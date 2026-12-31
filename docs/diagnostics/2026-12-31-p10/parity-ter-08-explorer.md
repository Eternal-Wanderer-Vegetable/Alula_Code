# TER-08 · 从资源管理器启动终端（#844）

2026-12-31，Windows 10.0.26300 x64。基于 [#931](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/931) 的 `927ab140`，沿用 ABI 132。

## 固定版与接入

| Code-OSS 4bda7217 | Alula 行为 |
| --- | --- |
| [Explorer 选择](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/views/explorerView.ts#L96-L139)和[集成终端动作](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/externalTerminal/browser/externalTerminal.contribution.ts#L34-L83) | #96 的[路径操作](../../../app/lib/workbench/workbench_page.dart)保留宿主 openIntegratedTerminal 回调。没有注入回调时，[内置宿主](../../../app/lib/workbench/workbench_terminal_explorer.dart)按选择快照顺序处理本地资源。每个路径异步核对类型，超时 3 秒，失效项显示通知。复用 [FS-08 的目录规则](../../../app/lib/workbench/path_actions.dart)，文件取父目录，目录用自身。固定版 integrated 分支遇到第一个已打开的 cwd 就 return，因此 A、A、B 只创建第一个 A。去重只在本批生效。 |
| [活动项判定](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/externalTerminal/browser/externalTerminal.contribution.ts#L72-L80) | [面板](../../../app/lib/terminal/terminal_panel.dart)按启动顺序分配实例。单项或 cwd 与右键目标或其父目录一致时激活，后续不匹配项不抢焦点。没有活动项时首项成为活动项。 |
| [受限模式](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts#L1993-L2018) | [配置选择](../../../app/lib/workbench/workbench_terminal_profiles.dart)等待首次信任读取，探测前和交互后核对当前根、工作区信任和有效的 terminal.integrated.allowInUntrustedWorkspace。拒绝时提示使用“管理工作区信任”，不自动授予权限。未实现上游内联授信对话框。 |
| [创建时传 cwd](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/externalTerminal/browser/externalTerminal.contribution.ts#L73-L79) | [工作台](../../../app/lib/workbench/workbench_terminal_panel.dart)按所选目录确定配置根，[环境解析](../../../app/lib/terminal/terminal_environment.dart)按绝对路径字面值覆盖 profile.cwd 和 terminal.integrated.cwd，不解释目录中的变量。失败重试或重新启动时保留所选路径，若该根已被移除则拒绝。 |

## 复现

```powershell
bash scripts/build_core.sh
Push-Location app
flutter.bat test --plain-name parity-ter-08-explorer --no-pub --reporter expanded test/parity_ter_04_panel_test.dart
flutter.bat test --no-pub --reporter expanded --concurrency=5 test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart
Pop-Location
```

[新增 5 项](../../../app/test/parity_ter_08_explorer.dart)复用[固定版 FS-08 夹具](../../../tools/vscode-parity/fixtures/fs-08/path-actions.json)，从“路径操作…”点击“在集成终端中打开”。[PowerShell 脚本](../../../app/test/parity_ter_04_panel_test.dart)收到 pwd 时将完整 CurrentDirectory 以 UTF-8 Base64 输出到真实 ConPTY，去掉屏幕换行后比对完整编码。配置中的 cwd 故意指向不存在的 wrong。专项 5 项、面板文件 22 项、组合回归 292 项通过，含原 FS-08、Git 回调和工作区信任。

| 用例 | 操作和预期 | 实测 |
| --- | --- | --- |
| parity-ter-08-explorer-normal | 临时信任存储授予两个同名根权限。Ctrl 依次选择左右两个 notes with space 🐙.txt，右键第一项启动 | 创建顺序为 left root/same、right root/same，两次 cwd 均完整命中，第一项保持活动。切换到第二项重启仍回报右根，实例数仍为 2 |
| parity-ter-08-explorer-boundary | 依次选择左根 another.txt、左根同名文件、右根同名文件，右键左根同名文件 | 只创建一个左根会话，未越过重复项创建右根进程 |
| parity-ter-08-explorer-failure | 打开目录，关闭后再开菜单，在执行前删除目录。另在未授信目录写入允许不受信任工作区启动的项目设置 | 已移除项明确提示资源变化，未创建进程。项目不能自行授权，受限提示可见，实例数为 0 |
| parity-ter-08-explorer-platform | 选择名为 `目录 🐙 ${workspaceFolder}` 的目录。另以用户设置显式允许受限目录启动 | PowerShell 回报完整字面路径，变量没有展开。用户设置生效时打开选中文件的父目录 |

面板上限 16 项，保留各实例的 Explorer 路径与一个失败重试目标。关闭或覆盖时释放。每个窗口同一时间只处理一批，串行启动，不增加轮询。GitNexus 对工作台、启动上下文及面板报 CRITICAL，resolve 报 HIGH，已核对配置、重启与关闭路径。[mem-probe](parity-ter-08-explorer-probe.json) 每 0.25 秒采样，共 175 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1986.9、尾部 40% 中位 1765.1 MiB，结束时列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 测量对象不同，不能推断应用增量。

未验证原生像素对拍、远程资源、编辑器内终端、Linux/macOS 与 Unix PTY #826。内置终端 Git 环境租约与实际认证属于 #893。本票保留既有宿主注入接口，未对真实账户发起请求。阶段复核留给 #911。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 473 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4189 通过、14 跳过）和 Harness 100/100。
