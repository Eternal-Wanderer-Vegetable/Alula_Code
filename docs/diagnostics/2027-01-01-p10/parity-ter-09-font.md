# P10 / TER-09 · 终端字体、连字与网格度量（#854）

2027-01-01，Windows，基于 #853 合入点 `826cdf76`。总览 #824，直接前置 #839 已关闭。P05、P07、N.2 保留验收缺口。沿用 #833 的列与 UTF-16 边界、#839 可见页和 #853 浮窗通道，未改变 ABI 或 PTY 所有权。

## 固定版与实现

| Code-OSS 1.145.0 快照入口 | 对应行为与 Alula 位置 |
| --- | --- |
| [配置定义](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalConfiguration.ts#L179-L238)、[字重](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalConfiguration.ts#L269-L301)、[配置解析](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalConfigurationService.ts#L132-L163) | [docs/12 §2.5](../../12-字体规范.md)、`app/lib/theme/workbench_typography.dart`、`app/lib/terminal/terminal_font.dart`。读取 `terminal.integrated.fontFamily`，为空时回退 `editor.fontFamily` 和平台栈。字号 `fontSize`、`fontWeight`、`fontWeightBold`、`letterSpacing`、`lineHeight` 分别控制大小、常规与粗体、列与行。Windows 默认 14、400、700、0、1。|
| [xterm 选项](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L242-L277)、[实例](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts#L2101-L2105) | `terminal_grid_painter.dart` 用普通体 W 测量。对齐锁定包的 `CharSizeService.ts` 与 `WebglRenderer.ts`，在设备像素上先舍入字形，再计算单元格。`terminal_viewport.dart`、`terminal_dimensions.dart`、`terminal_panel.dart` 将同一度量用于命中、绘制、PTY 行列、固定尺寸、内容宽度和分屏步长。|
| [连字设置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalConfiguration.ts#L194-L220) | `terminal.integrated.fontLigatures.enabled` 默认关闭。`featureSettings` 解析 OpenType 四字符标签及开关或数值。`fallbackLigatures` 默认采用固定版运算符表，另识别常见 fi / fl 组合。在同一行的单宽格中按最长匹配塑形，遇到不同样式、光标和选区边界即拆分。Flutter 未暴露字体 GSUB 表，不保证自动发现每个字体的专属序列。|
| [缩放贡献](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/zoom/browser/terminal.zoom.contribution.ts#L50-L161) | `app/lib/workbench/workbench_terminal_font.dart` 注册 `workbench.action.terminal.fontZoomIn`、`fontZoomOut`、`fontZoomReset`，沿用 P07 目标层、策略和 JSONC 写入。Windows Ctrl + 滚轮仅在 `terminal.integrated.mouseWheelZoom` 开启时生效。未新增默认快捷键、独立菜单、服务或 AI 贡献。|
| [字体平滑入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/terminalFontRendering.ts) | macOS 实验性 `fontRendering` 保留未验。`terminal_window.dart`、`workbench_terminal_window.dart` 和 `auxiliary_terminal.dart` 同步字体快照，浮窗按自己的 DPR 测量。缩放请求校验来源、焦点、开关和方向。|

## 同尺寸图像

参考为锁定版本的 Electron 43.8.3、xterm 6.1.0-beta.304、WebGL 0.20.0-beta.300 和 Ligatures 0.11.0-beta.301，独立渲染器运行，未启动完整 Code-OSS 工作台。Alula 使用 Flutter 3.50.3 的实际网格画笔读取[参考缓冲区](parity-ter-09-font-reference.json)中的列、字符和粗体属性，以隔离渲染差异。黑底白字，DPR 1，Cascadia Code / NSimSun，字号 16，字距 1，行高 1.15，开启 calt。使用 Windows 本机字体，仓库不分发字体或外部运行包。

| 指标 | 固定版 | Alula |
| --- | --- | --- |
| W 宽度、行框高 | 9.375、19 | 9.375、19 |
| 字母基线距行框顶部 | 15（下行 4） | 14.84375 |
| 单元格、网格、画布 | 10×21、32 列 5 行、320×105 | 10×21、32 列 5 行、320×105 |

| 参考 | Alula | RGBA 绝对差 |
| --- | --- | --- |
| ![xterm](parity-ter-09-font-reference.png) | ![Alula](parity-ter-09-font-actual.png) | ![差分](parity-ter-09-font-diff.png) |

[测量](parity-ter-09-font-metrics.json)逐像素比较四通道，没有抗锯齿掩膜。中英文、组合字符与制表符、运算符、框线、粗体五行依次有 772、309、280、467、551 个像素不同，共 2,379 / 33,600。字形边缘彩色抗锯齿、框线笔画宽度和粗体栅格仍有可见差异。最初把普通单词也作为连字连续排版，字距会累积偏移。限定候选序列后，同一画笔开关连字逐行变化为 0、0、419、0、0，画布和单元格几何差均为零。

## 用例与复跑

| 编号 | 夹具、操作与预期 | 实测 |
| --- | --- | --- |
| parity-ter-09-font-normal | `app/test/parity_ter_09_font_test.dart` 设置两个候选字体、455/860 字重、三个特性，检查主窗和浮窗快照往返。按参考列选取中文半格、组合字符、Tab 展开、单个运算符和框线。 | 设置一致。选区按逻辑列返回完整字符，Tab 后 T 在第 9 列。|
| parity-ter-09-font-boundary | 切换字号和字体，在 1、1.25、1.5、2、3、1 倍下反复测量。500 列、33 行反算，检查第 512 列左边界及其前 0.01 逻辑像素。读取画布中光标、选区和邻格的颜色，变更字号再拖选。| 全部命中预期位置，拖选均得 `0123`，默认 Ctrl 滚轮滚屏，开启后只缩放。|
| parity-ter-09-font-failure | 非有限数、错误类型、控制字符、非法特性、超限列表及关闭状态的滚轮入口。 | 非法值回退。字号 6–100，字距 −5 至 512，行高上限 32，候选序列最多 256 条，每条最多 32 个 UTF-16 单元。未启用滚轮的浮窗拒绝请求。|
| parity-ter-09-font-platform | `app/test/parity_ter_09_font.dart` 通过面板夹具启动 Windows ConPTY 和 PowerShell，按增大、减小、Ctrl 滚轮、重置操作，逐步读回配置文件、可见页和 shell 行列。模拟浮窗通道再回迁。 | 16 → 17 → 16 → 15 → 14，行列与绘制区域一致，保留一个会话。浮窗 14 → 15，PID 不变，回迁保留 15。|

从仓库根运行 `bash scripts/build_core.sh`。在临时目录按上述版本安装 Electron 与三个 @xterm 包，令 `$modules` 指向其 node_modules 绝对路径。Windows 字体 SHA-256 为 CascadiaCode.ttf `CFB6A8D474018FE46D53A427E5FBEE44B998822D0D3D8772914BD712CFC55AC4`、simsun.ttc `1526AC24375F51F6EB73BC2D3F8072DBE4A80A3A65217677C9D9A84F67DAB2AB`。

```powershell
$d = (Resolve-Path docs/diagnostics/2027-01-01-p10).Path
& "$modules/electron/dist/electron.exe" "$d/parity-ter-09-font-reference.cjs" $modules $d
$env:ALULA_TER09_FONT = $d
Push-Location app
try {
  flutter test --no-pub test/parity_ter_09_font_test.dart
  Remove-Item Env:ALULA_TER09_FONT
  flutter test --no-pub test/parity_ter_04_panel_test.dart
} finally { Pop-Location }
```

日常测试从 JSON 复用参考列，显式设置环境变量才加载系统字体和写截图。固定字体对比含 6 项通过。扩展回归从 app 目录运行。

```powershell
flutter test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart test/parity_ter_09_font_test.dart test/workbench_typography_test.dart test/parity_ter_06_window_test.dart test/parity_ter_06_pipe_test.dart test/auxiliary_window_transfer_test.dart test/auxiliary_window_test.dart test/auxiliary_tab_split_drop_test.dart test/auxiliary_shared_editors_test.dart test/auxiliary_scroll_hold_test.dart test/auxiliary_palette_focus_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_compact_mode_test.dart test/editor_tab_tear_out_test.dart
```

68 个测试文件合跑 786 项通过、2 项跳过。面板单独运行 88 项通过。

## 资源和边界

配置快照仅保留当前值，弱键缓存每份快照的最后一组度量。单视口至多 512 个字形与样式组合，配置切换和销毁时释放。[mem-probe](parity-ter-09-font-probe.json) 每 0.25 秒采样，共 943 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1,882.2、尾部 40% 中位 1,700.0 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。

未验证两台实体显示器之间的 DPI 切换、完整桌面逐像素一致性、高精度触控板的连续滚动分组、实机 IME、Linux 发行版特定默认字体、macOS 字体平滑及 Unix PTY。浮窗字体交互覆盖至协议与回迁，#853 的原生窗口实验单独记载。未签收 N.2 或 #911。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 477 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4,279 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。
