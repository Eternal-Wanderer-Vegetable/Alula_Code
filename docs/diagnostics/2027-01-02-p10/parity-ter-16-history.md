# TER-16 · 最近命令、目录与原生历史（#875）

2027-01-02，#824 / feat-032，直接前置 #871 已关闭。Windows，Flutter 3.50.3。固定版 4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e。

## 对照与实现

- [历史贡献](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/history/browser/terminal.history.contribution.ts) 对应 [VT](../../../crates/editor-terminal/src/vt/commands.rs)、[宿主](../../../crates/editor-core/src/terminal_host.rs) 和[控制器](../../../app/lib/terminal/terminal_view_controller.dart)。ABI 142 双侧握手。仅在所有者请求时，读取批次顶层返回目录变更及有执行和结束标记的非空命令。单批最多保留最近 128 条，不随屏幕快照或辅助窗转发。没有命令文本时不从按键或屏幕猜测。记录来源不提供执行授权。
- [持久化与文件解析](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/history/common/history.ts) 对应[会话和存储](../../../app/lib/terminal/terminal_history.dart)、[原生文件](../../../app/lib/terminal/terminal_shell_history.dart)及[工作台](../../../app/lib/workbench/workbench_page.dart)。使用与应用最近历史同目录的 `terminal-history.json`，按窗口读取各自 [受限设置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/history/common/terminal.history.ts) `terminal.integrated.shellIntegration.history`，默认 100。持久化命令与目录分别淘汰最旧记录。命令键去首尾空白，重复时更新位置及最后一次 shell 类型，目录按连接目标过滤。保存明文命令与路径，命令自身可能包含敏感信息。不会额外保存环境、认证字段、终端输出或原生文件内容。
- [来源合并规则](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/history/browser/terminalRunRecentQuickPick.ts) 由会话查询提供。当前会话优先，再查应用历史及本机文件，每组从最近开始，Windows 目录忽略大小写。当前执行文本可单独保留给调用方。原生文件在首次查询时只读，命中和缺失均按窗口及 shell 缓存，路径只取宿主环境。Windows 支持 PowerShell 的 APPDATA 和 Python 的 HOME，跳过 Bash、Zsh、Fish。远端会话不回退到本机文件。
- [清除上一会话历史记录](../../../app/lib/workbench/workbench_terminal_panel.dart) 注册 `workbench.action.terminal.clearPreviousSessionHistory`，条件为 `terminalProcessSupported || terminalHasBeenCreated`。清除共享命令和本窗文件缓存，保留当前会话、目录和原生文件。失败显示警告。无独立默认快捷键。选择器、输出操作、菜单和交互属于 #876。
- 资源边界为每会话命令和目录各 1,000 条，每条最多 4,096 个 UTF-16 单元。窗口各有两组最多 1,000 条的待写变更、一个写入任务和最多五种文件缓存。持久记录每类最高 1,000 条并限制编码预算 1 MiB。读取只接受不超过 4 MiB 的普通文件。后台 isolate 合并变更，在锁内重读并通过临时文件替换，争用重试最多 24 次、间隔 10 ms。关闭等待写入。无常驻轮询。禁用时该服务停止采集和查询，显式清除仍可用。独立的 #871 屏幕标记保留。

## 夹具和实测

| 用例 | 操作 | 预期与观测 |
| --- | --- | --- |
| parity-ter-16-history-wire | [Rust](../../../crates/editor-terminal/tests/parity-ter-16-history.rs) 逐字节分割 633、OSC 7、Emoji、组合字符、分号、CRLF 和环境字段。输入缺失执行标记、空白、备用屏、400 次目录变更 | 仅收两个目录和一条命令。无历史请求时无积压，突发保留 /272 至 /399 |
| parity-ter-16-history-store | [Dart](../../../app/test/parity_ter_16_history_test.dart) 使用两个所有者、同名跨 shell 命令、不同存储目录、远端标识、执行中命令、大小写和斜杠变体 | 当前、先前、文件三组去重正确，缓存按窗独立。上限 2、单条移除、重新打开、清除、关闭采集前存在待写目录均符合断言 |
| parity-ter-16-history-failure | 目录占位、无效 UTF-8、损坏 JSON、4 MiB 加一字节、同机双写、Windows 原生文件和写锁被独占 | 不可读来源为空，损坏文件不覆盖。拒绝写入时当前记录仍可用，清除返回失败状态。并发写入的两条命令均保留 |
| parity-ter-16-history-files | 用 Node stripTypeScriptTypes 运行固定版 history.ts 的五个 fetch 函数及 Fish 转义逻辑。模拟环境和文件读取，输入同 Dart 夹具，反序比较 | Bash 跨行引号、Zsh 普通和扩展格式、Fish 奇偶反斜线、PowerShell 反引号、Python CRLF 共六组结果一致。额外限制过长命令、空值及控制字符 |
| parity-ter-16-history-conpty | [工作台测试](../../../app/test/parity_ter_16_history.dart) 运行 Windows PowerShell，输入一条带目录和输出的 633 序列，分别配置上限 0 和 2，再执行清除 | 禁用时未创建文件。开启时命令与目录可见，输出不入库。清除后新会话仅见目录，原会话仍有命令 |
| parity-ter-16-history-windows | [Release 入口](../../../app/tool/terminal_history_native_smoke.dart) 在非交互桌面运行两个并存的工作台进程和两个 ConPTY，再退出重启，见[三份结果](parity-ter-16-history-windows.json) | 根 one 的默认 Profile 上限 20，PowerShell 仅见当前 echo one 及合成原生记录。根 two 的 Other 上限 10，Git Bash 仅见当前 echo two。两窗的新会话和重启进程均按 shell 读到一条先前命令，目录顺序 /two、/one。原生文件未变，五个 PID 均已退出 |

