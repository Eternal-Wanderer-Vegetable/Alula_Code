# Issue #118 创建、保存和重开 Search Editor

从 Search 复制当前结果到可保存的 `.code-search` 文档，写入查询、匹配开关、包含、排除和上下文参数。沿用固定版的查询转义、文件标题、匹配行与上下文行。用工作台现有保存、另存和重开路径。结果位置选择器会验证文件和匹配文本，并把源编辑器定位到 UTF-16 范围。取消保存后结果文档保持打开，损坏的查询头显示错误。

共享夹具使用 CRLF、Emoji、跨行正则和中文文件名。Windows 和 WSL2 固定版已编译序列化器验证正文及 UTF-16 预览坐标，写入实际 `.code-search` 文件后读回。Alula 用实际 ripgrep 生成结果，在工作台取消然后保存至临时文件，关闭并重开后逐项核对查询、范围、上下文和正文，再打开跨行命中及无效查询头。

## 复测

```powershell
node tools/vscode-parity/parity-src-12-editor.mjs E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub -j 1 test/parity_src_12_editor_test.dart test/parity_src_11_quick_text_test.dart test/parity_src_07_test.dart test/editor_tab_preview_test.dart
```

Windows `bash init.sh` 全绿，Flutter 2466 项通过、6 项跳过。入口置于现有工具栏后，上一切片的跨批尾部可见性回归通过。WSL2 专项 12 项通过。文档解析每次最多读 2 Mi UTF-16 单元，工作台至多缓存四个文档版本。原生 macOS、笔记本结果、外部 URI 及未采证的配置组合待验收。 [固定版序列化与读取](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/searchEditor/browser/searchEditorSerialization.ts)

Windows Dart AOT 以 500 条记录反复写读临时文件，使用 `mem-probe watch --duration 12 --interval 1` 采样。普通文本峰值 / 稳态 33.3 / 13.0 MiB，序列化、解析及查阅结果行 47.4 / 46.4 MiB。该夹具与完整窗口基线对应不同负载。 [空工作区基线](../../baselines/2026-10-26/alula-w2-empty.md)
