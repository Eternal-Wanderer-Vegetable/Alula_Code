# P10 / TER-09 · 主题、最小对比度与光标样式（#855）

2027-01-01，Windows，main `5c6d4c93`，总览 #824 和直接前置 #854 已核对。P05、P07 和 N.2 仍有验收缺口。终端外观消费既有主题、设置及视口，没有新增命令、菜单、快捷键、提供程序或 AI 入口。

## 固定版与映射

| Code-OSS 1.145.0 开发快照 | Alula 实现与默认行为 |
| --- | --- |
| [终端注册色](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalColorRegistry.ts#L17-L39)、[16 色顺序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalColorRegistry.ts#L103-L245)、[宿主背景](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts#L2977-L2991) | `app/lib/workbench/workbench_color_customizations.dart`、`workbench_terminal_colors.dart`、`workbench_page.dart`。按打包主题、完整注册表和全局或限定主题的 `workbench.colorCustomizations` 解析 `terminal.foreground/background`、`terminal.ansi*`。未指定终端背景时使用面板或编辑器背景。主题和设置切换、异步主题加载完成时刷新主窗与独立渲染进程。 |
| [xterm 配色](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L1104-L1129) | `app/lib/terminal/terminal_colors.dart` 和 `terminal_grid_painter.dart`。支持 `terminal.selectionBackground`、`inactiveSelectionBackground`、`selectionForeground` 与 `terminalCursor.foreground/background`，按焦点选择选区背景。显式前景优先，高对比色使用注册表。独立窗口通过 `terminal_window.dart` 和 `auxiliary_terminal.dart` 接收当前样式快照。 |
| [配置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalConfiguration.ts)、[xterm 实例](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L242-L277) | `terminal.integrated.drawBoldTextInBrightColors` 默认开启，粗体前八色映射亮色。`minimumContrastRatio` 默认 4.5，在 1–21 之间保留一位小数，1 关闭。比较相对亮度，沿首选方向每次前进剩余通道值的 10%，无法达到则比较反向结果。细体用一半阈值，未校正的细体降低一半不透明度。框线、块符号和 Powerline 装饰字形豁免。 |
| [光标配置更新](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L600-L607) | `terminal_viewport.dart` 读取 `cursorBlinking`（默认关）、`cursorStyle`（block、line、underline，默认 block）、`cursorStyleInactive`（另外支持 none，默认 outline）、`cursorWidth`（默认 1，限 1–512 并裁到格内）。聚焦时每 600 ms 改变一次可见状态。光标移动重启周期，失焦和生命周期变化会重算。 |

## 帧与兼容性

`crates/editor-terminal/src/vt/osc.rs` 记录 OSC 4、10、11、12 的显式覆盖，104、110、111、112 单独重置。即使颜色值恰与初始值相等，也不会被切换后的主题覆盖。索引 16–255 继续使用原生调色板，真彩继续走 0x01RRGGBB。Rust 核心不依赖 GUI。OSC 查询仍读取 VT 自己的调色板，未向 VT 注入桌面主题。

`crates/editor-core/src/terminal_frame.rs` 在 palette 中增加 `overrides`，低 16 位为 ANSI，16–18 位为前景、背景和光标。掩码变更也会触发调色板增量。同步 `ffi.rs`、`ffi_terminal.rs` 与 `app/lib/bridge/alula_core.dart` 到 ABI 134，沿用版本握手和帧通道。列、UTF-16、字节及 PTY 所有权保持原约定。

## 固定字体对照

[脚本](parity-ter-09-colors-reference.cjs) 在隐藏 Electron 43.8.3 窗口中，以同一个 `@xterm/xterm@6.1.0-beta.304`、`@xterm/addon-webgl@0.20.0-beta.300` 终端和同一选区，依次切换四种配色并纵向拼接原始画布。通过 DOM 焦点和失焦事件初始化轮廓光标，未取得桌面焦点。配色值从[固定版主题与继承文件](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/theme-defaults/themes)和注册表逐项取值。对比端由 Flutter 3.50.3 加载打包主题并绘制相同 SGR 行、选区和失焦光标。锁定的外部依赖和系统字体仅用于本机取证，未随项目分发。

Cascadia Code 16 px，字距 1，行高 1.15，DPR 1。每个主题 24×5 格，240×105 像素。对照与实测均为 240×420。按 RGBA 逐通道绝对差，无抗锯齿掩膜。[输入和画布参数](parity-ter-09-colors-reference.json) · [逐行差异与颜色](parity-ter-09-colors-metrics.json)。

| 主题 | 底色 | 反色底 | 失焦选区底 | 不同像素 / 25,200 |
| --- | --- | --- | --- | --- |
| Dark 2026 | 191a1b | cccccc | 3a3d41 | 2,545 |
| Light 2026 | fafafd | 3b3b3b | e5ebf1 | 2,397 |
| Default High Contrast | 000000 | ffffff | b3b3b3 | 2,494 |
| Default High Contrast Light | ffffff | 292929 | 87a4c2 | 2,374 |

以上 12 个取样点及各主题低对比区底色 3e3f40 均对齐。低对比字 3d3e3f 校正为 aeaeaf。测量文件的前景顺序为默认、红、粗红、真彩、细体、反色、低对比、选中。总差异为 9,810 / 100,800，仍可见字形边缘栅格和彩色抗锯齿差异。初次只用工作台缩减色表时丢失浅色前景及两处失焦选区色。改用完整主题文件，并在主题异步就绪时清除终端的旧值。

| 参考 | 实测 | 差分 |
| --- | --- | --- |
| ![xterm](parity-ter-09-colors-reference.png) | ![Alula](parity-ter-09-colors-actual.png) | ![RGBA diff](parity-ter-09-colors-diff.png) |

## 操作与结果

| 用例 | 夹具、操作与预期 | 结果 |
| --- | --- | --- |
| parity-ter-09-colors-normal | `app/test/parity_ter_09_colors_test.dart` 对同一页依次应用上表四套主题、主题限定规则、16 色、真彩、反色和选区。再检查切换焦点和显式前景。 | 颜色取样与快照往返通过。自定义普通红、亮红与选区前景分别为 ff1234、eeffff、abcdef。 |
| parity-ter-09-colors-boundary | 10×20 空格，线宽 3，分别绘制 block、line、underline、outline、none、闪烁隐藏。599 ms 前常亮，600 ms 翻转，再失焦、禁用、停用 TickerMode、隐藏、关闭 VT 光标、退出会话、销毁。 | 光标像素数分别为 200、60、10、56、0、0。停用时无翻转，恢复后可再启动，销毁无残留周期定时器。 |
| parity-ter-09-colors-failure | 非法样式、负宽度、非布尔开关、非有限阈值、超限对比度及装饰字形。Rust 同值覆盖、查询、非法输入、单独及整体重置，含 BOM、Emoji、组合字符、CRLF、中日韩双宽列。 | 配置回退及裁限通过，查询与非法值不制造调色板增量，重置精确清除，UTF-16 尾偏移与文本一致。 |
| parity-ter-09-colors-platform | `app/test/parity_ter_09_colors.dart` 运行 Windows ConPTY 和 PowerShell，移除自定义调色板和光标配置，刷新后核对页面、会话和默认设置。模拟浮窗收到空闲主题更新并回迁。 | 两项均通过，原始输出仍在、PID 保持，默认光标恢复为 block / outline、宽 1，最小对比度 4.5，亮色开启、闪烁关闭。 |

从根目录执行 `cargo test -p editor-core parity_ter_09_colors` 和 `bash scripts/build_core.sh`。参照 [#854](parity-ter-09-font.md) 的固定字体与 npm 环境，将 `$modules` 指向临时 node_modules 绝对路径。进入 app 后运行以下对拍与回归。

```powershell
$d = (Resolve-Path ../docs/diagnostics/2027-01-01-p10).Path
& "$modules/electron/dist/electron.exe" "$d/parity-ter-09-colors-reference.cjs" $modules $d
$env:ALULA_TER09_COLORS = $d
flutter test --no-pub test/parity_ter_09_colors_test.dart
Remove-Item Env:ALULA_TER09_COLORS
flutter test --no-pub test/parity_ter_04_panel_test.dart --plain-name parity-ter-09-colors
flutter test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart test/parity_ter_09_colors_test.dart test/parity_ter_09_font_test.dart test/parity_lng_19_calls_workbench_test.dart test/parity_lng_06_words_workbench_test.dart test/workbench_typography_test.dart test/parity_ter_06_window_test.dart test/parity_ter_06_pipe_test.dart test/auxiliary_window_transfer_test.dart test/auxiliary_window_test.dart test/auxiliary_tab_split_drop_test.dart test/auxiliary_shared_editors_test.dart test/auxiliary_scroll_hold_test.dart test/auxiliary_palette_focus_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_compact_mode_test.dart test/editor_tab_tear_out_test.dart
```

Windows 固定对拍含 5 项通过，日常无取证变量时运行 4 项。扩展回归 71 个文件，797 项通过、2 项跳过。Rust 1.101.0 另跑 editor-core 和 editor-terminal 全目标 Clippy 零警告。

## 资源与未验项

每份 VT 增加 32 位标记，帧保留最近一个标记。主工作台至多缓存当前面板和编辑器两套配色。对比度缓存限 512 条，单次绘制后释放。每个符合条件的可见聚焦视口至多一个闪烁计时器。面板单跑 90 项通过。[mem-probe](parity-ter-09-colors-probe.json) 每 0.25 秒采样，共 900 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1,896.8、尾部 40% 中位 1,702.4 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。

对照为固定 xterm 渲染器，尚未验证整个 Code-OSS 工作台、真实辅助窗配色切换、系统辅助技术及物理键鼠和 IME。保留 Linux/macOS、Unix PTY 与 N.2 设备项。#911 阶段复核不在本票范围。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 478 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4,285 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。
