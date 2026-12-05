# FS-03 · Explorer 复制、粘贴与创建副本

Issue #85 对应 feat-579，基线为 `bfdb9a7a`。Explorer 菜单、命令面板以及树内 Ctrl/Cmd+C、Ctrl/Cmd+V 共用工作区文件服务。对文件粘贴使用其父目录，对目录粘贴进入该目录；在源目录自身粘贴则在同级创建副本。创建副本直接使用每个所选资源的父目录。

| 场景 | 可观察结果 |
| --- | --- |
| 文件与递归目录 | 逐字节核对 UTF-8 BOM、Emoji、CRLF 和二进制夹具。保留嵌套路径、中文名称及空目录。 |
| 名称冲突 | 使用固定版默认 `simple` 命名。文件在末尾扩展名前加 ` copy`、` copy 2`。目录名称中的点保留在后缀之前。已存在的路径保留原字节。 |
| 多选 | 复制文件和目录混选时，去掉已选目录覆盖的后代。目标选中首项。单个文件以固定标签打开并保留 Explorer 焦点。 |
| 脏工作副本 | 副本的磁盘字节来自源路径的已保存内容，目标工作副本继承源未保存文本。源文档 ID、版本、缓冲和磁盘字节保持独立。 |
| 失败与取消 | 复制前检查源和目标关系。缺失源、递归到自身后代均返回通知。取消前置检查时磁盘和剪贴板内容保持不变。批次取消会跳过尚未开始的条目，已完成条目保留。 |
| 原生权限 | Linux 用普通用户复制含不可读子文件的目录，核对 PermissionDenied、空目标和源文件字节。Windows 用拒绝共享读取的文件句柄复验，并核对目标和源。 |

ABI 59 将文件复制接入 Rust 本地文件服务。每个资源在目标卷上暂存并以排他重命名发布。后台 isolate 执行磁盘操作，未保存文本快照与现有撤销字符预算共用上限。

## 复测

```bash
node tools/vscode-parity/parity-fs-03.mjs /path/to/compiled-code-oss
cargo fmt --all -- --check
cargo test -p editor-workspace copy::tests
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_fs_03_test.dart
```

Windows 11 和 WSL2 Ubuntu 24.04 都用相同 JSON 夹具复验。固定版夹具运行编译后的 Copy/Paste 处理器、工作副本恢复回调和磁盘 FileService，使用适配器模拟 Explorer 选择、剪贴板和编辑器宿主。Alula 专项通过工作台菜单、命令和键盘事件执行，并由真实 Rust 动态库操作临时目录。Windows、Linux 和 macOS 的 Flutter 键位变体均有覆盖。

- Windows Flutter 全量 2,336 项通过、5 项跳过。Rust 工作区、Clippy、核心库构建和 Flutter 静态分析通过。Windows 整套复跑中，既有 FS-02 删除测试清理遇到文件占用。随后 FS-02 和 FS-03 专项 11 项全部通过。
- WSL2 的 `init.sh` 完整门禁通过，Flutter 2,337 项通过、4 项跳过。先用 `flutter pub get --offline` 解析缓存，再用 `--no-pub` 执行测试。FS-03 专项 6 项通过，非 root 用户验收了真实文件权限。仓库 harness 为 100/100。

Windows `mem-probe` 以 50 毫秒间隔采样同一 Python FFI 进程夹具。两组均先写入 256 MiB 文件，实验组调用 ABI 59 复制并核对 SHA-256。空闲组和复制组的私有内存尾部中位数分别为 12.0 MiB 和 12.1 MiB，采样峰值分别为 13.0 MiB 和 12.9 MiB。仓库最近的 W2 基线是 189.9 MiB 的空闲 Release 工作台，与本次 FFI 进程的采样对象不同。[仓库内存基线](../../baselines/2026-10-26/alula-w2-empty.md)

## 覆盖边界

固定版通过在同级粘贴触发 Duplicate 语义，Alula 提供独立的创建副本菜单项。固定版原生剪贴板确认由夹具覆盖取消，Alula 验证的是进度取消。复制缓冲覆盖当前工作台，固定版的原生文件剪贴板、`smart` 和 `disabled` 命名设置、复制撤销、剪切移动及拖放复制留待相应入口验收。macOS 实机、桌面键鼠和网络卷未运行。符号链接的跨平台系统权限未进行原生对拍。
