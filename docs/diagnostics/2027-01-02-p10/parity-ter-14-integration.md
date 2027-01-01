# TER-14 · Shell 集成探测与降级（#866）

2027-01-02，#824 / feat-032，直接前置 #845 已关闭。Windows、Flutter 3.50.3、工作台 1420×960 / DPR 1，默认主题及字体。本票处理协议与启动策略，Bash、Zsh、Fish、PowerShell 启动脚本分别由 #867–#870 接入，命令和工作目录的还原由 #871 处理。

## 固定版与实现

- [注入资格、参数规则](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalEnvironment.ts#L52-L222) 对应 `app/lib/terminal/{terminal_environment,terminal_integration}.dart`。P07 按资源读取受信任配置 `terminal.integrated.shellIntegration.enabled`（默认 true）。严格环境、关闭注入、未知程序、非交互命令行及不兼容参数不调用适配器。只接收内置适配器给出的替换参数，缺少适配器时维持原 argv，状态为可手动集成。Windows 路径支持 pwsh.exe、powershell.exe、bash.exe 判断，Unix 路径支持 pwsh、bash、zsh、fish 判断。自动注入尚无随产品启用的脚本，用受控适配器测试实际启动。任务、调试与远程终端未接入。
- [超时规则](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalEnvironment.ts#L420-L446) 对应 `terminal.integrated.shellIntegration.timeout`，本地默认 -1，启用时 5000 ms、禁用时 2000 ms，正值限制在 500–60000 ms，0 立即超时。这里将本地命令等待时间用于注入后的状态提示。只有请求注入的会话才启动一次性定时器，无轮询、遥测、输入阻塞或自动重启。任一识别到的能力允许迟到，关闭或退出时取消。
- [OSC 处理器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/common/xterm/shellIntegrationAddon.ts#L367-L739) 对应 `crates/editor-terminal/src/vt/{parser,osc,integration}.rs`。633 的 A–D、F–I、E、P 属性、SetMark、EnvJson 和 EnvSingle 系列，133 的 A–D、1337 的 CurrentDir 与 SetMark、7 的 file URI 和 9 的 9 子命令。133 也能补足 633 之后的命令检测，不降级协议。未知操作码忽略，只有已识别的事件才激活，固定版外层即使遇到未知 633 也会切换状态。兼容协议的目录始终未验证。最后一次有效报告按字段分别记录未见、未验证、已验证，能力不授予执行权限。收到 A 清除前一条命令行状态。环境批次从开始到结束逐项核验，中断或超长丢弃批次；覆盖已有未验证环境需完整重置。没有向应用传递报告内容或启用环境采集。
- ABI 138 在 `crates/editor-core/src/{ffi,ffi_terminal,terminal_host,terminal_frame}.rs` 和 `app/lib/bridge/{alula_core,alula_terminal}.dart` 同步。启动计划剔除保留的 VSCODE_NONCE 与 VSCODE_INJECTION。仅请求注入时 Rust 通过 getrandom（沿用锁定的 0.4.3）为当前 PTY 创建 16 字节随机数，交给子进程环境和对应 VT。凭据不进命令行、重启计划、诊断或状态帧。脚本负责读取后删除环境变量，手动上报无可信凭据。每会话只保留固定大小的能力、凭据和一个待完成批次标志，复用 4096 字节的 OSC 上限，随会话释放。
- [活动终端上下文](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts#L1279-L1290) 对应 `terminal_view_controller.dart`、`terminal_panel.dart`、`app/lib/workbench/{workbench_terminal_panel,workbench_terminal_keys,auxiliary_terminal}.dart`。沿用标签悬浮提示、选择器与无障碍标签，焦点和按键路由使用 `terminalShellIntegrationEnabled`，仅存活的 633 会话为真。浮窗快照只转发能力，不转发注入信息。无独立命令、菜单、快捷键或提供程序。未改变网格绘制、编辑缓冲、磁盘、保存和撤销路径。

## 用例与实测

| parity-ter-14-integration 用例 | 操作与预期 | 实测与夹具 |
| --- | --- | --- |
| normal | BEL、ST 逐字节与整段输入同一串，包含 BOM、中文、肤色 ZWJ、组合字符、CRLF。两个 VT 交换正确和错误 nonce | `crates/editor-terminal/tests/parity-ter-14-integration.rs` 分片与整段相同，目录和命令行信任相反，光标为 (0,1)，无回复或凭据回显 |
| boundary | 重复握手、混合 133 与 633、增强检测启停、三种兼容目录 | 同文件逐个验证，协议保持 633，命令能力补齐，增强检测可撤回，目录降级不影响命令行 |
| failure | 错误、缺失或多余字段、伪造环境项、超长批次、重启使用旧凭据 | 同文件与 `terminal_frame.rs` 的 parity_ter_14 测试通过，错误凭据不可信，全量与增量帧均不含私有字段 |
| settings | 启动参数、禁用、严格环境、缺少脚本、超时值与浮窗快照 | `app/test/parity_ter_14_integration_test.dart` 断言参数保留、清除伪造控制变量、迟到旧帧被拒绝 |
| windows | PowerShell 夹具先读走并删除控制变量，0 ms 超时后输入 ping，再触发 633，重开同一终端 | 同文件真实 ConPTY 返回 INPUT-ping，迟到握手恢复，命令行已验证、目录未验证，第二代初始状态清空 |
| manual | 工作台禁用自动注入，手动输出 633，在两个会话间切换并重新启动 | `app/test/parity_ter_14_integration.dart` 及 `parity_ter_04_panel_test.dart` 的 Alpha 夹具，提示与上下文随焦点变化，重启后普通输入得到 ONE=normal |

固定版离线抽取上述 TypeScript 函数，Node 24 stripTypeScriptTypes 保留实际分派和参数判断，以记录器代替能力对象，file URI 用 URL.pathname。分别向 633、133 输入 A/B/C/D;0，向 633 输入 E、P;Cwd 的正确/错误/缺省凭据、增强检测 True/False、EnvJson 的正确/错误凭据，向 7/9/1337 输入目录。21 次分派的能力种类和可比信任位与夹具一致。参数判断对照 pwsh 空参数、-NoLogo -L、-nol、原始字符串 -nol -l、-command exit 得到真/真/真/假/假，sh 的 -i --login、-i、-c x、-l 得到真/假/假/真。超时对照默认开启、默认关闭、0、2、60000 得到 5000/2000/0/500/60000 ms。未运行完整上游桌面或逐像素比对悬浮提示。

## 复跑

```sh
cargo test -p editor-terminal --test parity-ter-14-integration
cargo test -p editor-core --lib ffi::terminal
bash scripts/build_core.sh
cd app
flutter test --no-pub --reporter expanded test/parity_ter_14_integration_test.dart test/parity_ter_04_panel_test.dart --plain-name parity-ter-14-integration
flutter test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_context_collision_test.dart test/keybindings_document_boundary_test.dart test/keybindings_line_boundary_test.dart test/parity_cfg_08_composition_shortcuts_test.dart test/parity_cfg_08_keyboard_layout_test.dart test/parity_cfg_09_chord_sequences_test.dart test/parity_cfg_09_keybinding_precedence_test.dart test/parity_cfg_10_keybindings_reload_test.dart test/parity_cfg_11_keybinding_row_edits_test.dart test/parity_cfg_11_keybindings_search_test.dart test/parity_cfg_11_keybindings_table_test.dart test/parity_cfg_12_keybinding_troubleshooting_test.dart test/parity_cfg_12_system_wide_keybindings_test.dart test/parity_ter_14_integration_test.dart test/parity_ter_10_find_test.dart test/parity_git_18_submodule_discovery_test.dart test/parity_ter_12_runtext_test.dart test/parity_ter_11_paste_test.dart test/parity_ter_03_paste_test.dart test/parity_ter_11_copy_test.dart test/parity_ter_11_selection_test.dart test/parity_ter_12_pointer_test.dart test/parity_git_12_worktree_test.dart test/parity_ter_12_keys_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart test/parity_ter_03_echo_test.dart test/parity_ter_03_ime_test.dart test/parity_ter_09_gpu_test.dart test/parity_ter_09_colors_test.dart test/parity_ter_09_font_test.dart test/parity_lng_19_calls_workbench_test.dart test/parity_lng_06_words_workbench_test.dart test/workbench_typography_test.dart test/parity_ter_06_window_test.dart test/parity_ter_06_pipe_test.dart test/auxiliary_window_transfer_test.dart test/auxiliary_window_test.dart test/auxiliary_tab_split_drop_test.dart test/auxiliary_shared_editors_test.dart test/auxiliary_scroll_hold_test.dart test/auxiliary_palette_focus_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_compact_mode_test.dart test/editor_tab_tear_out_test.dart
```

Rust 专项 4 项、核心终端 9 项、Flutter 专项 5 项通过。98 文件并发 4 扩展回归复跑 979 项通过、2 项跳过。首次发现未探测到集成的浮窗快照多出空字段，改为仅在有能力时传递，原有完整快照往返断言未改动。真实 Linux / macOS、旧 Windows 版本和跨屏浮窗交互未验，Unix PTY #826 保留，阶段复核留给 #911。

[mem-probe](parity-ter-14-integration-probe.json) 每 0.25 秒采样，共 243 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1627.8、尾部 40% 中位 412.4 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。末次采样 4 个进程 1168.8 MiB，随后 final_processes 为空。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 497 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4,383 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。

PR #958 首次 CodeQL 扫描指出 terminal_frame.rs 的测试夹具将固定字面量传给 nonce 接口。核心帧和协议用例改由 getrandom 在测试时生成，每个会话独立取值，保留错误凭据、交错和不回显断言。生产启动逻辑未变，未调整 CodeQL 规则。
修正后复跑同一套全量门禁，通过数与忽略数相同，分析零问题，Harness 100/100。
