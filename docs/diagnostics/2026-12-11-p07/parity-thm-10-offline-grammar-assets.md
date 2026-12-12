# parity-thm-10 随包离线语法资产（#252）

## 固定参考与资源清单

参考 Code OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 与 [P00 默认扩展清单](../../plans/vscode-builtin-manifests.json)。生成器逐项比对 51 个扩展的 89 条语法声明，使用固定版的 `vscode-textmate` 解析 Git 对象原始字节，逐条核对声明与文件的 scopeName。总计 84 个 scope、84 个语法文件、6,969,113 字节。共享的声明均保留，例如 `ini` 与 `properties` 共用 `source.ini`。另有 4 份源许可证与第三方声明。

随包目录 `assets/bundled_grammars` 中的 `catalog.json` 记录 scope、声明扩展、原始 manifest 与语法路径、资产路径、字节数、SHA-256、notice 路径、嵌入与注入定义及跨 scope include。13 条声明含 embeddedLanguages，5 条声明含 injectTo。逐项核对后记录 90 条未解析引用，其中 58 条指向随包范围外的 scope，20 条本地 rule 名、11 条嵌入语言 ID 和 1 条其他 scope 内的 rule 缺失。原始引用随资产保留，可据目录重查。

`BundledGrammarCatalog.read` 按需读取索引，`declarationsForScope` 和 `loadScope` 分别提供声明与字节。P08 负责注册、分词和 colorize 对拍。

## 产品复测

```sh
node tools/vscode-parity/generate-bundled-grammars.mjs <固定版检出目录> --check
bash scripts/build_core.sh
cd app
flutter test --no-pub test/bundled_grammars_test.dart
```

固定版生成检查需先安装其锁定的 `vscode-textmate` 依赖。生成器直接读取参考提交的 Git 对象，在 CRLF 和 LF 两种工作区配置下生成相同资产。

Release 的 Linux x64 / arm64 作业分别解包后，以空的 HOME、XDG 用户目录和只有 loopback 的网络命名空间启动实际发布二进制。用 `--bundled-grammar-probe text.html.basic <report.json>` 读取 HTML 与其引用闭包。归档验证器读取 `data/flutter_assets`，比对目录及每份 grammar/notice 的 SHA-256，并核对诊断 JSON 记录的 HTML、CSS、JavaScript、Python 和未解析项。作业还独立复验正常主窗与随包 Rust 核心加载。

Windows x64 Release 压缩后解包，在空用户目录启动 EXE，归档通过 84 个 grammar 与 4 份 notice 的哈希对照。HTML 诊断实际读取 8 个 scope，含两条注入语法。记录到 3 条未解析引用，分别是 JavaScript 的 `jsx-tags` 及两份 HTML 声明的 `smarty`。另从同一解包产物直接按 `source.js.regexp` 读取了带空格源文件名的 5,864 字节 plist grammar。Windows 复测使用本机网络，断网复测由 Linux Release 作业执行。

在独立空档案各启动一次 Windows #251 基线与 #252 候选，用 `mem-probe watch` 每秒采集进程树 Private Bytes，共 30 秒。基线的峰值和稳态分别为 229.5、214.9 MiB，候选分别为 230.6、222.9 MiB。该对照为单次采样。[历史 W2 空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 峰值 204.7 MiB、稳态 189.9 MiB。

隔离工作区的完整候选通过 bash init.sh，Flutter 415 个测试文件共 2906 项通过、9 项跳过。Rust 测试、Clippy、核心库构建、cargo fmt --check、Flutter 静态检查与 harness 100/100 均通过。GitNexus 将 Dart 入口标记为 CRITICAL，诊断入口和正常窗口分别复测。
