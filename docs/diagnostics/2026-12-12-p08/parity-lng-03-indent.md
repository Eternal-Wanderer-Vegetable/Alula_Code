# parity-lng-03-indent · 语言词边界、缩进与折叠

关联 [#390](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/390)、P08 / feat-030、LNG-03。固定 Code-OSS 版本为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。

[随附规则表](../../../app/lib/editor/bundled_language_editing.g.dart)含 75 条语言规则。固定版解析得到 26 条自定义词边界、29 条缩进配置、29 条含 Enter 规则的语言与 45 条折叠配置。词边界接受 UTF-16 偏移，缺失或无效词规则使用缺省词边界；无缩进规则时 Enter 按当前策略保留或禁用缩进，显式重缩进保持正文。无效折叠标记回退到缩进范围。

| 固定版贡献 | 实现入口 | Windows x64 实测 |
|---|---|---|
| `getWordAtText` 和 `wordPattern` | [规则执行](../../../app/lib/editor/language_document_rules.dart)接入鼠标双击与从光标填充查找。 | HTML 为 `data-café` 选中完整词，纯文本在连字符处断开。组合字符、代理对、无配置和无效正则通过固定版样本。 |
| `OnEnterSupport`、`getInheritIndentForLine`、`editor.autoIndent` | 工作台的现有 Enter 事务读取同一份有效语言配置，包括前行条件、括号、追加与删除。 | HTML 成对标签将光标置于中间缩进行。Rust 的注释、嵌套括号与跨空行继承通过。设置热改为 `none` 后只插入换行。分屏和撤销恢复原始输入与光标。 |
| `getReindentEditOperations` 和两条重缩进命令 | [Rust 行计划](../../../crates/editor-lang/src/configured_lines.rs)计算目标缩进列，既有工作台事务更新 Rust 权威文档。 | HTML 整文档四层文本、选中行前置上下文、Rust 嵌套和无规则空操作对拍。两次撤销按顺序恢复选区及原文。 |
| `IndentRangeProvider`、offSide、区域标记、结构范围 | 编辑器优先使用该模式实际提供的结构范围；无可用结构结果或 `editor.foldingStrategy=indentation` 时调用 Rust 配置回退。 | HTML 区域包括结束标记；Python 与纯文本对空行取不同边界。Rust 结构符号在自动模式优先，切换缩进模式后显示区域。切换语言丢弃旧折叠而保留文本。 |

[固定版语言配置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/common/languages/languageConfigurationRegistry.ts) · [固定版重缩进](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/indentation/common/indentation.ts) · [固定版折叠](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/folding/browser/indentRangeProvider.ts)

## 复跑

```sh
node tools/vscode-parity/generate-bundled-language-editing.mjs <built-fixed-checkout> --check
node tools/vscode-parity/parity-lng-03-indent.mjs <built-fixed-checkout> --check
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_lng_03_indent_test.dart test/workbench_smart_enter_test.dart \
  test/editor_folding_test.dart test/workbench_indentation_conversion_test.dart \
  test/workbench_word_navigation_test.dart test/workbench_cross_window_line_selection_test.dart
```

## N.2 回填

- 第 1–3 条。固定版独立生成 6 个选词、8 个 Enter、3 个重缩进、3 个折叠样本。[工作台和 FFI 测试](../../../app/test/parity_lng_03_indent_test.dart)复用夹具，另外核对 JavaScript 正则解析回退、真实 Rust 动态库、所选行入口、热设与折叠状态。两条原有 Rust Enter 断言按固定版更新。
- 第 4 条。ABI 双端匹配 67。Rust 与 Flutter 全量门禁、静态分析和精确提交的 CI 见交付 PR。GitNexus 将回车和共享编辑组件标为 HIGH、FFI 桥标为 CRITICAL；回归覆盖编辑入口、分屏、选词和原生库工作路径。
- 第 5–7 条。计划最多使用 4,096 行和 256 Ki UTF-16 输入；回车回看最多 16 行，单行配置匹配最多 2,048 UTF-16 单元。折叠保留现有防抖与文档版本检查，语言或策略变化清除旧范围。超限重缩进取消，窗口外折叠、嵌入语言与完整语法 token 的逐场景对拍仍待验证。原生系统按键、IME 和像素差分未验收，桌面启动资源采样与口径见交付 PR。
- 第 8 条。里程碑、功能矩阵、功能清单、进度及交接已同步。
