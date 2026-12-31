# TER-08 · 运行中终端的环境变更（#845）

2026-12-31，Windows 10.0.26300 x64，基于 [#932](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/932) 的 `c75e8e78`。沿用 ABI 132。

## 固定版与实现

| Code-OSS 4bda7217 | Alula 对应行为 |
| --- | --- |
| [创建会话时的集合](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalProcessManager.ts#L497-L517)及[后续差异](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalProcessManager.ts#L760-L775) | [启动解析](../../../app/lib/terminal/terminal_environment.dart)在普通启动时取 P07 环境配置及 profile 的合并结果，再应用[贡献集合](../../../app/lib/terminal/terminal_changes.dart)。支持全局和指定根的替换、前置、追加、删除，提交空集合撤销来源。strictEnv 隔离路径不参与。会话按来源、作用域、变量和同一变量的出现顺序比较启动时和当前的摘要，回到原状态时清除提示。 |
| [自动重启条件](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts#L2369-L2415) | [工作台](../../../app/lib/workbench/workbench_terminal_changes.dart)合并 300 ms 内的变更，按启动资源重新解析。只有本地普通会话满足 `terminal.integrated.environmentChangesRelaunch`、信任、根与命令不变、[未写入](../../../app/lib/terminal/terminal_view_controller.dart)、无额外子进程等条件才自动替换。[面板](../../../app/lib/terminal/terminal_panel.dart)启动候选进程前后复查，沿用 UI 编号、尺寸、外观和选中项，旧版本或启动失败时保留旧会话。候选占一个额外的原生名额，满额时保留手动入口。 |
| [生效、需重启状态](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/environmentVariableInfo.ts#L17-L95)与[显示贡献](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/environmentChanges/browser/terminal.environmentChanges.contribution.ts#L23-L100) | 面板信息或警告按钮、终端菜单、命令 `workbench.action.terminal.showEnvironmentContributions` 展示各层条数和新增、修改、撤销数。这里使用脱敏对话框，未复刻上游的明文文档。[重新启动](../../../app/lib/workbench/workbench_terminal_panel.dart)需确认会结束进程，默认保留会话。配置版本变化或切换活动实例时作废旧确认。 |

## 复现和结果

```powershell
bash scripts/build_core.sh
Push-Location app
flutter.bat test --plain-name parity-ter-08-changes --no-pub --reporter expanded test/parity_ter_04_panel_test.dart
flutter.bat test --no-pub --reporter expanded --concurrency=5 test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart
Pop-Location
```

[5 个用例](../../../app/test/parity_ter_08_changes.dart)随[面板夹具](../../../app/test/parity_ter_04_panel_test.dart)运行。Windows PowerShell 启动和收到 env 时分别回报 ALULA_CHANGE_TEST。测试使用临时配置和合成值，观测真实 ConPTY 屏幕与进程。面板 27 项、组合 297 项通过。

| 用例 | 操作与预期 | 实测 |
| --- | --- | --- |
| parity-ter-08-changes-normal | 一个会话输入 keep，一个空闲。连续提交 first、second、final，另开终端，再撤销 | 空闲会话换 PID、编号不变，旧 PID 退出。它和新开的进程均回报 final，输入过的会话仍为空且保留焦点目标。撤销后原会话提示消失，已输入的新会话显示撤销 1 项，空闲进程恢复空值 |
| parity-ter-08-changes-boundary | 同一来源在全局追加和指定根前置，插入无关删除项，移除根并提交超限集合 | 同名变量两项独立计数。插入仅新增 1，另一根只取全局。超过 256 项或 96 Ki 个 UTF-16 码元时拒绝整批，通知次数和旧快照稳定 |
| parity-ter-08-changes-failure | 启动子任务，收到环境警告后点重新启动并选择保留当前会话。另在变更等待期间移除根 | 原实例和子进程仍运行，焦点回到终端，提示无明文。移除根后原 PID 退出、快照为空、来源清零、旧句柄拒绝提交，无新会话 |
| parity-ter-08-changes-platform | 禁用自动更新，修改用户 `terminal.integrated.env.windows` 并刷新。点击信息按钮确认重启 | 旧进程保留，提示修改 1 项。新进程同编号，回报 latest，提示清除 |

## 生命周期与限制

每个窗口的面板持有当前工作区的来源集合，移除根时释放其贡献，关闭时清除来源、通知回调和随机 HMAC 密钥。会话上限 16，单份快照上限 1024 项，保留资源定位信息和带密钥摘要。当前有效的贡献值仅供构造启动环境，累计展开上限 1 Mi 个码元，最终环境沿用 96 Ki 个码元上限。无新增常驻轮询。GitNexus 对面板、工作台、贡献集合和启动计划报 CRITICAL，对配置调度、解析、输入和退出路径报 HIGH，已核对实际调用和进程回收。

[mem-probe](parity-ter-08-changes-probe.json) 每 0.25 秒采样，共 337 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1789.1、尾部 40% 中位 1537.9 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。

未验证扩展宿主、远程会话、原生视觉及辅助功能对拍、Linux/macOS 和 Unix PTY #826。扩展来源通过本地集合接口注入，用户环境配置经实际工作台刷新。子进程依据 #841 的 Windows Job 检查，不能识别 shell 内建命令的忙闲或区分前后台进程。阶段复核留给 #911。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 473 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4194 通过、14 跳过）和 Harness 100/100。首次并发 6 时 5 项 Git 测试失败，相关 5 个文件并发 2 单跑 16 项通过。改用临时目录的并发 4 包装器后，init.sh 按包装器位置推导 Dart SDK 路径，导致 3 项恢复测试找不到 dart.exe。仅在本次进程 PATH 补入 Flutter 自带的 cache/dart-sdk/bin，并发 4 完整复跑通过，未更改断言或超时。
