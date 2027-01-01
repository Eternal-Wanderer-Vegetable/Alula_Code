# TER-14 · PowerShell 与 PSReadLine（#870）

2027-01-02，#824 / feat-032，直接前置 #866 已关闭。#868 的 Zsh、#869 的 Fish 在固定版走 Unix 注入路径，均需真实 Unix shell，保留开放。Windows 机器使用 Flutter 3.50.3、默认 80×24 ConPTY。没有新增绘制、工作台命令、菜单、设置、键位或提供程序。

## 实现与分发

- [固定版 Windows 与 Unix PowerShell 参数](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalEnvironment.ts#L327-L361) 对应 `app/lib/terminal/{terminal_integration,terminal_shell_scripts}.dart`。Windows 识别 powershell.exe、pwsh.exe，Unix 识别 pwsh。接受空参数、-nol/-NoLogo、-l/-login 及登录加隐含参数组合。沿用 #866 的 enabled、timeout 和严格环境决策。安装目录校验通过后，按需给出 -l，使用 -NoExit -Command 在正常 profile 后点加载，绝对路径中的单引号成对转义。缺失、超限或校验失败时沿用原参数。不传执行策略或 -NoProfile，不调用策略修改命令。脚本被拒绝时清理注入变量，保留交互和 #866 的超时提示。
- [固定版脚本](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/scripts/shellIntegration.ps1) 和 [本地脚本](../../../app/assets/shell_integration/shellIntegration.ps1)。仅 PowerShell 5.1 以上（含 5.1）、FullLanguage、已有提示函数且未安装时启用。保留原提示符、退出状态、目录和输入函数，在加载 PSReadLine 且有对应读行函数时增加 E/C 和续行提示。手动与自动共用全局状态守卫。目录沿用无 nonce 状态，Windows 10 不向命令序列附 nonce。脚本可访问当前会话变量，信任位仅表示匹配当前终端的报告。无 PSReadLine 时只用基础提示符与历史状态，不安装或替换模块。
- 读取现有绑定，兼容 2.0 无 -Chord 查询，按固定版 Ctrl+Spacebar、Alt+Spacebar、Shift+Enter、Shift+End 顺序镜像可用内置动作至 F12,a 至 F12,d；保留原 F12、已有目标及自定义处理器。未启用 AI 历史策略、扩展环境激活、Insiders 和屏幕阅读器模块替换。
- [MIT 许可](../../../app/assets/shell_integration/LICENSE.txt)、[修改说明与手动入口](../../../app/assets/shell_integration/NOTICE.md)、[离线资源 SBOM](../../../app/assets/release_resources/catalog.json)。Code OSS 1.145.0 / 4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e，原始 SHA-256 为 `03ad774e17026ac72a48997e33ea9724ba69a0aacf4b8d6991fd648db5cfb483`，随附脚本为 `0bb71aafe2b039a35b4ad69fd5ffcbff5538597c13e08d010503ae61ee6d54a6`。Windows Release 的 data/flutter_assets/assets/shell_integration 中四个文件与构建输入逐字节一致。cargokit 的 resolve_symlinks.ps1 报 AppData 路径警告，另有 media_kit 插件警告，构建成功。没有分发 PSReadLine。

## parity-ter-14-powershell 用例与证据

[专项测试](../../../app/test/parity_ter_14_powershell_test.dart) 使用含中文、空格、单引号和美元符号的临时目录。Windows PowerShell 5.1.26100.10248 / PSReadLine 2.0.0 和 pwsh 7.6.9 / PSReadLine 2.4.5，均 FullLanguage，默认 RemoteSigned。下表手动和交互场景在两者上分别执行。仅测试进程使用 -NoProfile 和内存中的等效 profile 夹具，隔离 AppData，关闭测试历史保存，不修改实际用户配置。

| 场景 | 操作与预期 | 实测 |
| --- | --- | --- |
| launch | -l -NoLogo 生成登录参数，单引号保留；关闭注入、缺失脚本及 -File、-Command、-NoProfile、-NonInteractive、-EncodedCommand 走原始路径 | 启动策略断言通过，产品参数没有关闭 profile 或调整执行策略 |
| manual | 手动加载两次，预置原 Prompt、F12 和读行函数，令历史 id 变化，模拟包含中文、分号和 LF 的命令 | 只安装一次，原 F12 与返回行保留，原提示符出现 3 次，报告 D;1 和 D;0 |
| basic / policy | 无 PSReadLine，再在独立子进程中把执行策略收紧至 Restricted | 前者保留目录和 A/B，后者无 OSC，两者均能继续输出且环境变量清除 |
| ConPTY | 各启两代常规终端，输入未闭合括号，等待 More> 并补齐表达式。第 3 代使用 Restricted 和单行表达式 | 两版共 6 个真实会话。常规会话识别 633、增强检测与未验证目录，受限会话保持普通交互，均看到自定义 Studio> 和计算结果 MARK-OK |

对照使用同一 PowerShell 和 PSReadLine，在两个子进程内分别点加载固定版及本地脚本两次。设原提示符 Original>、续行提示 More;>，输入函数返回两行，Get-History 夹具返回递增 id。首次执行后模拟失败，再执行成功。按 OSC 633 前缀及 BEL 终止符提取字段，临时路径替换为 <home>。两版各 18 个标记及原提示次数一致，未传入真实凭据。␠ 表示末尾的 ASCII 空格。

```text
P;HasRichCommandDetection=True
P;ContinuationPrompt=More\x3b>␠
P;IsWindows=True
A
P;Cwd=<home>
B
E;echo '中文\x3bok'\x0asecond;
C
D;1
A
P;Cwd=<home>
B
E;echo '中文\x3bok'\x0asecond;
C
D;0
A
P;Cwd=<home>
B
```

## 复跑

```sh
python tools/vscode-parity/offline-release-resources.py generate <固定版含锁定的Codicons> <Flutter-3.50.3> --check
python tools/vscode-parity/offline-release-resources.py check
bash scripts/build_core.sh
cd app
flutter build windows --release --no-pub
flutter test --no-pub --reporter expanded test/parity_ter_14_powershell_test.dart
flutter test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_context_collision_test.dart test/keybindings_document_boundary_test.dart test/keybindings_line_boundary_test.dart test/parity_cfg_08_composition_shortcuts_test.dart test/parity_cfg_08_keyboard_layout_test.dart test/parity_cfg_09_chord_sequences_test.dart test/parity_cfg_09_keybinding_precedence_test.dart test/parity_cfg_10_keybindings_reload_test.dart test/parity_cfg_11_keybinding_row_edits_test.dart test/parity_cfg_11_keybindings_search_test.dart test/parity_cfg_11_keybindings_table_test.dart test/parity_cfg_12_keybinding_troubleshooting_test.dart test/parity_cfg_12_system_wide_keybindings_test.dart test/parity_ter_14_powershell_test.dart test/parity_ter_14_bash_test.dart test/parity_ter_14_integration_test.dart test/parity_ter_10_find_test.dart test/parity_git_18_submodule_discovery_test.dart test/parity_ter_12_runtext_test.dart test/parity_ter_11_paste_test.dart test/parity_ter_03_paste_test.dart test/parity_ter_11_copy_test.dart test/parity_ter_11_selection_test.dart test/parity_ter_12_pointer_test.dart test/parity_git_12_worktree_test.dart test/parity_ter_12_keys_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart test/parity_ter_03_echo_test.dart test/parity_ter_03_ime_test.dart test/parity_ter_09_gpu_test.dart test/parity_ter_09_colors_test.dart test/parity_ter_09_font_test.dart test/parity_lng_19_calls_workbench_test.dart test/parity_lng_06_words_workbench_test.dart test/workbench_typography_test.dart test/parity_ter_06_window_test.dart test/parity_ter_06_pipe_test.dart test/auxiliary_window_transfer_test.dart test/auxiliary_window_test.dart test/auxiliary_tab_split_drop_test.dart test/auxiliary_shared_editors_test.dart test/auxiliary_scroll_hold_test.dart test/auxiliary_palette_focus_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_compact_mode_test.dart test/editor_tab_tear_out_test.dart
```

资源目录 generate --check 与离线 256 项 check 通过。专项 7 项、并发 4 的 100 文件扩展回归 992 项通过、2 项跳过。未验自定义第三方 profile、Windows 10、受管设备组策略、屏幕阅读器、Unix 原生交互和逐像素显示差异。#826、#868、#869 仍待对应平台。阶段复核留给 #911。

[mem-probe](parity-ter-14-powershell-probe.json) 每 0.25 秒采样，共 252 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1449.1、尾部 40% 中位 438.7 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。末次采样 8 个进程 1309.9 MiB，随后 final_processes 为空。脚本启动时只读一份至多 64 KiB 的文件，提示和读行函数按会话保存一份，无额外常驻进程，关闭时随宿主释放。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 497 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4,396 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。
