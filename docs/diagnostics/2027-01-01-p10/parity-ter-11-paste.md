# TER-11 · 终端安全粘贴与多行确认（#863）

2027-01-01，#824 / feat-032，直接前置 #862 已关闭。Windows、Flutter 3.50.3、默认主题与字体，面板 1420×960 / DPR 1，双视口各 216×90。用模拟通道提供剪贴板和 PRIMARY 数据，面板与宽字符探针使用真实 Windows PowerShell / ConPTY。

## 固定版映射

- [命令与菜单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/clipboard/browser/terminal.clipboard.contribution.ts#L81-L162) 和 [粘贴入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/clipboard/browser/terminal.clipboard.contribution.ts#L293-L321) 对应 `app/lib/workbench/{keybindings,workbench_terminal_keys}.dart`、`app/lib/terminal/{terminal_keys,terminal_selection,terminal_viewport}.dart`。沿用 `workbench.action.terminal.paste`、`pasteSelection`、右键和中键分派，Ctrl+V、Ctrl+Shift+V、Cmd+V、Linux Shift+Insert 按平台和终端焦点路由，普通和 PRIMARY 读取共用一次决策。
- [配置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalConfiguration.ts#L163) 和 [shouldPasteTerminalText](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/clipboard/browser/terminalClipboard.ts#L13-L110) 对应 `terminal_colors.dart`、`terminal_paste.dart`、`terminal_paste_prompt.dart` 及 `workbench_terminal_colors.dart`。单行直发，`terminal.integrated.enableMultiLinePasteWarning` 为 auto 时仅对非括号模式的多行提示，若只有末行空白则删去它及换行。always 提示所有多行，never 不提示。旧 true、false 分别映射到 auto、never，未知值按 auto。取消、确认失败均不保存设置，勾选“不再询问”并接受输入后经已有设置写入逻辑更新至 never，尊重策略和现有工作区覆盖。
- 固定依赖 `@xterm/xterm@6.1.0-beta.304/src/browser/Clipboard.ts:13–29,54–59`。普通输入保留控制字符，LF / CRLF 归一到 CR。括号模式仅在会话持有者处添加一对 ESC[200~ / ESC[201~，内部 ESC 转为 U+241B。粘贴为一行直接拼接各行。明确差异为孤立 CR 同样可能执行命令，故也按换行检查。预览最多 3 行，每行截取至多 30 个 UTF-16 单元，避免截断代理对，显式显示控制字符和双向格式符，默认选中取消。
- 分离窗口沿用 `auxiliary_terminal.dart`、`workbench_terminal_window.dart` 的鉴权通道，共用外观配置，渲染端最多排队一次粘贴。主窗检查窗口、会话、焦点和括号模式，拒绝时丢弃随后的“不再询问”请求。失焦、隐藏、替换或关闭撤销待定预览，IME 暂停，按键由确认框处理。

## parity-ter-11-paste

| 用例 | 夹具、操作及实测 |
| --- | --- |
| normal | `app/test/parity_ter_11_paste_test.dart` 双视口。命令和 Ctrl+V 预览相同，Tab 两次后 Enter 仅送出一次 `first\rsecond`。Linux 变体下右键、中键取消无输入，PRIMARY 选区含中文、CRLF、ESC[201~、LF，实际得到单对包装、可见 ␛ 和两个 CR。 |
| boundary | 7 种配置 × 两种模式，复测单行、空文本、尾随空格或 Tab、CR、LF、CRLF。29 个 x 后接 🦊 的四行文本预览为完整 x 和省略号、转义后的中文控制字符、第三行和省略号。选“粘贴为一行”保留所有正文。 |
| failure | 拒绝并发预览、超限输入和读取异常。Esc、默认 Enter、勾选后取消、焦点切至另一终端再切回、模式变更、输入拒绝、关闭均未写入任一终端，也未保存设置。 |
| windows | `app/test/parity_ter_11_paste.dart` 经面板用原始字节接收器，命令粘贴 X + CRLF 只收到 58，右键取消无新增。Ctrl+V 对 A + CRLF + B 勾选并粘贴为一行，追加 41 42。临时 settings.json 写入并重载为 never，焦点保留，命令重贴追加 41 0D 42。 |

独立对拍使用 Node 24 去掉上述固定源码的类型和导入，提供配置、对话框和字符串判定替身，执行原判定、换行和包装函数，与 Dart 决策逐项比较。输入依次为 `abc`、`单行🦊`、`\t\x1b[201~`、`A\r\nB`、`A\nB`、`A\n`、`A\r\n \t`、`A\nB\nC\nD`、`A\n\n`、`\nB`、`中\r\n\x1b[201~\n`、`🦊\n👩‍💻e\u0301`。每项 × 2 模式 × 7 配置（auto、always、never、true、false、null、invalid）× 3 选择（取消、粘贴、粘贴为一行）。504/504 提示与发送结果一致，138 组弹窗。孤立 CR 单独在本地测试。

## parity-ter-03-paste

- `app/lib/terminal/terminal_view_controller.dart` 与 `terminal_paste.dart` 对应 `crates/editor-terminal/src/flow.rs`。每会话上限 256 项，常规输入 100000 字节，另允许一项大粘贴，输入最多 2 Mi 个 UTF-16 单元，UTF-8 最多 6 MiB + 12 包装字节。每批 ≤8192 字节，切在 UTF-8 码点边界。WouldBlock 保留原批次，先读回再重试，仅成功后推进。关闭时清空。
- `app/test/parity_ter_03_paste_test.dart` 依次排入 first、大粘贴和 end，重复读取批次模拟未接收，逐块严格解码、核对余量及最终顺序，拒绝第二项大输入和超限输入。真实接收器 110×10，先发 `单行🦊e\u0301\t\r`，收到 `E5 8D 95 E8 A1 8C F0 9F A6 8A 65 CC 81 09 0D`。开启 DECSET 2004，拒绝过期模式，发送含伪结束标记的多行文本、8185 个 a 加 🦊 和跨块重复的 👩‍💻、组合字符与中文，最后排入 END。峰时待写 >100000，结束归零，164217 字节与期望相同，SHA-256（Base64）`GxElfRWWTwkV6vTBT7RToofY1uydJHnapDrC+fBxQH8=`。
- Windows PowerShell 的标准输入字节流在 CP65001 下将 🦊 替换为两个 U+FFFD。宽字符探针使用 ReadConsoleW 接收并拼合 UTF-16 后一次编码为 UTF-8，验证控制台应用实际接收的内容。未直接截获 ConPTY 内部管道字节。

## 复跑与边界

先在仓库根目录执行 `bash scripts/build_core.sh`，再在 app 下执行

```sh
flutter test --no-pub --reporter expanded test/parity_ter_04_panel_test.dart test/parity_ter_11_paste_test.dart test/parity_ter_03_paste_test.dart --plain-name paste
flutter test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_context_collision_test.dart test/keybindings_document_boundary_test.dart test/keybindings_line_boundary_test.dart test/parity_cfg_08_composition_shortcuts_test.dart test/parity_cfg_08_keyboard_layout_test.dart test/parity_cfg_09_chord_sequences_test.dart test/parity_cfg_09_keybinding_precedence_test.dart test/parity_cfg_10_keybindings_reload_test.dart test/parity_cfg_11_keybinding_row_edits_test.dart test/parity_cfg_11_keybindings_search_test.dart test/parity_cfg_11_keybindings_table_test.dart test/parity_cfg_12_keybinding_troubleshooting_test.dart test/parity_cfg_12_system_wide_keybindings_test.dart test/parity_ter_11_paste_test.dart test/parity_ter_03_paste_test.dart test/parity_ter_11_copy_test.dart test/parity_ter_11_selection_test.dart test/parity_ter_12_pointer_test.dart test/parity_git_12_worktree_test.dart test/parity_ter_12_keys_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart test/parity_ter_03_echo_test.dart test/parity_ter_03_ime_test.dart test/parity_ter_09_gpu_test.dart test/parity_ter_09_colors_test.dart test/parity_ter_09_font_test.dart test/parity_lng_19_calls_workbench_test.dart test/parity_lng_06_words_workbench_test.dart test/workbench_typography_test.dart test/parity_ter_06_window_test.dart test/parity_ter_06_pipe_test.dart test/auxiliary_window_transfer_test.dart test/auxiliary_window_test.dart test/auxiliary_tab_split_drop_test.dart test/auxiliary_shared_editors_test.dart test/auxiliary_scroll_hold_test.dart test/auxiliary_palette_focus_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_compact_mode_test.dart test/editor_tab_tear_out_test.dart
```

专项 9 项通过。扩展回归首次命中工作台字体规范，预览改为继承对话框字体后，94 文件并发 4 复跑 954 项通过、2 项跳过。Linux PRIMARY、Unix PTY #826、macOS 设备、浮窗进程内的实际弹窗与多屏切换、固定版对话框逐像素比对未验证。#911 保留阶段复核。

[mem-probe](parity-ter-11-paste-probe.json) 每 0.25 秒采样，共 238 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1784.4、尾部 40% 中位 411.9 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。末次采样 6 个进程 1512.0 MiB，随后 final_processes 为空。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 486 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4,364 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。
