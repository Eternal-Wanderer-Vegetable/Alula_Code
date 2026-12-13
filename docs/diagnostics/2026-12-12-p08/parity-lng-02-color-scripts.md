# parity-lng-02-color-scripts · 脚本与数据分析语法逐声明对拍

关联 [#399](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/399)、P08 / feat-030、LNG-02。固定 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。索引来自各扩展的 `package.json#/contributes/grammars`。

| 扩展 / 索引 | Scope | 输入中触发的规则 | 原始 / 跨行编辑后词元 |
|---|---|---|---:|
| bat / 0 | `source.batchfile` | 参数、延迟展开、条件分组与插入符续行 | 40 / 42 |
| lua / 0 | `source.lua` | 带等号的长括号串及越过关闭边界的语句 | 25 / 19 |
| perl / 0 | `source.perl` | 插值 heredoc、变量和 `qr` 正则 | 37 / 41 |
| perl / 1 | `source.perl.6` | Raku 的 `qq:to` heredoc、变量与移动关闭标签 | 22 / 19 |
| powershell / 0 | `source.powershell` | 可展开 here-string、嵌套子表达式、属性引用和 `-match` | 50 / 38 |
| shellscript / 0 | `source.shell` | Bash heredoc 内嵌套参数展开，编辑增加命令替换 | 34 / 49 |
| python / 0 | `source.python` | 三引号 f-string、格式说明和 `re.compile` 的命名组 | 53 / 54 |
| python / 1 | `source.regexp.python` | 独立正则语法的扩展模式、跨行分组、命名反向引用及量词 | 35 / 35 |
| r / 0 | `source.r` | 原始字符串中的正则文本，移动关闭边界并保留后续 `grepl` | 33 / 34 |
| ruby / 0 | `source.ruby` | 缩进 heredoc、插值与 `%r` 正则中的分组 | 38 / 44 |
| julia / 0 | `source.julia` | 原生三引号插值，第 5–8 行 `py` 字符串内嵌 Python；编辑增加一行 Python 注释 | 45 / 48 |
| 合计 | 11 条声明 | 11 组跨行编辑与撤销 | 412 / 423 |

Python 文件内的正则使用 `source.python` 的本地仓库规则，独立的 `source.regexp.python` 使用自己的声明和输入。Julia 的 `py` 字符串直接引用 Python，词元语言切换为 `python`。参考生成器临时移除该引用的目标后，Julia 宿主词元流发生变化。所有样本使用 CRLF，七条输入另覆盖代理对。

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

复跑 Julia 的 Python 引用实验时，临时样本只保留 `extensions/python/package.json#/contributes/grammars/0` 键，复用 `julia-interpolation-python` 的输入和规则断言，`host` 设为 `extensions/julia/package.json#/contributes/grammars/0`。生成器校验移除 Python 贡献前后的词元流。

跨组件采集沿用 [#387 的环境变量与报告步骤](parity-lng-02-colors.md)。Windows x64 的 Rust 声明采集和 Flutter 主题解析全部吻合。本次 11 条通过，0 差异、0 未采集。共享报告为 74 通过、0 失败、15 待采集。

## N.2 回填

- 第 1–3 条。按声明索引验证 UTF-16、完整 scope 栈、词元语言及 Dark+、Monokai 主题。11 组增量编辑与撤销均与新建全文分词一致。Linux/macOS 实机交互、系统输入法和像素差分待验证。
- 第 4 条。固定版与现有分词实现一致，沿用 Rust ABI 69。完整门禁与精确提交的 CI 见 PR。
- 第 5–7 条。样本、移除贡献实验和配对快照在验证时运行，沿用 [#394 的有界增量分词入口及采样记录](parity-lng-02-color-web.md)。
- 第 8 条。里程碑、矩阵、功能清单、进度和交接已回填。
