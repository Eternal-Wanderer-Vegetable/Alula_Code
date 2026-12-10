# parity-thm-05 TextMate scope 主题规则（#245）

## 固定参考与产品路径

固定 Code-OSS 提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的 Rust TextMate grammar 经 `vscode-textmate` 与 Oniguruma 生成 33 个词元、UTF-16 区间和外层到内层的 scope 栈。固定版主题加载器读入 Dark+ 和 Monokai 的规则，再由 `ColorThemeData.resolveScopes` 求值。用固定版同一个求值入口生成一组额外规则的结果和胜出下标。[Rust grammar](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/rust/syntaxes/rust.tmLanguage.json) · [固定版解析器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/themes/common/colorThemeData.ts) · [可复验夹具](../../../app/test/fixtures/textmate_scope_themes.json)

Alula 从现有 Rust tree-sitter 高亮捕获及其祖先节点生成 scope 栈。ABI 63 随每个词元提供捕获类别、UTF-16 区间与 scope 栈，版本与文本在同一 Rust 文档快照读取。正文与小地图依据活动主题重新计算，LSP 词元继续走现有分派。本次产品覆盖范围是 Rust tree-sitter 捕获，固定版 TextMate grammar 另用于上游对照。语法主题仅在打开有捕获结果的 Rust 文档时加载，窗口保存一份活动主题解析器及最多 256 项 scope 结果。Rust 对有序区间的 UTF-16 转换只向前扫描。

选择器按点号分隔的前缀匹配，复合名称组要求 scope 栈中有各相关项。评分按末项匹配的最深层及其名称长度排序，后来同分规则可以覆盖。前景和完整 fontStyle 分别求胜。缺省属性保留此前胜出项，空 fontStyle 显式恢复普通字重、普通字形并清除两种装饰。

## 对拍与 Windows 原生复测

固定版夹具共 99 个词元和规则组对照，包含函数定义嵌套、同分前景、缺省及无匹配、空字形覆盖、数组和逗号、组合与排除。额外规则组中 `demo` 的前景胜出下标为 3，字体重置胜出下标为 4。原生 Windows Debug runner 中，同一文档经默认主题和弦与主题选择器从 Dark+ 切至 Monokai，逐 UTF-16 位置复核 8 个实际 Rust 捕获的前景、字重、斜体及两种装饰，并确认焦点、文档标识、规范化正文和原始 BOM/CRLF 文件字节。动态库接口测试另用含 BOM、CRLF 和代理对的原始字符串检查范围、scope 栈与版本。

| Rust 捕获 | Dark+ 前景 / 字体规则 | Monokai 前景 / 字体规则 |
| --- | --- | --- |
| `// 🦀 theme` | `#6a9955` / — | `#88846f` / — |
| `fn` | `#569cd6` / — | `#f92672` / — |
| `demo` | `#dcdcaa` / — | `#a6e22e` / `15`（普通） |
| `let` | `#569cd6` / — | `#66d9ef` / `12`（斜体） |
| `"😀"` | `#ce9178` / — | `#e6db74` / — |
| `if`、`return` | `#c586c0` / — | `#f92672` / — |
| `true` | `#569cd6` / — | `#ae81ff` / — |

完整的前景和字体规则下标见夹具。额外将两套主题注入固定版 `vscode-textmate` 的 `tokenizeLine2`，解码每套主题实际语法渲染的 11 个相关区间，前景与字体位均和上表一致。Windows runner 两项通过，Dart 静态检查和普通 Windows Release 构建通过。GitNexus 对核心 ABI、正文与小地图入口标记 CRITICAL，共报告 13 个代码文件、17 个已有符号和 507 条可能影响的流程。FTS 扩展无法加载，实际调用经 FFI、输入版本、渲染和编辑回归核对。隔离工作区的完整候选补丁通过 bash init.sh，Flutter 408 个测试文件共 2891 项通过、8 项跳过。Rust 测试、Clippy、核心动态库构建、cargo fmt --check 和 harness 100/100 均通过。

```sh
node tools/vscode-parity/generate-textmate-scope-fixture.mjs <已构建的固定版目录> --check
bash scripts/build_core.sh
cargo test -p editor-core syntax_tokens_over_ffi
cd app
flutter test --no-pub test/parity_thm_05_textmate_scope_themes_test.dart
flutter test --no-pub -d windows integration_test/textmate_scope_themes_desktop_test.dart --dart-define=TEXTMATE_SCOPE_FIXTURE=<夹具绝对路径>
```

## 文档内存

以 Monokai 和相同的 4791 字节 Rust 文档独立启动 Windows Release，共 60 组来自固定版夹具的函数及注释。两个隔离会话均记录了 `sample.rs`。按进程树 Private Bytes 每秒采样，单次 30 秒，稳态取最后 40% 的中位数。

| Windows Release | 峰值 MiB | 稳态 MiB |
| --- | --- | --- |
| #244 基线，ABI 62 | 279.7 | 247.9 |
| #245 候选，ABI 63 | 285.0 | 254.5 |

同次对照观察到峰值增加 5.3 MiB，稳态增加 6.6 MiB。每个版本各运行一次，差值含构建间与运行间波动。[历史 W2 空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 峰值 204.7 MiB、稳态 189.9 MiB，采样场景为空窗。
