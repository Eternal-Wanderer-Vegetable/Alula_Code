# LNG-02 两轮着色对拍

[返回阶段账本](p08-stage-exit.md) · [采集规则](parity-lng-02-colors.md) · [声明索引](../../../app/assets/bundled_grammars/catalog.json) · [固定版样本](../../../tools/vscode-parity/parity-lng-02-colors.samples.json)

Windows x64，Alula `60f513b9`，Code-OSS `4bda7217`。原文通过 89/89（3,353 个词元），编辑后通过 89/89（3,344 个词元），两轮失败和未采集均为 0。表内保留报告中的声明 ID、scope、两轮通过的词元数量和不同根语法。`html/1` 表示 `extensions/html/package.json#/contributes/grammars/1`，序号从 0 开始。「同」表示该声明直接作根。两个输入共用同一套 89 条声明。

Rust 的 `collect_colorize_tokens` 对带 edited 的样本另验增量结果与重新分词、参考 scope、撤销和行复用。它导出的 JSON 只有原文 tokens。第二轮保留声明和根，将 edited 的 source、tokens 提为独立输入，再走 Rust、Flutter、逐字段比较。这样也核对了编辑后两个主题的实际解析结果。此处没有独立桌面窗口，桌面设备字段均为 `not-tested`。

## 复跑

