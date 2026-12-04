# FS-15 递归文件监听与路径合批

Issue #74 对应 feat-568，基线为 `7fb10797`。固定版对照从 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的编译产物加载文件服务、递归磁盘 watcher 和路径合并函数。[工作区监听](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/workspaceWatcher.ts) · [事件合并](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/files/common/watcher.ts) · [已打开文本模型](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/textfile/common/textFileEditorModelManager.ts)

| 场景 | 固定版对照 | Alula 复验 |
| --- | --- | --- |
| 多层目录创建、修改和突发写入 | 真实递归监听返回受影响路径，同一路径的重复更新合并为一条。 | 真实文件系统覆盖已有深层文件修改、建多层目录、30 次写入和最终内容。工作台按事件路径读回已打开的干净文档与有关目录。 |
| 移动和删除 | 目录移动包含旧路径删除及新路径增加。父目录删除匹配旧路径下的文档。 | 移动后 Explorer 显示新路径，旧缓冲标为已移动或删除且可继续编辑。真实 Linux/Windows 监听覆盖移入后的后续写入及递归删除。 |
| 无关路径和脏缓冲 | 文本模型按收到的资源增改事件决定是否重载。脏模型跳过自动重载。 | 组件夹具让同工作区另一分支在磁盘上静默变化，先只送受影响分支的事件。另一分支及其已打开文档维持原状，送达对应事件后才刷新。相关脏文档按 P02 冲突规则保留本地编辑与磁盘原内容。 |
| 切根和释放 | 释放旧监听后，新根接收事件，旧根变更不再送达。 | 工作台从旧根切到新根，取消旧订阅与已排队批次。两边的静默改动都保持原状，新根事件随后只刷新新根。 |

原版 Alula 在 WSL2 对同一组件夹具将无关的 `silent.txt` 带入 Explorer。修复后，夹具逐项检查两条分支、打开文档回读、冲突、移动、删除和切根。新的刷新路径复用 Rust 目录枚举与文档读取，继续使用 ABI 55。

默认合批从首条事件开始计时 600 ms，到 1,024 个路径时提前投递。删除和移动覆盖路径下的子树。Linux 为每个发现的真实子目录注册 inotify，最多 16,384 个目录，也受系统原生限额约束。停止监听时释放订阅和待发批次。macOS 实机、网络卷、符号链接指向的外部子树、监听超限和操作系统事件溢出恢复尚未验证。

GitNexus 在基线将监听启动和防抖标为 CRITICAL 和 HIGH。工作台的生产调用由打开工作区和会话恢复进入，同一批次在刷新 Explorer 后进入既有文档冲突判定。手动重新检查仍遍历打开文档。

## 复测命令

```bash
# 仓库根目录，固定版参考目录需包含 out/ 和本平台的 watcher 二进制。
node tools/vscode-parity/parity-fs-15.mjs "/path/to/pinned-code-oss"
cargo fmt --check
bash init.sh
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_fs_15_test.dart test/workspace_watcher_test.dart \
  test/parity_fs_13_test.dart test/parity_fs_14_test.dart test/core_sync_test.dart \
  test/text_diff_test.dart
```

## 本次验证

- Windows 完整门禁通过，Flutter 2,292 项通过、5 项跳过。Rust 格式检查与 Windows、WSL2 Linux 的 Flutter 静态分析均通过，项目 harness 100/100。
- Windows 和 WSL2 Linux 的固定版 Code-OSS 夹具各通过 5 个场景。Linux 使用 WSL2 的本地文件系统和 Linux 版 Parcel watcher。
- WSL2 Linux 的 Flutter 专项 60 项通过、1 项跳过，包括真实递归监听、工作台路径分派、FS-13/14、核心同步与 UTF-16 差分。
- Windows 使用 `tools/mem-probe` 对同一 Dart 监听夹具做前后各 10 秒采样。每轮创建 312 个目录、1,728 个文件并逐个改写两遍。进程树 Private Bytes 峰值为 195.0 → 194.1 MiB，稳态尾部中位为 194.0 → 191.7 MiB。仓库[完整桌面空窗基线](../../baselines/2026-10-26/alula-w2-empty.md)的稳态为 189.9 MiB，测量对象为 Flutter 桌面进程。本次前后变化仅对应独立 Dart 夹具的单轮样本。
