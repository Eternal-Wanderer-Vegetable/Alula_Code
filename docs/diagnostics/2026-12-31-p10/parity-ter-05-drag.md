# TER-05 · 终端标签拖放、排序和合组（#851）

2026-12-31，Windows 10.0.26300 x64，Flutter 3.50.3，1420×960、DPR 1。直接前置 [#849](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/849) 已通过 #938 交付。基于 [#942](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/942) 的 `e3180638`，保留 #850 的固定网格和 ABI 133。

## 固定版对照

| Code-OSS 4bda7217 | 实现与边界 |
| --- | --- |
| [多选拖动来源](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/base/browser/ui/list/listWidget.ts#L1353-L1357)、[标签反馈及目标悬停](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalTabsList.ts#L568-L635) | [列表](../../../app/lib/terminal/terminal_tabs.dart)从按下的行取源，已选行按列表顺序携带所有选中实例，其他行只携带本身。[拖放层](../../../app/lib/terminal/terminal_drag.dart)显示标题或数量、整行命中框。稳定悬停 500 ms 后预览目标组。固定版会激活目标，本实现先预览，成功释放后才切换活动项，取消可恢复原焦点。 |
| [列表内落下](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalTabsList.ts#L632-L707)、[空白区域](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalTabbedView.ts#L477-L548)、[组间与组内移动](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalGroupService.ts#L338-L418)、[实例重排](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalGroup.ts#L417-L437) | 同组标签移动所选实例，跨组标签移动来源所在的完整组，组去重且保序。首源在目标前时插在目标后，反向时插在目标前。空白区将组移到末尾。标签行落下仅选原序首源，用实例身份定位。空白区域按固定版列表外空白区保留多选。目标是来源、目标退出或目标组属于多个来源组之一时拒绝行落下。 |
| [窗格半区](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts#L2616-L2696)、[方向](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts#L2722-L2740)、[合组](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalService.ts#L879-L908)、[移出](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalGroupService.ts#L420-L428) | [分屏](../../../app/lib/terminal/terminal_splits.dart)接收实际命中。上下位置按左、右半区，侧方按上、下半区，中心归后半。只移动所选实例，支持同组调整和跨组插入。拖动时额外显示“拆出到新组”，将所选合为末尾新组。批量放入时保持原序并聚焦首源。移走最后一个会话同时移除空组，保留其余组与会话。 |
| [资源身份](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalUri.ts#L16-L35)、[移除邻项](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalGroup.ts#L370-L415) | [模型](../../../app/lib/terminal/terminal_panel.dart)持有原对象、控制器、焦点节点与 PID，移动不调用启动或释放。VT 历史滚动仍由原会话持有。[固定网格](../../../app/lib/terminal/terminal_dimensions.dart)按实例保留两个轴的 PageStorage 位置，切换固定值重置，实例回收时释放。拖放限同一窗口，不传递 OS 进程句柄。 |

拖动只持有本窗口至多 16 个会话的有序快照、一份选择、单个悬停计时器和监听器。指针移动更新提示，预览组或面板状态变化才重建内容。Esc、原指针取消、离开后松开、会话集合变动、目标退出或组件销毁均清理。提交前以实际抬起位置重新命中同一实例及半区。GitNexus 标记面板、模型和实例 CRITICAL，组查找、分离、分配、焦点选中和尺寸变更等 HIGH。未解析的 Flutter 回调和新文件通过调用处及注册点复查。

## Windows 复现

```powershell
bash scripts/build_core.sh
Push-Location app
flutter.bat test --no-pub --plain-name parity-ter-05-drag --reporter expanded test/parity_ter_04_panel_test.dart
flutter.bat test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart
Pop-Location
```

[工作台与 PowerShell 夹具](../../../app/test/parity_ter_04_panel_test.dart)、[鼠标回归](../../../app/test/parity_ter_05_drag.dart)。使用 Flutter 注入的鼠标事件和真实 Windows ConPTY。专项 7 项、扩展组合 507 项通过。

| parity-ter-05-drag 用例 | 操作与预期 | 实测 |
| --- | --- | --- |
| 正常 row、hover | 48×8 两终端写超长行，各向上滚动 4、9 行。双向拖动，跨 C 行再拖到尾部。Ctrl 多选 A 和 C，悬停另一组后拖入左半，拆出再跨组排序 | 组内 A/B → B/A → A/B → B/A，跨组 C/B/A 后回到 B/A/C。PID 顺序匹配，两个视口精确恢复，独立回显。400 ms 时仍在原组，550 ms 时可见目标，合组 A/C/目标，拆出后 A/C 独立成组，B 和 A/C 共同移动后只保留 B 活动并聚焦 |
| 边界 right、boundary | 底部面板右半和侧方上、下半；最后移动在有效行，抬起实际在面板外 | 三窗格 B/C/A → A/B/C → B/C/A，仍为一组。外部抬起未重排、未改活动项 |
| 失败 escape、exit | 预览后 Esc、悬停早期 Esc、指针取消、移出后松开。目标或源在有提示时先退出 | 恢复原组及焦点，650 ms 后无残留提示。退出 PID 查无进程，新占位行未误收，剩余会话仍可输入，最终退出 |
| 平台 platform | 260×9 固定网格横向偏移 150 像素，拆出单项，再移动整组 | 拆出后两组，原会话持续活动，重挂和重排后偏移均为 150 |

首次测试只等巨大行的末段文本，换行分帧时在拖动前记录的预期视口 46、实际 47。现等待末段位于倒数第二行且末行为空，再计算精确偏移。另一个新测试复现最后移动在目标内、实际抬起在目标外时仍误排。改为匹配原指针的抬起事件提交，手势结束只负责清理。

[mem-probe](parity-ter-05-drag-probe.json) 每 0.25 秒采样，共 428 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1871.4、尾部 40% 中位 1652.7 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。 面板文件 67 项全部通过。最后一个定时样本仍包含 6 个进程，读数 1580.1 MiB。进程结束后的 final_processes 为空，两次读取时点不同。

未验证 Linux、macOS 原生行为、物理鼠标和固定版逐像素或辅助技术对拍。跨窗口持久会话、外部文件拖入不在本票范围。阶段复核留给 #911。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 477 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4235 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。
