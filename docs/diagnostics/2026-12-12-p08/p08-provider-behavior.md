# 四个随附语言服务的声明和行为对照

2026-12-17 · [#562](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/562) · [P08 账本](p08-stage-exit.md) · 主线 `ab13e137` · [固定 Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e)

## 分母与结果

Windows x64，Node 24.22.1，四个上游扩展的 manifest 版本均为 10.0.0。以 [#470 客户端配置](p08-provider-capabilities.json) 重跑握手，共有键 HTML 7/16、CSS 9/15、JSON 5/11、Markdown 5/11。按服务和顶层键计，27 个固定端独有，3 个 Alula 独有。四个进程对分开运行，30/30 个差异均向两端实际发送了对应请求。**7 项存在其他实现路径，23 项在本次 Alula 服务中缺少对应方法。** 这里的替代只说明给定样本有结果，不能推算整个功能已等价。

- [请求与输入](../../../tools/vscode-parity/p08-provider-behavior.mjs) 包括打开的全文、行列、配置、启停、负例、Markdown 客户端回调及 30 个键的覆盖断言。[原始计数与位置摘要](p08-provider-behavior.json) 区分方法不存在 (`-32601`) 与已注册但无结果。位置按零基 UTF-16，范围右开。测试用本地临时项目和真实服务进程，Markdown 的客户端分词和文件回调仅服务于夹具。
- 下表键名省去 `Provider`。除 JSON 最后两项和 Markdown 最后一项，均为固定版静态声明。通常请求是 `textDocument/<键名>`，例外为 `documentColor`、`workspace/symbol`。大纲对应 Ctrl+Shift+O，扩选对应 Expand Selection。UI 栏按命令与宿主源码核实，未声称每条都操作了原生窗口。
- 标为缺失的行均实测到 Alula 方法不存在。通用控件、词法/缩进回退和嵌入语言的私有辅助方法不计作服务响应。服务方法缺失也不能推断所有相似操作均不可用。四项诊断见下方协议边界。未按 AI 范围排除任何差异键。

| 服务 | 键 | 输入与入口 | 固定版实测 | Alula 处置 |
|---|---|---|---|---|
| HTML | definition | 脚本调用 add，F12 | 1 个目标 (2,13–16) | 缺失，[#568](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/568) |
| HTML | references | 同处包含声明，转到引用 | 声明和调用共 2 处 | 缺失，[#568](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/568) |
| HTML | signatureHelp | add 的第一个实参，Ctrl+Shift+Space | 1 个签名，add(a: any, b: any): any | 缺失，[#568](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/568) |
| HTML | documentHighlight | section 内的光标，语义高亮 | 2 处 | 缺失，[#569](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/569) |
| HTML | rename | section → article，F2 | 2 处编辑。标记联动另测 | 缺失，[#570](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/570) |
| HTML | documentSymbol | 含脚本和样式的 section，大纲 | 7 项 | 缺失，[#571](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/571) |
| HTML | diagnostic | 损坏的脚本与样式，Problems | 2 条拉取 | 替代。推送 2 条，范围、级别、代码相同 |
| HTML | foldingRange | 多行 section，折叠 | 2 段 | 缺失，[#572](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/572) |
| HTML | selectionRange | section 名内，扩选 | 1 条选择链 | 缺失，[#573](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/573) |
| CSS | codeAction | colr 诊断，Ctrl+. | 3 个修复。无诊断时 0 | 缺失，[#574](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/574) |
| CSS | diagnostic | colr，Problems | 1 条拉取 | 替代。推送 1 条，范围、级别、代码相同 |
| CSS | documentHighlight | .item 内，语义高亮 | 2 处 | 缺失，[#569](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/569) |
| CSS | documentSymbol | 两个 .item，大纲 | 2 项 | 缺失，[#571](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/571) |
| CSS | foldingRange | 多行 .item，折叠 | 1 段 | 缺失，[#572](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/572) |
| CSS | selectionRange | .item 内，扩选 | 1 条选择链 | 缺失，[#573](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/573) |
| JSON | color | 匹配 color-hex 的 accent，色块 | JSON 和 JSONC 各 1 个 | 缺失，[#575](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/575) |
| JSON | documentLink | 局部 $ref，Ctrl+单击 | JSON 和 JSONC 各 1 个 | 缺失，[#575](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/575) |
| JSON | diagnostic | 对象尾逗号，Problems | 1 条 519 错误 | 替代。推送 1 条，范围、级别、代码相同 |
| JSON | documentSymbol | 含嵌套对象，Ctrl+Shift+O | 7 项 | 缺失，[#571](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/571) |
| JSON | foldingRange | 外层对象，折叠 | 1 段 | 缺失，[#572](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/572) |
| JSON | selectionRange | accent 值内，扩选 | 1 条选择链 | 缺失，[#573](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/573) |
| JSON | definition | package.json 的 %title%，F12 | JSON 服务无此方法，extension-editing 负责 | 替代。Alula 返回 package.nls.json 的 1 处声明，普通 JSON 为 0 |
| JSON | references | package.nls.json 的 title，排除声明，转到引用 | 同上，独立客户端提供器 | 替代。Alula 返回 package.json 的 2 处引用 |
| Markdown | codeAction | 带乱序及未用定义的 test.md，源操作 | 1 个 source.organizeLinkDefinitions，resolve 后 2 处编辑 | 缺失，[#577](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/577) |
| Markdown | diagnostic | 未用定义、缺图、缺标题，Problems | 默认关为 0，开启后拉取 3 条 | 替代。开启后推送 3 条，范围、级别、代码相同 |
| Markdown | hover | logo.png 内，Ctrl+K Ctrl+I | 图片 1，普通文本链接 0 | 缺失，[#578](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/578) |
| Markdown | workspaceSymbol | Scope，Ctrl+T | 2 个标题，Scope Alpha 和 Scope Notes | 缺失，[#579](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/579) |
| Markdown | foldingRange | 两级标题，折叠 | 2 段 | 缺失，[#572](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/572) |
| Markdown | selectionRange | 标题内，扩选 | 1 条选择链 | 缺失，[#573](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/573) |
| Markdown | completion | 相对链接 ./ 后，Ctrl+Space | 动态注册，开启 6 项，关闭 0 项 | 替代。静态声明，6 个标签相同，关闭为 0 |

## 选择器、设置与客户端边界

### HTML 和样式

- [HTML 选择器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/html-language-features/client/src/languageParticipants.ts#L38-L71) 由 html 和 htmlLanguageParticipants 构成，变更在客户端延迟重启。固定清单中额外参与者为 [handlebars](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/handlebars/package.json#L22-L48)。`test.hbs` 使用 handlebars 打开，双方 linkedEditingRange 都命中 (0,1–8) 和 (0,74–81)。即使有损坏的脚本和样式，两端都没有嵌入诊断。对应 html 正例同时启用 html.validate.styles、html.validate.scripts，返回脚本错误及 unknownProperties。链接编辑不替代 F2。[固定服务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/html-language-features/server/src/htmlServer.ts#L190-L222) · [Alula](../../../scripts/html-language-server/server.mjs)
- [CSS 客户端](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/css-language-features/client/src/cssClient.ts#L43-L57) 按 css/scss/less 三个语言 ID 同步对应配置。验证打开、lint.unknownProperties 保持默认。三方言均见同一处诊断，固定版传入该条诊断后各建议 color、clear、clip。Alula 改名内部可以定位同名使用，但没有对外提供 documentHighlight。[固定服务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/css-language-features/server/src/cssServer.ts#L95-L138) · [Alula](../../../scripts/html-language-server/stylesheet_server.mjs)

### JSON、片段与清单本地化

- [固定参与者](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/json-language-features/client/src/languageParticipants.ts#L40-L59) 含 json/jsonc/snippets，另听取 jsonLanguageParticipants。固定清单未发现额外贡献。前两种样本都指定 color-hex 和可解析的 `#/$defs/n`。验证开启，json.maxItemsComputed 等保持默认。editor.defaultColorDecorators 的通用颜色识别不能证明 schema 命中，普通 URL 也不充当内部引用的正例。
- [Alula JSON 服务](../../../scripts/html-language-server/json_server.mjs) 和 [工作台选择](../../../app/lib/workbench/workbench_page.dart) 只接 json、jsonc。强行以 snippets 发送 sample.code-snippets 时，固定端返回 2 个符号、4 处格式化编辑，直接使用本探针配置的注释诊断为 1 条 521，Alula 没有符号方法且格式化 0 处。这是单独的选择器缺口，见 [#576](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/576)。真实 JSON 客户端可另外传递语言或 schema 规则，不能由这一条推断所有片段的注释策略。
- [固定版 extension-editing](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/extension-editing/src/packageDocumentL10nSupport.ts) 在 JSON 文件模式下另行注册 package.json / package.nls.json 的定义和引用。结合 [#464](parity-lng-20-ext.md) 核对客户端与服务的分工。本次实际请求固定版 JSON 服务本身得到方法不存在，未重新启动完整扩展宿主。

### Markdown

- [固定客户端](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/markdown-language-features/src/client/client.ts) 与 [Alula 工作区](../../../scripts/html-language-server/markdown_workspace.mjs) 均覆盖 markdown、prompt、instructions、chatagent、skill。其余四种用独立语言 ID 打开同一正文的链接，每种两端各返回 1 条。仅核对文本语言服务，不涉及模型或聊天执行。
- markdown.suggest.paths.enabled 默认开，固定端启用时动态注册 completion，关时注销。Alula [请求处理](../../../scripts/html-language-server/markdown_server.mjs) 在服务内检查设置。开启时返回的 6 个候选是同一目录的文件名。额外开启默认关闭的 markdown.occurrencesHighlight.enabled，固定端动态注册 documentHighlight，静态分母中两端均没有该键，归 [#569](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/569)。markdown.validate.enabled 默认关，显式开启后才核对链接诊断。悬浮只核对返回的预览内容，未加载图像。

### 通用宿主

[工作台](../../../app/lib/workbench/workbench_page.dart) 在可写、受信任的工作区文件上选择这些服务。固定版 HTML、CSS 声明支持未信任工作区，JSON 和 Markdown 为 limited。这里使用可信本地文件，不外推虚拟文档、工作区外文件、网络和未信任模式。工作台存在入口不保证本次服务有实现。大纲可回退语法快照，折叠可回退缩进和标记，Expand Selection 与匹配文本选择也有不同语义。固定版还受 editor.foldingStrategy、editor.occurrencesHighlight、颜色装饰开关与数量上限影响。

本次固定端支持拉取，四项诊断用 textDocument/diagnostic 实测。Alula [客户端](../../../crates/editor-lsp/src/lib.rs) 消费 publishDiagnostics。样本只比较范围、级别与代码，不要求跨实现消息相同。除 Markdown 补全和额外高亮，当前配置没有观测到差异键的动态注册。provideFormatter 取 true 是为保持 #470 口径，固定客户端也能自行代理格式化，不加入本轮差异。

## 复测

在项目根，准备与 [#470](p08-stage-exit.md) 相同的已构建固定检出、`scripts/html-language-server` 锁定依赖以及随包 Node。临时目录只含合成项目。每次只启一个服务，30 秒上限，退出时释放进程、连接和目录。原始服务声明与行为分别冻结。

~~~powershell
$ref = 'E:\_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e'
app/native/tsserver/node.exe tools/vscode-parity/p08-provider-capabilities.mjs $ref --check
app/native/tsserver/node.exe tools/vscode-parity/p08-provider-behavior.mjs $ref --check
~~~

同一份客户端配置连续两轮采集得到相同 JSON，两个 `--check` 通过。把本项目目录作为上游时校验失败，实际与预期提交均打印。Windows 对单次行为复跑使用 `mem-probe tree`，27 次采样、进程树同时至多 4 个进程，Private Bytes 采样峰值 299.1 MiB。结束 700 ms 后 11 个观测 PID 均无残留。此处包括 PowerShell、Node 和处理文档的服务。#470 只握手的 128.1 MiB 和 [Release 空窗](../../baselines/2026-10-26/alula-w2-empty.md) 的 204.7 MiB 使用不同进程和负载，不据此估计产品常驻增量。原始日志位于本机 `E:/temp/alula-followups/` 的 confirm1.json、confirm2.json、negative-562.log、behavior-mem.json 和 562-gate.log。

Windows 本地门禁中，默认 `bash init.sh` 首轮 Flutter 3,271 通过、9 跳过、4 失败（保存、TS 整理导入、配置文件及调用层级）。未改动产品或测试。使用相同 SDK 和 `FLUTTER_BIN` 分组入口完整复跑 `bash init.sh`，9 个套件单独执行，其余 497 个文件按排序下标对 5 取余分组，组内并发 5，各组隔离临时目录和本地缓存。与 `app/test` 的 506 个文件逐一对齐，合计 3,275 通过、9 跳过。Rust 272 通过、22 忽略，fmt、Clippy、构建、Flutter analyze 和 harness 均通过。日志为 `562-replay-gate.log` 和 `562-replay/`。分组复跑不能排除默认并发下的时序问题。

本次只补可复测探针、快照和验收记录。修复按表中独立任务推进。N.2 中的桌面、键鼠、故障恢复和资源验收由 #564 长期跟踪，G-P08 保持未通过。
