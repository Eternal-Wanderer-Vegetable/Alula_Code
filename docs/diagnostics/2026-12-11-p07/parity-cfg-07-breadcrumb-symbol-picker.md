# CFG-07 面包屑符号选择器（#266）

## 固定参考

对照 Code OSS 4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e。运行从固定源码提取的排序比较器和种类过滤器，对照注册值及两份 Rust 结构夹具。排序缺省为 position，26 个种类默认显示。选择器用窗口有效配置决定排序，用文档资源和语言决定显示哪些种类。兄弟节点在各自层级内排序。隐藏父项时，该父项的整个子树从选择器移除。[设置注册](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/editor/breadcrumbs.ts#L154-L338) · [选择器排序入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/editor/breadcrumbsPicker.ts#L442-L482) · [比较器与种类过滤](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/codeEditor/browser/outline/documentSymbolsTree.ts#L287-L365)

左根隐藏 struct 时，两份实现给出相同结果。

| 排序 | 可见顶层符号 |
| --- | --- |
| position | zebra, alpha, group, same, gamma |
| name | alpha, gamma, group, same, zebra |
| type | group, gamma, same, zebra, alpha |

## Alula 实测

两根各打开一个带 CRLF 和 emoji 的 Rust 文件，保留同名的不同符号及嵌套子项。测试覆盖根文件夹设置、Rust 语言覆盖、排序热更新、清除后继承和回到默认值。隐藏父项时，路径和选择器均剔除其子树。所有项被过滤时显示空状态。已打开的选择器遇到影响当前资源的配置变化时关闭，并在自身处于前台时把焦点交还原编辑器。

用方向键预览、Enter 跳转以及 Esc 取消，核对 UTF-16 光标位置、分组、原本的选区恢复和两份文件的原始字节。另用构造的文档符号逐一核对 26 个设置键的默认值和独立性。Rust 语法标签 impl、macro、type 分别按 class、function、type parameter 筛选。

- 在仓库根目录执行 bash scripts/build_core.sh。从 app/ 执行 flutter test test/parity_cfg_07_breadcrumb_symbol_picker_test.dart。
- 执行 bash init.sh、cargo fmt --check、flutter analyze 和 node scripts/validate_harness.mjs。

隔离候选通过 bash init.sh，Flutter 428 个测试文件共 2930 项通过、9 项跳过。Rust Workspace、Clippy、核心库构建、cargo fmt --check、Flutter analyze 和 harness 100/100 均通过。66 项定向用例及 Windows 桌面集成的两项用例通过。隔离复测使用规范的临时目录，三项已有不稳定测试单独执行，其余文件分批执行。
