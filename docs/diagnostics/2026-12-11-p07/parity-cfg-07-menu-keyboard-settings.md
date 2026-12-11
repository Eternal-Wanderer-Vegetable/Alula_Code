# CFG-07 菜单助记键与 Alt 聚焦（#261）

## 固定参考

从 Code OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 运行注册条件、`shouldAltKeyFocus` 和 Alt 助记键入口条件的对照。Windows 与 Linux 注册两项用户设置，缺省均为启用。macOS 不注册两项，也不把 Option 转成自绘菜单的 Alt 路径。暂时隐藏的菜单仍可用 Alt 唤出，即使常显菜单的 Alt 聚焦关闭。[设置注册](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/workbench.contribution.ts#L946) · [Alt 状态与助记键路由](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/base/browser/ui/menu/menubar.ts)

| Windows/Linux 菜单助记键 | Alt 聚焦 | 单独按 Alt | Alt+F |
| --- | --- | --- | --- |
| 开 | 开 | 聚焦常显菜单 | 打开 File |
| 开 | 关 | 编辑器保留焦点 | 打开 File |
| 关 | 开 | 聚焦常显菜单 | 执行用户编辑器键位 |
| 关 | 关 | 编辑器保留焦点 | 执行用户编辑器键位 |

## 实际用例

`parity-cfg-07-menu-keyboard-settings` 通过实际 Workbench 设置读取入口切换四种组合。验证菜单命令与用户绑定的 Alt+F 不会并行触发，Escape 关闭菜单并恢复原编辑器焦点。重建工作台复验磁盘设置。macOS 测试把两个值分别写成启用与停用后重建工作台，核对设置目录中未注册、应用端两个开关均不启用、菜单通过原生入口显示，以及 Option 和 Option+F 不抢占编辑器焦点。标题栏独立用例还覆盖暂时隐藏菜单的 Alt 唤出；原有的矩形拖选与焦点撤销用例一起复跑。

Windows 桌面集成用例运行 Flutter 桌面进程，将按键送入应用实际的焦点和快捷键路由。Linux 与 macOS 的同一用例接入 Platform Availability 的桌面作业，结果随 PR 检查留存。macOS 托管用例主动显示测试窗口，并为该用例启用 Skia，保留失败时的进程诊断。

工作区信任回归需要用 Alt+F 打开 File 菜单。该用例显式使用 Windows 平台，符合实际适用范围。

## 复测

- `bash scripts/build_core.sh`，然后在 `app/` 运行 `flutter test test/parity_cfg_07_menu_keyboard_settings_test.dart test/title_bar_test.dart test/workbench_cross_window_drag_selection_test.dart`。
- 从 `app/` 运行 `flutter test -d windows integration_test/menu_keyboard_settings_desktop_test.dart`。Linux 用 `-d linux`，无头会话通过 Xvfb 启动，macOS 用 `-d macos`。
- `bash init.sh`、`cargo fmt --check`、`flutter analyze`、`node scripts/validate_harness.mjs`。

隔离候选通过 bash init.sh，Flutter 423 个测试文件共 2924 项通过、9 项跳过。Rust Workspace、Clippy、核心库构建、cargo fmt --check、Flutter analyze 和 harness 100/100 均通过。40 项定向用例及 Windows 桌面集成通过。测试门禁分别运行此前偶发失败的字体别名、搜索上限和本次遇到目录占用的删除历史测试，其余文件分批执行。

GitNexus 对标题栏的 Dart 构造、Flutter 生命周期和键盘回调未解析到调用边，已对照标题栏消费入口和 Flutter SDK 的焦点分派。预提交运行全量变更分析。
