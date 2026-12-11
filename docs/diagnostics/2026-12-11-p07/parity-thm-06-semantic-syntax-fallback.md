# parity-thm-06 语义样式与语法回退（#254）

## 固定参考与产品路径

固定 Code OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。使用其 Rust TextMate grammar、Dark+、语义 provider 的元数据和 `SparseTokensStore` 生成编辑器可见的逐位置结果。前景、粗体、斜体、下划线与删除线各有独立标记，语义层只覆盖已提供的属性。[固定版语义元数据](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/common/services/semanticTokensProviderStyling.ts) · [固定版叠加实现](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/common/tokens/sparseTokensStore.ts) · [对拍夹具](../../../app/test/fixtures/semantic_syntax_overlay.json)

编辑器优先使用当前资源和语言的显式 `editor.semanticHighlighting.enabled`。默认路径依次采用现代语义定制的启用值、较早的 TextMate 设置启用值和活动主题的启用值。启用后，语义范围与当前版本的语法范围按 UTF-16 边界叠加。语义主题规则及注册的 TextMate scope 探测仍参与属性计算，其余属性使用实际词法 token。局部规则关闭下划线时，词法删除线仍可生效。语义范围之间继续使用语法样式。正文和小地图共用按版本选择的范围及样式。

同一对输入词元列表复用合并结果。缓存通过语义快照的弱引用持有对应结果，新的语法快照替换该结果。主题及设置变化直接作用于当前快照上的样式求值。禁用、未提交编辑、文档版本不符或输入窗口不符时，语义结果不进入当前绘制。

## 实际显示和晚到响应

对同一个 `demo` 检查下列状态，旁边的 `fn` 保持词法前景 `#569cd6`。原生复测读取 EditableText 的实际绘制文本和对应 UTF-16 范围。

| 配置 | `demo` 前景 | 字形 |
| --- | --- | --- |
| Dark+ 主题启用，完整规则 | `#f28035` | 粗体 |
| 显式启用，部分规则 | `#369cba` | 斜体、粗体、删除线 |
| 已启用，无匹配语义规则 | `#369cba` | 斜体、下划线、删除线 |
| 显式禁用 | `#369cba` | 斜体、下划线、删除线 |
| TextMate 配置关闭，按主题设置 | `#369cba` | 斜体、下划线、删除线 |

文件开头含代理对。两次真实编辑将 `demo` 的绝对 UTF-16 起点由 9 移到 10，再移到 11。受控 LSP 保留两次请求。编辑器到达最新版本后，服务先发出起点 10 的旧响应。当前响应仍由服务扣留时，可见文本上的 `demo` 使用词法样式。服务发出同一会话的最新响应后，语义覆盖只出现在 `[11, 15)`。

## 复测

```sh
node tools/vscode-parity/generate-semantic-token-fixture.mjs <已构建的固定版> --check
bash scripts/build_core.sh
cargo build -p editor-core --bin async_completion_fake_lsp
cd app
flutter test --no-pub test/editor_highlight_tokens_test.dart test/parity_thm_06_semantic_token_themes_test.dart test/parity_thm_06_semantic_syntax_overlay_test.dart
flutter test -d windows --no-pub integration_test/semantic_syntax_overlay_desktop_test.dart --dart-define=SEMANTIC_OVERLAY_FIXTURE=<夹具绝对路径> --dart-define=SEMANTIC_TEST_LSP=<受控服务绝对路径>
```

## 检查记录

Windows x64 原生 runner 通过上述固定版显示和晚到响应复验。Windows Release 构建通过。内存对照分别启动 #253 基线和 #254 候选，使用相同的 60 函数 Rust 工作区、Dark+ 用户规则和已安装的 rust-analyzer 1.97.1。两个会话均打开 lib.rs，并确认采样结束时含语言服务的 3 个进程。mem-probe 每秒采集进程树 Private Bytes，共 45 秒。基线峰值 683.8 MiB、稳态 621.1 MiB，候选峰值 673.7 MiB、稳态 623.8 MiB。每个版本采样一次。[历史 W2 空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 峰值 204.7 MiB、稳态 189.9 MiB。

隔离工作区的完整候选通过 bash init.sh，Flutter 417 个测试文件共 2,909 项通过、9 项跳过。Rust 测试、Clippy、核心库构建、cargo fmt --check、Flutter 静态检查与 harness 100/100 均通过。GitNexus 将共享语义主题和编辑视图标记为 CRITICAL，未解析的调用经源码和固定参考回归复核。
