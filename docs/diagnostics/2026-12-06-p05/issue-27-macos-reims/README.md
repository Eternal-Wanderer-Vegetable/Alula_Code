# Issue #27 macOS Reims-Go 虚拟机复验

2026-12-06 在已有的 `macos-tahoe` 上补测。Reims-Go 的 `vm list` 和 QEMU `query-status` 均返回 `running`。客体桌面已解锁，`sw_vers` 返回 macOS 26.7.0（25G342），`uname -m` 返回 `x86_64`。客体为 Reims vGPU，Reims Display 的 framebuffer 与逻辑尺寸均为 2336 × 1320，100 Hz，系统浅色、`zh_Hans_US`，Alula 使用启动默认深色主题与默认字体。测试时临时选用美式输入源。记录适用于这个虚拟显示环境，未做固定版 Code-OSS 像素比较。

Issue #27 按 Reims-Go 虚拟机补测范围结案，Apple Silicon 实机剩余项目迁至 #155。实机窗口、辅助窗和历史退出记录见 [PR #148 的实机证据](../issue-27-macos-device/README.md)。 [已关闭的 Issue #27](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/27) · [实机验收 #155](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/155)

## 官方 Intel 预览包

归档 `alula-code-v0.1.0-preview-macos-x64.zip` 对应 `641dddbb059cdd06aa4251b338090c1985952ff1`，宿主和客体 SHA-256 均为 `ba81f0e8ebe7fff447658fcff8322bfaacf1bead5f58d4d264cc9d60877d2371`。用 `open -n -W` 与 `--native-titlebar` 在客体临时目录启动，状态栏显示 ABI 54。输入经 QEMU 客体键盘和绝对指针，保存内容另从客体磁盘读取。 [官方预览发布](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/releases/tag/v0.1.0-preview)

| 检查 | 客体观察 |
| --- | --- |
| macOS 原生菜单、焦点 | 鼠标展开应用菜单和“文件”菜单。Terminal 切回 Alula 后，系统菜单回到 `alula_app`，Alula 标题栏按钮恢复彩色。 |
| 主窗控件 | 拖动标题栏和右下角改变位置与大小。黄色按钮将窗口最小化到 Dock，点击缩略图还原。绿色按钮进入全屏，移到屏幕顶边后再次点击绿色按钮恢复窗口。 |
| 辅助窗 | 由文件标签菜单“在新窗口打开”创建，移动辅助窗并在主辅窗之间切换焦点，两个窗口的系统标题栏按焦点改变。点击辅助窗系统红色关闭按钮后，两个窗口均消失，原应用 PID `7178` 退出。此包在 PR #148 修复之前。[辅助窗截图](preview-auxiliary-window.png) |
| 系统键盘输入与保存 | `⌘N` 新建，键入 `ALULA-ISSUE27-KEYBOARD`，`⌘S` 出现另存为。确认后客体磁盘内容与输入完全一致。 |
| Finder 文件拖放 | 将 `finder-drop.txt` 从 Finder 拖到已有编辑区，打开同名标签并显示 `Alula macOS Finder file drop 27.`。[编辑器截图](preview-finder-drop.png) |
| TextEdit 文本拖放 | 选中文字后尝试拖入 Alula，编辑器没有插入文本。未独立确认 TextEdit 是否发布了文本拖放数据，记录为未通过验证。 |
| Safari 文本拖放（自绘标题栏） | 同一包用 `--custom-titlebar` 启动后，从 Safari 将声明 `text/plain` 和 `effectAllowed=copy` 的本地夹具拖到编辑区。源页面记录 `dragstart` 和 `dropEffect=none`，编辑器没有插入标记。相同源和客体指针拖到 TextEdit 时，文本插入且源页面返回 `dropEffect=copy`。[Alula 结果](preview-safari-text-drop.png) · [TextEdit 对照](preview-safari-text-control.png) |
| 系统菜单 Quit | 点击 `Quit Alula Code` 后，原生和自绘标题栏两种模式下，应用和 `open -W` 进程均在 15 秒后仍存活。按应用可执行路径核对 PID 后发送 SIGTERM 清理，之后应用和 wrapper 均退出，wrapper 退出码为 0。[菜单截图](preview-native-quit-menu.png) · [进程记录](preview-quit.json) |
| 主窗红色关闭按钮 | 点击后主窗消失，随后两个 PID 均已退出。首轮脚本未取得 wrapper 退出码，进程消失由客体直接复查。 |

预览包结果按发布提交保留。辅助窗关闭的修复来自后来合入的 PR #148。

## 当前提交的托管构建

`main` 的 `e0b126ba21bcf870eb4613aba2867edd08fcb243` 在 macOS Intel 托管任务中通过 Flutter 静态分析。Flutter 测试 2,404 项通过、3 项失败、23 项跳过。失败分别位于 `workspace_watcher_test.dart`（移动后子目录事件）、`parity_fs_06_filter_sort_test.dart`（Explorer 筛选）和 `parity_fs_07_test.dart`（Explorer dirty 装饰）。任务在 Release 构建之前退出，没有发布这个提交的 Intel 安装包，因此该提交的虚拟机复验待构建。 [macOS 任务](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/47622613905/job/145996861909)

同一运行的 Linux 任务通过，Windows 任务在 Accessibility Tree/Smoke Lifecycle 检查失败。Windows 隔离检出的 `bash init.sh` 完成，Flutter 2,424 项通过、6 项跳过。另行通过 `cargo fmt --check`、`flutter analyze` 和仓库 harness。 [Platform Availability](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/47622613905)

## 复测方法

1. 在解锁的客体桌面使用与本记录相同的主题、字体、输入源和显示设置。将核对过 SHA-256 的 x86_64 归档解包到临时目录。
2. 用 `open -n -W` 启动，分别传入 `--native-titlebar` 和 `--custom-titlebar`。记录 `open` PID，按解包后完整可执行路径识别唯一的 Alula PID。记录两者的启动与退出。
3. 在编辑器里用客体键盘新建、输入和保存，读取测试文件字节。用 Finder 拖普通文本文件到已有编辑页中心。跨应用文本以 Safari 的本地拖放夹具发出单个 `text/plain` 标记，由 TextEdit 检查同一拖放源和指针路径。
4. 点击 macOS 顶部应用菜单中的 `Quit Alula Code`，从菜单操作后采样 15 秒。若超时，记录应用和 wrapper 的实际存活状态。清理信号和清理后的 wrapper 状态单独记录。
