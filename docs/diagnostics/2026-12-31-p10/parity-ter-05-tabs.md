# TER-05 · 终端标签列表和多选操作（#848）

2026-12-31，Windows 10.0.26300 x64。基于 [#935](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/935) 的 `1be31cf0`，前置 #841、#842 已关闭。沿用 ABI 132。当前每个面板会话独占一组，行顺序与组顺序一致。创建拆分和同组布局属于 #849，拖放属于 #851。

## 固定版与接入

| Code-OSS 4bda7217 | Alula 行为 |
| --- | --- |
| [设置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalConfiguration.ts#L62-L137)及[布局](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalTabbedView.ts#L168-L311) | [面板](../../../app/lib/terminal/terminal_panel.dart) 读取 P07 的 `terminal.integrated.tabs.*`。enabled=false 使用下拉。hideCondition 默认 singleTerminal，never 单项可见，当前 singleGroup 与 singleTerminal 一致。默认右侧，可选左侧。showActiveTerminal 控制标题文字，showActions 控制标题终止按钮。保留图标切换入口。 |
| [标签内容和行操作](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalTabsList.ts#L349-L497) | [列表](../../../app/lib/terminal/terminal_tabs.dart) 默认水平面板 120、竖直面板 46 逻辑像素。拖动分隔条调整宽度，小于 63 吸附 46，否则至少 80，最多 500，优先为终端本体保留 120。超过 105 显示行终止按钮。宽态显示图标、标题、说明、状态，窄态优先显示退出或环境警告。悬停与辅助标签包含会话详情。 |
| [列表选择与激活](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalTabsList.ts#L93-L217)、[聚焦标签](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L516-L526) | [快捷键](../../../app/lib/workbench/keybindings.dart) 将 CtrlCmd+Shift+反斜杠绑定至 `workbench.action.terminal.focusTabs`，条件 terminalTabsFocus 或 terminalFocus。支持方向键、Home/End、翻页、CtrlCmd 切换、Shift 范围、全选和 Enter 进入终端。默认单击切换并保留列表焦点，双击转入终端，focusMode=singleClick 时单击转入。F2 调用[重命名](../../../app/lib/workbench/workbench_terminal_identity.dart)，macOS 用 Enter。 |
| [批量终止](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L1321-L1344)、[目标解析](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L1474-L1506)和[逐项确认](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalService.ts#L430-L444) | 列表焦点下 Delete（macOS 另有 Cmd+Backspace）调用 `workbench.action.terminal.killActiveTab`。[工作台](../../../app/lib/workbench/workbench_terminal_panel.dart) 在提示前捕获对象集合，串行复用 #841，忙碌项可分别拒绝。行按钮及右键针对选区或该行，中键只关该行。关闭时保留剩余已选会话，否则激活相邻项，回收后恢复可见焦点。 |

## 复现

```powershell
bash scripts/build_core.sh
Push-Location app
flutter.bat test --no-pub --plain-name parity-ter-05-tabs --reporter expanded test/parity_ter_04_panel_test.dart
flutter.bat test --no-pub --reporter expanded --concurrency=4 test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart
Pop-Location
```

[专项 7 项](../../../app/test/parity_ter_05_tabs.dart)在[工作台夹具](../../../app/test/parity_ter_04_panel_test.dart)中操作实际 PowerShell、ConPTY 和 Windows Job，组合回归 314 项通过。初始 1420×960，DPR 1。

| 用例 | 操作和预期 | 实测 |
| --- | --- | --- |
| parity-ter-05-tabs-normal | 创建同名 Alpha。单个隐藏，两个按顺序显示，选第一行后 End、Enter，再键入 b | 仅第二个收到 b。聚焦标签后 Home、下、上、Enter 回到第一项，点第二项删除后第一项仍活动，列表隐藏 |
| parity-ter-05-tabs-boundary | 同名三项，点 A、Shift+C 行、Ctrl+B 行再按 Delete。另让未选中的前一行自行退出 | 仅 A、C 关闭，B 保持可输入。后台退出后忙碌和空闲两项仍保持原选区，活动项不变 |
| parity-ter-05-tabs-failure | 同选忙碌和空闲进程。拒绝前者。另一轮弹窗期间第二目标已退出，确认第一目标 | 拒绝后子进程仍在，空闲项关闭。第二轮原第三行存活并成功回显 live，未按旧下标误删 |
| parity-ter-05-tabs-platform | 左侧强制单项显示，切右侧面板后退出码 17。另试禁用、单击聚焦、物理快捷键与宽度边界 | 左侧布局位置正确，窄态有退出图标及等待信息。禁用后仅保留下拉。Ctrl+Shift+反斜杠进入列表。行高 22，宽 120，输入 62、63、700 分别得到 46、80、500 |

面板按窗口持有一个列表焦点节点和两个方向的宽度值。选区、锚点与光标使用稳定 ID，数量受面板 16 项上限约束，退出同步移除，关闭工作区清空。仅批量动作执行期间保留目标快照，列表卸载释放滚动控制器。GitNexus 对面板和快捷键表报 CRITICAL，对单选更新和移除报 HIGH，已覆盖异步退出、隐藏和焦点恢复。

[mem-probe](parity-ter-05-tabs-probe.json) 每 0.25 秒采样，共 199 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1741.5、尾部 40% 中位 1622.9 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。

未验证固定版原生像素、辅助技术实机、Linux/macOS。当前方向宽度只在本窗口工作区生命周期内保留，未持久化到 profile。分隔条双击在默认宽度和折叠间切换，未按文本自动量宽。列表隐藏未延迟至鼠标移出。阶段复核留给 #911。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 473 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4211 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4，内存采样下的面板 44 项通过。
