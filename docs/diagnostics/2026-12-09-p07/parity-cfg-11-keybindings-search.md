# parity-cfg-11 键位搜索、同键规则与优先级（Issue #209）

## 固定参考

使用 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。普通文本可匹配命令名称、标识、按键、条件和来源。固定版把引号内的查询用于键位匹配。`@command:` 精确查命令，可追加 `+when:`。对已有命令查询一个新条件时，结果显示带该条件的未绑定行。`@source:user`、`@source:default` 与 `@source:system` 可与文本或带引号的键位组合。`@keybinding:` 可查单键或带引号的多段序列。扩展来源查询在当前系统和用户规则集中为空。[固定版查询模型](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/preferences/browser/keybindingsEditorModel.ts)

「显示相同键位」从行菜单填入带引号的键位。结果包含不同条件和来源的候选。排序按钮单独切换当前结果的顺序。固定版按钮标注最高优先，但模型直接返回规则注册顺序，固定版分派器逆向求值。Alula 采用按钮标注的高优先在前，并直接复用当前规则的分派权重和顺序。条件随焦点参与执行匹配，表格仍显示整个候选集。[固定版表格操作](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/keybindingsEditor.ts) · [固定版分派器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/keybinding/common/keybindingResolver.ts)

## 复测

1. 执行 `node tools/vscode-parity/parity-cfg-11-keybindings-search.mjs <已构建的固定版源码目录>`。共享输入驱动固定版的 Windows 键位解析、搜索模型和分派器。26 项查询、顺序及上下文检查通过。[共享用例](../../../app/test/fixtures/parity-cfg-11-keybindings-search.json)
2. 构建 Rust 核心，在 `app/` 运行 `flutter test test/parity_cfg_11_keybindings_search_test.dart test/parity_cfg_11_keybindings_table_test.dart test/parity_cfg_09_keybinding_precedence_test.dart test/keybindings_context_collision_test.dart test/keybindings_test.dart`。77 项通过。
3. 在工作台打开图形键位表。输入无匹配查询，使用清除按钮恢复列表并验证搜索框回焦。在搜索框按方向下进入结果表。
4. 对系统行右键，再对用户行按菜单键，执行「显示相同键位」。用 F4 验证结果包含 `editorTextFocus` 与 `filesExplorerFocus` 两条互斥规则。打开优先级排序，观察后写用户规则、先写用户规则、系统 Search、系统 Peek 的次序。关闭表格后分别聚焦文本编辑器和资源管理器，按 F4 核对实际调用记录。

## 本地门禁

Windows `bash init.sh` 通过。Flutter 2,783 项通过、8 项跳过。Rust 格式、Flutter 静态分析和 harness 均通过，harness 100/100。

Windows Release 使用独立用户目录和所属窗口的键消息。在 1320×840 的实际工作台验证空结果、清除回焦、F4 文本查询、菜单键打开系统行菜单、确认相同键位和切换优先级排序。搜索 `"F4"` 最终显示两条互斥用户规则及两条系统规则。截图为 `native-search-empty.png`、`native-search-cleared.png`、`native-search-row-menu.png`、`native-search-similar.png` 和 `native-search-precedence.png`。进程退出码为 0，`app.so` SHA-256 为 `2c970bb87e8553d15f7c129dc51db8141fc54e3ae91ad5975bc322aeede6e25c`。Windows 构建带有 Cargokit 访问 AppData 的既有警告。

原始 Windows 截图随 #370 归档。[空结果](../2026-12-12-p07/windows-native-evidence/native-search-empty.png) · [清除回焦](../2026-12-12-p07/windows-native-evidence/native-search-cleared.png) · [行菜单](../2026-12-12-p07/windows-native-evidence/native-search-row-menu.png) · [相同键位](../2026-12-12-p07/windows-native-evidence/native-search-similar.png) · [优先级排序](../2026-12-12-p07/windows-native-evidence/native-search-precedence.png)

在独立配置目录启动空工作台，用 `mem-probe` 每秒采集进程树 Private Bytes，共 30 秒。每条样本含一个应用进程，稳态为尾部 40% 的中位数。键位表打开后保留当前行集合，搜索时只更新可见结果及已选行。

| 构建 | 峰值 MiB | 稳态 MiB |
|---|---:|---:|
| [存档 W2](../../baselines/2026-10-26/alula-w2-empty.md) | 204.7 | 189.9 |
| #208 单次采样 | 229.0 | 210.8 |
| 本切片单次采样 | 229.1 | 209.9 |
