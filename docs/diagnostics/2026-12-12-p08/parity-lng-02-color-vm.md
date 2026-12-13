# parity-lng-02-color-vm · 托管语言与函数式语言语法逐声明对拍

关联 [#400](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/400)、P08 / feat-030、LNG-02。固定 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。索引来自各扩展的 `package.json#/contributes/grammars`。

| 扩展 / 索引 | Scope | 输入中触发的规则 | 原始 / 跨行编辑后词元 |
|---|---|---|---:|
| clojure / 0 | `source.clojure` | 函数定义、跨行文档字符串、向量、映射及条件关键字 | 44 / 45 |
| csharp / 0 | `source.cs` | 嵌套类与泛型、移动块注释结束位置后重新着色、字符串插值 | 72 / 54 |
| dart / 0 | `source.dart` | 嵌套块注释、`List<Map<...>>` 与三引号字符串表达式插值 | 59 / 60 |
| fsharp / 0 | `source.fsharp` | 嵌套注释、泛型记录及 `let` 和 `letdown` 的边界 | 47 / 28 |
| groovy / 0 | `source.groovy` | 嵌套类、跨行 GString 的嵌入表达式及变量插值 | 52 / 53 |
| java / 0 | `source.java` | 泛型嵌套类型、块注释边界及 `class` 和 `classy` 的边界 | 62 / 41 |
| vb / 0 | `source.asp.vb.net` | 嵌套类、声明跨行续写和括号转义名称的固定版着色 | 79 / 85 |
| 合计 | 7 条声明 | 7 组跨行编辑与撤销 | 415 / 366 |

固定版将 Java `classy` 和 F# `letdown` 标为变量。VB 样本的 `[Class]` 中 `Class` 仍取 `storage.type.asp`，VB 和 F# 这两条样本的插值正文仍取其普通双引号字符串 scope。C#、Dart 和 Groovy 样本分别断言固定版的插值 scope。这七条声明没有 `injectTo`，Groovy 的嵌入表达式来自它自己的语法。样本使用 CRLF，六条输入另覆盖代理对。

[固定版扩展](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions) · [输入与规则断言](../../../tools/vscode-parity/parity-lng-02-colors.samples.json) · [原文及编辑后的固定版快照](../../../app/test/fixtures/parity_lng_02_colors.json)

## 复跑

```sh
node tools/vscode-parity/generate-textmate-scope-fixture.mjs <built-fixed-checkout> --colorize \
  tools/vscode-parity/parity-lng-02-colors.samples.json /absolute/path/reference.json
cargo test -p editor-lang collect_colorize_tokens
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_02_colors_test.dart)
node --test tools/vscode-parity/compare-textmate-colorize.test.mjs
```

跨组件采集沿用 [#387 的环境变量与报告步骤](parity-lng-02-colors.md)。Windows x64 的 Rust 声明采集和 Flutter 主题解析全部吻合。本次 7 条通过，0 差异、0 未采集。共享报告为 81 通过、0 失败、8 待采集。

## N.2 回填

- 第 1–3 条。逐声明验证 UTF-16、完整 scope 栈、词元语言及 Dark+、Monokai 主题。7 组增量编辑与撤销均与新建全文分词一致。Linux/macOS 实机交互、系统输入法和像素差分待验证。
- 第 4 条。固定版与现有分词实现一致，沿用 Rust ABI 69。完整门禁与精确提交的 CI 见 PR。
- 第 5–7 条。样本和配对快照在验证时运行，沿用 [#394 的有界增量分词入口及采样记录](parity-lng-02-color-web.md)。
- 第 8 条。里程碑、矩阵、功能清单、进度和交接已回填。
