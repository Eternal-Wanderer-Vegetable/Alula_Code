# TER-14 · Bash 自动注入与手动集成（#867）

2027-01-02，#824 / feat-032。直接前置 #866 已关闭。实测 Windows、Git for Windows Bash 5.3.15(2)-release、Flutter 3.50.3、默认 ConPTY 80×24。未引入新窗口、绘制、命令、菜单、快捷键或扩展提供程序。

## 固定版与实现

- [启动参数](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalEnvironment.ts#L123-L159) 和 [登录判定](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalEnvironment.ts#L338-L368) 对应 `app/lib/terminal/{terminal_environment,terminal_integration,terminal_shell_scripts}.dart`。沿用 #866 的 `terminal.integrated.shellIntegration.enabled`（默认 true）、严格环境、超时、提示与上下文。Windows bash.exe 或 Unix bash 的空参数及登录参数可注入。登录参数包括 Git Bash 默认的 --login -i。按固定版剔除交互标志后要求恰好一个 -l 或 --login。手工命令、禁用和不兼容参数沿用普通启动。候选确认后按需异步读取安装目录，不搜索工作区、PATH 或用户脚本。脚本为普通文件，至多 64 KiB，核验打包字节的 SHA-256。文件缺失、不可读、内容不符时保留原始参数，不发放注入凭据。
- [固定版脚本](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/scripts/shellIntegration-bash.sh) 对应 [离线副本](../../../app/assets/shell_integration/shellIntegration-bash.sh)。用 --init-file 传绝对路径，登录时设置 VSCODE_SHELL_LOGIN。先读 /etc/profile，再按顺序取首个可读的 ~/.bash_profile、~/.bash_login、~/.profile。非登录读取 ~/.bashrc。脚本在启动文件前清除注入环境变量，令 nonce 仅驻留当前 shell。VSCODE_SHELL_INTEGRATION 防重入，手动加载不再读取初始化文件。保留 DEBUG、bash-preexec、PS1/PS2、PROMPT_COMMAND 和退出码，支持数组形式的原提示钩子。沿用固定版目录不附 nonce 的行为，目录保持未验证。命令行通过 #866 的会话凭据验证。未启用 Python、AI、环境上报或 Insiders 功能。
- 资产账本见 [NOTICE 与手动步骤](../../../app/assets/shell_integration/NOTICE.md)、[MIT](../../../app/assets/shell_integration/LICENSE.txt) 和 [发布资源目录](../../../app/assets/release_resources/catalog.json) 的 shell-integration 组。Code OSS 1.145.0 / 4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e，来源与改动登记至 SBOM，脚本按二进制校验，Git 固定 LF。原始 SHA-256 `d332cf4f442951caf33f3280a9f33cdfc50c80cdfa644edf73db48e02c2b0734`，打包 SHA-256 `e8f9d5631ec7481d4f220288e05653bdd976c948f0ca5c6ffe7c2eee9ef5fdc0`。Windows Release 构建成功，核对 `data/flutter_assets/assets/shell_integration/` 三个文件与来源字节一致。构建有 cargokit 的 resolve_symlinks.ps1 AppData 路径和 media_kit 插件警告。未做媒体功能验收。

## parity-ter-14-bash 用例

[Flutter 夹具](../../../app/test/parity_ter_14_bash_test.dart) 仅在临时 HOME 写入测试启动文件。当前 shell、用户文件和工作区文件不参与。原始输出不保留真实凭据。

| 场景 | 操作与预期 | 实测 |
| --- | --- | --- |
| login / rc | 含空格安装目录、工作目录和 HOME，创建四个启动文件。先后执行 false、true、exit 17 | 登录只读 .bash_profile，非登录只读 .bashrc。自定义提示符出现 3 次，HOOK 得到 0、1、0。文件逐字不变，进程返回 17 |
| manual / both | 用户 .bashrc 两次 source 同一脚本，先关闭再开启自动注入。后一组用两个 PROMPT_COMMAND 数组元素 | 每个新会话只上报一次增强检测，3 对提示符，第二个钩子恰好执行 3 次 |
| missing / modified / disabled / noninteractive | 删除或替换副本、禁用设置、传 -c false | 返回原始参数路径，未置登录标志或发放 nonce |
| Windows ConPTY | 经 TerminalLaunchContext 和原生 bridge 自动启动登录及非登录。启动文件断言注入凭据已清除。输入 read answer、done、echo RESULT-$answer | 两次均看到 INIT-OK、Ready# 和 RESULT-done。等待输入时命令行已验证，增强检测为真，目录未验证。首次测试误用会裁切尾空格的 visibleText，改用原始行验证提示符后通过 |

同一 Git Bash 下另以管道启动固定版和打包脚本，分别测普通、登录和手动重复加载。显式 -i 使管道进入交互模式，ConPTY 用例不附加该标记。令 HISTCONTROL=ignoredups、HISTFILE=/dev/null。分别捕获 stdout、stderr，替换临时目录名为 <HOME>，独立比较各流，不假定跨流时序。三组各 19 个 OSC 633 标记一致，提示符、原钩子状态、启动文件、退出码均一致。夹具无 nonce，E 尾部为空。以下为每组的原始字段，省略共同 ESC ] 633 ; 前缀和 BEL 终止符。

