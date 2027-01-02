# TER-17 · 终端非 AI 补全请求与筛选（#880）

2027-01-02，#824 / feat-032，前置 #871 已关闭。Windows，Flutter 3.50.3，固定版 4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e。

## 接线和边界

- [固定版 terminalSuggestAddon](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/suggest/browser/terminalSuggestAddon.ts) 对应[输入通知](../../../app/lib/terminal/terminal_view_controller.dart)、[当前提示符](../../../app/lib/terminal/terminal_prompt.dart)和[会话模型](../../../app/lib/terminal/terminal_suggest.dart)。入队只通知是否为普通文本，所有输入立即废弃旧请求。粘贴、执行、鼠标报告、控制序列不触发自动请求。40 ms 合并屏幕更新，只读当前内容版本的 OSC 633 / 133 活动输入。按 input 锚点、软换行、续行与右提示符范围截取可见页，按单元格的 UTF-16 spans 还原完整文本、光标、前后缀、词区间及引号。歧义、已执行、滚离、备用屏幕或不可见光标保守跳过。cwd 保留信任标记，后续来源需独立验证路径。没有写回终端、执行命令或变更 ABI 144。
- [terminalCompletionService](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/suggest/browser/terminalCompletionService.ts) 对应[工作台](../../../app/lib/workbench/workbench_page.dart)的 terminalCompletionProviders 和[终端面板](../../../app/lib/terminal/terminal_panel.dart)的 PanelTerminal.suggestions。request() 显式请求可处理空输入。自动请求在普通输入回显后按命令或参数开关判断，支持空格后的减号、目录模式的分隔符及提供程序触发串。按 ID 和 shell 筛选来源，触发后像上游 addon 一样请求全部已启用且适用的来源。不同来源并发，先完成的先发布。每次输入、换帧、失焦、工作区 / 设置 / 信任变化、新请求及会话卸载都能使旧结果失效，晚到结果不能写回。
- [terminalCompletionItem 和 terminalCompletionModel](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/suggest/browser) 对应 TerminalCompletionKind 的 17 个普通类型和 request(kinds: ...) 过滤。逐条验证 UTF-16 替换范围、代理对边界和插入文本。按完全、前缀、子序列匹配分层，然后按显式优先级、方法或别名、参数、Git 主分支、详情、标签和来源顺序消除到达次序的影响。PowerShell 标签去重忽略大小写。未覆盖上游完整模糊打分、全部文件扩展名权重及语言特定词法。
- 会话至多 16 个本地提供程序，每个至多 32 个触发串、512 项候选，合并后最多发布 256 项。命令行和 cwd 各限 4,096 个 UTF-16 单元，标签 512、插入内容和详情各 1,024。元数据等待 350 ms，自动来源 5 秒，手动 30 秒。每来源对象至多 4 个未结束调用，每 isolate 至多 64 个。超时立即结束当前等待并通知来源，忽略取消的底层 Future 仍占名额到返回。只有注入来源时订阅输入与帧，关闭会话移除监听并清除定时器、请求和候选。无新轮询、持久缓存或外部网络服务。

## 设置与功能归属

[固定版设置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/suggest/common/terminalSuggestConfiguration.ts) 均以前缀 `terminal.integrated.suggest.` 读取。受限工作区始终不请求，即使显式允许在其中使用终端。默认不注入测试来源。

| 设置 | 固定版默认值及本次范围 |
| --- | --- |
| enabled | true，需工作区可信、受支持的 shell、会话有焦点、命令集成可用 |
| providers | 预览设置，普通来源默认启用，以 ID=false 停用。lsp 默认 false，本次不注册实验性语言服务器来源 |
| quickSuggestions | commands、arguments、unknown 均 off。旧值 true 开前两项，unknown 仍 off。仅显式请求或 unknown=on 时允许资源回退 |
| suggestOnTriggerCharacters | false，打开后识别提供程序触发串和条件分隔符 |
| windowsExecutableExtensions、cdPath | 默认空覆盖表和 absolute。命令、随附规范和资源解析分别留给 #881、#882、#883 |
| runOnEnter、selectionMode、inlineSuggestion | 默认 never、partial、alwaysOnTop。弹层、快捷触发、接受与 Shell 内联文本协调留给 #884 |
| showStatusBar、upArrowNavigatesHistory、insertTrailingSpace | 默认 true、true、false。列表操作留给 #884 |

本票没有新增可见菜单、快捷键或命令面板动作。显式触发通过 session API 测试，避免无可用列表时截获 Ctrl+Space。AI 来源按 N.2 外接 AI 排除项不注册，未接入模型、遥测或远程补全。普通 Shell 自带的预测文本协调留在 #884。

## 夹具、操作与结果

