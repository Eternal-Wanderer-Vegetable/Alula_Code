# parity-thm-01 编辑区和辅助窗口（#240）

参考版本为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。通过同一固定版本的 `ColorThemeData.getColor`，为 #238 的 19 个随附主题增加 40 个编辑区和窗口相关的颜色 ID。空颜色沿用容器背景，保留高对比主题中只绘制边框的状态。对照见固定版 [工作台颜色注册表](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/common/theme.ts)、[编辑器颜色注册表](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/common/core/editorColorRegistry.ts) 和 [小地图颜色注册表](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/theme/common/colors/minimapColors.ts)。

| 区域 | 采用的颜色 |
| --- | --- |
| 正文、插入点、选区 | `editor.{background,foreground,selectionBackground,inactiveSelectionBackground}`、`editorCursor.foreground`、`editorMultiCursor.secondary.foreground` |
| 行号、缩进参考线及空白字符 | `editorGutter.background`、`editorLineNumber.foreground`、`editorIndentGuide.background1`、`editorWhitespace.foreground` |
| 编辑器组与标签栏 | `editorGroup.{border,emptyBackground,focusedEmptyBorder}`、`editorGroupHeader.{tabsBackground,tabsBorder,noTabsBackground}`、`icon.foreground` |
| 活动、非活动和多选标签 | `tab.{active,inactive,unfocusedActive,unfocusedInactive,selected}{Background,Foreground}`、`tab.{activeBorderTop,unfocusedActiveBorderTop,selectedBorderTop,activeBorder,unfocusedActiveBorder,border}` |
| 面包屑 | `breadcrumb.{background,foreground,focusForeground,activeSelectionForeground}` 和 `focusBorder` |
| 小地图 | `minimap.{background,foregroundOpacity}`、`minimapSlider.background`、`editor.{background,foreground}` |
| 辅助窗框 | 继承 #239 的 `titleBar.*`、`statusBar.*`、`disabledForeground` 和 `toolbar.hoverBackground`。正文、标签及路径栏使用与主窗同一组颜色。 |

主窗跟随 `workbench.colorTheme`。辅窗载荷保存设置 ID 用于首帧。辅窗登记后向属主查询当前版本，已登记窗口也会收到变更通知。按属主 ID 和单调版本校验通知，在快速连续切换或窗体创建重叠时保持最新主题。变更沿用已有 Flutter 编辑视图和 Rust 文档引用。

## 切换与保存

窗口回归在 Windows 桌面尺寸下打开两个标签，并将带 emoji 和 CRLF 磁盘换行的文档分到两个编辑组。带脏修改和非空选区从 Dark 2026 切换到 Light 2026。正文、选区填色、活动与非活动标签及活动上边沿按固定版值断言。切换保持 Flutter 编辑视图、同一 Rust 文档 ID 和版本、选区、焦点、组矩形及磁盘原始内容。随后执行撤销和重做，并核对按原 CRLF 格式保存和清除脏状态。

Windows Release 测试入口创建真实辅助窗口。第一次打开时申请 Dark 2026，更新主窗设置后在同一辅窗确认 Light 2026。随后创建第二个辅窗，启动载荷与首个可采样帧均为 Light 2026。主窗和辅窗的正文背景由原生 Flutter 窗口渲染帧读像素，前景及选区值从实际编辑控件读取。通过属主窗口正常关闭并回收辅窗。

| 取样场景 | 主题 | 背景 RGB | 正文 RGB | 选区 RGBA | 渲染帧 |
| --- | --- | --- | --- | --- | --- |
| 主窗切换前 | Dark 2026 | `#121314` | `#bbbebf` | `#276782dd` | [PNG](parity-thm-01-editor-window-frames/main-dark.png) |
| 先打开的辅窗，初始 | Dark 2026 | `#121314` | `#bbbebf` | `#276782dd` | [PNG](parity-thm-01-editor-window-frames/existing-auxiliary-dark.png) |
| 主窗切换后 | Light 2026 | `#ffffff` | `#202020` | `#0069cc40` | [PNG](parity-thm-01-editor-window-frames/main-light.png) |
| 同一个辅窗，切换后 | Light 2026 | `#ffffff` | `#202020` | `#0069cc40` | [PNG](parity-thm-01-editor-window-frames/existing-auxiliary-light.png) |
| 切换后新开的辅窗 | Light 2026 | `#ffffff` | `#202020` | `#0069cc40` | [PNG](parity-thm-01-editor-window-frames/new-auxiliary-light.png) |

## 复测

```sh
node tools/vscode-parity/generate-color-themes.mjs <已构建的固定版目录> --check
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_thm_01_editor_colors_test.dart
flutter build windows --release --no-pub --target tool/parity_thm_01_auxiliary_editor_colors.dart
```

将 `ALULA_THM240_FIXTURE_DIR` 指向一个空的可写目录，然后运行输出的 `alula_app.exe` 并等待进程退出。目录内的 `accepted.json` 给出两个辅窗 ID，窗口对应的 JSON 记录坐标与颜色，PNG 保存实际渲染帧。退出码 0 表示两个打开顺序与正常关闭均完成。

已复核五张最终 PNG 的背景采样坐标与实际像素。汇总保留窗口 ID、主题、DPR 等效 1 的渲染帧尺寸、样本坐标、ARGB 读数和图像 SHA-256。[原始采样汇总](parity-thm-01-editor-window-frames/native-samples.json)

最终聚焦测试 33 项全绿。辅窗标签栏保留 32 逻辑像素高度和原有 31 像素可点击区域，主题边框与布局独立。固定版生成器 `--check`、`flutter analyze --no-pub` 和另行构建的 Windows 产品 Release 均通过。隔离工作区的完整候选补丁通过 bash init.sh，Flutter 403 个测试文件共 2875 项通过、8 项跳过。Rust 测试、Clippy、核心动态库构建、cargo fmt --check 和 harness 100/100 均通过。GitNexus 将共享的编辑和窗口路径标记为 CRITICAL。图谱全文搜索扩展不可用，Dart 动态调用以源码调用点及窗口回归复核。

## 空窗内存

Windows 产品 Release 采用进程树 Private Bytes 口径，每主题 30 秒、1 秒采样。Dark 2026 峰值 238.4 MiB、稳态 214.2 MiB，Light 2026 峰值 239.6 MiB、稳态 214.5 MiB。#239 同口径分别为 237.1 / 212.6 MiB 和 234.1 / 224.1 MiB，[历史 W2 空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 为 204.7 / 189.9 MiB。每个主题采集一次，差值包含运行间波动。
