# TER-10 · 当前屏和历史查找（#865）

2027-01-02，#824 / feat-032，直接前置 #861 已关闭。Windows、Flutter 3.50.3、默认主题与字体。面板 1420×960 / DPR 1，模拟视口 420×160、216×160，像素断言采用 24×5、9×18 的固定单元格。

## 固定版与实现

- [查找命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/find/browser/terminal.find.contribution.ts#L105-L239) 对应 `app/lib/terminal/terminal_keys.dart`、`app/lib/workbench/{keybindings,workbench_terminal_keys,workbench_terminal_panel,auxiliary_terminal}.dart`。命令前缀 workbench.action.terminal.，focusFind 为 Ctrl/Cmd+F，hideFind 为 Esc、Shift+Esc。toggleFindRegex / toggleFindWholeWord / toggleFindCaseSensitive 为 Alt+R/W/C，macOS 另加 Cmd。findNext 为 F3 或框内 Shift+Enter，findPrevious 为 Shift+F3 或框内 Enter，macOS 另有 Cmd+G 和 Cmd+Shift+G。沿用终端快捷键跳过 shell 策略，当前任务只处理终端内查找。
- [单行预填、焦点与复制](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/find/browser/terminalFindWidget.ts#L111-L194) 对应 `terminal_viewport.dart`、`terminal_find_bar.dart` 和 `terminal_find.dart`。用所属会话选区预填，拒绝硬换行，历史选区向原会话提取。输入、查找选项和导航按钮共用点击区域。初次增量查找从最后一项开始，F3 从第一项开始，支持首尾循环。目标超出可见范围时滚向其所在行。搜索期间抑制自动复制，Esc 和关闭按钮归还终端焦点。
- [装饰与配色](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L661-L703) 对应 `terminal_colors.dart` 及 TerminalFindPainter。使用 terminal.findMatchBackground / Border 和 terminal.findMatchHighlightBackground / Border，缺省高亮和当前项区分。二分查找首个可见结果，跨行裁切矩形，单独前景层绘制，不改终端单元格、编辑文档或剪贴板。
- 固定版 `@xterm/addon-search@0.17.0-beta.301/src/{SearchEngine,SearchLineCache,SearchAddon}.ts` 对应 `crates/editor-terminal/src/vt/find.rs`。复用 TextMap 并为每个软换行逻辑行保留临时 UTF-8 字节至字形单元索引，跳过宽字符换行前的空垫格。保留显式空格，硬换行不拼接。整词按插件分隔符，非重叠匹配，忽略零宽结果。正则采用 Rust regex，反向引用与环视等不支持的表达式提示无效。
- `crates/editor-core/src/{ffi,ffi_terminal,terminal_host,terminal_frame}.rs` 与 `app/lib/bridge/{alula_core,alula_terminal}.dart` 同步 ABI 137。find 限定窗口、终端、代际、句柄和内容版本，返回含首尾的绝对单元格坐标。历史文本不传给渲染端。滚动只改变投影，输出、清屏、淘汰、尺寸变化或切换缓冲区使旧坐标失效。

## parity-ter-10-find

| 用例 | 夹具、操作、预期与实测 |
| --- | --- |
| normal | `app/test/parity_ter_10_find.dart` 经面板测试打开 PowerShell，输出 SCOPE、60 行、scope scope_more。Ctrl+F 输入 scope 显示 3/3，下一项循环到 1/3 并滚到 SCOPE。整词后 2/2，再打开区分大小写为 1/1。Esc 返回原终端，发送 b 仅收到 INPUT=b。切换会话再返回，查找框已移除，模拟剪贴板通道零次写入。 |
| boundary | `app/test/parity_ter_10_find_test.dart` 拖选 ALULA 预填。F3、Enter、Shift+Enter、按钮逐一核对索引及可见范围，离开视口后重新 F3 从历史读取。窄视口切换三种开关，错误表达式、零结果和恢复均通过。绘制 216×90 RGBA，检查被动项 x=0–44、跨行活动项 x=198 起及相邻透明像素，无抗锯齿掩膜。 |
| failure | 首次查询未返回时模拟 30 次内容变化，只有一个请求在途。返回旧结果后只重查最新版本。再次变化立即清空，关闭取消延时操作。真实桥接测试覆盖旧代际拒绝，Frame 覆盖旧版本拒绝、滚动不改版本、BOM、CRLF、Emoji、组合符。 |
| history | `crates/editor-terminal/tests/parity-ter-10-find.rs` 5×2 宽字符与 7×2 ASCII 跨行，末行裁切、大小写、整词、重复、正则、无效、零宽、超限、历史淘汰、备用屏、清屏。200×120 连续 20001 个 x 保留 20000 个并标出上限。 |

## 与 xterm 对拍

使用固定 xterm 6.1.0-beta.304、Unicode11 插件 0.10.0-beta.301、上述搜索插件。Node 中加载 Terminal 与两个插件，rows=2，按 SearchAddon 的前向查找循环从 (0,0) 使用 SearchEngine.find，以 col+size 推进至下一处，换算为含端点坐标，与 Rust 测试比较。

- 5 列输入 `abcd中🦊e\u0301\r\nnext\r\nend`，查 中、🦊、组合锐音、tend、d中 均一致。d中🦊e 在插件止于第二行第 3 列（从 0 计），Alula 保留 e 和组合符所在的完整第 4 列。
- 40 列输入 `Foo foo foo_bar /foo/ Foo. aaaa`，普通 foo、aa、missing 为 5、2、0，均一致。区分大小写整词 foo 和忽略大小写整词正则 f[o]+ 在插件为 1、2，Alula 为 2、4。固定版在 foo_bar 首个边界失败后直接结束本行查找，Alula 继续扫描后面的独立词。
- 7 列输入 `ab12345abc\r\nend`，45ab、ab、cend 分别为 1、2、0，一致。合计 14 组中 11 组一致，上述三项差异保留以覆盖完整字形和所有有效整词。

## 预算、复跑与边界

每个可见查找框只保留当前内容的至多 20000 处坐标和一次在途查询。65 ms 合并输入与内容变化，持续输出时先清除旧标记，待稳定后重新查询。隐藏、替换或关闭释放结果、文本控制器、计时器和焦点。Rust 侧只在查询时构造逻辑行与索引，输入最多 4096 UTF-8 字节，编译及 DFA 各限 1 MiB，在正则迭代返回匹配时检查 1 秒预算，无法中断单次匹配调用。达到高亮上限后以 + 标注，当前在返回的结果范围内导航。

```sh
cargo test -p editor-terminal --test parity-ter-10-find
cargo test -p editor-core --lib ffi::terminal
bash scripts/build_core.sh
cd app
flutter test --no-pub --reporter expanded --plain-name parity-ter-10-find test/parity_ter_10_find_test.dart test/parity_ter_04_panel_test.dart
flutter test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_context_collision_test.dart test/keybindings_document_boundary_test.dart test/keybindings_line_boundary_test.dart test/parity_cfg_08_composition_shortcuts_test.dart test/parity_cfg_08_keyboard_layout_test.dart test/parity_cfg_09_chord_sequences_test.dart test/parity_cfg_09_keybinding_precedence_test.dart test/parity_cfg_10_keybindings_reload_test.dart test/parity_cfg_11_keybinding_row_edits_test.dart test/parity_cfg_11_keybindings_search_test.dart test/parity_cfg_11_keybindings_table_test.dart test/parity_cfg_12_keybinding_troubleshooting_test.dart test/parity_cfg_12_system_wide_keybindings_test.dart test/parity_ter_10_find_test.dart test/parity_git_18_submodule_discovery_test.dart test/parity_ter_12_runtext_test.dart test/parity_ter_11_paste_test.dart test/parity_ter_03_paste_test.dart test/parity_ter_11_copy_test.dart test/parity_ter_11_selection_test.dart test/parity_ter_12_pointer_test.dart test/parity_git_12_worktree_test.dart test/parity_ter_12_keys_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart test/parity_ter_03_echo_test.dart test/parity_ter_03_ime_test.dart test/parity_ter_09_gpu_test.dart test/parity_ter_09_colors_test.dart test/parity_ter_09_font_test.dart test/parity_lng_19_calls_workbench_test.dart test/parity_lng_06_words_workbench_test.dart test/workbench_typography_test.dart test/parity_ter_06_window_test.dart test/parity_ter_06_pipe_test.dart test/auxiliary_window_transfer_test.dart test/auxiliary_window_test.dart test/auxiliary_tab_split_drop_test.dart test/auxiliary_shared_editors_test.dart test/auxiliary_scroll_hold_test.dart test/auxiliary_palette_focus_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_compact_mode_test.dart test/editor_tab_tear_out_test.dart
```

Rust 专项 5 项、核心 8 项、Flutter 专项 5 项通过。97 文件并发 4 扩展回归复跑 974 项通过、2 项跳过。前次新增 F3 重开用例的屏外选区替身未提供提取结果，补齐并断言查询坐标后通过。#864 合并后 main 的 Linux Git 子模块夹具 git add note.txt 返回 1，无 stderr，[同提交重跑](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/53172623755/attempts/2)通过，本地已纳入回归，根因未定。未验真实 Linux / macOS、浮窗与多屏交互、固定版查找框逐像素差异。Unix PTY #826 和阶段复核 #911 另行跟踪。

[mem-probe](parity-ter-10-find-probe.json) 每 0.25 秒采样，共 242 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1673.8、尾部 40% 中位 417.1 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。末次采样 6 个进程 1519.8 MiB，随后 final_processes 为空。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 492 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4,378 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。
