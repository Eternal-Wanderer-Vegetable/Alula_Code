# TER-15 · 命令和标记导航（#872）

2027-01-02，#824 / feat-032，直接前置 #871 和 #862 已关闭。Windows、Flutter 3.50.3。沿用 ABI 139 和当前会话现有查询通道，不传输完整终端缓冲区。没有新设置、提供程序或全局剪贴板监听。

## 入口和行为

- [固定版操作](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L875-L985) 对应 [终端命令](../../../app/lib/terminal/terminal_keys.dart)、[工作台注册](../../../app/lib/workbench/workbench_terminal_keys.dart)、[键位](../../../app/lib/workbench/keybindings.dart)和[辅助窗本地处理](../../../app/lib/workbench/auxiliary_terminal.dart)。以下命令均带 `workbench.action.terminal.` 前缀。沿用终端命令面板和焦点路由，标题区保持默认隐藏，不新增常显按钮。未验证自定义标题区显隐。
- [导航和选择](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/markNavigationAddon.ts) 对应 [视口](../../../app/lib/terminal/terminal_viewport.dart)、[标记状态](../../../app/lib/terminal/terminal_marks.dart)和[查询](../../../app/lib/terminal/terminal_view_controller.dart)。命令模式选取有退出码的历史和已执行的当前命令；只有标记能力时用可见标记。可见目标不移动视口，离屏目标上方保留四分之一页。手动滚动后从视口顶行重新定位。状态、选区起点和短时轮廓只属于该视口，内容版本变化后重新取数。每个视口至多一个 350 ms 定时器，输入、隐藏、换控制器或释放时取消。查询只临时处理 #871 的有界元数据，不缓存命令或输出。
- [复制](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/clipboard/browser/terminal.clipboard.contribution.ts#L187-L247) 和 [输出边界](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/common/capabilities/commandDetection/terminalCommand.ts#L123-L153) 通过宿主已有字符选区读取，保留 4 MiB 限制。命令输出从执行行开始，排除结束行，软行拼接，每个硬行以 LF 结束。普通选区复制仍使用平台换行。沿用现有选区的 NBSP 和空白处理，特殊填充与上游差异未逐一验证。所有剪贴板测试仅使用模拟平台通道，未访问系统剪贴板。

| 命令或入口 | 默认绑定 | 行为 |
| --- | --- | --- |
| scrollToPreviousCommand / scrollToNextCommand | Ctrl+↑ / ↓，macOS 用 Cmd | terminalFocus 且未启用无障碍模式。逐个定位，越界到顶部或底部 |
| selectToPreviousCommand / selectToNextCommand | 上述键加 Shift | terminalFocus。固定选择起点，排除后一条命令，反向回到起点清空 |
| selectToPreviousLine / selectToNextLine | 无 | 按物理行扩选，可在无集成的主屏使用 |
| copyLastCommand / copyLastCommandOutput / copyLastCommandAndLastCommandOutput | 无 | 仅最后一条完成记录。命令为空时不单独写入，无输出时后两项均不写入，不授予任何执行权限 |
| TerminalViewport.scrollToMark | 内部 API | 按起始 ID 和可选结束 ID 定位，离屏时顶对齐。同名取最新，隐藏标记可按 ID 找到但不显示高亮。无效 ID 不移动 |

## 证据与用例

[组件与平台](../../../app/test/parity_ter_15_marks_test.dart) 和 [真实终端工作台](../../../app/test/parity_ter_15_marks.dart) 使用以下输入。

| 用例 | 夹具与预期 | 实测 |
| --- | --- | --- |
| parity-ter-15-marks-navigation | 固定版 MarkNavigationAddon 以 Node 24.22.1 转译 TypeScript，注入 24×5 网格、baseY 15、命令起点 2/3/4/6、退出码 0/未知/1/0 和滚动、选区回调。向前、向前扩选两次、向后扩选两次、向后、手动滚至 4、向前两次和向后 | 顶行依次 5、3、1、1、5、15、4、1、0、0。选区依次 4–5、2–5、4–5 和空。起点相同时固定版传入反向空区间，本地直接清空 |
| parity-ter-15-marks-clipboard | 固定版 TerminalCommand.getOutput 使用 one🦊、软续行 two 和硬行 three，再用相同首尾模拟无输出 | 输出为 one🦊two 和 three 两行，各带 LF。命令保留多行；输出查询排除末端。截断、无输出、焦点离开再返回和内容换代均未写入旧值 |
| parity-ter-15-marks-fallback | 仅标记、隐藏 ID、缺集成、备用屏、已执行的活动命令、三平台键位及发送到 shell 覆盖项 | 可见标记回退和按 ID 跳转生效，隐藏标记无高亮。缺集成保留逐行选择，备用屏不移动、不写入 |
| parity-ter-15-marks-conpty | 临时 Windows PowerShell 以 -NoProfile 构造两个相邻提示、无输出命令、320 个 x 的软换行、60 行跨屏输出和下一个提示符 | Ctrl+↑ 回到命令，扩选前一条只复制 first> true。三种复制按完整字符串比较，软行中间无额外换行，末端不含 READY 提示。向后到底并用 target ID 顶对齐。首次测试未给异步按键回复泵帧，等待超时；改为真实异步发键并逐帧等待 |
| parity-ter-15-marks-highlight | [固定版样式](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/media/terminal.css#L568-L616) 和默认绘制颜色，240×100、DPR 1、行高 18，目标相对第 1–2 行。初始 1 px 边框，350 ms 后保留 5 px 左条 | 首轮细线绘制有 4 个像素偏差，改为四边独立填充。两帧逐像素对几何预期均 0 / 24,000 不同，无掩膜。使用网格内部左缘，未模拟 DOM 的负边距或概览尺，未进行整窗截图对拍 |

## 复现

```sh
bash scripts/build_core.sh
cd app
flutter test --no-pub --reporter expanded --plain-name parity-ter-15-marks test/parity_ter_15_marks_test.dart test/parity_ter_04_panel_test.dart
flutter test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_context_collision_test.dart test/keybindings_document_boundary_test.dart test/keybindings_line_boundary_test.dart test/parity_cfg_08_composition_shortcuts_test.dart test/parity_cfg_08_keyboard_layout_test.dart test/parity_cfg_09_chord_sequences_test.dart test/parity_cfg_09_keybinding_precedence_test.dart test/parity_cfg_10_keybindings_reload_test.dart test/parity_cfg_11_keybinding_row_edits_test.dart test/parity_cfg_11_keybindings_search_test.dart test/parity_cfg_11_keybindings_table_test.dart test/parity_cfg_12_keybinding_troubleshooting_test.dart test/parity_cfg_12_system_wide_keybindings_test.dart test/parity_ter_15_marks_test.dart test/parity_ter_15_commands_test.dart test/parity_ter_14_powershell_test.dart test/parity_ter_14_bash_test.dart test/parity_ter_14_integration_test.dart test/parity_ter_10_find_test.dart test/parity_git_18_submodule_discovery_test.dart test/parity_ter_12_runtext_test.dart test/parity_ter_11_paste_test.dart test/parity_ter_03_paste_test.dart test/parity_ter_11_copy_test.dart test/parity_ter_11_selection_test.dart test/parity_ter_12_pointer_test.dart test/parity_git_12_worktree_test.dart test/parity_ter_12_keys_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart test/parity_ter_03_echo_test.dart test/parity_ter_03_ime_test.dart test/parity_ter_09_gpu_test.dart test/parity_ter_09_colors_test.dart test/parity_ter_09_font_test.dart test/parity_lng_19_calls_workbench_test.dart test/parity_lng_06_words_workbench_test.dart test/workbench_typography_test.dart test/parity_ter_06_window_test.dart test/parity_ter_06_pipe_test.dart test/auxiliary_window_transfer_test.dart test/auxiliary_window_test.dart test/auxiliary_tab_split_drop_test.dart test/auxiliary_shared_editors_test.dart test/auxiliary_scroll_hold_test.dart test/auxiliary_palette_focus_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_compact_mode_test.dart test/editor_tab_tear_out_test.dart
```

首轮扩展 998 通过、2 跳过、1 个轮廓用例失败。并行启动的专项受到 Flutter 构建目录 icu4x.dll 占用影响，未开始计数。改为串行后专项 5 项、102 文件扩展 999 项通过、2 项跳过。未验 Unix 原生终端、物理多屏、辅助窗原生快捷键、屏幕阅读器及真实系统剪贴板。#826、#868、#869 仍待对应平台，阶段复核留给 #911。

[mem-probe](parity-ter-15-marks-probe.json) 每 0.25 秒采样，共 241 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1551.7、尾部 40% 中位 415.9 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。末次采样 6 个进程 1484.8 MiB，随后 final_processes 为空。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 505 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4,403 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。
