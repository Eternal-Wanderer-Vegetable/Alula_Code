# TER-11 · 终端字符、词、行与矩形选择（#861）

2027-01-01，#824 / feat-032，直接前置 #860 已关闭。Windows、Flutter 3.50.3、默认字体和主题，工作台 1420×960、DPR 1。面板测试使用实际 PowerShell 和 ConPTY，鼠标、按键和剪贴板通道由 Flutter 测试控制。

## 固定版与实现

- [选择命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L695) 与 [全选](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L1199) 对应 `app/lib/workbench/{workbench_terminal_keys,keybindings,auxiliary_terminal}.dart`、`app/lib/terminal/terminal_keys.dart`。Escape 只在选中且查找框未显示时清除，macOS Cmd+A 全选，Windows Ctrl+A 留给 shell。
- [分词配置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L616) 对应 `terminal_colors.dart` 中的 `terminal.integrated.wordSeparators`。保留空字符串，超过 4096 UTF-8 字节回退默认值。浮窗只收到有效配置。
- `@xterm/xterm@6.1.0-beta.304` 的 `src/browser/services/SelectionService.ts` 第 203–262、484–738、793–1057 行与 `src/browser/selection/SelectionModel.ts` 对应 `terminal_viewport.dart`、`terminal_selection.dart`、`terminal_grid_painter.dart` 和 `crates/editor-terminal/src/vt/selection.rs`。同格 500 ms 内连续点击按字符、词、逻辑行循环，Shift 扩展，Alt 拖动按列，保留应用鼠标跟踪与强制选择优先级。越界才启动 50 ms 定时器，每次 1–15 行，停止、失焦、关闭、内容更替时取消。
- `crates/editor-core/src/{terminal_host,terminal_frame,ffi,ffi_terminal}.rs`、`app/lib/bridge/{alula_core,alula_terminal}.dart` 同步 ABI 135。网格端点为零基列与绝对行、两端包含，行内文本映射继续使用 UTF-16。视口滚动只改变投影，其他新内容帧保守清空选区。会话代次、内容版本、焦点代次及请求序号共同阻止迟到结果覆盖当前选择。只保存端点，词与行扩展至多一路在途和一个最新目标。越页复制按行读取，超过 4 MiB 拒绝，保留显式空格，跳过未写的右侧填充。浮窗经 `workbench_terminal_window.dart` 校验窗口、令牌与焦点后向原会话查询。

## parity-ter-11-selection 对拍

