# parity-lng-02-color-docs · Markdown、数学与文档语法逐声明对拍

关联 [#397](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/397)、P08 / feat-030、LNG-02。固定 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。索引来自各扩展的 `package.json#/contributes/grammars`。

| 扩展 / 索引 | Scope | 输入中触发的规则 | 原始 / 跨行编辑后词元 |
|---|---|---|---:|
| markdown-basics / 0 | `text.html.markdown` | YAML 前置元数据、JavaScript 围栏及移过围栏边界的正文 | 26 / 28 |
| markdown-math / 0 | `text.html.markdown.math` | 独立数学语法中的注释、跨行 `\frac` 和参数括号 | 13 / 14 |
| markdown-math / 1 | `markdown.math.block` | 注入 Markdown 第 3–5 行的双美元跨行公式，移动关闭定界符 | 26 / 25 |
| markdown-math / 2 | `markdown.math.inline` | 注入 Markdown 第 3 行的行内公式，同行反引号保留字面 `$literal$`，编辑后公式移至第 4 行 | 14 / 15 |
| markdown-math / 3 | `markdown.math.codeblock` | 注入 Markdown 第 3–6 行的 `~~~math` 围栏，移动关闭边界 | 17 / 17 |
| latex / 0 | `text.tex` | 注释、控制序列与跨行宏定义 | 11 / 12 |
| latex / 1 | `text.tex.latex` | `equation` 环境、命令与数值，移动环境结束符 | 25 / 25 |
| latex / 2 | `text.bibtex` | 条目类型、引用键与跨行标题字段 | 24 / 25 |
| latex / 3 | `text.tex.markdown_latex_combined` | 同一文档的 Markdown 标题和加粗、LaTeX 环境 | 25 / 27 |
| latex / 4 | `source.cpp.embedded.latex` | LaTeX 第 2–6 行的 `minted` 环境，C++ 返回语句跨行 | 32 / 32 |
| restructuredtext / 0 | `source.rst` | 标题、`code-block` 指令内 Python 与缩进边界 | 13 / 17 |
| prompt-basics / 0 | `text.html.markdown.prompt` | `prompt` 的 YAML 前置元数据、段落和加粗 | 20 / 28 |
| prompt-basics / 1 | `text.html.markdown.prompt` | `instructions` 的 `applyTo` 前置元数据与 Markdown 链接 | 25 / 33 |
| prompt-basics / 2 | `text.html.markdown.prompt` | `chatagent` 的 `tools` 序列、前置元数据块标量与引用 | 24 / 32 |
| prompt-basics / 3 | `text.html.markdown.prompt` | `skill` 的前置元数据与 Markdown 列表 | 18 / 26 |
| 合计 | 15 条声明 | 15 组跨行编辑与撤销 | 313 / 356 |

参考生成器逐个移除三条 Markdown 数学注入和 LaTeX 的 C++ 直接引用，确认每次移除都会改变对应宿主的词元流。四条 `prompt-basics` 共用原始语法文件，各自验证独立语言 ID。原始和编辑结果使用 CRLF，Markdown 和行内数学样本包含代理对。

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

跨组件采集沿用 [#387 的环境变量与报告步骤](parity-lng-02-colors.md)。Windows x64 的 Rust 声明采集和 Flutter 主题解析全部吻合。本次 15 条全部通过，0 差异、0 未采集。共享报告为 51 通过、0 失败、38 待采集。

## N.2 回填

- 第 1–3 条。按声明索引验证 UTF-16、完整 scope 栈、词元语言及 Dark+、Monokai 主题。15 组增量编辑与撤销均与新建全文分词一致。Linux/macOS 实机交互、系统输入法和像素差分待验证。
- 第 4 条。夹具覆盖三条宿主注入和一条直接引用。固定版与现有分词实现一致，沿用 Rust ABI 69。完整门禁与精确提交的 CI 见 PR。
- 第 5–7 条。样本、移除贡献实验和配对快照在验证时运行，沿用 [#394 的有界增量分词入口及采样记录](parity-lng-02-color-web.md)。
- 第 8 条。里程碑、矩阵、功能清单、进度和交接已回填。
