# P07 CFG-03 Settings 注册筛选（Issue #190）

## 固定参考

Windows Code - OSS 1.145.0，commit `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，tree `1eda2e0b7d26792acb7ded9945676df13e36c18b`。用独立用户数据目录启动桌面，核对筛选提示、查询解析和结果列表。解析、作用域检查、功能分类和提示来自固定版源码。 [设置树模型](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/settingsTreeModels.ts) · [搜索框](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/settingsEditor2.ts) · [分类](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/settingsLayout.ts)

| 筛选 | 匹配规则 | 命中和反例 |
| --- | --- | --- |
| `@modified` | 当前目标有显式值。受管理策略锁定后该键退出已修改结果。 | 用户设置写入 `editor.fontSize` 后命中。切到未设置该键的工作区后消失 |
| `@lang:<id>` | 接受注册语言 ID，仅列出语言可覆盖键。与 `@modified` 组合时，检查所在目标的单语言或组合语言块。多个 ID 使用第一个 | `@lang:rust @id:editor.tabSize` 命中，未知语言和 `window.zoomLevel` 查询无结果 |
| `@id:<id>` | 键名精确匹配，支持逗号列表和末尾 `*` | `@id:editor.fontSize` 命中该键，跳过提及其 ID 的 `editor.suggestFontSize` |
| `@tag:<tag>` | 比对注册标签和信任限制。多个标签求交集 | `@tag:accessibility` 命中 `editor.accessibilitySupport`，跳过 `editor.fontSize` |
| `@feature:<feature>` | 比对固定版 Features 模式，按功能并集匹配核心键 | `@feature:explorer,search` 可命中 `explorer.compactFolders` 和 `search.actionsPosition`，跳过 `git.enabled` |
| `@ext:<owner>` | 大小写无关的扩展贡献来源，逗号分隔多个来源 | `@ext:VSCODE.GIT` 命中 `git.enabled`，跳过核心键 `scm.alwaysShowActions` |
| `@hasPolicy` | 当前存在生效的受管理策略值 | 策略夹具令 `extensions.autoUpdate` 命中。固定版无策略的 `@hasPolicy @id:editor.fontSize` 返回零项 |
| `@stable` | 去掉带 preview 或 experimental 标签的键 | 命中 `editor.fontSize`，过滤 `editor.occurrencesHighlightDelay` |
| 自由文本及未知筛选词 | 已注册条件与普通搜索求交集，未知操作词保留在普通搜索中 | 固定版 `@id:editor.fontSize font` 返回 1 项。`@id:editor.fontSize tab size` 和 `@notRegistered @id:editor.fontSize` 均返回零项 |

固定版还识别 Agents 窗口和实验分配标签。普通桌面没有这两个运行时状态，测试覆盖空结果。同步及已排除的外部 AI 专用标签也可能没有范围内设置。功能和标签的完整样本见 [筛选测试](../../../app/test/parity_cfg_03_settings_filters_test.dart)。

## 数据与复测

- `@lang:` 的 78 个 ID 由固定版桌面提示用向下键遍历并记录，包含没有专用默认覆盖块的语言。Windows 和 Linux CFG-01 快照在共同观察键的筛选标签、限制和贡献来源一致。生成器投影 881 个有相关元数据的键及 22 个范围内扩展来源，运行时按当前平台已有设置目录筛选。
- 固定版用户配置置入 `{"editor.fontSize":19,"[rust]":{"editor.tabSize":7}}`。打开 Ctrl+,，执行 `@modified @id:editor.fontSize`、`@modified @lang:rust @id:editor.tabSize`，各应返回一项。将 rust 改为 markdown 后应为零项。输入 `@lang:unknown-language @id:editor.tabSize` 应为零项。
- Alula 的 Settings 搜索框输入 `@`，用方向键选择 `@modified` 或 `@lang:`，用 Enter 或 Tab 接受。输入 `font @modified @lang:rust` 后移除 `@lang:rust`，查询应保留 `font @modified`。Escape 先关闭提示，再清空查询并还原目录焦点。
- 工作区夹具包含 `[rust][markdown]`，两个根分别设置 `[rust]` 与 `[markdown]`。切换目标后，目录计数、结果、有效值和来源随目标重新计算。语言筛选结果通过当前目标的 Settings JSON 修改语言块，返回后恢复查询。
- 元数据是固定大小的离线投影。筛选同步处理当前查询和当前配置快照，提示列表按需创建。参考查询和键盘用例采用 Windows Code - OSS 桌面与 Flutter 组件验证。系统键鼠注入与像素对照留待复验。

```powershell
node tools/vscode-parity/cfg-03-settings-filters.mjs --check
cd app
flutter test --no-pub test/parity_cfg_03_settings_filters_test.dart test/parity_cfg_03_settings_search_test.dart
```

## 验证记录

- Windows CFG-02/03/05/06 专项 86 项通过，2 项跳过，其中 #190 新增 42 项全部通过。
- `flutter analyze --no-pub` 无问题。`cargo fmt --check`、Clippy 和两项 CFG-03 元数据复验通过。
- Windows 完整 `bash init.sh` 通过。Rust workspace、Clippy、core 构建通过，Flutter 2,608 项通过、8 项跳过。基线期间外部 Cargo 目录缺少测试预期路径下的 LSP 程序，补齐程序后 14 项基线复跑全部通过。
- `node scripts/validate_harness.mjs` 为 100/100。GitNexus 结构化 `detect_changes --scope all` 报告 14 个文件、74 个符号、4 条流程，风险为 medium，`partial` 与 `truncated` 均为 false。图谱索引自身存在流程遍历预算，影响分析辅以对回调引用和专项回归的核对。

## Windows 桌面提示复验

点击筛选按钮会插入 `@` 并聚焦搜索框。Flutter 桌面默认聚焦时全选文本，导致插入后的选区无法用于提示。搜索框保留程序插入后的光标位置。Windows 目标组件测试在修复前可复现，在修复后通过方向键、Enter、Tab、单条件删除和 Escape。

Windows runner 复测将同一测试复制到临时 `integration_test` 入口，使用 `IntegrationTestWidgetsFlutterBinding`、`onlyPumps` 和测试文本输入，移除组件测试的固定视口覆盖，再以 `flutter test --no-pub -d windows` 运行。Windows Debug 应用成功构建，42 项全部通过。测试框架注入提示导航、焦点和点击事件。
