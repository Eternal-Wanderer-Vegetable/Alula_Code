# TER-04 · 终端入口（#843）

2026-12-31，Windows 10.0.26300 x64。基于 [#930](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/930) 的 `76942fc5`，沿用 ABI 132 和面板现有的 ConPTY、身份与关闭策略。

## 固定版和接入点

| Code-OSS 4bda7217 | Alula 行为 |
| --- | --- |
| [Terminal 主菜单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalMenus.ts#L57-L119) | P05.490 的[主菜单](../../../app/lib/workbench/workbench_page.dart)使用[分组声明](../../../app/lib/workbench/workbench_terminal_entry.dart)和同一个 CommandService。经典、紧凑和平台菜单共用名称、快捷键、启用条件与焦点策略。新操作在终端命令注册后可向 _terminalMenuGroups 追加 ID 和名称。现阶段提供 new、newWithProfile、selectDefaultShell、快速访问、focusPrevious、focusNext、rename、changeIcon、changeColor、恢复外观、relaunch、kill 和 killAll。保留查看菜单中的 toggleTerminal。 |
| [内置终端引导](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/welcomeGettingStarted/common/gettingStartedContent.ts#L499-L505) | P05.503 的[引导](../../../app/lib/workbench/walkthrough.dart)在支持终端且没有打开实例时提供“打开终端”，复用 toggleTerminal。[欢迎页](../../../app/lib/workbench/welcome_page.dart)另提供“切换或新建终端…”进入快速访问，现有实例不会因打开入口而关闭。 |
| [Open View](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/quickaccess/browser/viewQuickAccess.ts#L171-L184) | P05.491 和 P05.505 继续使用现有布局的面板区域。输入 `view 终端` 可显示并聚焦，已有实例时不重复创建。按组和标题列出每个面板会话，当前每组一个实例，显示序号从 1.1 开始，选择时按实际会话 ID 切换。 |
| [命令注册](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/quickAccess/browser/terminal.quickAccess.contribution.ts)与[列表](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/quickAccess/browser/terminalQuickAccess.ts) | P05.505 注册 `term `（含末尾空格）、workbench.action.quickOpenTerm、quickOpenNavigateNextInTerminalPicker 和 quickOpenNavigatePreviousInTerminalPicker（后两项同前缀 workbench.action.）。导航限同窗口、当前路由且有焦点的[选择器](../../../app/lib/workbench/quick_input.dart)。无参数 switchTerminal 复用该列表，整数参数只切换指定实例。列表保留两种新建入口，按标签模糊匹配，显示图标、颜色、描述和语义详情。右方向键在输入末尾支持后台接受。 |
| [重命名、终止和后台接受](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/quickAccess/browser/terminalQuickAccess.ts#L88-L153) | 行按钮把对象传给[重命名](../../../app/lib/workbench/workbench_terminal_identity.dart)或[关闭](../../../app/lib/workbench/workbench_terminal_panel.dart)，操作前确认实例仍存在。取消关闭后选择器保留键盘焦点。活动项跟随实例退出刷新。主窗口失焦期间 terminalFocus 为假。 |

## 复现

```powershell
bash scripts/build_core.sh
Push-Location app
flutter.bat test --no-pub --reporter expanded --concurrency=5 test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/widget_test.dart test/welcome_page_test.dart test/welcome_startup_test.dart test/walkthrough_progress_store_test.dart test/walkthrough_test.dart test/workbench_quick_access_contributions_test.dart test/workbench_quick_access_help_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_palette_focus_test.dart test/quick_input_async_test.dart test/quick_input_steps_test.dart test/quick_input_groups_test.dart test/quick_input_history_test.dart test/quick_input_focus_cycle_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart
flutter.bat test --no-pub --reporter expanded test/parity_ter_04_panel_test.dart test/workbench_quick_access_contributions_test.dart test/workbench_quick_access_help_test.dart
Pop-Location
```

[临时工作台与 PowerShell 脚本](../../../app/test/parity_ter_04_panel_test.dart)使用真实 Windows 子进程。[新增入口测试](../../../app/test/parity_ter_04_entry.dart)覆盖 5 项，面板文件共 17 项。组合回归 378 项通过，补充 Open View 实例行后第二条 Flutter 命令 23 项通过。另更新[菜单顺序](../../../app/test/widget_test.dart)和[引导计数及窄窗口更多菜单路径](../../../app/test/walkthrough_test.dart)。

| 用例 | 操作和预期 | 实测 |
| --- | --- | --- |
| parity-ter-04-entry-normal | Welcome 进入后取消，再由引导创建 Alpha。隐藏面板后在 Open View 接受终端项 | 首次取消仍为 0 项，引导创建后不再显示创建步骤，Open View 聚焦原实例，数量仍为 1 |
| parity-ter-04-entry-boundary | 两个 Alpha，依次输入 `view Alpha`、`view 2.1:`、`term aph`，前后导航、Enter、右方向键、Esc，重开后按编号过滤，重命名再关闭后台项 | Open View 两行可单独接受，快速访问匹配两个同名项。Enter 聚焦第一项，右方向键切到第二项而输入框保留，Esc 返回面板。第一项改为 Build 后按 Bld 命中，关闭后仅剩原第二项 |
| parity-ter-04-entry-failure | 后台 PowerShell 内启动 cmd，在 confirmOnKill=panel 下取消行终止。再让活动 shell 自行退出 | 取消后原 PID 存活，活动项未变，继续输入可清空过滤。第二项退出后行消失，第一项恢复为活动项。选择器以外的导航命令禁用 |
| parity-ter-04-entry-platform | 经典菜单 Alt+T、S，紧凑菜单 T、S，Flutter TargetPlatform.macOS 平台菜单模型，Windows 窗口失焦和恢复回调 | 空列表终止禁用，仍可选择两种新建。打开后紧凑和平台菜单终止可用，切换入口指向 1: Alpha。失焦到恢复时 terminalFocus 从假回真，原实例不变 |

列表监听只在选择器存在时挂载，每次最多读取面板的 16 个会话。关闭时撤销监听，用令牌避免旧路由清空新选择器的上下文。无后台轮询。[mem-probe](parity-ter-04-entry-probe.json) 每 0.25 秒采样，137 个样本，含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1690.0、尾部 40% 中位 1562.5 MiB，结束列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 的 204.7 / 189.9 MiB 不可用于推算本次应用增量。GitNexus 标记共享工作台、QuickInput、Welcome 和终端面板 CRITICAL，引导选择 HIGH，已核对导航、菜单状态和关闭链路。

尚未验收实体窗口间切换、macOS 原生菜单、Linux/macOS 实机、Unix PTY #826 和同尺寸视觉对拍。编辑器内终端、分屏、多窗口间移动和后续任务菜单按各自票推进。阶段复核留给 #911。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 473 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4184 通过、14 跳过）和 Harness 100/100。
