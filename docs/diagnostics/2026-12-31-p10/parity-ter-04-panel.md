# TER-04 · 面板与活动终端（#840）

2026-12-31，Windows 10.0.26300 x64。在 [#927](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/927) 的 `7a3a315f` 上接入 #838、#839。覆盖本地面板内独立实例。

## 固定版入口与实现

| Code-OSS 4bda7217 | Alula |
| --- | --- |
| [容器、显示与焦点](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalView.ts#L116-L223) | [PanelViewTab](../../../app/lib/workbench/layout_model.dart) 追加 terminal，保留原有索引。使用 [P05 标准标签、分组、折叠、位置与布局持久化](../../../app/lib/workbench/workbench_page.dart)。存在移入视图时水平留白调整到每侧 8，避免最后一个标签落在工具按钮下。布局只保存视图，不持久化命令、合并环境或进程。 |
| [新建](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L1217-L1266)和[配置选择](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L1540-L1564) | 查看菜单、面板标签、工具栏、命令面板和[快捷键](../../../app/lib/workbench/keybindings.dart)共用[工作台命令](../../../app/lib/workbench/workbench_terminal_panel.dart)。以下均以 workbench.action.terminal. 为前缀。toggleTerminal（Ctrl + 反引号）显示或隐藏，new（Ctrl + Shift + 反引号）使用默认项，newWithProfile 使用选择器或 profileName。沿用[配置检查](../../../app/lib/workbench/workbench_terminal_profiles.dart)、不安全路径确认和 [TerminalLaunchContext](../../../app/lib/terminal/terminal_environment.dart)，保留外部回调优先级。 |
| [聚焦与前后切换](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L498-L560)、[切换实例](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L1407)和[关闭](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L1280) | focus 空时新建，focusPrevious、focusNext 循环选择，switchTerminal 从下拉列表按实例 ID 选择或弹出快捷选择器。kill 只释放活动实例，优先切到后继。空态允许重试，正常退出保留末帧与退出码供关闭。只有活动实例安装 [TerminalViewport](../../../app/lib/terminal/terminal_viewport.dart)，隐藏和非活动实例仍由各自的控制器 ACK。 |
| [上下文](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalContextKey.ts#L13-L32) | 共享 terminalProcessSupported、terminalIsOpen、terminalCount、terminalGroupCount、terminalViewShowing、terminalFocus、terminalFocusInAny、terminalHasBeenCreated 与本地 terminalStarting。当前一实例一组。非 Windows 平台显示未支持，不替代 Unix PTY。 |

[窗口模型](../../../app/lib/terminal/terminal_panel.dart) 包括已退出实例最多保留 16 项，一次一个待启动请求，仍受原生每工作区 8 个活跃会话等限制。主工作区服务重置、页面销毁时取消探测并使旧代次失效。窗口关闭在保存成功后等待待启动与释放中的所有项，随后调用原生关闭。只恢复布局时不自动启动 shell。

## 操作和证据

```powershell
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub --reporter expanded --concurrency=5 test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/sidebar_view_move_integration_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart
Pop-Location
```

[面板夹具](../../../app/test/parity_ter_04_panel_test.dart) 使用隔离配置、临时目录和固定探测结果。通过真实 DLL 启动系统 Windows PowerShell，以不同 UTF-16LE EncodedCommand 参数区分进程。3 项面板测试和组合回归共 281 项通过。第一次复跑发现旧面板移入标签被工具区遮挡，修复留白后原有 5 条失败断言均通过。

| 用例 | 操作和预期 | 实测 |
| --- | --- | --- |
| parity-ter-04-panel-normal | 空窗用键盘打开默认 Alpha，在面板下拉菜单选 Beta。两者应分别使用各自参数，输入只到前台 | 进程报告 DIR=home，键入 a 回显 ONE=a。第二个 PID 不同，START-TWO、TWO=b，第一屏无 ONE=b。下拉切换、前后循环命中正确的控制器 |
| parity-ter-04-panel-boundary | 移至右侧、快捷键折叠与恢复。项目窗关闭面板再聚焦，逐个杀掉运行中的实例 | 面板位置变化后仍聚焦。隐藏时上下文取消焦点且两个 PID 均在，恢复后再次聚焦。项目回报 DIR=project，隐藏未关闭，关闭第二个后仅第一个 PID 在，关闭最后一个后无视口 |
| parity-ter-04-panel-failure | 指定不存在的启动目录，然后重试正常配置 | missingDirectory，实例为空，保留面板焦点。重新聚焦启动默认项后清除错误，键盘焦点回到终端 |
| parity-ter-04-panel-platform | PowerShell 收到 q 后退出 17。仍有活动进程时卸载工作台 | 显示退出码并可单独移除。卸载后等待控制器结束，用 tasklist 按 PID 检查两个子进程均已退出，列表为空 |

[mem-probe](parity-ter-04-panel-probe.json) 以 0.25 秒间隔采得 36 个测试进程树样本。Private Bytes 峰值 1601.9 MiB，末端 40% 中位 1540.0 MiB，结束进程列表为空。包含 Flutter 工具和编译器，与[空工作台 Release 基线](../../baselines/2026-10-26/alula-w2-empty.md)的 204.7 / 189.9 MiB 不能直接计算差值。

独立视口的[参考图和差异](parity-ter-09-viewport.md)仅覆盖网格。本次记录 1420×960、DPR 1 的工作台组件行为。完整窗口视觉对拍、原生系统关闭按钮与异常退出、IME、Linux/macOS 实机和 Unix PTY #826 仍未验证。确认、重启、标题与扩展菜单分别由 #841–#843 接续。面板外位置留给 #852，不执行 #911 复核。

GitNexus 预检对工作台、布局模型、快捷键和窗口模型报告 CRITICAL，已检查面板组、命令分派、焦点切换和销毁调用路径。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 472 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4170 通过、14 跳过）和 Harness 100/100。
