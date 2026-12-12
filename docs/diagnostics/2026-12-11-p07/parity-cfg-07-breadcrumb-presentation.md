# CFG-07 面包屑图标、编辑器类型与符号路径分隔符（#265）

## 固定参考

使用 Code OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的 Windows 桌面进程。默认启用 `breadcrumbs.icons` 和 `breadcrumbs.showEditorType`。主编辑器标题下的面包屑显示文件主题图标和符号图标，普通文件夹段使用名称。单标签内嵌样式只显示符号图标。编辑器类型下拉菜单只在资源具备可用的替代编辑器时出现。[设置定义](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/editor/breadcrumbs.ts#L166-L182) · [图标与类型控制](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/editor/breadcrumbsControl.ts#L456-L551) · [单标签表现](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/editor/singleEditorTabsControl.ts#L60-L72)

`breadcrumbs.symbolPathSeparator` 默认是 `.`。复制面包屑路径时读取活动文档的资源和语言设置，用该分隔符连接符号祖先路径。面包屑条的可见分段符由导航控件绘制。切换分隔符后截图中的段名、顺序与分段标记一致。[复制路径命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/editor/breadcrumbsControl.ts#L1104-L1153)

## 同状态截图

固定版同一个深层 Markdown 文件包含三层标题，以 Text Editor 打开，光标和面包屑焦点落在最深标题。Markdown Preview 提供替代类型。两组设置写入隔离档案，逐项核对了 DOM 中相同的七个段名。窄窗使用聚焦面包屑命令把最后一段滚入视口。

| 配置 | 宽窗内容 / 视口 | 窄窗内容 / 视口 | 符号图标 | 类型下拉 |
| --- | --- | --- | --- | --- |
| 图标和类型开启，复制分隔符为 `.` | 1740 / 1740 | 1514 / 415 | 3 | Text Editor |
| 图标和类型关闭，复制分隔符为 `::` | 1818 / 1818 | 1435 / 493 | 0 | 隐藏 |

- [宽窗开启](breadcrumb-presentation/code-oss-breadcrumbs-on-wide.png) · [窄窗开启](breadcrumb-presentation/code-oss-breadcrumbs-on-narrow.png)
- [宽窗关闭](breadcrumb-presentation/code-oss-breadcrumbs-off-wide.png) · [窄窗关闭](breadcrumb-presentation/code-oss-breadcrumbs-off-narrow.png)

## Alula 实测

同一个深层 Rust 文件含三个嵌套符号。默认绘制文件图标和三个符号图标，使用 `.` 复制完整祖先路径。在窄窗用键盘定位末段及前一段，热改设置后，分段顺序、编辑器光标和当前面包屑焦点均保留。全局分隔符为 `/` 时，Rust 的语言覆盖 `::` 实际写入剪贴板测试替身。清除设置并重开，外观和复制分别恢复默认值。

Alula 的 `settings.json` 和 `keybindings.json` 可使用已有的 Text Editor 或 Modal Editor。对 `keybindings.json` 在宽窗、窄窗和重开后核对类型入口，关闭设置后入口隐藏，重置后可从入口打开并退出 Modal Editor。普通 Rust 文档只有一种编辑器，类型入口保持隐藏。两种夹具文件在操作后逐字节一致。

- 在仓库根目录运行 `bash scripts/build_core.sh`。从 `app/` 运行 `flutter test test/parity_cfg_07_breadcrumb_presentation_test.dart test/parity_cfg_07_breadcrumb_settings_test.dart test/breadcrumb_keyboard_test.dart test/breadcrumb_picker_test.dart test/breadcrumb_overflow_test.dart test/breadcrumb_reveal_test.dart test/modal_editor_test.dart test/parity_fs_07_open_with_test.dart`。
- 执行 `bash init.sh`、`cargo fmt --check`、`flutter analyze` 和 `node scripts/validate_harness.mjs`。

Windows Debug 桌面进程通过临时集成入口复跑同一场景，复验窗口缩窄时的选择、编辑器类型切换、重开和配置读回；复制结果由测试替身接收。

文件图标主题的原有回归增加了面包屑位置。预览、取消、保存、重开和快速打开时，同时核对面包屑、标签、Explorer 和 Open Editors 使用同一主题。

隔离候选通过 bash init.sh，Flutter 427 个测试文件共 2928 项通过、9 项跳过。Rust Workspace、Clippy、核心库构建、cargo fmt --check、Flutter analyze 和 harness 100/100 均通过。64 项定向用例及 Windows 桌面集成通过。隔离复测使用规范的临时目录，三项已有不稳定测试单独执行，其余文件分批执行。