| 案例 | 操作和预期 | 实测 |
| --- | --- | --- |
| parity-ter-17-providers-reference | Node stripTypeScriptTypes 加载固定版 normalizeQuickSuggestionsConfig、_getEnabledProviders 和 compareCompletionsFn，以布尔配置、禁用 ID、相同或不同分数对拍[单测](../../../app/test/parity_ter_17_providers_test.dart) | true 归一化为 on/on/off，false 三项 off。空 ID、off、lsp 排除，保留 fast、slow。方法 git 优先于参数 give，别名 gz 优先于选项 --global，低分 abc 排在高分 ab 后。git 参数 main 优先于 dev，普通命令按标签排序 |
| parity-ter-17-providers-input | 模拟空提示符、含引号和转义空格路径、管道、换行、Emoji、宽字符软换行、右提示符和行中光标 | 手动空输入发起请求，自动空输入不触发。双引号内替换范围 [4,11)，后缀保留。界abcd 的光标为 UTF-16 偏移 4，右提示符未进入输入。代理对中间、超长行及已执行标记不产生请求 |
| parity-ter-17-providers-order | 快来源与延迟来源竞争，禁用项、不同 shell 和抛错来源并存。传入类型过滤与自定义优先级 | 慢来源完成前先得到 Git、give。完成后得到 gin、git、give，重复 Git 由高优先级来源替换。只选参数时仅剩 give，禁用和不适用来源调用数 0 |
| parity-ter-17-providers-cancel | 延迟 a 的返回，改为 bee-tail 中间光标，切 cwd、设置版本、焦点、信任和关闭状态。模拟超时及超量 | a 收到取消，迟到结果未覆盖 bee，替换范围 [0,8)。去抖期间版本改变调用数 0。30 ms 超时来源不影响正常来源，10,000 项惰性返回只发布 256 项 |
| parity-ter-17-providers-trigger | 分别开启命令、参数和触发字符，连续输入 a、ab、abc | 空格后的 - 和 :: 可触发，cherry- 不触发，目录模式才触发尾随 /。三次连续更新仅一次请求，特殊输入清空结果 |
| parity-ter-17-providers-pty | [Windows 工作台](../../../app/test/parity_ter_17_providers.dart) 启动真实 PowerShell ConPTY，脚本标注 OSC 633 提示符，输入 gi 后再输入 t 和回车。关闭建议、受限模式及去掉标记分别重试 | 正常时获得 gi、偏移 2、pwsh 和未认证 C:/work/active。快来源给出 git，失败来源被隔离，慢来源尚在等待。后三种模式无调用。四次 ReadLine 都读回 git，关闭后不能重新请求 |

## 复现

```sh
bash scripts/build_core.sh
cd app
flutter analyze --no-pub
flutter test --no-pub --reporter expanded --plain-name parity-ter-17-providers test/parity_ter_17_providers_test.dart test/parity_ter_04_panel_test.dart
flutter test --no-pub --reporter expanded --concurrency=4 test/parity_ter_17_providers_test.dart test/parity_git_10_rebase_test.dart test/parity_ter_13_openlinks_test.dart test/parity_git_09_checkout_test.dart test/parity_ter_13_detectlinks_test.dart test/parity_ter_16_sticky_test.dart test/parity_ter_16_picker_test.dart test/parity_ter_16_history_test.dart test/parity_lng_14_remote_workbench_test.dart test/parity_ter_25_guide_test.dart test/parity_ter_15_decorations_test.dart test/parity_git_14_askpass_test.dart test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_context_collision_test.dart test/keybindings_document_boundary_test.dart test/keybindings_line_boundary_test.dart test/parity_cfg_08_composition_shortcuts_test.dart test/parity_cfg_08_keyboard_layout_test.dart test/parity_cfg_09_chord_sequences_test.dart test/parity_cfg_09_keybinding_precedence_test.dart test/parity_cfg_10_keybindings_reload_test.dart test/parity_cfg_11_keybinding_row_edits_test.dart test/parity_cfg_11_keybindings_search_test.dart test/parity_cfg_11_keybindings_table_test.dart test/parity_cfg_12_keybinding_troubleshooting_test.dart test/parity_cfg_12_system_wide_keybindings_test.dart test/parity_ter_15_marks_test.dart test/parity_ter_15_commands_test.dart test/parity_ter_14_powershell_test.dart test/parity_ter_14_bash_test.dart test/parity_ter_14_integration_test.dart test/parity_ter_10_find_test.dart test/parity_git_18_submodule_discovery_test.dart test/parity_ter_12_runtext_test.dart test/parity_ter_11_paste_test.dart test/parity_ter_03_paste_test.dart test/parity_ter_11_copy_test.dart test/parity_ter_11_selection_test.dart test/parity_ter_12_pointer_test.dart test/parity_git_12_worktree_test.dart test/parity_ter_12_keys_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart test/parity_ter_03_echo_test.dart test/parity_ter_03_ime_test.dart test/parity_ter_09_gpu_test.dart test/parity_ter_09_colors_test.dart test/parity_ter_09_font_test.dart test/parity_lng_19_calls_workbench_test.dart test/parity_lng_06_words_workbench_test.dart test/workbench_typography_test.dart test/parity_ter_06_window_test.dart test/parity_ter_06_pipe_test.dart test/auxiliary_window_transfer_test.dart test/auxiliary_window_test.dart test/auxiliary_tab_split_drop_test.dart test/auxiliary_shared_editors_test.dart test/auxiliary_scroll_hold_test.dart test/auxiliary_palette_focus_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_compact_mode_test.dart test/editor_tab_tear_out_test.dart
```

[mem-probe](parity-ter-17-providers-probe.json) 每 0.25 秒采样，39 个样本。13 项专项通过，包含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1582.9 MiB，尾部 40% 中位 1535.7 MiB。末次采样 6 进程 1501.5 MiB，结束时 final_processes 为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 的 204.7 / 189.9 MiB 口径不同，不能推断应用增量或长期稳定态。

## 本地门禁

13 项专项通过，114 个文件的扩展回归 1,094 通过、2 跳过。初次分析发现多行判断缺少大括号，修正后 `flutter analyze --no-pub` 零问题。Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`bash init.sh`（Rust 全工作区 519 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 全量 4,481 通过、14 跳过）及 Harness 100/100。Flutter 并发 4，Rust 线程 1。

Windows 用脚本控制提示符边界，尚未覆盖每种真实 Shell 的编辑重绘、内联预测、独立渲染浮窗实机交互和 Linux / macOS 设备。没有列表 UI 或视觉验收结论。#826、#868、#869 保持开放，#911 阶段复核另行执行。
