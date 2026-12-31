# TER-05 · 固定行列、按内容调宽与尺寸提示（#850）

2026-12-31，Windows 10.0.26300 x64，Flutter 3.50.3，初始 1420×960、DPR 1。基于 [#938](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/938) 的 `93af34c2`，直接前置 #849 已关闭。终端使用真实 ConPTY 和 PowerShell 夹具。

## 固定版对照

| Code-OSS 4bda7217 | 实现和差异 |
| --- | --- |
| [设置固定尺寸](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L1387-L1404)、[分步输入及尺寸切换](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts#L2238-L2359) | [命令](../../../app/lib/workbench/workbench_terminal_panel.dart) `workbench.action.terminal.setDimensions` 依次询问列和行，每轴留空用自动值，两轴留空回到自动布局。也可传入含 cols 或 rows 的对象。固定版第二步前已写入第一项，本实现遵循 #850 的取消约束，两次输入成功后一起提交，复查会话仍活动。限制 1–512 列、1–256 行、最多 32768 格。单轴固定时优先限制自动轴。 |
| [按内容调宽及 Alt+Z](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L1456-L1472)、[标签菜单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalMenus.ts#L657-L666)、[标题变量](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts#L2832-L2834) | [面板](../../../app/lib/terminal/terminal_panel.dart)和[标签](../../../app/lib/terminal/terminal_tabs.dart)提供设置及宽度切换，按票面要求在菜单增加设置固定尺寸。sizeToContentWidth 作用于活动实例，[Alt+Z](../../../app/lib/workbench/keybindings.dart)只在终端打开且输入聚焦时触发。sizeToContentWidthActiveTab 使用标签选择。当前已固定宽度时重置两轴，短行不缩窄。上限取 4096 逻辑像素可容纳的完整格数和剩余格数预算的较小值。重启保留设置，[模板](../../../app/lib/terminal/terminal_identity.dart)支持 `${fixedDimensions}`。 |
| [跨折行宽度](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L731-L761) | [Rust 终端](../../../crates/editor-terminal/src/vt/history.rs)按需从活动缓冲区底部回扫至视口顶部，软换行跨过顶部时继续回溯至保留的行首。排除擦空的尾格，保留显式空格。末字符为双宽字形时计足两格，可能比固定版按末尾非空单元定位多一列。没有新增滚动缓存或定时查询。[终端宿主](../../../crates/editor-core/src/terminal_host.rs)核对会话代次后响应 contentWidth，不生成帧或消费 ACK。[Dart 桥](../../../app/lib/bridge/alula_terminal.dart)通过[控制器](../../../app/lib/terminal/terminal_view_controller.dart)调用，双方 ABI 132 → 133，异步返回时核对会话、存活状态和固定值。 |
| [开关默认值](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/resizeDimensionsOverlay/common/terminalResizeDimensionsOverlayConfiguration.ts#L10-L19)、[挂载时机](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/resizeDimensionsOverlay/browser/terminal.resizeDimensionsOverlay.contribution.ts#L27-L57)、[提示计时](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/resizeDimensionsOverlay/browser/terminalResizeDimensionsOverlay.ts#L14-L62)、[样式](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/resizeDimensionsOverlay/browser/media/terminalResizeDimensionsOverlay.css) | [窗格](../../../app/lib/terminal/terminal_splits.dart)按会话对象挂载[固定网格和提示](../../../app/lib/terminal/terminal_dimensions.dart)。溢出时按实际网格范围滚动，没有模拟上游额外的滚动条留白。提示由控制器已应用的尺寸驱动，居中、忽略指针、liveRegion，沿用编辑器浮层颜色和高对比描边。默认开启，`terminal.integrated.resizeDimensionsOverlay.enabled` 关闭或组件销毁时取消计时。挂载后一秒内不显示，重新挂载重新计时，固定版按 PTY 就绪时间起算。每次尺寸变化重计 500 ms，随后 80 ms 淡出。每窗格两个随组件释放的滚动控制器和最多一个隐藏计时器。 |

## Windows 复现

```powershell
cargo test -p editor-terminal
cargo test -p editor-core stale_request_cannot_access_or_release_the_replacement
bash scripts/build_core.sh
Push-Location app
flutter.bat test --no-pub --reporter expanded test/parity_ter_01_bridge_test.dart
flutter.bat test --no-pub --plain-name parity-ter-05-dimensions --reporter expanded test/parity_ter_04_panel_test.dart
flutter.bat test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart
Pop-Location
```

[VT 专项](../../../crates/editor-terminal/tests/parity-ter-05-dimensions.rs) 4 项，终端 crate 共 40 项通过。旧代次请求测试通过。另用 Rust 1.101.0 对 editor-core 和 editor-terminal 运行全目标 Clippy，-D warnings 通过。[桥测试](../../../app/test/parity_ter_01_bridge_test.dart) 5 项、[工作台夹具](../../../app/test/parity_ter_04_panel_test.dart)下的[尺寸](../../../app/test/parity_ter_05_dimensions.dart)和[调宽](../../../app/test/parity_ter_05_content.dart)专项 6 项、扩展组合回归 500 项通过。

| parity-ter-05-dimensions 用例 | 操作与预期 | 实测 |
| --- | --- | --- |
| 正常 fixed、normal | 设定两轴，缩小窗口，再留空恢复。输出短行和长行，Alt+Z 切换，滚动并读取终端回复 | 940×800 窗口中 160×12 对应 1440×216，PTY 返回固定值，恢复后按可用空间重新匹配。短行保持自动，长行扩至 314 列，描述含 ↔314，横向滚动 160 像素，切换后恢复 |
| 边界 boundary、independent | 2704 列跨页折行后使用标签菜单。关闭提示并重启。拆分后仅改右侧单轴 | 超长行受限为 455 列，新 PID 仍保持该宽度，菜单可恢复自动值。关闭提示后无遗留。右侧依次固定 110 列、19 行及重置，左侧 PTY 尺寸不变 |
| 失败 invalid、drag | 输入 0、513 列、257 行、512×65，第二步取消。拖动 72 像素，间隔 230 ms 后再拖动 63 像素，在提示期内关闭组 | 非法值和取消后仍为 88×12，未增加 resize 次数。连续拖动提示对应最新 PTY 尺寸，650 ms 后消失，关闭后无陈旧提示 |
| 平台和协议 | 切换主副屏、带滚动历史回溯、组合字符及界和 🐙、显式空格、裁剪历史。ConPTY 80×12 有未确认帧时连续查询 | 宽度符合逻辑行，视口和标记不变。两次查询均为 156 列，当前窗口仍为 80×12，原帧仍需确认。旧 ABI 握手拒绝 |

GitNexus 编辑前对共享 ABI、面板、快捷键和颜色等标记 CRITICAL，替换窗格及颜色解析等为 HIGH，未解析项逐处查引用。组合回归覆盖命令、主题、设置、快速输入、面板、桥和文本差异。

[mem-probe](parity-ter-05-dimensions-probe.json) 每 0.25 秒采样，共 353 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 2027.0、尾部 40% 中位 1821.2 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。 本轮采样运行整个面板文件的 60 项测试，全部通过。末次内存读数 1.9 MiB，最终进程数 0。

未验证 Linux、macOS 原生行为，未进行固定版原生像素或辅助技术对拍。组间拖放留给 #851，阶段复核留给 #911。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 477 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4228 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。