```text
stdout
P;IsWindows=True
P;HasRichCommandDetection=True
P;Cwd=<HOME>
E;false;
C
D;1
P;Cwd=<HOME>
E;true;
C
D;0
P;Cwd=<HOME>
E;exit 17;
C
stderr
A
B
A
B
A
B
```

## 复跑

```sh
python tools/vscode-parity/offline-release-resources.py generate <固定版含锁定的Codicons> <Flutter-3.50.3> --check
python tools/vscode-parity/offline-release-resources.py check
bash -n app/assets/shell_integration/shellIntegration-bash.sh
bash scripts/build_core.sh
cd app
flutter build windows --release --no-pub
flutter test --no-pub --reporter expanded test/parity_ter_14_bash_test.dart
flutter test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_context_collision_test.dart test/keybindings_document_boundary_test.dart test/keybindings_line_boundary_test.dart test/parity_cfg_08_composition_shortcuts_test.dart test/parity_cfg_08_keyboard_layout_test.dart test/parity_cfg_09_chord_sequences_test.dart test/parity_cfg_09_keybinding_precedence_test.dart test/parity_cfg_10_keybindings_reload_test.dart test/parity_cfg_11_keybinding_row_edits_test.dart test/parity_cfg_11_keybindings_search_test.dart test/parity_cfg_11_keybindings_table_test.dart test/parity_cfg_12_keybinding_troubleshooting_test.dart test/parity_cfg_12_system_wide_keybindings_test.dart test/parity_ter_14_bash_test.dart test/parity_ter_14_integration_test.dart test/parity_ter_10_find_test.dart test/parity_git_18_submodule_discovery_test.dart test/parity_ter_12_runtext_test.dart test/parity_ter_11_paste_test.dart test/parity_ter_03_paste_test.dart test/parity_ter_11_copy_test.dart test/parity_ter_11_selection_test.dart test/parity_ter_12_pointer_test.dart test/parity_git_12_worktree_test.dart test/parity_ter_12_keys_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart test/parity_ter_03_echo_test.dart test/parity_ter_03_ime_test.dart test/parity_ter_09_gpu_test.dart test/parity_ter_09_colors_test.dart test/parity_ter_09_font_test.dart test/parity_lng_19_calls_workbench_test.dart test/parity_lng_06_words_workbench_test.dart test/workbench_typography_test.dart test/parity_ter_06_window_test.dart test/parity_ter_06_pipe_test.dart test/auxiliary_window_transfer_test.dart test/auxiliary_window_test.dart test/auxiliary_tab_split_drop_test.dart test/auxiliary_shared_editors_test.dart test/auxiliary_scroll_hold_test.dart test/auxiliary_palette_focus_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_compact_mode_test.dart test/editor_tab_tear_out_test.dart
```

离线资源清单 generate --check 与 255 项 check 均通过。Bash 专项 6 项通过。99 文件并发 4 扩展回归 985 项通过、2 项跳过。真实 Linux / macOS 的启动文件和 PTY、第三方提示符框架、旧版本 Bash 和逐像素视觉差异未验。Unix PTY #826 保留，阶段复核留给 #911。

[mem-probe](parity-ter-14-bash-probe.json) 每 0.25 秒采样，共 243 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1370.2、尾部 40% 中位 441.5 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。末次采样 11 个进程 1290.2 MiB，随后 final_processes 为空。每次启动至多读取一份受限脚本，不缓存、不启动额外服务；变量、钩子随 Bash 进程退出释放。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 497 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4,389 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。
