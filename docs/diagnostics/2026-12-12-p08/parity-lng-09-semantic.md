# parity-lng-09-semantic · 语义词元范围、增量与样式回退

关联 #423、P08 / feat-030、LNG-09，延续 #254 的语义着色开关和 TextMate 样式回退。ABI 86 支持整篇、范围及增量响应。Rust 按语言服务公布的图例解码类型和修饰符，按协商编码转换位置，工作台把当前快照接入现有叠加着色器和词元检查器。[LSP 3.17 Semantic Tokens](https://raw.githubusercontent.com/microsoft/language-server-protocol/gh-pages/_specifications/lsp/3.17/language/semanticTokens.md) · [固定版文档语义词元](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/semanticTokens/browser/documentSemanticTokens.ts) · [#254 的样式回退证据](../2026-12-11-p07/parity-thm-06-semantic-syntax-fallback.md)

| 夹具 | Windows x64 实测 |
|---|---|
| 图例、样式和检查器 | UTF-8 夹具在 emoji 后生成词元，核对 UTF-16 范围、类型、修饰符与实际绘制样式。更换暗色和亮色主题及用户规则，确认前景、倾斜、粗体、下划线和删除线。复跑 #254 的 TextMate 回退和现有检查器 |
| 有效增量和回退 | 编辑后增量沿用本文件的 resultId。错误编辑索引或服务端拒绝旧 resultId 时重取整篇，再使用有效响应。Rust 用例核对原数组坐标、乱序编辑、重叠、越界和非法整数 |
| 范围与刷新 | 仅支持范围的服务收到当前窗口范围，响应按文档绝对位置绘制。工作区刷新得到确认且重新取词元。大文档在所选视图的有界输入窗口发出范围请求 |
| 文档、配置和退出 | 两个文件分别使用各自的 resultId。禁用语义时显示 TextMate 样式，编辑时未新增语义请求；恢复设置后重新取得当前版本。服务退出时使用语法回退 |
| 真实服务 | Windows rust-analyzer 公布整篇、范围和增量能力。临时 crate 首次整篇 19 个词元，编辑后得到整篇 39 个词元。UTF-16 范围 [156, 206] 得到 10 个词元。增量编辑与失败回退通过受控服务复测 |

## 复跑

```sh
bash scripts/build_core.sh
cargo build -p editor-core --bin async_completion_fake_lsp
cargo test -p editor-lsp semantic_token
(cd app && flutter test --no-pub test/parity_lng_09_semantic_workbench_test.dart test/parity_thm_06_semantic_syntax_overlay_test.dart test/parity_thm_06_semantic_token_themes_test.dart test/parity_thm_09_token_scope_inspector_test.dart)
bash init.sh
```

[工作台夹具](../../../app/test/parity_lng_09_semantic_workbench_test.dart) · [原生重建和边界用例](../../../crates/editor-lsp/src/semantic_tokens.rs) · [服务端协议夹具](../../../crates/editor-core/src/bin/async_completion_fake_lsp.rs)

Windows 集成夹具进程树的 Private Bytes 峰值为 1,222.0 MiB，采样包含 Flutter 编译器与测试宿主。空工作台 Release 基线为 204.7 MiB，运行场景不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) · 本地原始采样 E:/temp/alula-423-memory.json

## N.2 回填

- 第 1–3 条。核对固定版整篇、范围、增量和主题配置的作用。Windows 夹具覆盖范围、版本、主题、检查器、禁用与失效回退。Linux 和 macOS 实机的视觉逐像素对照仍待验证。
- 第 4 条。ABI 双侧、Rust 协议和 Flutter 集成验证均执行。PR 检查留存完整仓库门禁。
- 第 5–7 条。每服务保留最多 8 份增量基础、合计 100 万个编码整数。单份结果最多 50 万个整数。关闭或重新打开文档释放旧基础，范围响应独立于整篇结果。错误增量只重试一次整篇并共用同一等待预算。
- 第 8 条。设计、里程碑、对照矩阵、功能证据、进度与交接已登记。
