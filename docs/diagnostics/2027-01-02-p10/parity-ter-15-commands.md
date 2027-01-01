# TER-15 · 命令边界与目录（#871）

2027-01-02，#824 / feat-032，直接前置 #867 已关闭。Windows、Flutter 3.50.3、80×24 ConPTY。本项提供按需读取的会话数据，导航、装饰和操作属于后续票。没有新绘制、菜单、命令注册、设置或键位。

## 固定版与本地路径

- [OSC 处理和转义](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/common/xterm/shellIntegrationAddon.ts#L397-L739) 对应 [解析入口](../../../crates/editor-terminal/src/vt/parser.rs)、[字段解码](../../../crates/editor-terminal/src/vt/integration.rs)和[每会话命令模型](../../../crates/editor-terminal/src/vt/commands.rs)。633 的 A 为提示符开始，B 为输入开始并采集当时目录，E 为明确报告的命令，C 为输出开始，D 为结束及可选有符号退出码。E 可在 C 两侧。F/G 标出续行，H/I 标出右提示，P 的 ContinuationPrompt 去掉颜色和隐藏区段。SetMark 支持 Id、Hidden，兼容 1337 标记。P 的 Cwd 与 E 分别解码双反斜杠、十六进制转义和各自的 nonce。OSC 7 文件 URI 解析百分号，9 的 9 子命令与 1337 的 CurrentDir 保留路径字面量。
- [固定版命令生命周期](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/common/capabilities/commandDetectionCapability.ts#L302-L462) 对应 [滚动重排](../../../crates/editor-terminal/src/vt/history.rs)、[内容版本校验](../../../crates/editor-core/src/terminal_frame.rs)、[宿主路由](../../../crates/editor-core/src/terminal_host.rs)、[Dart 桥](../../../app/lib/bridge/alula_terminal.dart)及[控制器](../../../app/lib/terminal/terminal_view_controller.dart)。ABI 139，commands 返回 commands、active、marks、cwd、cwdTrusted 和 continuationPrompt。半开区间用零基 [列, 缓冲区绝对行] 表示，允许待换行列等于列数，坐标单位是网格。滚动不更改内容版本，尺寸或内容改变后旧请求被拒绝。结束或换代后原控制器不能取新会话数据，普通帧不附带报告文本或认证字段。
- 安全与差异。133 仅记录边界。无显式 E 时不从屏幕猜测可执行命令。未认证路径与命令分别保留 false，弱来源、错误 nonce 和多余字段不能提升权限。空输入可能只有 B、D，没有 C 时不授予命令信任。D 缺码、格式错或溢出保留未知，重复命令也不继承前一次状态。缺序、协议交错、重复边界和解析中断丢弃当前未完成记录。备用屏幕不参加主缓冲区命令采集。匹配只说明该字段携带当前会话凭据，不提供执行许可。没有持久化或命令执行。

## 用例与实测

[VT 夹具](../../../crates/editor-terminal/tests/parity-ter-15-commands.rs) 和 [Windows 实测](../../../app/test/parity_ter_15_commands_test.dart) 使用下列输入。

| 用例 | 操作与预期 | 实测 |
| --- | --- | --- |
| parity-ter-15-commands-bash | Git Bash 5.3.15 临时 HOME，禁写历史，固定版与本地脚本各用 --init-file 加 -i，合并标准输出与错误流录制。依次输入 false、带分号的 echo、空行、跨行引号、exit 17 | 仅替换临时 HOME 名后两份均 748 字节，SHA-256 均为 35a2061556ff68a18ffac81fae4b7482ac4e6ec88efe379111bb3301f53e99e3。[录制流和参考坐标](../../../crates/editor-terminal/tests/parity-ter-15-commands-bash.json) 包含无作业控制的管道提示与 LF。固定版 @xterm/xterm 6.1.0-beta.304 用 registerOscHandler(633) 逐事件读取 cursorX 和 baseY + cursorY，33/33 坐标一致。4 条结束码依次为 1、0、未知、0，exit 尚未结束。按 1、7、29、128 字节和整段重放得到相同快照 |
| parity-ter-15-commands-windows | Bash 与 Windows PowerShell 5.1 分别使用本地校验脚本、临时目录和真实 ConPTY，PowerShell 使用 -NoProfile 和禁写历史的 PSReadLine，路径含空格与分号 | 两个会话各验证失败、带分号、空行和多行四次输入。命令匹配本会话，cwd 未签名。Bash 可见 F/G，PowerShell 读回 More> 提示。旧 content 返回 StaleCommands。桥关闭后查询为空 |
| parity-ter-15-commands-fields | 录制的 PowerShell 字段顺序，加中文、反斜杠、换行、分号、带样式的续行属性和额外 D 变体。另逐字节送入 BOM、Emoji、CRLF、BEL/ST、右提示、可见及隐藏标记 | 退出 1、0、未知、无效、负数和多余参数分别识别，空字符串和缺失字段分开。提示、输入、输出、结束和附加区间坐标通过 |
| parity-ter-15-commands-isolation | 两个随机 nonce、伪造和重复 E、错序、133 与 633 交错、取消、备用屏、终端重置、滚动和过期请求 | 两会话认证独立，弱目录不能提升，未完成项不串联。桥接测试确认普通帧未附命令，查询不返回 nonce |
| parity-ter-15-commands-reflow | 窄屏中文和标记依次在 4、10、3、10 列下重排并检查实际字形，再滚出历史。连续创建 140 个命令及标记、17 段续行 | 双宽字符跨行、软行合并后位置正确。行被淘汰后整段失效，最旧可见编号为 12，超额续行放弃本条 |

每个 VT 保存最多 128 条完成记录、1 条活动记录、128 个标记，每条最多 16 个附加区间，单个 OSC 上限 4096 字节。只持有弱行引用，未保存输出副本。查询时按当前缓冲区解析，锚点消失的记录不返回，记录本体在队列轮换、重置或释放时回收。重排仅建立临时索引。无新增进程、轮询或后台订阅。

## 复现

```sh
cargo test -p editor-terminal --test parity-ter-14-integration --test parity-ter-10-scrollback --test parity-ter-15-commands
cargo test -p editor-core --lib ffi::terminal
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_ter_15_commands_test.dart
flutter test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_context_collision_test.dart test/keybindings_document_boundary_test.dart test/keybindings_line_boundary_test.dart test/parity_cfg_08_composition_shortcuts_test.dart test/parity_cfg_08_keyboard_layout_test.dart test/parity_cfg_09_chord_sequences_test.dart test/parity_cfg_09_keybinding_precedence_test.dart test/parity_cfg_10_keybindings_reload_test.dart test/parity_cfg_11_keybinding_row_edits_test.dart test/parity_cfg_11_keybindings_search_test.dart test/parity_cfg_11_keybindings_table_test.dart test/parity_cfg_12_keybinding_troubleshooting_test.dart test/parity_cfg_12_system_wide_keybindings_test.dart test/parity_ter_15_commands_test.dart test/parity_ter_14_powershell_test.dart test/parity_ter_14_bash_test.dart test/parity_ter_14_integration_test.dart test/parity_ter_10_find_test.dart test/parity_git_18_submodule_discovery_test.dart test/parity_ter_12_runtext_test.dart test/parity_ter_11_paste_test.dart test/parity_ter_03_paste_test.dart test/parity_ter_11_copy_test.dart test/parity_ter_11_selection_test.dart test/parity_ter_12_pointer_test.dart test/parity_git_12_worktree_test.dart test/parity_ter_12_keys_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart test/parity_ter_03_echo_test.dart test/parity_ter_03_ime_test.dart test/parity_ter_09_gpu_test.dart test/parity_ter_09_colors_test.dart test/parity_ter_09_font_test.dart test/parity_lng_19_calls_workbench_test.dart test/parity_lng_06_words_workbench_test.dart test/workbench_typography_test.dart test/parity_ter_06_window_test.dart test/parity_ter_06_pipe_test.dart test/auxiliary_window_transfer_test.dart test/auxiliary_window_test.dart test/auxiliary_tab_split_drop_test.dart test/auxiliary_shared_editors_test.dart test/auxiliary_scroll_hold_test.dart test/auxiliary_palette_focus_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_compact_mode_test.dart test/editor_tab_tear_out_test.dart
```

Rust 命令测试 7 项和核心桥接组 10 项通过。Flutter 并发 4 的 101 文件回归通过 994 项、跳过 2 项。未验 Windows 10、Unix 原生交互、第三方提示符、极端内存压力、屏幕阅读器和逐像素显示差异。#826、#868、#869 仍待对应平台。阶段复核留给 #911。

[mem-probe](parity-ter-15-commands-probe.json) 每 0.25 秒采样，共 236 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1481.7、尾部 40% 中位 413.5 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。末次采样 3 个进程 619.8 MiB，随后 final_processes 为空。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 505 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4,398 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。
