# FS-12 根目录失效与工作区切换

Issue #81 对应 feat-575，基线 ae26c82c。工作台复用 #74/#75 的有界监听和重扫、#77 的有序根，以及 P02 的磁盘状态和关闭确认。

| 场景 | 固定版 Code-OSS 对照 | Alula 行为 |
| --- | --- | --- |
| 删除、移走或暂时无法读取 | Explorer 根记录错误，其他根仍能列出。恢复原路径后可重新读取。 | 保留工作区根的路径、顺序与显示名称。重扫只影响失效范围。已打开的脏缓冲仍可编辑和恢复。原路径重新可读后恢复监听和文件树。 |
| 工作区切换 | 在要求确认的分支，取消会否决关闭，丢弃需显式选择。 | 复用 P02 的保存、取消和不保存决策。关闭编辑器前重验目标路径。取消或目标在确认期间消失时，原工作区和编辑缓冲仍可用。 |
| 任务与订阅归属 | 删除根的订阅随根释放，仍在工作区的根保留订阅。 | 旧根移除或切换时取消待处理事件、重订阅和父目录监听。主根失效时取消搜索并关闭其 LSP，保留健康根的监听。主根恢复后，搜索和资源采样可再次使用，启用自动 LSP 的窗口按现有设置恢复服务。 |

父目录监听只处理根路径的结构事件，覆盖原生目录订阅跟随 inode 移动的情况。每根最多增加一个非递归订阅，健康根沿用事件驱动。重新出现的目录按原路径打开，脏文档仍按 P02 保存点检查磁盘冲突。显式移除工作区根沿用 FS-10，并可保留在编辑器里打开的文件。切换主根前已开始的 Git 写操作可以完成，旧的只读刷新结果随服务实例失效。

固定版夹具加载 4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e 的编译产物。它对真实目录执行改名、恢复与删除，驱动 Explorer 模型，并注入关闭对话框和订阅记录器核对取消及作用域释放。[Explorer 模型](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/common/explorerModel.ts#L312-L336) · [工作副本确认](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/workingCopy/electron-browser/workingCopyBackupTracker.ts#L295-L328) · [订阅归属](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/workspaceWatcher.ts#L50-L60)

## 复测

    node tools/vscode-parity/parity-fs-12.mjs /path/to/compiled-pinned-code-oss
    cargo fmt --check
    bash init.sh
    node scripts/validate_harness.mjs
    cd app
    flutter analyze --no-pub
    flutter test --no-pub test/parity_fs_12_test.dart test/parity_fs_09_test.dart test/parity_fs_10_test.dart test/parity_fs_11_test.dart test/parity_fs_15_test.dart test/workspace_watcher_test.dart test/workspace_watcher_recovery_test.dart test/operation_notifications_test.dart test/workbench_saved_compare_test.dart

在已有 rust-analyzer 的环境，把 ALULA_FS12_REAL_LSP 设为 1 后运行 FS-12 专项可附加真实语言服务进程的工作区归属检查。Windows 使用 PowerShell 的环境变量语法。WSL2 设置 no_proxy 和 NO_PROXY 让 Flutter 测试回环连接直连。

## 验证记录

- 固定版夹具在 Windows 与 WSL2 Ubuntu 24.04 验证根删、重命名、读回、关闭取消和订阅释放。
- 使用同一专项在既有 ae26c82c 基线上复现两个问题。根移走后旧搜索进程未收到取消，目标目录在脏确认期间消失时原缓冲区被关闭。
- Windows 完整 init.sh 通过，Flutter 通过 2,320 项、跳过 5 项。Rust 格式、Flutter 静态分析与仓库 harness 均通过。
- Windows FS-12 和保存态比较专项 16 项通过。真实 rust-analyzer 在单轮切换时触发核心已有的一秒退出超时，进程树进入强制终止路径，随后进程清单中没有旧根的语言服务。
- WSL2 工作台专项 58 项通过，含保存态比较。使用真实目录、Rust 核心与 rust-analyzer。搜索的进程取消用注入的进程检查次数，仍存根的变更由原生订阅投递。
- Windows mem-probe 对同一独立 Dart 负载各采样一轮。64 个健康根，每根 8 个空子目录，采样间隔 0.5 秒。进程树 Private Bytes 峰值和稳态尾部中位数均从 198.8 MiB 到 201.8 MiB。仓库最近的[桌面空窗基线](../../baselines/2026-10-26/alula-w2-empty.md)为 189.9 MiB。独立监听样本比较同一负载的变化，桌面基线提供量级参照。

## 待验收

macOS 实机、Windows 网络卷及实际拔盘待复测。离线用本地路径不可用和重新出现复测。固定版夹具覆盖关闭确认分支，热退出和原生窗口交互保留单独验收。
