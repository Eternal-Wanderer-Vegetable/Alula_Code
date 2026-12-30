# TER-07 · 默认终端选择与启动描述（#837）

2026-12-31，Windows 10.0.26300 x64，基于 [#924](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/924) 合并提交 `6cedf42f`，直接依赖 #836 已合并。

## 固定版本映射

| Code-OSS | 实现与范围 |
| --- | --- |
| [选择默认配置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L1376)与[选择器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalProfileQuickpick.ts#L36-L108) | [工作台](../../../app/lib/workbench/workbench_terminal_profiles.dart) 注册 `workbench.action.terminal.selectDefaultShell`，使用 [Quick Input](../../../app/lib/workbench/quick_input.dart) 的分组、键盘选择与 Esc 取消，按需读 P07 有效配置。分组内默认优先，其余按小写名称排序。 |
| [新建配置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalActions.ts#L1531-L1580) | [TerminalProfileMenu](../../../app/lib/terminal/terminal_profile_menu.dart) 的 dropdown 输出命令 `workbench.action.terminal.newWithProfile`、profileName、图标和颜色。命令接受名称及可选 view/editor 位置，也可临时选择。通过 [WorkbenchPage](../../../app/lib/workbench/workbench_page.dart) 的 onTerminalProfileLaunch 传递描述，未连接处理器时隐藏该新建命令的命令面板入口。 |
| [展示与警告](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalProfileQuickpick.ts#L237-L299) | 使用产品图标和[当前主题及颜色覆盖](../../../app/lib/workbench/workbench_color_customizations.dart)。缺路径、未知来源、坏参数、环境和目录报告字段名并排除该项，错误图标和颜色回退。风险路径列出实际文件，取消不写入、不启动。 |
| [用户设置写回](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalProfileQuickpick.ts#L56-L80) | 保存 `terminal.integrated.defaultProfile.<os>`。仅对自动发现项补写同平台 `profiles` 子键，不复制工作区环境或整个合并表。沿用 P07 的策略、共享档案目标、脏文档和磁盘冲突保护。单文件先在内存合成再原子写入，跨共享设置文件时先写配置再写默认名，两个文件之间没有事务保证。 |
| [配置解析](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalProfileResolverService.ts#L117-L150) | Windows 的原始字符串保留原样，数组保留每一项并提供 Windows 引号和反斜杠转义。环境 null 删除标记、cwd 和来源保留至下一层。设置元数据中捕获的 Windows 名称枚举仍用于补全，[JSONC 诊断](../../../app/lib/workbench/settings_json_schema.dart)和原生 schema 校验类型，实际可用性在探测时判定。 |

## 操作、夹具与结果

[固定输入和启动描述断言](../../../app/test/parity_ter_07_profiles_test.dart)使用可控文件探针、隔离临时用户目录、真实工作台和动态库。6 项通过，连同 #836、设置 schema、JSONC、Quick Input 和命令面板回归共 67 项通过。

| 用例 | 操作、预期与实测 |
| --- | --- |
| parity-ter-07-profiles-normal | 选择 Custom PS，重开工作台并回车。收到同名 PowerShell 描述。图标 terminal-bash，主题色 #123456。显式 Raw 新建传递 editor 位置，两次临时指定未改设置。 |
| parity-ter-07-profiles-boundary | 数组含空格、空参数、嵌入引号、尾反斜杠、中文和 ZWJ。按元素和转义后整串断言通过。保留环境 null、工作区覆盖和带空格 cwd，禁用项不出现。 |
| parity-ter-07-profiles-failure | 字段错误有提示，诊断不泄露环境值。Esc 取消和拒绝 Cygwin 均保持字节不变。确认后只新增指定路径及登录参数和默认名，保留旧配置、注释、BOM、CRLF 与显式 null。弹层打开后外部改写配置，拒绝过期选择。 |
| parity-ter-07-profiles-platform | Windows 工作台重挂与文件写回通过。macOS 夹具使用 osx 键与登录参数，Linux 夹具拒绝字符串参数。跨平台实际系统和桌面交互仍未验证。 |

```powershell
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub --reporter expanded --concurrency=5 test/parity_ter_07_profiles_test.dart test/parity_ter_07_detect_test.dart test/parity_cfg_04_settings_schema_test.dart test/parity_cfg_04_settings_json_test.dart test/quick_input_groups_test.dart test/quick_input_async_test.dart test/workbench_command_palette_entry_test.dart
Pop-Location
```

每窗口按请求持有一个探测器，销毁与新请求取消旧扫描。沿用 #836 的 256 候选上限，仅建当轮菜单和提示，一次通知最多五条，不缓存环境和参数。工作区、信任、用户档案或有效配置发生变化时旧选择失效。[进程树采样](parity-ter-07-profiles-probe.json) 使用 mem-probe watch 启动 Flutter tools 的上述单个 profiles 测试文件，间隔 0.25 秒，34 个样本，Private Bytes 峰值 1492.8、末端 40% 中位 1443.2 MiB，退出后列表为空。包含编译器和测试宿主，与[空工作台 Release 基线](../../baselines/2026-10-26/alula-w2-empty.md)峰值 204.7、稳态 189.9 MiB 不可直接比较。

TER-04 负责实际面板下拉渲染和进程启动，#838 处理环境与目录变量。未验三平台原生菜单、视觉逐像素、焦点和 IME 对拍，扩展贡献配置和自定义配置齿轮未覆盖。P07、N.2 和 #911 不在此处关闭。GitNexus 预检对工作台入口、QuickItem、设置校验和主题公用文件报告 CRITICAL，现有调用方保持默认行为，终端图标为可选字段。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 469 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4156 通过、14 跳过）和 Harness 100/100。GitNexus 变更分析覆盖 13 个文件、86 个符号，整体风险 LOW。
