# parity-lng-12-embed · HTML 内嵌脚本、样式诊断与颜色

关联 #440、P08 / feat-030 和 LNG-12。参考 Code-OSS 固定提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。HTML 扫描器区分 `script`、`style`、`style="…"` 和事件属性，保留原文行列以回映原生结果。服务新增固定版 `vscode-css-languageservice 7.0.0-next.2`，并按需加载应用随附的 TypeScript 6.0.3。既有 FFI ABI 102 接收版本化诊断、颜色及补全。

| 能力 | 固定版贡献与 Alula 入口 |
|---|---|
| 补全和路径 | `textDocument/completion` 按位置选择 HTML、CSS、JavaScript 或 TypeScript。CSS 的 `url()` 目录补全沿用工作区文件访问边界。HTML 文档链接仍返回 HTML 属性的目标及原文范围 |
| 诊断 | 内嵌样式和脚本调用原生验证。资源设置 `html.validate.scripts` 和 `html.validate.styles` 独立启停。错误合并到同一文档版本，并保留同 URI 的 HTML 自定义数据警告 |
| 颜色 | CSS 提供 `textDocument/documentColor` 和 `textDocument/colorPresentation`。原文范围用于色块、选择器和编辑事务。宿主属性文本不参与 CSS 色块匹配 |
| 生命周期 | 区域和 CSS 解析模型缓存最多 10 个版本化文档。只为有脚本的请求或验证加载 TypeScript，每种脚本语言保留一个服务宿主。文档关闭时释放模型、诊断和待执行验证，工作区关闭时回收整个进程 |

[固定版 HTML Server](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/html-language-features/server/src/htmlServer.ts) · [嵌入区域投影](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/html-language-features/server/src/modes/embeddedSupport.ts) · [CSS 模式](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/html-language-features/server/src/modes/cssMode.ts) · [JavaScript 模式](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/html-language-features/server/src/modes/javascriptMode.ts)

| N.2 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 路径、属性和脚本补全 | 固定版与 Alula 均从 CSS `url("./ch")` 返回 `child.png`，在样式属性返回 `red`，在脚本及事件属性的 `document.bo` 返回 `body`。各候选替换原文同一范围。工作台接受并撤销事件属性补全 |
| 验证与宿主边界 | `colr` 返回一条 CSS 警告，`const x = ;` 返回一条 JavaScript 错误。分别关闭脚本与样式时只留下另一类诊断。宿主 HTML 文本无新增诊断，自定义数据警告与嵌入诊断可同时存在 |
| 颜色和编码 | BOM、CRLF 文件与 Emoji 前置文本中的颜色在原文产生四处色块。缺失样式结束标签时仍返回末尾颜色。确认属性中的颜色范围、色彩表示和原文链接位置 |
| 版本清理 | 快速替换脚本文本后移除所有嵌入块，旧版本的诊断和色块消失，宿主内容与磁盘原文件仍按既有保存约定处理 |
| 进程与资源 | 原生脚本、样式与颜色夹具每 0.25 秒采样，Private Bytes 峰值 267.6 MiB，结束时观测进程数为零。#439 仅 HTML 编辑夹具峰值 70.3 MiB。[Windows 空工作台 Release 基线](../../baselines/2026-10-26/alula-w2-empty.md)为 204.7 MiB，三者负载不同 |

## 复测

```sh
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
cargo test -p editor-core --test p08_html_service -- --ignored --nocapture
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_12_html_embed_workbench_test.dart)
bash init.sh
```

[原生协议夹具](../../../crates/editor-core/tests/p08_html_service.rs) · [工作台夹具](../../../app/test/parity_lng_12_html_embed_workbench_test.dart) · [嵌入服务许可说明](../../../scripts/html-language-server/THIRD_PARTY_NOTICES.md)

Windows 原生与工作台日志见 `E:/temp/alula-440-native-second.log`、`E:/temp/alula-440-flutter-first.log`、`E:/temp/alula-440-memory.json`。固定版真实服务请求记录在 `E:/temp/alula-440-pinned-probe.log` 和 `E:/temp/alula-440-pinned-diagnostics.log`。Linux 原生与工作台随主 CI 执行。macOS 桌面、ARM64 实机、同负载 Release 内存及完整 TypeScript 语义矩阵待复验。
