# TER-11 · 终端文本、带样式复制与平台剪贴板（#862）

2027-01-01，#824 / feat-032，直接前置 #861 已关闭。Windows、Flutter 3.50.3、默认字体与主题。面板 1420×960 / DPR 1，固定网格用 9×18 逻辑像素，Release 读回用 64×10、576×180 视口。

## 固定版映射

- [Clipboard contribution](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/clipboard/browser/terminal.clipboard.contribution.ts#L59-L165) 与 [快捷键](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/clipboard/browser/terminal.clipboard.contribution.ts#L248-L322) 对应 `app/lib/terminal/{terminal_viewport,terminal_keys,terminal_selection}.dart` 与 `app/lib/workbench/{keybindings,workbench_terminal_window,auxiliary_terminal}.dart`。命令前缀 `workbench.action.terminal.`。复制为 HTML 与普通复制可从菜单或命令访问，焦点和会话仍归视口，未选中时不写入。清除以成功写入为前提，窗口焦点或选区变更时丢弃过期结果。
- [右键行为](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalConfiguration.ts#L371-L392) 和 [Shift 优先菜单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts#L2584-L2612) 对应 `terminal_colors.dart`、`terminal_viewport.dart`。传递 `terminal.integrated.copyOnSelection`（默认关）、`rightClickBehavior`、`middleClickBehavior`，浮窗共享有效设置，旧配置可回退。普通跟踪事件由应用接收。普通屏支持 default 菜单、selectWord 选词后开菜单、copyPaste 优先复制并清除否则粘贴、paste 直接粘贴、nothing 不开菜单。按住 Shift 强制菜单。中键 paste 使用常规剪贴板。
- [带格式复制](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L848-L870) 在 `terminal_clipboard.dart` 通过已有 super_clipboard 一次写入 plainText 与 htmlText，普通文本保留为可用选区内容。HTML 从调色板及 UTF-16 样式段生成，仅输出固定标签和数字颜色，正文转义。保留粗体、斜体、下划线、删除线、反色、暗色与隐藏属性，不加入超链接或来自 shell 的 HTML。未做带动画闪烁的格式。
- `crates/editor-terminal/src/vt/selection.rs`、`crates/editor-core/src/{terminal_host,terminal_frame,ffi,ffi_terminal}.rs` 与 `app/lib/bridge/{alula_core,alula_terminal}.dart` 同步 ABI 136。copyStyled 使用 #861 的选区边界和会话保护，屏外历史按需取回，不保留剪贴板副本。纯文本上限 4 MiB、16384 段、HTML 8 Mi UTF-16 单元，超限拒绝，纯文本仍可独立请求。选中即复制只在完成选区时触发，拖动中间点不写。剪贴板请求超时 3 秒。Linux PRIMARY 通过 `app/linux/runner/my_application.cc` 请求 GTK 异步文本接口，独立于常规剪贴板，失败不切换来源。

## parity-ter-11-copy 验证

| 用例 | 操作和预期 | 结果 |
|---|---|---|
| Windows / copySelection、copyAndClearSelection | Ctrl+Shift+C 复制，Ctrl+C 仅在选中时复制并清除，右键默认 copyPaste | 无选区时不复制，右键粘贴。有选区复制成功才清除，失败保留。Shift 菜单复制后焦点及选区保留 |
| macOS / copySelection | Cmd+C、Cmd+V，默认右键 selectWord | 平台模拟先选 ALULA 再开菜单，重复点击选区内不重新分词 |
| Linux / pasteSelection | Ctrl+Shift+C、Ctrl+Shift+V，Shift+Insert 或默认中键读 PRIMARY，右键默认开菜单 | 平台模拟验证 PRIMARY 与普通通道分别读写。失败不回退，启用自动复制时两个通道均写入 |
| 选中即复制、右键 paste、nothing | 反向或矩形选择、单击、Shift 菜单、读取失败 | 矩形释放时复制一次，保留 CRLF。读取失败无输入且选区保留。nothing 下 Shift 可强制菜单 |
| HTML、边界和失败 | UTF-16、Emoji、组合符、BOM、CRLF、真彩色、索引色、软换行、NBSP、越界和过期版本 | 样式端点按 UTF-16 计算，不拆代理对。超出样式预算不截断普通文本。沿用 #861 选区和换行对拍 |

### Windows Release 实读

[读回记录](parity-ter-11-copy-win.json) 来自 `app/tool/terminal_clipboard_native_smoke.dart`。真实 PowerShell 通过 ConPTY 输出 HISTORY-0 到 HISTORY-29，随后带 SGR 粗体、下划线和 RGB(12,34,56) 的 `A<&B` 与下一行 CDEF。Flutter 以全选和 Alt 拖动矩形触发，独立 isolate 在 Win32 读取 CF_UNICODETEXT 和 HTML Format。实测纯文本逐字含 CRLF，样式段终点 348、354、360，HTML 包含转义后的内容和 #0c2238。矩形为 `<&`、CRLF、DE。另一 isolate 占用剪贴板时复制失败且选区保留，释放后成功复制并清除。焦点保持。此处 Flutter 焦点由夹具控制，未验证前台应用间切换。

复跑仅用可丢弃的剪贴板。先构建 `flutter build windows --release --no-pub -t tool/terminal_clipboard_native_smoke.dart`。预置上述 32 行纯文本（CRLF，末尾无换行），将对应 Win32 剪贴板序列号和独立结果路径分别传给 ALULA_COPY_SEQUENCE、ALULA_COPY_RESULT 后运行 Release 夹具。夹具写入前校验序列与测试文本，结束时只清除本进程持有的剪贴板。独立桌面与用户共享同一窗口站的剪贴板。先前跨桌面外部恢复实验无法可靠识别剪贴板所有者，已移除该方案。不要在含有需保留内容的剪贴板上执行。

### 专项与回归

```sh
cargo test -p editor-terminal --test parity-ter-11-copy
cargo test -p editor-core ffi::terminal
bash scripts/build_core.sh
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_ter_04_panel_test.dart test/parity_ter_11_copy_test.dart --plain-name parity-ter-11-copy
flutter test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_context_collision_test.dart test/keybindings_document_boundary_test.dart test/keybindings_line_boundary_test.dart test/parity_cfg_08_composition_shortcuts_test.dart test/parity_cfg_08_keyboard_layout_test.dart test/parity_cfg_09_chord_sequences_test.dart test/parity_cfg_09_keybinding_precedence_test.dart test/parity_cfg_10_keybindings_reload_test.dart test/parity_cfg_11_keybinding_row_edits_test.dart test/parity_cfg_11_keybindings_search_test.dart test/parity_cfg_11_keybindings_table_test.dart test/parity_cfg_12_keybinding_troubleshooting_test.dart test/parity_cfg_12_system_wide_keybindings_test.dart test/parity_ter_11_copy_test.dart test/parity_ter_11_selection_test.dart test/parity_ter_12_pointer_test.dart test/parity_git_12_worktree_test.dart test/parity_ter_12_keys_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart test/parity_ter_03_echo_test.dart test/parity_ter_03_ime_test.dart test/parity_ter_09_gpu_test.dart test/parity_ter_09_colors_test.dart test/parity_ter_09_font_test.dart test/parity_lng_19_calls_workbench_test.dart test/parity_lng_06_words_workbench_test.dart test/workbench_typography_test.dart test/parity_ter_06_window_test.dart test/parity_ter_06_pipe_test.dart test/auxiliary_window_transfer_test.dart test/auxiliary_window_test.dart test/auxiliary_tab_split_drop_test.dart test/auxiliary_shared_editors_test.dart test/auxiliary_scroll_hold_test.dart test/auxiliary_palette_focus_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_compact_mode_test.dart test/editor_tab_tear_out_test.dart
```

Rust 专项 2 项，核心终端 7 项，Flutter 专项 9 项通过，含真实 ConPTY 面板设置、命令和自动复制时机（平台通道模拟）。扩展回归 92 文件并发 4，945 通过、2 跳过。HTML 以读取系统格式、内容和样式为准，未做菜单像素对拍。Linux PRIMARY 及 macOS 真机交互、跨屏和浮窗进程实操仍未验。Unix PTY #826、粘贴风险提示和阶段复核 #911 分开跟踪。

[mem-probe](parity-ter-11-copy-probe.json) 每 0.25 秒采样，共 282 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1561.6、尾部 40% 中位 418.6 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。专项 9 项均通过，末次采样 5 个进程 1181.7 MiB，随后 final_processes 为空。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 486 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4,355 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。GitNexus 标记 HIGH，9 条受影响流程覆盖样式、写入、选择、焦点与指针重置。
