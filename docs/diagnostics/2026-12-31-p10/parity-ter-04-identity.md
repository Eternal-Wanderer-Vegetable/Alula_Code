# TER-04 · 终端标题与外观（#842）

2026-12-31，Windows 10.0.26300 x64。基于 [#929](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/929) 的 `38e2245e`，沿用 ABI 132。

## 固定版与行为

| Code-OSS 4bda7217 | Alula 实现 |
| --- | --- |
| [配置覆盖](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstanceService.ts#L69)、[进程和 OSC](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts#L2179-L2220)、[标题模板](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts#L2794-L2864) | [TerminalIdentity](../../../app/lib/terminal/terminal_identity.dart) 依次采用手动名称、overrideName 配置名、非空模板、启动进程、配置名与“终端”。Windows 去可执行文件扩展名。[启动](../../../app/lib/workbench/workbench_terminal_panel.dart)读取 terminal.integrated.tabs 下的 title（默认 `${process}`）、description、separator、defaultIcon 和 defaultColor。模板支持 process、sequence、cwd、cwdFolder、workspaceFolder、workspaceFolderName、shellType、separator，未提供的值为空，不输出空段分隔符。 |
| [操作](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L711-L786)与[参数](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L1018-L1047)、[图标选择](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalIconPicker.ts) | [命令](../../../app/lib/workbench/workbench_terminal_identity.dart)使用 workbench.action.terminal. 前缀。rename、changeIcon、changeColor 和各自 ActiveTab 别名操作打开选择器时的会话，活动项改变后丢弃回调。renameWithArg 接收非空 name。QuickInput 支持 Esc、清空名称、分别还原、已注册产品图标和八种主题终端色。alula.terminal.resetAppearance 一次恢复三项。 |
| [实例详情](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts) | [面板](../../../app/lib/terminal/terminal_panel.dart)按 ID 选中，外观菜单提供三种编辑和重置。切换时显示编号、标题、描述及图标，工具提示和语义标签包含配置、PID、进程、不同于标题的 OSC 与运行或退出状态。重新启动复制手动覆盖，关闭释放控制器上的监听。 |

每个面板最多 16 个实例。每项保留有限的显示字段，去掉控制字符及双向格式控制符，按字素边界截到含省略号的 256 个 UTF-16 单元。模板最长 1024 单元，分隔符取前 32 个字素。标题模型不保留环境变量表、命令行或启动计划。控制器通知时只在标题变化后触发面板更新。

## 复现

```powershell
bash scripts/build_core.sh
Push-Location app
flutter.bat test --plain-name parity-ter-04-identity --no-pub --reporter expanded test/parity_ter_04_panel_test.dart
flutter.bat test --no-pub --reporter expanded --concurrency=5 test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_thm_08_default_product_icons_test.dart test/parity_thm_08_product_icon_theme_picker_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart
Pop-Location
```

[面板夹具](../../../app/test/parity_ter_04_panel_test.dart)在临时目录创建两个 Beta 会话，模拟原生拖放通道。独立运行[新增用例](../../../app/test/parity_ter_04_identity.dart) 3 项通过，面板文件 12 项通过，组合回归 243 通过、1 跳过。

| 用例 | 操作与预期 | 实测 |
| --- | --- | --- |
| parity-ter-04-identity-normal | 对同名 PowerShell 分别设置 Console.Title，第二项手动命名后再次设置标题，按 Esc 取消编辑，再提交空名 | 两项显示 1: Same 与 2: Same。第二项保留 Fixed 👩🏾‍💻，清空后显示 Another，第一项仍为 Same |
| parity-ter-04-identity-boundary | 测 overrideName、空序列、含控制字符的名称、254 个 x 后接 ZWJ 字素，以及 940×800 窗口右侧面板的 300 个 🦊 | 配置覆盖显示 Shell，空序列回退 cmd，控制字符过滤后为 ABC。ZWJ 整体省略。实测面板宽度小于 320，长名至多 256 单元，内容有省略号且布局无异常 |
| parity-ter-04-identity-failure | 第二项 waitOnExit=true，退出 17 后比对提示和语义树，再关闭它 | 提示含第二个 PID，排除第一个 PID，运行中变为已退出 (17)。语义标签匹配第二项 PID，关闭后活动项和语义标签回到第一项 |
| parity-ter-04-identity-platform | Windows 绝对路径 OSC、真实 ConPTY 标题更新、产品图标主题覆盖及 Default High Contrast 下选色与重置 | 路径显示 build。主题夹具映射 terminal-cmd 到 U+EA87。面板选择 terminal-cmd 和红色得到 #cd0000，第一项颜色未变。重置恢复 terminal-powershell 及默认色 |

[mem-probe](parity-ter-04-identity-probe.json) 每 0.25 秒采样，共 80 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1663.6、尾部 40% 中位 1524.5 MiB，退出列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 的 204.7 / 189.9 MiB 测量对象不同，不能据此判断应用内存变化。GitNexus 对工作台、面板与标题模型报 CRITICAL，_release 报 HIGH，已核对会话归属与关闭路径。

进程、目录和模板采用启动快照，未验证前台子进程切换、动态 shell 集成目录、任务和进度占位符。未做同尺寸 Code-OSS 原生像素对拍、实体读屏、Linux/macOS 与 Unix PTY #826 验收。阶段复核留给 #911。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 473 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4179 通过、14 跳过）和 Harness 100/100。
