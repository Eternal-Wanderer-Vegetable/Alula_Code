# TER-05 · 终端拆分与组内布局（#849）

2026-12-31，Windows 10.0.26300 x64，Flutter 3.50.3，初始 1420×960、DPR 1。基于 [#937](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/937) 的 `e1ad141c`，直接前置 #848 已关闭。沿用 ABI 132、P05 面板、P07 设置和 #841 进程终止策略。

## 固定版对照

| Code-OSS 4bda7217 | 接入与边界 |
| --- | --- |
| [拆分与目录](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L92-L122)、[命令入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L1056-L1126)、[默认设置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalConfiguration.ts#L511-L521)、[目录探测回退](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts#L2422-L2429) | [面板命令](../../../app/lib/workbench/workbench_terminal_panel.dart)支持 `workbench.action.terminal.split`、`splitActiveTab`、`splitInActiveWorkspace`、标题与行按钮、右键。Windows Ctrl+Shift+5 区分终端和标签焦点，多选按会话引用逐一创建。initial 取启动目录。默认 inherited 在没有 shell 目录探测能力的 Windows 路径同 initial。workspaceRoot 使用单根、多根选择、无根时用户主目录。字面目录与资源作用域分别传递，经[配置选择](../../../app/lib/workbench/workbench_terminal_profiles.dart)重新解析。异步交互后复查父会话、工作区、信任和配置代次。 |
| [组内分隔](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalGroup.ts#L21-L161)、[方向与调整](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalGroup.ts#L585-L623) | [布局](../../../app/lib/terminal/terminal_splits.dart)按父项后插入，增删和双击分隔条均分。上下面板横排，左右面板竖排。WbSplit 限制最小 80 逻辑像素，空间不足时沿拆分轴滚动。四个 resizePane 命令沿轴调整后邻边界，末项用前邻，一步四格。垂直于轴时改工作台面板大小。每个可见窗格独立挂载 TerminalViewport，布局产生行列后送入对应 ConPTY。 |
| [组内焦点](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L405-L495)、[跨组焦点](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L528-L562)、[取消拆分](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalGroupService.ts#L420-L428) | [模型](../../../app/lib/terminal/terminal_panel.dart)每组保留活动项，单独保留每个输入节点。[快捷键](../../../app/lib/workbench/keybindings.dart) Alt+方向键绑定 focusPreviousPane / focusNextPane，Ctrl+PageUp / PageDown 绑定 focusPrevious / focusNext。unsplit 将当前实例移入末尾新组，进程不重启。面板[标签树](../../../app/lib/terminal/terminal_tabs.dart)和打开视图编号反映组内顺序。singleGroup 以组数判断。[选择器](../../../app/lib/workbench/quick_input.dart)在终端或打开视图入口提供回调时，于取消时解析当前焦点。 |
| [删除实例](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalGroup.ts#L378-L407)、[删除组](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalGroupService.ts#L214-L247)、[终止范围](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L1270-L1343) | 关闭活动窗格先选后邻，无后邻时选前邻。重新启动等待旧进程退出后原位替换，保留尺寸、节点和组内顺序，失败重试绑定原对象。整组终止只取本组快照，一次确认，取消不关闭任何目标。固定版没有找到独立的均分或终止整组命令，本实现额外暴露 equalizePanes、killGroup，保留已有 kill、killActiveTab、killAll 的各自范围。 |

## Windows 复现

```powershell
bash scripts/build_core.sh
Push-Location app
flutter.bat test --no-pub --plain-name parity-ter-05-split --reporter expanded test/parity_ter_04_panel_test.dart
flutter.bat test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart
Pop-Location
```

[工作台及 PowerShell 夹具](../../../app/test/parity_ter_04_panel_test.dart)、[分组测试](../../../app/test/parity_ter_05_split.dart)、[目录与按键测试](../../../app/test/parity_ter_05_split_cwd.dart)。专项 10 项和扩展组合回归 488 项通过。

| 用例前缀 | 操作与预期 | 实测 |
| --- | --- | --- |
| parity-ter-05-split-normal | 三窗格、父项后插入、单组隐藏、切换组与窗格、取消拆分 | 按键与标题按钮生成 A/C/B，打开视图编号为 1.1、1.2、1.3。不同进程只收到各自键入的 a、b、c。取消拆分后原 PID 仍存活，返回原组保留上次选择 |
| parity-ter-05-split-boundary | 测量相邻边界、最小宽高、双击均分、关闭中间项及非均分时重启 | 水平步长 36、垂直 72，未参与调整的窗格尺寸不变。拖动 2000 后最小 80，双击后三项差不超过 1。中间项关闭优先激活右邻，即使上次聚焦的是左邻。重启换 PID 并保留 ID、焦点和比例 |
| parity-ter-05-split-failure | 组内一项持有 cmd 子进程。取消与确认整组终止。目录不存在后重试。选根时取消或父会话退出 | 拒绝时既有 cmd 子进程仍存活，确认后组内两个 PID 均消失，另一组可继续输入。目录恢复后在原位重试。选择中断或原父项消失没有误建会话 |
| parity-ter-05-split-platform | 初始目录含中文、Emoji 和字面变量，比较三种 splitCwd。上下左右移动，比较真实进程窗口与 Flutter 布局。切换焦点与弹窗取消 | initial、inherited 的 CWD64 对应实际目录，workspaceRoot 可选择第二根。横竖三窗格测得的 [Console]::WindowWidth / WindowHeight 与各自 TerminalMetrics.fit 一致。点击遮罩或 Esc 恢复预览项，F6 转走焦点后文件内容不变 |

首次联调复现过重启丢焦点、关闭中间项按历史焦点回跳和快速选择器恢复到旧会话。现保留重启节点，释放后指定接收焦点的相邻项，弹窗取消时捕获预览项，原 #843 入口测试也通过。GitNexus 在编辑前对面板、共享快捷键、工作台及快速输入标记 CRITICAL，对组内变动、释放和焦点等标记 HIGH。新增组和节点受每窗口 16 个会话上限约束，关闭末项释放组，工作区关闭回收进程及节点。无新增常驻定时器。

[mem-probe](parity-ter-05-split-probe.json) 每 0.25 秒采样，共 341 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1764.6、尾部 40% 中位 1620.5 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。 本轮采样覆盖整个面板文件的 54 项测试，均通过。

未验证 Linux、macOS 原生行为，未进行固定版原生像素或辅助技术对拍。尚未接入 shell 实时目录检测。当前组布局仅随窗口存活，未覆盖跨重启恢复。拖放留给 #851，阶段复核留给 #911。

## 全量门禁回归

首轮 Flutter 4218 通过、14 跳过、3 失败。两项 [命令面板测试](../../../app/test/widget_test.dart#L674-L737) 在没有终端时搜索“拆分”，禁用的拆分终端项排在拆分编辑器前，回车未执行。现同时约束命令可见性，创建会话前隐藏拆分项，已有拆分时才显示取消拆分。保留原有编辑器断言并增加三种状态的终端命令可见性断言。

[视口滚轮测试](../../../app/test/parity_ter_09_viewport_test.dart)先前只等待文本。夹具将 ECHO=end 和最终换行分开发出，先滚动后观察可复现与失败日志相同的 viewport/base 14/18。换行会新增一行历史并保留阅读锚点。现在先确认视口跟随底部、完整回显在倒数第二行且最后一行空白，再发送滚动事件。保留精确 3 行和 10 行断言，保留分开发送的夹具。该文件 5 项连续三轮通过。上面的采样在命令可见性和测试同步修复前取得。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 473 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4221 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。
