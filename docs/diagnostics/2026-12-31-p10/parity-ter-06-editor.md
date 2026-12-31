# TER-06 · 在编辑器组与面板之间移动终端（#852）

2026-12-31，Windows 10.0.26300 x64，Flutter 3.50.3，1420×960、DPR 1。直接前置 [#849](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/849) 已通过 #938 交付。基于 [#943](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/943) 的 `38b50477`。保留 ABI 133。

## 固定版对照

| Code-OSS 4bda7217 | Alula 行为与入口 |
| --- | --- |
| [命令和位置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L315-L403)、[默认位置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalConfiguration.ts#L117-L126)、[菜单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalMenus.ts#L702-L761) | [终端编辑器](../../../app/lib/workbench/workbench_terminal_editor.dart)注册 `workbench.action.createTerminalEditor`、后缀 `SameGroup` 和 `Side`。常规打开走 P05 隐式分组，指定组可直接打开，侧开创建独立进程。标签右键、组菜单、编辑器加号和 Alt 侧开。[启动](../../../app/lib/workbench/workbench_terminal_profiles.dart)读取 `terminal.integrated.defaultLocation`，接受配置名与显式 `view`、`editor`。 |
| [终端输入](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalEditorInput.ts#L27-L78)、[单资源注册](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalMainContribution.ts#L78-L127)、[恢复条件](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalEditorSerializer.ts#L18-L56) | [工作台](../../../app/lib/workbench/workbench_page.dart)用独立负编号的只读输入，每个实例至多一个终端标签。支持标题、图标、颜色、提示、打开的编辑器和最近使用列表。输入没有文档路径，脏状态恒为假，不写入文件历史。当前没有持久终端进程 ID，重启不恢复会话。 |
| [面板转编辑器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalService.ts#L1211-L1277)、[编辑器分组](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalEditorService.ts#L140-L235)、[终端拖放](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminal.contribution.ts#L83-L103) | `workbench.action.terminal.moveToEditor`、`moveToEditorActiveTab`、`moveToTerminalPanel`、[终端标签](../../../app/lib/terminal/terminal_tabs.dart)、[拖放层](../../../app/lib/terminal/terminal_drag.dart)和 P05 组移动共用实例。只认同窗模型和原指针的有效抬起，跨组时删除已空的源组，拖回面板可按窗格半区插入。取消或来源失效清除临时提示。 |
| [编辑器视口与焦点](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalEditor.ts#L76-L114)、[挂载](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalEditor.ts#L163-L176) | [同一视口](../../../app/lib/terminal/terminal_splits.dart)随宿主重新测量和调整 ConPTY 行列。面板与编辑器共享焦点节点、屏幕、终端标识、滚动状态及固定尺寸。[切换列表](../../../app/lib/workbench/workbench_terminal_entry.dart)按所在位置分组。 |
| [关闭确认](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalEditorInput.ts#L96-L192)、[快捷键](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L1308-L1319)、[退出设置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalConfiguration.ts#L401-L423) | [按键](../../../app/lib/workbench/keybindings.dart)在 `terminalFocus && terminalEditorFocus` 时将 Windows Ctrl+W、Ctrl+F4 交给 `workbench.action.terminal.killEditor`。[关闭策略](../../../app/lib/workbench/workbench_terminal_panel.dart)按 `confirmOnKill` 区分宿主，默认仅编辑器有子进程时确认。移动不走关闭路径。普通退出移除输入，`waitOnExit` 保留最后一帧。批量关闭先确认终端，再由文件原有流程保护草稿；窗口退出检查两处会话。 |

[TerminalPanelModel](../../../app/lib/terminal/terminal_panel.dart) 仍按工作台窗口持有全部进程。面板与编辑器共享 16 个会话的上限，移动只重新归属，空闲时无新增轮询。环境刷新或重启以原终端编号重绑定。关闭会话或工作区时由原所有者释放，拖动期间只挂一层跨区域提示和临时监听器。

## 夹具与复现

在仓库根目录执行以下命令。专项需真实 Windows ConPTY、Windows PowerShell 和 cmd.exe。

```powershell
bash scripts/build_core.sh
Push-Location app
flutter.bat test --no-pub --plain-name parity-ter-06-editor --reporter expanded test/parity_ter_04_panel_test.dart
flutter.bat test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart
Pop-Location
```

[工作台夹具与脚本](../../../app/test/parity_ter_04_panel_test.dart)为 Alpha、Beta 启动独立交互 PowerShell，回显分别为 ONE、TWO，使用 `tasklist` 对照 PID 和退出结果。[专项测试](../../../app/test/parity_ter_06_editor.dart)用真实 ConPTY 及 Flutter 注入的键盘和鼠标事件。10 项通过，扩展组合 677 项通过、2 项跳过。

| parity-ter-06-editor 用例 | 操作和预期 | Windows 实测 |
| --- | --- | --- |
| 正常 create | 当前组开两个终端，点击第一个输入 a。侧开第三个，移回左组，分别关闭 | 三个 PID 独立，只有首个回显 ONE=a，侧开、移回后视口计算的行列均与 ConPTY 的 SIZE 相等，关闭只回收目标 |
| 正常 last、extract | 重命名最后一个面板终端，输入 panel，移入编辑器、输入 x，再从右键菜单返回。拆分面板仅移入右侧，再按命令返回 | 同一实例和 PID，标题 Keep Me、原输出和 ONE=x 保留，前后行列相符。拆分的左侧进程仍能输入，右侧返回后聚焦并独立回显 |
| 边界 drag | 拖入时 Esc，重新拖入，侧开另一进程，跨编辑器组拖放，再拖回指定窗格 | 取消后没有悬浮层和新标签。成功转移后活动组、焦点和行列正确，另一终端重新可见，原 PID 仍回显 ONE=d |
| 失败与取消 busy、closing | PowerShell 拉起 cmd 子进程后取消关页，再确认。文件输入含 Emoji 和 CRLF 的草稿，批量关页时取消，再单独关终端和取消文件关闭 | 首次取消仍有子进程并可聚焦，确认后终端退出。批量取消保留 PID 和脏文档，单关终端未误弹文件提示，原 Rust 文档和逐字符草稿不变，磁盘仍为 saved |
| 边界 exit、defaultLocation | 正常退出码 0，Beta 退出码 17 带等待消息。默认位置 editor，指定 Beta 为 view | 正常退出自动关页；异常退出保留最后一帧、拒绝写入，修饰键不关闭，空格移除。默认与显式位置分别生效 |
| 平台 Ctrl+W、panel tools | 焦点在编辑器时注入 Ctrl+W 和 Ctrl+F4，检查执行命令。保持编辑器运行，从面板按钮依次重启、拆分及终止面板进程 | 两个键都只派发 killEditor，面板原 PID 可继续输入。工具栏只替换面板 PID，拆分后两窗格同组，终止面板后编辑器原 PID 仍回显 ONE=safe |

首次运行发现旧组仍持焦时重复激活会抢回侧开焦点，跨宿主移动还可能沿用旧上下文。现在按获得焦点的事件激活所属组，并在切换输入时同步上下文。另两次失败分别来自测试环境的按键平台回退不一致和面板按钮误用编辑器目标。终端关闭复用固定版本同平台关页键位，面板操作直接捕获面板实例。由点击启动的进程在测试中交替推进 Flutter 帧和真实异步 I/O，避免夹具阻塞视口更新。

[mem-probe](parity-ter-06-editor-probe.json) 每 0.25 秒采样，共 787 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 2309.0、尾部 40% 中位 1673.4 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。 本次完整面板文件 77 项通过。最后一个定时样本仍有 5 个进程、1295.6 MiB，程序退出后独立读取的 final_processes 为空。

未验证 Linux / macOS 的 PTY 及原生按键、真实设备拖放、固定版逐像素和辅助技术对拍。当前只处理同一工作台的分组与面板。浮窗留给 #853，阶段复核留给 #911。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 477 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4245 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。GitNexus 对 20 个文件识别出 6 条受影响流程，风险为高，集中在跨宿主命中、拖放清理、视口和环境刷新。
