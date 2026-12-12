# CFG-07 Open Editors 排序设置（#263）

## 固定参考

固定 Code OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 将 `explorer.openEditors.sortOrder` 注册为窗口设置，默认值为 `editorOrder`。运行固定源码的 `getElements`，使用该提交的名称比较器、URI 比较器和两组夹具，核对组位置、同名项次序与未命名资源分桶。配置监听重新生成列表，排序的输入来自各组标签的顺序。[设置定义](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/files.contribution.ts#L433-L443) · [排序投影](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/views/openEditorsView.ts#L415-L454) · [配置监听](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/views/openEditorsView.ts#L555-L567)

夹具的主组标签从左到右依次为 `z/same.txt`、`a/same.txt`、未命名草稿、`b/alpha.txt`，第二组为 `z/zeta.txt` 和 `a/beta.txt`。

| 设定 | 主组列表从上到下 | 第二组列表从上到下 |
| --- | --- | --- |
| `editorOrder` | `z/same.txt`、`a/same.txt`、未命名、`b/alpha.txt` | `z/zeta.txt`、`a/beta.txt` |
| `alphabetical` | `b/alpha.txt`、`z/same.txt`、`a/same.txt`、未命名 | `a/beta.txt`、`z/zeta.txt` |
| `fullPath` | 未命名、`a/same.txt`、`b/alpha.txt`、`z/same.txt` | `a/beta.txt`、`z/zeta.txt` |

名称排序一行记录固定版英语夹具的结果。Alula 工作台测试核对三个同组文件的相对次序，以及本地化未命名行的身份、焦点和内容。

## 会话兼容

有效窗口配置沿用现有配置层优先级。存在显式设置时，工作台采用该项并移除旧会话中的 `openEditorsSortOrder`。只有在尚未采用显式设置且旧会话带有排序值时才沿用旧偏好。Settings 的重置操作移除所选层的键，再采用较低层的配置或 `editorOrder`。列表标题中的排序菜单写到当前生效的工作区目标或用户设置，普通会话重开使用同一个配置值。

## 实测与复测

以旧 `fullPath` 会话重新打开两组文档。外部写入用户 JSON 切换到 `alphabetical` 后，Open Editors 的两项多选、焦点节点和草稿选择保持。Settings 界面选择 `fullPath` 并执行重置，核对磁盘值、列表顺序及从 Settings 返回后的草稿焦点。重开后恢复默认显示次序，再写入工作区配置复验。每次比较均以原标签位置为基准，验证显示列表只调整各组中的行位置。

- 在仓库根目录执行 `bash scripts/build_core.sh`。在 `app/` 运行 `flutter test test/parity_cfg_07_open_editors_sort_setting_test.dart test/open_editors_view_test.dart test/open_editors_sort_order_test.dart test/open_editors_group_close_test.dart`。
- 执行 `bash init.sh`、`cargo fmt --check`、`flutter analyze` 和 `node scripts/validate_harness.mjs`。

隔离候选通过 bash init.sh，Flutter 425 个测试文件共 2926 项通过、9 项跳过。Rust Workspace、Clippy、核心库构建、cargo fmt --check、Flutter analyze 和 harness 100/100 均通过。74 项定向用例通过、2 项跳过。隔离复测使用规范的临时目录，三项已有不稳定测试单独执行，其余文件分批执行。
