# parity-lng-06-resolve · 按需解析候选详情和补全文档

关联 [#409](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/409)、P08 / feat-030、LNG-06。固定 Code-OSS 参考包括选中时解析、独立的详情显隐、代码块和焦点保留。LSP 能力仅声明延迟获取 `detail` 与 `documentation`。[选中与取消](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/suggest/browser/suggestWidget.ts#L392-L465) · [详情显隐](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/suggest/browser/suggestWidget.ts#L710-L765) · [文档容器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/suggest/browser/suggestWidgetDetails.ts#L134-L204) · [LSP Completion](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/language/completion.md)

工作台在候选选中且服务声明支持时请求解析。切换候选时取消已离开的请求，按当前文档版本、语言服务代次、建议会话和选中项校验结果。同名候选以当前批次中的对象区分。每个会话最多缓存 24 项，已取得结果或失败时重复选中沿用缓存；取消的候选可重新请求。失败、超时或慢响应期间保留原始展示和原始编辑。同一 ABI 以 UTF-16 保存范围，发回 UTF-8 或 UTF-32 服务前重新转换并保留其候选数据。

详情窗支持按钮、Ctrl+Space 和相应平台的 Ctrl/Cmd+I，既能由键盘切换候选，也能关闭窗格后继续编辑。宽布局并排显示，窄布局堆叠并可滚动。文档使用 `markdown` 7.3.1 解析，按 Flutter 文本和代码块显示。保留原有弃用标记和行内详情设置。图片用替代文字显示，链接以文本呈现。[Dart Markdown 解析器](https://pub.dev/packages/markdown/versions/7.3.1)

| 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 按需选择与重复选择 | 两个同名候选只请求选中的一项。按钮反复打开、关闭和回到已解析候选时复用同一结果 |
| 展示、紧凑布局、焦点 | 渲染标题、粗体、行内代码、围栏代码块及弃用提示。缩窄窗口后滚动仍可见代码块。关闭详情保留建议列表，方向键、Tab 及编辑器焦点有效 |
| 慢返回、换行与取消 | 先请求慢候选，再切换到快候选并释放慢响应，快候选文档保持。新会话快速换行和 Escape 后，晚回包不会重新打开文档窗 |
| 失败与原始编辑 | 解析失败时显示原文档。即使服务在解析响应中附带另一段编辑，接受候选仍写入原编辑 |
| UTF-16 与直接协议 | 原生 UTF-8 子进程收到保留原始数据及重新编码的范围，拒绝过期版本和代次。取消状态可重查，解析只返回可选的展示属性 |

## 复跑

```sh
cargo test -p editor-core --test p08_completion_resolve --test p08_completion_apply
cargo build -p editor-core --bin async_completion_fake_lsp
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_06_resolve_workbench_test.dart test/parity_lng_06_apply_workbench_test.dart test/parity_lng_06_suggest_workbench_test.dart)
bash init.sh
```

[协议夹具](../../../crates/editor-core/tests/p08_completion_resolve.rs) · [工作台夹具](../../../app/test/parity_lng_06_resolve_workbench_test.dart) · [Release 内存基线](../../baselines/2026-10-26/alula-w2-empty.md)

Windows 原生进程树采样间隔 0.10 秒，共 12 个样本，最多 2 个进程。Private Bytes 峰值为 2.77 MiB，尾部中位约 2.8 MiB。仓库 Release 空工作台的峰值与尾部中位分别为 204.7 MiB 和 189.9 MiB，场景与进程不同。原始报告位于 `E:/temp/alula-409-resolve-memory.json`。

## N.2 回填

- 第 1–3 条。记录上游动作、Windows x64 工作台与真实子进程、窄窗布局和复测方法。Linux 托管 CI 见 PR。macOS 实机与实际语言服务器的文档样式待复验。
- 第 4 条。ABI 73 双端更新。UTF-8 线级范围与 Flutter UTF-16 编辑源的一致性通过带 BOM、CRLF 和 emoji 的夹具验证。
- 第 5–7 条。候选详情走有界队列，原生输出将签名和文档分别限制在 8 KiB 和 32 KiB。会话缓存最多 24 项，候选切换和版本变化会取消旧解析。
- 第 8 条。技术设计、里程碑、对照矩阵、功能证据、进度与交接已回填。
