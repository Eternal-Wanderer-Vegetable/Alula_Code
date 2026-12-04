# FS-16 文件监听溢出与失效恢复

Issue #75 对应 feat-569，基线 `030de840` 已包含 #74。固定版 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。对照夹具加载该版本的编译产物。[watcher 客户端](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/files/common/watcher.ts) · [Parcel watcher](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/files/node/watcher/parcel/parcelWatcher.ts) · [挂起订阅](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/files/node/watcher/baseWatcher.ts)

| 场景 | 固定版观察 | Alula 复验 |
| --- | --- | --- |
| 溢出和事件遗漏 | Parcel 记录重扫信号。传输级错误会重建客户端并重放请求，最多五次。 | watcher 报错或结束后重订阅，再发出受影响子树的失效批次。Windows 原生夹具阻塞监听 isolate、由另一个 isolate 写入 12,000 个长文件名，触发底层 watcher 意外结束。注入夹具验证漏报的 Explorer 节点、干净文档和脏文档冲突。 |
| 权限和订阅中断 | 单个请求的 EACCES 保留其他请求。缺失根目录挂起，目录出现后恢复真实事件。 | 权限未恢复时显示降级状态，继续重试并重扫。WSL2 用 `chmod 000` 触发真实目录权限错误，恢复权限后重新收到事件。逐目录模式下健康兄弟分支继续监听。 |
| 递归能力降级 | 固定版按请求选择 Parcel 与 Node.js watcher。 | 注入递归订阅不可用后复用逐目录订阅，验证深层文件的后续事件。Linux 日常使用同一逐目录路径。 |
| 切根和停止 | 释放客户端和原生 watcher 后停止投递。 | 切根取消旧监听的待发批次和恢复任务。另在重新订阅的取消等待期间调用 `stop`，验证不会再次安装订阅或重扫。 |

工作台通过通知中心显示恢复中、降级、已恢复和逐目录监听。错误原因与目录写入 `WorkspaceWatcher` 日志。恢复默认从 800 毫秒开始，仍失败时退避至最多每 30 秒一次。健康监听没有恢复计时器。恢复后按作用域重列 Explorer 已缓存的目录，并经 P02 对账已有文档。根级订阅失效时重扫根范围，逐目录订阅失效时保留兄弟分支。待恢复路径超过 1,024 条时合并为根范围。逐目录订阅维持 16,384 的上限。

原版工作台在同一故障注入中缺少中断通知和后续恢复。新增回归在 WSL2 的 `030de840` 上首先因缺少中断通知失败。实现复用 Rust 工作区枚举、文档读取和 ABI 55。

## 复测命令

```bash
# 仓库根目录。参考目录需包含固定提交的 out/ 与匹配平台的 Parcel watcher。
node tools/vscode-parity/parity-fs-16.mjs "/path/to/pinned-code-oss"
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub test/workspace_watcher_recovery_test.dart \
  test/workspace_watcher_test.dart test/parity_fs_15_test.dart \
  test/parity_fs_13_test.dart test/parity_fs_14_test.dart \
  test/core_sync_test.dart test/text_diff_test.dart
# Linux 以普通用户在本地文件系统执行。
dart run tool/parity_fs_16_native_probe.dart
```

## 平台与观测

- Windows 完整 `bash init.sh` 通过，Flutter 2,299 项通过、5 项跳过。WSL2 Flutter 专项 67 项通过、1 项跳过。两端 Flutter 静态分析、Rust 格式检查以及项目 harness 100/100 通过。
- 固定版夹具在 Windows 和 WSL2 Linux 各通过三个检查点。原生 Alula Dart 夹具在 Windows 通过实际缓冲区溢出后的恢复，在 WSL2 Linux 通过实际权限恢复。两端验证重新收到普通事件和停止后静默。
- Windows 用 `tools/mem-probe` 对相同的独立 Dart 监听负载，各采样 9 秒，每 0.5 秒一次。每轮创建 312 个目录、1,728 个文件并逐个改写两遍。进程树 Private Bytes 峰值从 193.7 到 194.6 MiB，稳态尾部中位数从 192.7 到 193.6 MiB。仓库[完整桌面空窗基线](../../baselines/2026-10-26/alula-w2-empty.md)稳态为 189.9 MiB。两个单轮 Dart 样本用于观察该工作负载，桌面数据提供量级参照。
- Linux 已覆盖错误与结束信号注入，以及操作系统权限错误。Dart 的 inotify 后端将无匹配订阅描述符的事件丢弃，应用无法从 `Directory.watch` 得知被运行时丢弃的内核 `IN_Q_OVERFLOW`。macOS 实机、网络卷和实际耗尽系统订阅配额保留复测。[Dart inotify 实现](https://github.com/dart-lang/sdk/blob/main/runtime/bin/file_system_watcher_linux.cc) · [Dart 事件分派](https://github.com/dart-lang/sdk/blob/main/sdk/lib/_internal/vm/bin/file_patch.dart)
