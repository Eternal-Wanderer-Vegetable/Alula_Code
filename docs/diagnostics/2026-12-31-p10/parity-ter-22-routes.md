# TER-22 · 资源管理器和 SCM 的终端分派（#847）

2026-12-31，Windows 10.0.26300 x64，基于 [#934](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/934) 的 `c9ef390e`。前置 #844、#846 已关闭。沿用 ABI 132。

## 固定版入口与接入

| Code-OSS 4bda7217 | Alula |
| --- | --- |
| [窗口级设置及默认值](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/externalTerminal/electron-browser/externalTerminal.contribution.ts#L121-L148) | [TerminalRoute](../../../app/lib/terminal/terminal_routes.dart) 分别读取 `terminal.explorerKind` 和 `terminal.sourceControlRepositoriesKind`。默认 integrated，external 只列外部，both 列两者。[工作台](../../../app/lib/workbench/workbench_page.dart) 在显示时计算菜单，在执行前复查作用域，设置仅影响菜单可见性。 |
| [Explorer 导航组](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/externalTerminal/browser/externalTerminal.contribution.ts#L105-L163) | 沿用 Alula 的“路径操作…”子菜单。按 30、31 顺序显示 `openInIntegratedTerminal`、`openInTerminal`。Windows 程序名为 wt 或 wt.exe 时外部项显示“在 Windows 终端中打开”。[四个上下文命令](../../../app/lib/workbench/workbench_terminal_entry.dart) 不加入命令面板，无默认键位。 |
| [选择、去重及激活](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/externalTerminal/browser/externalTerminal.contribution.ts#L31-L94) | [目标分派](../../../app/lib/workbench/workbench_terminal_explorer.dart) 取打开菜单时的选区。目录取自身、文件取父目录，跳过无效项。内置遇重复目录结束批次，按右键目标选择并聚焦。外部按目录首次出现顺序逐个调用 [#846](../../../app/lib/workbench/workbench_external_terminal.dart)，保留内置面板状态。 |
| [SCM 命令与菜单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scm.contribution.ts#L538-L619)、[多选传参](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmRepositoriesViewPane.ts#L681-L700) | [仓库视图](../../../app/lib/git/git_repositories_view.dart) 在菜单末组按固定版英文标题排序，先 `scm.openInTerminal`，后 `scm.openInIntegratedTerminal`。行菜单传当前目标仓库，命令校验根仍在已打开的集合中，再转交相应资源命令。显式多参数时外部取首个，内置要求仓库列表有焦点且聚焦仓库在入参中。无效或关闭的目标不回退到活动仓库。 |
| [内置启动](../../../app/lib/workbench/workbench_terminal_profiles.dart)及[会话](../../../app/lib/workbench/workbench_terminal_panel.dart) | 继续使用 #844 的工作区信任、目录与配置重查。将目标有效性检查传至启动和异步结果接收。跨工作区的独立仓库不自动获得工作区信任。 |

## 复现和结果

```powershell
bash scripts/build_core.sh
Push-Location app
flutter.bat test --no-pub --plain-name parity-ter-22-routes --reporter expanded test/parity_ter_04_panel_test.dart
flutter.bat test --no-pub --reporter expanded --concurrency=3 test/parity_git_01_repos_test.dart test/parity_git_02_badge_test.dart test/parity_git_09_manage_ui_test.dart test/parity_git_13_remote_ui_test.dart test/parity_git_18_submodule_ui_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart
Pop-Location
```

[Explorer 3 项](../../../app/test/parity_ter_22_routes.dart)复用[双根夹具](../../../app/test/parity_ter_08_explorer.dart)。[SCM 1 项](../../../app/test/parity_ter_22_scm_routes.dart)使用两个真实 git init 的同名仓库。专项 4 项与组合回归 324 项通过。

| 用例 | 操作和预期 | 实测 |
| --- | --- | --- |
| parity-ter-22-routes-normal | 两种设置独立切换。Explorer 多选 A、A、B 文件，菜单应内置在前，外部按首次出现顺序处理 | 外部计划仅 A、B。将两个实际计划交给 #846 隐藏窗口并附加固定的自退出 cwd 探针，两个 cmd.exe 打印的完整路径都匹配，面板未出现。#844 的内置重复项用例仍只打开 A |
| parity-ter-22-routes-boundary | SCM 两仓库可见，both 先外后内，切 external 再删除配置。Explorer 始终设 external | 两次外部分别只收到右根、左根。重置后只显示内置，真实 PowerShell 回报左根完整路径，焦点在终端。无列表焦点的多参内置命令未新增会话，多参外部只分派首项 |
| parity-ter-22-routes-failure | 菜单打开后删除目标，模拟宿主抛错，传入相对路径、NUL 和非文件 URI，关闭右仓库再调用两个 SCM 命令 | 失效目标和关闭仓库均未启动。宿主错误有提示且未带回原始程序名，未切换到另一宿主 |
| parity-ter-22-routes-platform | Windows 配置 wt.exe、外部单项。打开含字面变量的目录，再重置并对另一根的文件使用默认命令 | 专用菜单标题与目录匹配。重置只显示内置，真实 ConPTY 回报右根且获得焦点 |

每次菜单最多两个终端项。临时目标列表和去重集合由一次操作持有，受当前选区限制，每窗口只处理一批，串行启动，不新增轮询。GitNexus 对工作台和仓库视图报 CRITICAL，已复测路径回调、仓库操作、设置和信任。

[mem-probe](parity-ter-22-routes-probe.json) 每 0.25 秒采样，共 181 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1705.9、尾部 40% 中位 1596.6 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。

未验证远程资源、Linux/macOS 实机、真实 wt 窗口、平台菜单像素与本地化排序。SCM 外部断言覆盖到宿主计划，Windows 实际外部进程由 Explorer 用例验证。固定版对多个 provider 的内置分支检查活动 WorkbenchList，实际树控件可能不满足。本次核对源码及 Alula 本地聚焦行为，未做固定版原生多选对拍。阶段复核留给 #911。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 473 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4204 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。内存采样下的面板 37 项全部通过。