按 [#387 的生成命令](parity-lng-02-colors.md#复跑) 从已有编译产物和锁定依赖的固定检出生成 reference.json。在项目根目录使用 PowerShell 7.3 或更高版本，`$out` 为存放 reference.json 的目录绝对路径，事先完成 build_core 和 Flutter 依赖准备。

~~~powershell
@'
const fs = require('node:fs');
const p = process.argv[2];
const r = JSON.parse(fs.readFileSync(p + '/reference.json'));
for (const c of Object.values(r.cases)) {
  if (!c.edited) throw Error(c.root);
  Object.assign(c, c.edited);
  delete c.edited;
}
fs.writeFileSync(p + '/edited.json', JSON.stringify(r));
'@ | node - $out
if ($LASTEXITCODE) { throw "缺少编辑样本" }
foreach ($name in 'reference','edited') {
  $env:ALULA_COLORIZE_REFERENCE = "$out/$name.json"
  $env:ALULA_COLORIZE_RUST_OUTPUT = "$out/$name-rust.json"
  $env:ALULA_COLORIZE_ALULA_OUTPUT = "$out/$name-alula.json"
  cargo test -p editor-lang collect_colorize_tokens
  if ($LASTEXITCODE) { throw "Rust $name" }
  Push-Location app
  try {
    flutter test --no-pub test/parity_lng_02_colors_test.dart
    if ($LASTEXITCODE) { throw "Flutter $name" }
  } finally { Pop-Location }
  node tools/vscode-parity/compare-textmate-colorize.mjs $env:ALULA_COLORIZE_REFERENCE $env:ALULA_COLORIZE_ALULA_OUTPUT "$out/$name-report.json"
  if ($LASTEXITCODE) { throw "compare $name" }
}
Remove-Item Env:ALULA_COLORIZE_REFERENCE, Env:ALULA_COLORIZE_RUST_OUTPUT, Env:ALULA_COLORIZE_ALULA_OUTPUT
~~~

## 按声明核对

| 声明 | scope | 取样根 | 原文通过 | 编辑后通过 |
|---|---|---|---:|---:|
| `bat/0` | `source.batchfile` | 同 | 40 | 42 |
| `clojure/0` | `source.clojure` | 同 | 44 | 45 |
| `coffeescript/0` | `source.coffee` | 同 | 49 | 49 |
| `cpp/0` | `source.c` | 同 | 44 | 46 |
| `cpp/1` | `source.cpp.embedded.macro` | cpp/2 | 44 | 46 |
| `cpp/2` | `source.cpp` | 同 | 54 | 39 |
| `cpp/3` | `source.c.platform` | 同 | 5 | 5 |
| `cpp/4` | `source.cuda-cpp` | 同 | 66 | 65 |
| `csharp/0` | `source.cs` | 同 | 72 | 54 |
| `css/0` | `source.css` | 同 | 37 | 33 |
| `dart/0` | `source.dart` | 同 | 59 | 60 |
| `diff/0` | `source.diff` | 同 | 23 | 26 |
| `docker/0` | `source.dockerfile` | 同 | 45 | 55 |
| `dotenv/0` | `source.dotenv` | 同 | 19 | 17 |
| `fsharp/0` | `source.fsharp` | 同 | 47 | 28 |
| `git-base/0` | `text.git-commit` | 同 | 17 | 21 |
| `git-base/1` | `text.git-rebase` | 同 | 16 | 16 |
| `git-base/2` | `source.ignore` | 同 | 7 | 7 |
| `go/0` | `source.go` | 同 | 40 | 35 |
| `groovy/0` | `source.groovy` | 同 | 52 | 53 |
| `handlebars/0` | `text.html.handlebars` | 同 | 33 | 29 |
| `hlsl/0` | `source.hlsl` | 同 | 33 | 20 |
| `html/0` | `text.html.basic` | 同 | 35 | 38 |
| `html/1` | `text.html.derivative` | 同 | 45 | 56 |
| `ini/0` | `source.ini` | 同 | 9 | 15 |
| `ini/1` | `source.ini` | 同 | 9 | 15 |
| `java/0` | `source.java` | 同 | 62 | 41 |
| `javascript/0` | `source.js.jsx` | 同 | 46 | 40 |
| `javascript/1` | `source.js` | 同 | 54 | 59 |
| `javascript/2` | `source.js.regexp` | 同 | 24 | 24 |
| `json/0` | `source.json` | 同 | 46 | 48 |
| `json/1` | `source.json.comments` | 同 | 22 | 12 |
| `json/2` | `source.json.lines` | 同 | 54 | 67 |
| `json/3` | `source.json.comments.snippets` | 同 | 71 | 73 |
| `julia/0` | `source.julia` | 同 | 45 | 48 |
| `latex/0` | `text.tex` | 同 | 11 | 12 |
| `latex/1` | `text.tex.latex` | 同 | 25 | 25 |
| `latex/2` | `text.bibtex` | 同 | 24 | 25 |
| `latex/3` | `text.tex.markdown_latex_combined` | 同 | 25 | 27 |
| `latex/4` | `source.cpp.embedded.latex` | latex/1 | 32 | 32 |
| `less/0` | `source.css.less` | 同 | 46 | 26 |
| `log/0` | `text.log` | 同 | 27 | 26 |
| `lua/0` | `source.lua` | 同 | 25 | 19 |
| `make/0` | `source.makefile` | 同 | 40 | 43 |
| `markdown-basics/0` | `text.html.markdown` | 同 | 26 | 28 |
| `markdown-math/0` | `text.html.markdown.math` | 同 | 13 | 14 |
| `markdown-math/1` | `markdown.math.block` | markdown-basics/0 | 26 | 25 |
| `markdown-math/2` | `markdown.math.inline` | markdown-basics/0 | 14 | 15 |
| `markdown-math/3` | `markdown.math.codeblock` | markdown-basics/0 | 17 | 17 |
| `objective-c/0` | `source.objc` | 同 | 51 | 52 |
| `objective-c/1` | `source.objcpp` | 同 | 53 | 54 |
| `perl/0` | `source.perl` | 同 | 37 | 41 |
| `perl/1` | `source.perl.6` | 同 | 22 | 19 |
| `php/0` | `source.php` | 同 | 29 | 22 |
| `php/1` | `text.html.php` | 同 | 40 | 38 |
| `powershell/0` | `source.powershell` | 同 | 50 | 38 |
| `prompt-basics/0` | `text.html.markdown.prompt` | 同 | 20 | 28 |
| `prompt-basics/1` | `text.html.markdown.prompt` | 同 | 25 | 33 |
| `prompt-basics/2` | `text.html.markdown.prompt` | 同 | 24 | 32 |
| `prompt-basics/3` | `text.html.markdown.prompt` | 同 | 18 | 26 |
| `pug/0` | `text.pug` | 同 | 29 | 20 |
| `python/0` | `source.python` | 同 | 53 | 54 |
| `python/1` | `source.regexp.python` | 同 | 35 | 35 |
| `r/0` | `source.r` | 同 | 33 | 34 |
| `razor/0` | `text.html.cshtml` | 同 | 42 | 37 |
| `restructuredtext/0` | `source.rst` | 同 | 13 | 17 |
| `ruby/0` | `source.ruby` | 同 | 38 | 44 |
| `rust/0` | `source.rust` | 同 | 71 | 64 |
| `scss/0` | `source.css.scss` | 同 | 59 | 64 |
| `scss/1` | `source.sassdoc` | 同 | 26 | 26 |
| `search-result/0` | `text.searchResult` | 同 | 52 | 52 |
| `shaderlab/0` | `source.shaderlab` | 同 | 63 | 61 |
| `shellscript/0` | `source.shell` | 同 | 34 | 49 |
| `sql/0` | `source.sql` | 同 | 32 | 26 |
| `swift/0` | `source.swift` | 同 | 39 | 40 |
| `typescript-basics/0` | `source.ts` | 同 | 70 | 70 |
| `typescript-basics/1` | `source.tsx` | 同 | 79 | 81 |
| `typescript-basics/2` | `documentation.injection.ts` | typescript-basics/0 | 64 | 66 |
| `typescript-basics/3` | `documentation.injection.js.jsx` | javascript/1 | 56 | 58 |
| `vb/0` | `source.asp.vb.net` | 同 | 79 | 85 |
| `xml/0` | `text.xml` | 同 | 39 | 30 |
| `xml/1` | `text.xml.xsl` | 同 | 62 | 62 |
| `yaml/0` | `source.yaml` | 同 | 36 | 45 |
| `yaml/1` | `source.yaml.1.3` | 同 | 32 | 35 |
| `yaml/2` | `source.yaml.1.2` | 同 | 29 | 30 |
| `yaml/3` | `source.yaml.1.1` | yaml/2 | 25 | 36 |
| `yaml/4` | `source.yaml.1.0` | yaml/2 | 30 | 33 |
| `yaml/5` | `source.yaml.embedded` | 同 | 15 | 15 |
| `yaml/6` | `source.yaml` | 同 | 30 | 31 |
