# parity-lng-02-color-tools · 构建、版本控制与搜索结果逐声明对拍

关联 [#401](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/401)、P08 / feat-030、LNG-02。固定 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。索引来自各扩展的 `package.json#/contributes/grammars`。

| 扩展 / 索引 | Scope | 输入中触发的规则 | 原始 / 跨行编辑后词元 |
|---|---|---|---:|
| docker / 0 | `source.dockerfile` | 阶段别名、`RUN` 续行、JSON 风格 `CMD` 的双引号字符串 | 45 / 55 |
| make / 0 | `source.makefile` | 变量定义续行、目标及依赖、配方续行与函数调用 | 40 / 43 |
| diff / 0 | `source.diff` | unified diff 文件头、区段头、增删行与有前缀的冲突标记 | 23 / 26 |
| git-base / 0 | `text.git-commit` | 提交标题、文件状态元数据和 Git 提交消息末尾的内嵌 diff | 17 / 21 |
| git-base / 1 | `text.git-rebase` | 动作、提交摘要、注释、`exec` 与 `break`，编辑重排命令 | 16 / 16 |
| git-base / 2 | `source.ignore` | 路径、双星通配、否定、转义井号及移动注释 | 7 / 7 |
| log / 0 | `text.log` | 时间戳、数字以及 TRACE、INFO、DEBUG、WARN、ERROR 级别，编辑拆分时间戳和级别 | 27 / 26 |
| search-result / 0 | `text.searchResult` | 查询转义、参数、路径、匹配行与上下文行，TypeScript 块注释跨结果行着色 | 52 / 52 |
| 合计 | 8 条声明 | 8 组跨行编辑与撤销 | 227 / 246 |

固定版对补丁中带 `+` 或 `-` 前缀的冲突标记沿用增删行 scope，裸 `<<<<<<<` 留在根 scope。Git 提交样本从第 7 行开始通过 `text.git-commit` 引用 `source.diff`，搜索结果从第 6 行的 `.ts` 路径进入对应的 TypeScript 规则。样本使用 CRLF，并覆盖补丁、提交消息、日志和搜索结果中的代理对。

原有 Rust 逐行分词在 Git 提交消息进入 diff 后，把该规则的 `\z` 当成当前行末尾。下一行的区段头和增删行因此重新落入提交正文。固定版 `vscode-textmate` 将该锚点编译为 `$(?!\n)(?<!\n)`，虚拟换行处不退出。Alula 在加载 `text.git-commit` 时应用同样的变换，固定版资产保持字节原样。增量编辑和撤销复跑验证区段头与后续增删行都归属内嵌 diff。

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

跨组件采集沿用 [#387 的环境变量与报告步骤](parity-lng-02-colors.md)。Windows x64 的 Rust 声明采集和 Flutter 主题解析全部吻合。本次 8 条通过，0 差异、0 未采集。共享报告累计 89 条声明通过、0 失败、0 待采集。

## N.2 回填

- 第 1–3 条。按声明索引验证 UTF-16、完整 scope 栈、词元语言及 Dark+、Monokai 主题。8 组增量编辑与撤销均与新建全文分词一致。Linux/macOS 实机交互、系统输入法和像素差分待验证。
- 第 4 条。Git 提交内嵌 diff 的加载适配位于 `crates/editor-lang/src/bundled_textmate.rs`。Rust ABI 69 沿用现有接口。完整门禁与精确提交的 CI 见 PR。
- 第 5–7 条。样本和配对快照在验证时运行，沿用 [#394 的有界增量分词入口及采样记录](parity-lng-02-color-web.md)。
- 第 8 条。里程碑、矩阵、功能清单、进度和交接已回填。