按固定版 [默认 Unicode 11](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalConfiguration.ts#L555-L563) 加载锁文件中的 `@xterm/addon-unicode11@0.10.0-beta.301`。在 Node 中以包内 Terminal 写入下表数据，使用同包 SelectionModel 与 SelectionService 原方法，指定 Windows 换行。每项新建终端，调用 `_selectWordAt`、`_selectLineAt`、`isSelectAllActive` 或直接设矩形和字符边界，读取 finalSelectionStart、finalSelectionEnd 和 selectionText。上游右端列不包含，Rust 断言将末列加一后对比。11 组预期及逐项断言见 `crates/editor-terminal/tests/parity-ter-11-selection.rs`。

| 网格及输入 | 操作与预期 | 实测 |
|---|---|---|
| 5×2，`a foo.bar` 后两空格、CRLF、`post` | [1,1] 选词并将点加入分隔符，三击及全选 | `foo.bar` 与 `bar`，逻辑行跨三行保留两空格，全选再接 CRLF 与 post |
| 24×3，`A中🦊é` 后两空格、`B🦊中` 后 NBSP 和两空格、X | 词、字符、矩形、全选 | 词右界 6，字符得到 `中🦊é`，矩形得到 `中🦊` 与 `🦊中`，NBSP 转为空格 |
| 24×5，build 与 status | 第 2–3 行 [1,5) 列 | `uild`、CRLF、`tatu` |
| 24×1，hello.example READY | 第 8 列按自定义分隔符选词与整行 | [6,13) 为 example，整行右界 24 |

**已知差异** 同一上游实例先分词再整行复制，`BufferLine.ts:557–565` 的未裁剪缓存命中时调用 `trimEnd()`，上述第一组少一个尾空格，第二组首行少两个。Alula 按网格实际写入位置稳定保留显式空格，与独立操作结果一致。宽字符命中任一半都保留完整字素。

## 场景和复跑

- `app/test/parity_ter_11_selection.dart` 在真实 ConPTY 写入 80 行及提示，双击、三击、Escape、Shift 扩展、全选复制。得到 example、完整提示、空选区、ello 和含首尾历史行的 CRLF 文本。切入和退出 1049 备用屏均清除选区。缩至 940×800 后列数变化、旧选区不可复制，剪贴板写入仍只有一次。
- `app/test/parity_ter_11_selection_test.dart` 用 24×5、9×18 网格复测 UTF-16、外观与帧往返、反向 Alt 矩形、越界两次各上滚 15 行和下滚 2 行。释放或内容失效停止，连续拖动合并请求，取消后迟到响应及失焦再聚焦期间的复制均被拒绝。
- Rust 另测逆序端点、BOM、ZWJ、组合符、越界、历史容量 1 的淘汰、备用屏隔离。核心帧验证滚动后端点继续有效，旧内容版本与被替换的会话均被拒绝。

```sh
cargo test -p editor-terminal --test parity-ter-11-selection
cargo test -p editor-core ffi::terminal
bash scripts/build_core.sh
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_ter_04_panel_test.dart test/parity_ter_11_selection_test.dart --plain-name parity-ter-11-selection
flutter test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_context_collision_test.dart test/keybindings_document_boundary_test.dart test/keybindings_line_boundary_test.dart test/parity_cfg_08_composition_shortcuts_test.dart test/parity_cfg_08_keyboard_layout_test.dart test/parity_cfg_09_chord_sequences_test.dart test/parity_cfg_09_keybinding_precedence_test.dart test/parity_cfg_10_keybindings_reload_test.dart test/parity_cfg_11_keybinding_row_edits_test.dart test/parity_cfg_11_keybindings_search_test.dart test/parity_cfg_11_keybindings_table_test.dart test/parity_cfg_12_keybinding_troubleshooting_test.dart test/parity_cfg_12_system_wide_keybindings_test.dart test/parity_ter_11_selection_test.dart test/parity_ter_12_pointer_test.dart test/parity_git_12_worktree_test.dart test/parity_ter_12_keys_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart test/parity_ter_03_echo_test.dart test/parity_ter_03_ime_test.dart test/parity_ter_09_gpu_test.dart test/parity_ter_09_colors_test.dart test/parity_ter_09_font_test.dart test/parity_lng_19_calls_workbench_test.dart test/parity_lng_06_words_workbench_test.dart test/workbench_typography_test.dart test/parity_ter_06_window_test.dart test/parity_ter_06_pipe_test.dart test/auxiliary_window_transfer_test.dart test/auxiliary_window_test.dart test/auxiliary_tab_split_drop_test.dart test/auxiliary_shared_editors_test.dart test/auxiliary_scroll_hold_test.dart test/auxiliary_palette_focus_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_compact_mode_test.dart test/editor_tab_tear_out_test.dart
```

Rust 专项 4 项、核心终端 6 项、Flutter 专项 7 项通过。扩展回归首次 935 通过、2 跳过、1 失败。浮窗快照测试发现新字段 content 未进入旧夹具。`parity_ter_06_window_test.dart` 更新为 ABI 135 的内容版本和实际写入列数，保留完整快照相等校验，加测跳帧后两者。复跑 91 文件并发 4，936 通过、2 跳过。未验 Linux/macOS 原生输入、真实跨屏拖动、浮窗独立进程下的选区交互和 Code-OSS 桌面端到端操作。未变更视图布局，无新增像素金图。Unix PTY #826 和阶段复核 #911 保持独立。

[mem-probe](parity-ter-11-selection-probe.json) 每 0.25 秒采样，共 326 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1547.2、尾部 40% 中位 408.5 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。专项 7 项均通过，末次采样仍有 6 个进程共 1477.9 MiB，随后 final_processes 为空。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 483 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4,346 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。
