# parity-thm-01 工作台颜色（#239）

参考版本为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。生成器使用编译后的 `ColorThemeData.getColor` 读入 #238 的 19 个主题并解析 105 个工作台颜色 ID。源值包含主题覆盖、颜色别名、透明度及高对比主题的可选空值。高对比状态栏采用固定版注册表外的工作台背景函数作为底色。

在主窗按现有配置作用域求值 `workbench.colorTheme`。设置文件变化以现有重载通知送到主题扩展，保留工作台和 Navigator 的实例。无效的主题 ID 回落到 Dark 2026。各区域对照使用固定版 [工作台颜色](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/common/theme.ts)、[菜单颜色](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/theme/common/colors/menuColors.ts)、[Quick Input 颜色](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/theme/common/colors/quickpickColors.ts) 与 [列表颜色](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/theme/common/colors/listColors.ts)。

| 控件 | 颜色 ID |
| --- | --- |
| 自绘标题栏、命令中心 | `titleBar.{activeBackground,activeForeground,inactiveBackground,inactiveForeground,border}` 和 `commandCenter.{background,foreground,border,activeBackground,activeForeground,activeBorder,inactiveForeground,inactiveBorder}` |
| 经典菜单栏、紧凑菜单、活动栏菜单、布局菜单 | `menubar.selection{Background,Foreground,Border}` 和 `menu.{background,foreground,border,selectionBackground,selectionForeground,selectionBorder,separatorBackground}`，禁用项用 `disabledForeground` |
| 活动栏、横向活动栏和徽标 | `activityBar.*` 和 `activityBarTop.*` 的 background、foreground、inactiveForeground、activeBackground、activeBorder，竖向还用 border、activeFocusBorder。徽标用 `activityBarBadge.{background,foreground}` |
| 主侧栏、次侧栏、Explorer、打开的编辑器、时间线 | `sideBar.{background,foreground,border}`，`sideBarTitle.{background,foreground,border}`，`sideBarSectionHeader.{background,foreground,border}` |
| Explorer 和 Outline 行 | `list.{activeSelectionBackground,activeSelectionForeground,inactiveSelectionBackground,inactiveSelectionForeground,hoverBackground,focusBackground,focusForeground,focusOutline,focusAndSelectionOutline}`，高对比选中边沿用 `contrastActiveBorder` |
| 面板和诊断筛选输入 | `panel.{background,border}`、`panelTitle.{activeForeground,inactiveForeground,activeBorder,border}`、`toolbar.{hoverBackground,activeBackground}` 与 `input.{background,foreground,border,placeholderForeground}`、`focusBorder` |
| 状态栏与状态动作 | `statusBar.{background,foreground,border,noFolderBackground,noFolderForeground,noFolderBorder,focusBorder}`、`statusBarItem.{hoverBackground,hoverForeground,activeBackground,focusBorder,prominentBackground,prominentForeground,prominentHoverBackground,prominentHoverForeground}` |
| Quick Input 容器、输入和结果 | `quickInput.{background,foreground}`、`quickInputList.{focusBackground,focusForeground,focusIconForeground,focusHighlightForeground}`、`pickerGroup.{border,foreground}`、`widget.{border,shadow}`、`input.{background,foreground,border,placeholderForeground}`、`inputValidation.{infoForeground,warningForeground,errorForeground}` 和 `list.{focusOutline,highlightForeground}` |

## Windows 同布局对照

Windows 桌面集成 runner 在同一个窗口、同一个 `sample.txt`、同一套 Windows 字体和 1200 × 760 逻辑尺寸下以 DPR 1 逐帧导出 PNG。先打开 Quick Open 并输入 `sample`，再写入隔离档案的设置文件。实测变更通过文件监听应用。测试逐次比较标题栏、活动栏、侧栏、面板和状态栏的几何位置，核对同一输入焦点节点仍为主焦点、查询保留、结果仍选中，并在 Escape 后核对活跃文件。菜单鼠标悬停及键盘焦点颜色由状态属性断言覆盖。

| 主题 | 主窗五区底色 | Quick Input 底色 | 选择填色的像素 | 选择边沿像素 | 原始文件 |
| --- | --- | --- | --- | --- | --- |
| Dark 2026 | `#191a1b` | `#202122` | `#297aa0` | `#348cb4` | [PNG](parity-thm-01-workbench-frames/dark-2026.png) · [采样坐标与 RGB](parity-thm-01-workbench-frames/dark-2026.json) |
| Light 2026 | `#fafafd` | `#fafafd` | `#0069cc` | `#0069cc` | [PNG](parity-thm-01-workbench-frames/light-2026.png) · [采样坐标与 RGB](parity-thm-01-workbench-frames/light-2026.json) |
| Default High Contrast | `#000000` | `#0c141f` | `#0c141f` | `#f38518` | [PNG](parity-thm-01-workbench-frames/default-high-contrast.png) · [采样坐标与 RGB](parity-thm-01-workbench-frames/default-high-contrast.json) |

Dark 2026 的焦点边沿由半透明的 `#3994bcb3` 覆盖 `#297aa0` 后采样。Default High Contrast 的选中填色为空，因此采样显示底色。Windows Release 构建成功。系统桌面抓屏返回空白，表中的证据来自 Windows 原生 Flutter runner 的实际渲染帧。

## 复测

```sh
node tools/vscode-parity/generate-color-themes.mjs <已构建的固定版目录> --check
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_thm_01_workbench_colors_test.dart
flutter test --no-pub -d windows --dart-define=ALULA_THM01_CAPTURE_DIR=E:/temp/thm01-frames integration_test/parity_thm_01_workbench_colors_desktop_test.dart
```

GitNexus 对共享设置快照给出 CRITICAL（67 个直接关联、7 条流程）。成员查询缺失时回查了配置求值、文件监听、菜单构建、Explorer、Outline 和现有焦点测试。Quick Input 边框采用前景绘制，保留列表内容尺寸。侧栏继续继承原字体度量，原有大字号 Explorer 标题和按钮尺寸测试通过。相关 17 项测试和 Windows runner 2 项通过。

使用 Windows Release 在隔离的空档案上以 1 秒间隔采集 30 秒进程树 Private Bytes。Dark 2026 峰值 237.1 MiB、稳态 212.6 MiB，Light 2026 峰值 234.1 MiB、稳态 224.1 MiB。[W2 历史空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 为 204.7/189.9 MiB，差值包含此后的累计版本变化。

#239 的最终本地门禁全绿。隔离工作树与待提交代码的 staged diff SHA-256 同为 `2df77cb979dcd72472a3715bb9012fe9c734121efad306d5a9c36a757f3e1cb6`。短临时目录下 `bash init.sh` 包含 Rust workspace、Clippy、core 构建及 Flutter 四个分片的 402 个测试文件，汇总 2,874 项通过、8 项跳过。另通过 `cargo fmt --check`、零问题的 `flutter analyze --no-pub` 及仓库 harness 100/100。

提交前 GitNexus 扫描覆盖 32 个文件，关联 18 个符号和 487 条流程，风险为 CRITICAL。图中个别生成文件的符号名对应文档文本，已根据生成器复测、固定版输出和源码差异核查。
