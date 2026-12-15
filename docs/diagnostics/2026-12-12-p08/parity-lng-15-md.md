# parity-lng-15-md · Markdown 符号和文件引用

2026-12-15，Issue #448。上游基线 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。接入该版本锁定的 `vscode-markdown-languageservice@0.5.0` 和 `markdown-it@14.3.2`，沿用 GitHub 标题 slug、重复标题编号、引用定义和工作区链接解析。固定版包含 `markdown.findAllFileReferences` 和 `markdown/getReferencesToFileInWorkspace`，工作台命令沿用同一请求与引用面板。[上游锁文件](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/markdown-language-features/package-lock.json) · [客户端协议](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/markdown-language-features/src/client/protocol.ts) · [文件引用命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/markdown-language-features/src/languageFeatures/fileReferences.ts)

| N.2 试例 | 预期与 Windows x64 实测 |
|---|---|
| 文档符号和 Outline | 标题按层级显示，两个 `## Repeat` 维持独立选择范围。引用式链接定义也进入 Outline。围栏内伪标题和伪链接无符号、定义或引用 |
| URI 和列编码 | CRLF、Emoji 和 BOM 夹具使用 UTF-16 零基行列。转到定义和打开链接都到达原先未打开的 Unicode 文件内第二个同名标题。引用式链接跳至本地定义行 |
| 双根和引用集合 | 同名目标的普通、相对、无扩展名、锚点和引用式定义按实际 URI 匹配。另一根里的明确跨根链接计入，链接到该根同名文件的记录归该文件。打开文件引用命令得到 2 处，移除另一根后只剩 1 处 |
| 更新和取消 | 编辑中的版本覆盖磁盘，关闭文档重新读取磁盘。删除未打开的引用源后从结果移除。显式取消回复 LSP RequestCancelled，下一次查询仍返回准确集合 |
| 生命周期与预算 | 同一工作区的所有 Markdown 根共用一个按需启动的原生进程。改根后先回收旧进程，再从新的根列表重建。磁盘快照按需读取，最多 2,048 份、每份 1 MiB、总计 24 MiB 和 50,000 个目录项；同进程有 4 个请求槽，其中全工作区引用查询最多 1 个。测得 35 次原生进程 Private Bytes 采样，峰值 85.5 MiB，结束时为零进程。Windows 空工作台 Release 204.7 MiB 的对象范围和负载均不同。[基线](../../baselines/2026-10-26/alula-w2-empty.md) |

ABI 105 增设 Markdown 作用域及文件引用启动入口。符号、普通引用、定义和文档链接走现有同步与位置转换，Rust 匹配源文档版本和语言会话版本后消费结果。定位暂存的锚点链接时从服务重新读取目标位置。点击文件链接与原生范围读取均走已有编辑器入口，预览、富文本和渲染归 P12。

GitNexus 的编辑前检查将 `_languageRootFor`、`_ensureLanguageService`、`start_location_query` 标为 HIGH，分别有 7、9、8 个直接调用。工作台的打开、关闭、初始化、观察及已有位置请求依赖这些入口。Dart 的 `AlulaFfi` 和 `_syncCommandContext` 为 CRITICAL，图谱分别识别 13 和 6 种流程。只有新增 Markdown 调用分支和能力上下文接入这些公共路径。

## 复测

```sh
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
node --test scripts/html-language-server/markdown_server.test.mjs
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_15_markdown_workbench_test.dart)
bash init.sh
```

独立启动固定版 `vscode-markdown-languageserver@0.5.0`，以同一夹具通过真实 LSP 对比分层符号、跨文件定义、引用定义、围栏空结果、解析链接、两根的文件引用与标题引用。八组响应在 URI 规范化后逐字段相等。对拍脚本与记录位于 `E:/temp/alula-448-markdown-sdk/compare.mjs` 和 `E:/temp/alula-448-upstream-parity.log`。

Windows 记录位于 `E:/temp/alula-448-widget-final.log` 和 `E:/temp/alula-448-memory.json`。跨平台 CI 入口运行相同原生协议及工作台测试；macOS 原生桌面、ARM64 实机、同负载 Release 内存和控件像素对拍待验证。[原生协议夹具](../../../scripts/html-language-server/markdown_server.test.mjs) · [工作台夹具](../../../app/test/parity_lng_15_markdown_workbench_test.dart)
