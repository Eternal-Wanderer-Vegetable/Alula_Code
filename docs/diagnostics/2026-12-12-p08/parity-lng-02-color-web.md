# parity-lng-02-color-web · 网页模板与样式的逐声明对拍

关联 [#394](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/394)、P08 / feat-030、LNG-02。固定 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。下表的索引是各扩展 `package.json#/contributes/grammars` 的声明位置。

| 扩展 / 索引 | Scope | 输入中触发的规则 | 原始 / 跨行编辑后词元 |
|---|---|---|---:|
| html / 0 | `text.html.basic` | 样式块中 CSS 选择器、注释和 HTML 属性 | 35 / 38 |
| html / 1 | `text.html.derivative` | 宿主标签、JavaScript 脚本和 CSS，脚本新增跨行正则 | 45 / 56 |
| css / 0 | `source.css` | 伪类、URL 及跨行注释 | 37 / 33 |
| scss / 0 | `source.css.scss` | SassDoc 三斜杠注释、`@example scss`、变量与嵌套父选择器 | 59 / 64 |
| scss / 1 | `source.sassdoc` | 独立 SassDoc 中的类型、参数和示例块；宿主入口另见 scss / 0 的文件起始注释 | 26 / 26 |
| less / 0 | `source.css.less` | 变量、mixin、嵌套选择器和注释结束标记 | 46 / 26 |
| handlebars / 0 | `text.html.handlebars` | 条件块、partial、属性插值及跨行模板注释 | 33 / 29 |
| pug / 0 | `text.pug` | 缩进块、标签插值、脚本及无输出注释 | 29 / 20 |
| razor / 0 | `text.html.cshtml` | C# 指令、条件和隐式表达式、JavaScript 及 Razor 注释 | 42 / 37 |
| php / 0 | `source.php` | 类型化形参、函数、跨行注释及 return | 29 / 22 |
| php / 1 | `text.html.php` | HTML 宿主中的 PHP 开闭标记、短回显及单行到跨行嵌入 | 40 / 38 |
| 合计 | 11 条声明 | 11 组编辑与撤销 | 421 / 389 |

以上范围在 Windows x64 的 Rust 采集、Flutter 主题解析和固定版差异报告中实测通过。原始状态和编辑状态比较完整 scope 栈、UTF-16 范围、词元语言以及 Dark+、Monokai 的前景与字形。Rust 用同一增量文档执行 11 组原文→跨行编辑→撤销，对照每个阶段的新建全文分词，并验证重分词行数低于新建文档。工作台另用真正打开的 HTML 文件执行跨行脚本编辑和编辑器撤销，比较 ABI 返回的完整词元流，并校验磁盘上的 BOM 和 CRLF 字节。

## SassDoc 修复

SassDoc 独立冷加载首次出现差异的词元为索引 22、UTF-16 偏移 77。固定版在示例文本外保留 `source.embedded.css.scss` 标记，Alula 原先预载并展开了只在捕获规则引用的 SCSS 语法。目录保留所有原始引用，并登记六个含捕获组专用引用的 scope。Rust 冷加载跳过这些预载请求，捕获组仍可使用由其他规则加载的语法。SCSS 宿主开头的 SassDoc `@example` 样本对照了后一条路径。八个扩展的 11 条声明都以各自索引登记。

[固定版语法目录](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions) · [样本与规则断言](../../../tools/vscode-parity/parity-lng-02-colors.samples.json) · [固定版词元快照](../../../app/test/fixtures/parity_lng_02_colors.json) · [HTML 工作台撤销](../../../app/test/parity_lng_02_color_web_test.dart)

## 复跑

```sh
node tools/vscode-parity/generate-bundled-grammars.mjs <built-fixed-checkout> --check
node tools/vscode-parity/generate-textmate-scope-fixture.mjs <built-fixed-checkout> --colorize \
  tools/vscode-parity/parity-lng-02-colors.samples.json /absolute/path/reference.json
cargo test -p editor-lang
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_02_colors_test.dart \
  test/parity_lng_02_color_web_test.dart test/parity_lng_02_grammar_test.dart)
node --test tools/vscode-parity/compare-textmate-colorize.test.mjs
```

跨组件采集沿用 [#387 的环境变量与报告步骤](parity-lng-02-colors.md)。本次共享目录报告 14 通过、0 失败、75 待采集，其中 #394 的 11 条全部通过，0 差异、0 未采集。实际桌面设备、Linux/macOS 系统输入法和像素差分待验证。

## N.2 回填

- 第 1–3 条。11 条声明逐行登记，有实际规则触发断言。样本覆盖多行注释、HTML 脚本和样式、模板插值、PHP 开闭标记以及 BOM、CRLF 和代理对。
- 第 4 条。使用 ABI 69 和已有增量分词入口。固定目录重建、Rust 采集、Flutter 主题、HTML 编辑撤销和报告测试已复测。完整门禁和精确提交的 CI 见 PR。
- 第 5–7 条。Windows x64 使用同一份 44,640 UTF-16 HTML、每进程 28 次嵌入 JavaScript 点查询，两个基线进程与两个候选进程交替采样。基线的后续中位数为 8.289–12.153 ms，候选为 8.291–8.552 ms。进程树 Private Bytes 峰值分别为 18.8–19.1 MiB 和 17.6–19.5 MiB。间隔 0.2 秒，每进程 16–17 个样本。该采样包含 Python 驱动及 DLL，完整编辑器场景见[历史基线](../../baselines/2026-10-26/README.md)。
- 第 8 条。里程碑、矩阵、功能清单、进度和交接已回填。
