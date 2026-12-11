# parity-thm-05 编辑视图的 TextMate 语法和定制（#253）

## 固定参考与产品入口

固定参考是 Code OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的 JSONC grammar、Dark+ 和 Monokai。对照生成器用固定版主题的 `setCustomTokenColors` 与 `vscode-textmate` 的 `tokenizeLine`、`tokenizeLine2` 分别读取完整 scope 栈与最终颜色、字形位。[固定版主题设置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/themes/common/colorThemeData.ts) · [JSONC grammar](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/json/syntaxes/JSONC.tmLanguage.json) · [对拍夹具](../../../app/test/fixtures/editor_textmate_customizations.json)

Rust 按文档 URI 对 `.jsonc` 使用 #252 随附的原始语法。使用 `syntactic` 0.2.0 的 TextMate 分词器，关闭其自带 grammar 功能，每行沿用上一行状态。FFI ABI 63 沿用同一套版本化 UTF-16 区间与 scope 字符串。普通文件打开、还原和编辑继续走现有语法刷新路径。Rust 文档使用 tree-sitter 捕获。LSP 词元在文档版本和输入窗口匹配时优先。局部语法刷新只为未挂接语言服务的文档补登记 URI，避免取消已挂接服务的在途请求。P08 LNG-02 负责其余 grammar 的注册及逐语言验收。[分词器 API](https://docs.rs/syntactic/latest/syntactic/)

设置热加载后按当前窗口配置重新编译活动主题的 TextMate 规则。七组短写按固定版顺序展开，接着读取 `textMateRules`。命中的主题限定项按声明顺序合并，数组规则按顺序连接。最终前景和完整 `fontStyle` 按 scope 匹配分别求胜。主编辑器和小地图使用同一个样式入口。

## 逐位置复测

同一份含 BOM、CRLF、两处代理对和嵌套对象的原始 JSONC 文件参与四种状态。逐 UTF-16 位置检查全部 8 个标记的 scope 栈、前景及四种字形位，下面列出因配置或编辑改变的部分位置。

| 状态 | 行注释 `record` | 对象属性 `outer` | 数字所在位置 `42` |
| --- | --- | --- | --- |
| Dark+ 使用全局规则 | `#217f78` 斜体 | `#9cdcfe` | `#219567` 粗体、下划线 |
| Monokai 使用主题限定规则 | `#ca943d` 下划线 | `#308bc8` 斜体 | `#df8444` 斜体、删除线 |
| 删除块注释闭合符 | `#ca943d` 下划线 | `#308bc8` 斜体 | `#ca943d` 下划线 |
| 热删除定制 | `#88846f` | `#66d9ef` 斜体 | `#88846f` |

编辑后 `42` 与 `true` 落在未闭合的块注释 scope。主题切换、删除定制和编辑发生在同一文档。保存后重新读取磁盘字节，内容对应编辑后的版本，编码标记和 CRLF 行尾保留。Rust 单测另直接核对含 BOM、CRLF 和代理对的原始分词区间。

## 复测

```sh
node tools/vscode-parity/generate-textmate-scope-fixture.mjs <已构建的固定版> --check
bash scripts/build_core.sh
cargo test -p editor-lang packaged_jsonc_keeps_utf16_offsets_with_bom_crlf_and_surrogate_pair
cd app
flutter test --no-pub test/parity_thm_05_editor_textmate_customizations_test.dart
flutter test -d windows --no-pub integration_test/editor_textmate_customizations_desktop_test.dart --dart-define=EDITOR_TEXTMATE_FIXTURE=<夹具绝对路径>
```

## 检查记录

JSONC 语法在需要时初始化，进程共享一个已编译 grammar。此切片用版本化全文快照和现有防抖调度，快照上限 65,536 个 UTF-16 单元，词元上限 8,192。超限时以普通文本显示，编辑和保存照常。

Windows x64 原生 runner 通过四种状态的复测及保存回读，Windows Release 构建通过。内存采样使用同一份 5,912 字节 JSONC 文档、Monokai 和相同设置。分别使用空白档案启动 #252 基线和候选，`mem-probe watch` 每秒记录进程树 Private Bytes，持续 30 秒。第二轮交换启动顺序。

| Windows Release | 首轮峰值 / 稳态 MiB | 次轮峰值 / 稳态 MiB |
| --- | --- | --- |
| #252 基线 | 273.8 / 260.6 | 290.8 / 241.6 |
| #253 候选 | 305.7 / 276.1 | 309.4 / 272.1 |

最终候选的两轮稳态分别增加 15.5 和 30.5 MiB。发布核心动态库由 5,359,616 字节增至 6,433,792 字节。[历史 W2 空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 峰值 204.7 MiB、稳态 189.9 MiB，采样场景为空窗。

隔离工作区的完整候选通过 bash init.sh，Flutter 416 个测试文件共 2,907 项通过、9 项跳过。Rust 测试、Clippy、核心库构建、cargo fmt --check、Flutter 静态检查与 harness 100/100 均通过。GitNexus 将共享词元类型标记为 CRITICAL。图谱未解析的私有入口按源代码调用与原生回归复核。全量回归复验 LSP 启动、主题、规则删除和禁用回退。