第一次原生夹具仅创建了档案，第二窗实际仍为默认档案，触发断言。改为显式绑定工作区并保留档案、上限检查后，三个进程均以 0 退出。构建时插件脚本报告隐藏 AppData 路径和 media_kit 库提示，Release 生成和运行成功。

## 复现

```sh
bash scripts/build_core.sh
cargo test -p editor-terminal --test parity-ter-16-history --test parity-ter-25-guide --test parity-ter-15-decorations --test parity-ter-15-commands
cargo test -p editor-core --lib ffi::terminal
cd app
flutter test --no-pub --reporter expanded --plain-name parity-ter-16-history test/parity_ter_16_history_test.dart test/parity_ter_04_panel_test.dart
flutter build windows --release --no-pub --target tool/terminal_history_native_smoke.dart
flutter test --no-pub --reporter expanded --concurrency=4 test/parity_ter_16_history_test.dart test/parity_ter_25_guide_test.dart test/parity_ter_15_decorations_test.dart test/parity_git_14_askpass_test.dart test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_context_collision_test.dart test/keybindings_document_boundary_test.dart test/keybindings_line_boundary_test.dart test/parity_cfg_08_composition_shortcuts_test.dart test/parity_cfg_08_keyboard_layout_test.dart test/parity_cfg_09_chord_sequences_test.dart test/parity_cfg_09_keybinding_precedence_test.dart test/parity_cfg_10_keybindings_reload_test.dart test/parity_cfg_11_keybinding_row_edits_test.dart test/parity_cfg_11_keybindings_search_test.dart test/parity_cfg_11_keybindings_table_test.dart test/parity_cfg_12_keybinding_troubleshooting_test.dart test/parity_cfg_12_system_wide_keybindings_test.dart test/parity_ter_15_marks_test.dart test/parity_ter_15_commands_test.dart test/parity_ter_14_powershell_test.dart test/parity_ter_14_bash_test.dart test/parity_ter_14_integration_test.dart test/parity_ter_10_find_test.dart test/parity_git_18_submodule_discovery_test.dart test/parity_ter_12_runtext_test.dart test/parity_ter_11_paste_test.dart test/parity_ter_03_paste_test.dart test/parity_ter_11_copy_test.dart test/parity_ter_11_selection_test.dart test/parity_ter_12_pointer_test.dart test/parity_git_12_worktree_test.dart test/parity_ter_12_keys_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart test/parity_ter_03_echo_test.dart test/parity_ter_03_ime_test.dart test/parity_ter_09_gpu_test.dart test/parity_ter_09_colors_test.dart test/parity_ter_09_font_test.dart test/parity_lng_19_calls_workbench_test.dart test/parity_lng_06_words_workbench_test.dart test/workbench_typography_test.dart test/parity_ter_06_window_test.dart test/parity_ter_06_pipe_test.dart test/auxiliary_window_transfer_test.dart test/auxiliary_window_test.dart test/auxiliary_tab_split_drop_test.dart test/auxiliary_shared_editors_test.dart test/auxiliary_scroll_hold_test.dart test/auxiliary_palette_focus_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_compact_mode_test.dart test/editor_tab_tear_out_test.dart
```

Windows 使用真实临时目录，Rust 测试线程 1。原生测试用新建空目录 `ter16-<随机值>`，仅对子进程设置 ALULA_TERMINAL_HISTORY_HOME、HOME、USERPROFILE 为该绝对路径，APPDATA 和 LOCALAPPDATA 分别为其中的 appdata 和 local，清除 BASH_ENV 和 ENV。按 ALULA_TERMINAL_HISTORY_ROLE 启动 first，出现 first.ready 后启动 second，两者正常退出后启动 restart。三个角色写入同名 JSON。需安装 Git for Windows。原生测试使用单独入口，不随产品启动。

Windows 数据层和清除命令无新增可视控件，不作截图差异结论。未验 Linux 和 macOS 原生 shell、远端文件、完整 ACL 矩阵、磁盘满与断电。Unix 解析器只用了合成数据。#826、#868、#869 保留，阶段复核留给 #911。

首次扩展回归中，终端窗口关闭回调在 Flutter 的 pump 内触发断言，出现 Guarded function conflict。现在在回调中立即记录会话数与渲染进程状态，等待后断言只收到一次 (0, false)，继续独立检查 dispose 次数及 shell PID。见[关闭用例](../../../app/test/parity_ter_06_window.dart)。

[mem-probe](parity-ter-16-history-probe.json) 每 0.25 秒采样，38 个样本。10 项专项通过，包含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1573.2 MiB，尾部 40% 中位 1492.1 MiB。末次采样 5 进程 1454.0 MiB，结束时 final_processes 为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 的 204.7 / 189.9 MiB 口径不同，不能推断应用增量或长期稳定态。

## 本地门禁

窗口所有者两项连续三轮通过，扩展回归 106 个文件，1,024 通过、2 跳过。Rust 专项 13 项和 FFI 11 项通过。Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 512 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4,423 通过、14 跳过）和 Harness 100/100。Flutter 测试并发 4。
