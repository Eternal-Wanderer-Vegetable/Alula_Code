# TER-12 · 鼠标报告、Alt 点击与 Tab 焦点（#860）

2027-01-01，#824 / feat-032，直接前置 #859、#857 已关闭。Windows、Flutter 3.50.3、1420×960、DPR 1、默认字体和主题。沿用 #859 的 ConPTY 原始输入夹具，键鼠由 Flutter 测试注入，真实 PowerShell 按字节回显。独立视图夹具使用 24×5、9×18 逻辑像素的固定网格和软件渲染，隔离 GPU 探测异步计时器。

## 固定版与实现

- [xtermTerminal.ts 设置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L599-L614) 映射至 `app/lib/terminal/terminal_colors.dart`、`terminal_pointer.dart`。读取 `terminal.integrated.altClickMovesCursor`、`editor.multiCursorModifier`、`terminal.integrated.macOptionClickForcesSelection`、`terminal.integrated.mouseWheelScrollSensitivity` 与 `terminal.integrated.fastScrollSensitivity`。浮窗通过有版本回退的外观数组获得选项。
- [Tab 分派](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts#L1202-L1215)、[Tab 配置源](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/editor/editorStatus.ts#L297-L325)、仓库 `app/assets/default_keybindings/` 对应 `workbench/keybindings.dart`、`workbench_terminal_keys.dart`、`workbench_terminal_colors.dart`、`workbench_page.dart`。以 editor.tabFocusMode 初始化，editor.action.toggleTabFocusMode 在终端焦点内临时切换，Windows Ctrl+M、macOS Ctrl+Shift+M。配置值变化时重置覆盖，按 #859 规则允许移除、跳过和直送。本票不更改代码编辑器缩进语义。
- `@xterm/xterm@6.1.0-beta.304` 的 `src/browser/services/{MouseService,MouseCoordsService,SelectionService}.ts`、`src/common/services/MouseStateService.ts` 及 `src/browser/input/MoveToCell.ts` 对应 `terminal_viewport.dart` 和 `terminal_pointer.dart`。Rust 已在 `crates/editor-core/src/terminal_frame.rs` 传递模式与换行信息。普通屏 Alt 点击按列差越行，备用屏按逻辑行跳过软换行、根据字符跨度计算水平位移。仅接受底部、同一格、不到 500 毫秒的 Alt 点击，拖选与跟踪优先。
- `terminal_view_controller.dart`、`workbench/auxiliary_terminal.dart` 和 `workbench_terminal_window.dart` 保持原会话所有权。传统 CSI M 固定 6 字节，末三字节保持 32–255 原值。SGR 使用文本路径。两者共用原 256 条、100000 字节队列，浮窗继续按令牌及焦点校验。每个视图只保存一个按下指针、最后一次移动报告、模式快照和滚轮余量。切换模式、视图替换和失焦清理状态，不增加常驻轮询。

## parity-ter-12-pointer 实测

| 用例 | 操作 | 预期与结果 |
|---|---|---|
| live ConPTY | `app/test/parity_ter_12_pointer.dart` 在提示符 Alt 点击左侧两列，进入 1049、1000、1006 模式，点击第 3 列第 2 行，向上滚动，再退出这些模式 | 左移 `1B5B44` 两次。点击只收到 `ESC[<0;3;2M` 与 `ESC[<0;3;2m`，滚轮只收到 `ESC[<64;3;2M`。回到普通屏点击无报告，Tab 收到 09 |
| Tab mode false / true | 两种初始值，必要时 Ctrl+M，Tab 离开，聚焦终端命令返回，Ctrl+M 恢复输入 | 焦点离开时 terminalFocus 为 false。相同 PID 收到 `09 1B 5B 5A`，来自返回后 Tab 和 Shift+Tab。切换命令分别 2 次和 1 次 |
| protocol gates / matrix | `app/test/parity_ter_12_pointer_test.dart` 对拍固定版协议限制和编码 | X10 只报按下并去掉修饰键，VT200 无移动，drag 排除空移，any 允许悬停。传统坐标第 223 列为 FF，第 224 列抑制，SGR 可到第 512 列。像素模式使用零基逻辑坐标 |
| soft wrap / wide | 24 列，第 0 行 x=22 至第 1 行 x=2，后行以宽字符“中”起始且软换行 | 普通屏四次右移，备用屏应用光标三次 SS3 C，到下一逻辑行一次 SS3 B 再两次 SS3 D。滚动离底后不移动 |
| tracking drag / hover | Ctrl 拖动、同格重复、Shift 本地选择，跟踪中途退出，像素悬停和正反滚轮 | 按下、移动、释放各一次，编码 16/48/16。强制选择无报告，模式失效无迟到释放。悬停同像素去重，滚轮只在普通历史、备用方向键、鼠标报告中选择一条路径 |
| Alt click / slow / fractional | 禁用 Alt 点击、ctrlCmd 多光标、500ms 边界、滚动离底、分数滚轮 | 不产生多余位移，跟踪期间 Alt 修饰值 8。30 像素两次累计一次报告，切换后余量清零 |
| IME / rejected / blur / old renderer | 预编辑时 Tab 和鼠标，拒绝按下、窗口失活、重新点击聚焦、拖动中失焦、旧帧 | 不重复消费、不补发释放，重新聚焦的按下可达，旧帧恢复默认。GPU 专项和键盘、原编辑器选区及 undo 回归另跑 |

矩阵复现使用 Node 24.22.1 执行固定 xterm 的 DEFAULT_PROTOCOLS.restrict 后接 DEFAULT_ENCODINGS。按 NONE、X10、VT200、DRAG、ANY，再按 DEFAULT、SGR、SGR_PIXELS 遍历。零基 x 依次为 0、95、222、223、511，编码前列 x+1、行 2、像素 (9x+2, 21)。修饰位掩码 0–7 按 Shift、Alt、Ctrl 顺序。每轮三键按下、三键释放、三键移动、悬停、滚轮上/下，受抑制及空串记 null。共 7200 项，紧凑 JSON UTF-8 的 SHA-256 为 `7cd3e3aec5878475a32fa35bf7e69c40e8b04d51ef17c2e08216b1a8ea3a9928`，与 Dart 测试一致。

## 复跑与边界

```sh
bash scripts/build_core.sh
cd app
flutter test --no-pub --plain-name parity-ter-12-pointer test/parity_ter_12_pointer_test.dart test/parity_ter_04_panel_test.dart
flutter test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_context_collision_test.dart test/keybindings_document_boundary_test.dart test/keybindings_line_boundary_test.dart test/parity_cfg_08_composition_shortcuts_test.dart test/parity_cfg_08_keyboard_layout_test.dart test/parity_cfg_09_chord_sequences_test.dart test/parity_cfg_09_keybinding_precedence_test.dart test/parity_cfg_10_keybindings_reload_test.dart test/parity_cfg_11_keybinding_row_edits_test.dart test/parity_cfg_11_keybindings_search_test.dart test/parity_cfg_11_keybindings_table_test.dart test/parity_cfg_12_keybinding_troubleshooting_test.dart test/parity_cfg_12_system_wide_keybindings_test.dart test/parity_ter_12_pointer_test.dart test/parity_git_12_worktree_test.dart test/parity_ter_12_keys_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart test/parity_ter_03_echo_test.dart test/parity_ter_03_ime_test.dart test/parity_ter_09_gpu_test.dart test/parity_ter_09_colors_test.dart test/parity_ter_09_font_test.dart test/parity_lng_19_calls_workbench_test.dart test/parity_lng_06_words_workbench_test.dart test/workbench_typography_test.dart test/parity_ter_06_window_test.dart test/parity_ter_06_pipe_test.dart test/auxiliary_window_transfer_test.dart test/auxiliary_window_test.dart test/auxiliary_tab_split_drop_test.dart test/auxiliary_shared_editors_test.dart test/auxiliary_scroll_hold_test.dart test/auxiliary_palette_focus_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_compact_mode_test.dart test/editor_tab_tear_out_test.dart
```

90 文件并发 4，929 项通过、2 项跳过。保留 Linux/macOS 实机、触控板硬件、候选窗人工操作、不同缩放屏幕间拖动和独立浮窗原生输入实测。协议矩阵与受控全屏程序不替代第三方 TUI 或 Code-OSS 桌面端到端验收。没有新增视觉布局、存盘或 ABI 变动，未作新增像素金图。Unix PTY 仍由 #826 跟踪，阶段复核另属 #911。

[mem-probe](parity-ter-12-pointer-probe.json) 每 0.25 秒采样，共 252 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1567.1、尾部 40% 中位 419.9 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。 采样包含上述 13 个专项用例，全部通过。末次样本 200.2 MiB，随后 final_processes 为空。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 478 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4,339 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。
