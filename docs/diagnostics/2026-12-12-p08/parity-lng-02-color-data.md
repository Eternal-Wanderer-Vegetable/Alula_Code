# parity-lng-02-color-data · 配置与结构化数据的逐声明对拍

关联 [#396](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/396)、P08 / feat-030、LNG-02。固定 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。索引来自各扩展的 `package.json#/contributes/grammars`。

| 扩展 / 索引 | Scope | 输入中触发的规则 | 原始 / 跨行编辑后词元 |
|---|---|---|---:|
| json / 0 | `source.json` | Unicode、制表符与引号转义，跨行数组 | 46 / 48 |
| json / 1 | `source.json.comments` | 跨行块注释、行注释及字符串转义 | 22 / 12 |
| json / 2 | `source.json.lines` | 独立行记录、嵌套对象及转义引号 | 54 / 67 |
| json / 3 | `source.json.comments.snippets` | 片段占位符、选项、命名变量与多行 body 数组 | 71 / 73 |
| yaml / 0 | `source.yaml` | Docker Compose 端口序列、字符串转义及环境变量的块标量 | 36 / 45 |
| yaml / 1 | `source.yaml.1.3` | 1.3 指令、16 位 Unicode 转义及多行标量 | 32 / 35 |
| yaml / 2 | `source.yaml.1.2` | 1.2 指令、单引号转义及折叠标量 | 29 / 30 |
| yaml / 3 | `source.yaml.1.1` | 1.2 宿主第 1 行的 1.1 指令、八进制值、锚点和别名 | 25 / 36 |
| yaml / 4 | `source.yaml.1.0` | 1.2 宿主第 1 行的 1.0 指令、文档边界与块序列 | 30 / 33 |
| yaml / 5 | `source.yaml.embedded` | 文档分隔符、带 chomping 标记的多行字面标量 | 15 / 15 |
| yaml / 6 | `source.yaml` | 多文档流、注释、文档起止符与多行标量 | 30 / 31 |
| xml / 0 | `text.xml` | XML 属性、实体、CDATA 边界及其后的标签 | 39 / 30 |
| xml / 1 | `text.xml.xsl` | 命名空间、模板和跨行 `select` 属性 | 62 / 62 |
| ini / 0 | `source.ini` | INI 的分号注释、标题和键值，编辑增添第二节 | 9 / 15 |
| ini / 1 | `source.ini` | Properties 的共享语法和独立语言映射，同样验证第二节 | 9 / 15 |
| dotenv / 0 | `source.dotenv` | 赋值、注释、变量插值和跨行引号 | 19 / 17 |
| sql / 0 | `source.sql` | DML、引号中的标识符与字符串、跨行注释 | 32 / 26 |
| 合计 | 17 条声明 | 17 组跨行编辑与撤销 | 560 / 590 |

固定版从 1.2 的指令规则载入 1.0 与 1.1 的版本贡献。分别移除对应依赖后，固定版的宿主词元流发生变化。1.0/1.1 的独立冷加载样本只得到注释与无效输入 scope，表中使用实际能触发版本规则的入口。INI 与 Properties、Docker Compose 与 YAML 各自保留声明记录和语言断言。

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

跨组件采集沿用 [#387 的环境变量与报告步骤](parity-lng-02-colors.md)。Windows x64 的 Rust 声明采集和 Flutter 主题解析全部吻合。本次 17 条均通过，0 差异、0 未采集。共享报告为 37 通过、0 失败、52 待采集。

## N.2 回填

- 第 1–3 条。按声明索引验证 UTF-16、完整 scope 栈、词元语言及 Dark+、Monokai 主题。17 组增量编辑与撤销均与新建全文分词一致。Linux/macOS 实机交互、系统输入法和像素差分待验证。
- 第 4 条。固定版夹具支持验证直接语法引用和声明注入两种宿主关系。Rust ABI 69 沿用现有接口。完整门禁与精确提交的 CI 见 PR。
- 第 5–7 条。样本、移除依赖实验和配对快照在验证时运行，沿用 [#394 的有界增量分词入口及采样记录](parity-lng-02-color-web.md)。
- 第 8 条。里程碑、矩阵、功能清单、进度和交接已回填。
