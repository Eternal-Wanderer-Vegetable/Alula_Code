# P08 内置语言能力与 Problems 验收

2026-12-17 · [#470 阶段复核][470] · [#380 交付总览][380] · [21 行定义](../../11-VSCode功能对照矩阵.md) · [89 项交付索引](p08-delivery.md)

**G-P08 暂未通过，feat-030 进入 `in-progress`。** [阶段状态与 N.2](../../03-里程碑计划与验收标准.md#n2-所有产品功能的共同-dod) 中 P04 已完成，P06、P07 仍在进行，二者都依赖尚未完成的 P05。已有逐项实现和验收，不能继续记成尚未开始。固定版服务仍有差异，三平台原生交互和故障恢复证据不足。后续见 [#562][562]、[#563][563]、[#564][564]、[#565][565]。

[后续差异复测](p08-fixes.md) 覆盖 #568–579 和 #581–599 的 31 个问题。#580 为已合并的 PR。修复分支的 Windows MP4 播放、工作台及协议测试另列，下表保留阶段复核时的计数。

复核基线为 [main 60f513b9](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/commit/60f513b946c90b1510f33a5a16c93d602dcec845)。基线晚于 #380 的拆分起点 7bbd1bf6，包含所有功能 PR 和 #561。参考为 [Code-OSS 1.145.0 开发快照 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e)。以下区分历史切片实测与基线重跑。

| 核对项 | 结果 | 分母和排除项 |
|---|---|---|
| 有交付记录的功能族 | 21/21 | 每行至少有一个有效 case，未按整行等价计分 |
| 已关闭的功能项及独立 PR | 89/89 | #381～469 各有一个关闭 PR，89 个不同 PR 均进 main，合并树与受测 head 一致。#380 的第 90 个子项是本次复核，不计入功能 |
| 提交对应的托管 CI | 89/89 通过 | 每个功能 PR 最后提交上的 CI 工作流。[基线 main CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49840430671) 也通过 |
| 同一批 head 的 Release | 3/27 通过、24/27 失败 | 62 个 head 没有 Release。后续 [#561 预览](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49833610946) 的树与本基线相同，Windows x64、Linux 和 macOS 各 x64/arm64 打包 5/5，发布步骤跳过。历史失败逐项保留 |
| 原生桌面记录 | Windows 局部 2/89，Linux 0/89，macOS 0/89 | 限本批有记录的独立 Alula 桌面进程。Flutter 组件、FFI、TargetPlatform 变体、外部工具、过往阶段和 hosted 打包不折算设备证据 |
| 满足三平台桌面验收的行 | 0/21 | 包括同条件视觉、原生输入与恢复。尚未取得满足 N.2 的完整行 |

## 复核后的跟踪记录

- [P08 输入窗口与 Windows 门禁复验（#565）](p08-stability.md)。TS 提取按同一文件的编辑 URI 生成快照，补全在挂载窗口原位刷新。#564 因设备条件长期开放。

- [P08 四个随附服务的行为复核（#562）](p08-provider-behavior.md)。27 个固定端独有键和 3 个 Alula 独有键已逐项实发。7 项有样本替代，23 项缺少服务方法，后续 #568～579。

- [P08 工作台行为与固定版复核（#563）](p08-behavior-review.md)。74/74 载入与恢复，直接语法的工作台本地词元 5/72。真实外接改名和 CodeLens、10 个 CSS 落点、ZWJ 通知与正文分项核验。后续 #581～599，#564 长期开放，G-P08 未通过。

## 语言与语法分别核算

- [90 份 manifest](../../plans/vscode-builtin-manifests.json) 中 54 份含语言贡献。按路径及 `/contributes/languages/i` 对 [P00](../2026-10-27-p00/atomic-contributions.md) 和 [逐 ID 原值](parity-lng-01-catalog.json) 核对 81/81 条。合并同名后 74 个 ID，69 个有配置，5 个所有声明均无配置。另有 19 条未解析来源和 2 条范围外贡献，未加入分子。
- [识别样本](../../../tools/vscode-parity/fixtures/lng-01/recognition.json) 74/74。路径 57、首行 13，另 `cpp_embedded_latex`、`jsx-tags`、`markdown-math`、`markdown_latex_combined` 只验证注册。固定版注册表与 Alula 解析器各 70 个可识别输入。P00 的 client-only 运行时快照只见清单中的 `log`，不能作扩展加载率。
- [语法索引](../../../app/assets/bundled_grammars/catalog.json) 按 `manifestPath#/contributes/grammars/declarationIndex` 核对 89/89，来自 51 个扩展、84 份文件和 84 个 scope。15 条没有 language，显式关联 72 个不同 ID，`jsx-tags` 和 `juliamarkdown` 没有同 ID 直接声明。[90 个未解析引用](parity-lng-02-grammar.json) 按固定版跳过或保留 ID 的规则登记，既不新增也不扣减声明。
- [样本](../../../tools/vscode-parity/parity-lng-02-colors.samples.json) 对 [固定版快照](../../../app/test/fixtures/parity_lng_02_colors.json) 按声明逐键匹配。#394～401 各 11、8、17、15、12、11、7、8 条，合计 89，#387 的首批 4 条不重复计。[逐声明结果与复测](p08-colorize.md)覆盖原文 3,353 和编辑后 3,344 个词元，逐项核对 UTF-16 范围、语言、scope 栈及 Dark+、Monokai 颜色和样式。9 例经其他根语法触发。测试采集器可指定声明，不能推算用户打开文件时的实际启用率。

## 按来源核算 provider

**真实服务家族有返回 7/7**，以 #380 指定的 JS/TS、HTML、样式、JSON、Markdown、PHP、Emmet 为分母。前六类核心语言样本为 4+1+3+2+1+1，共 12/12，Emmet 跨语言另计。每个家族要求有至少一次真实调用和可核对的结果。不能从该指标推出所有 API 均可用。

| 来源 | 已核对 / 目标 | 计数边界 |
|---|---|---|
| 工作台宿主 LNG-05～09 | 23/23 个子项有夹具或本地记录 | 单词、片段来自本地。9/23 有同票额外真实服务探测，8/23 有非空结果。真实服务不会重复算成内置 |
| 随附 tsserver | 4/4 种脚本，12/12 个原生用例 | JS、JSX、TS、TSX。SDK 切换 2/2。ATA 为真实 SDK 和受控 npm，公网获取未验 |
| HTML、样式、JSON、Markdown | 1/1、3/3、2/2、1/1 种核心语言 | CSS/SCSS/LESS、JSON/JSONC 分列。Markdown 的 #451 是客户端编辑。Handlebars、snippets 及 Markdown 参与模式未逐一确认服务结果 |
| 随附 PHP 与外部 CLI | 3/3 个内置提供器，1/1 个外部 lint 路径 | 补全 7/7、悬浮 7/7、签名 4/4 为 #452 结果。`php -l` 需信任和解释器，慢进程是夹具 |
| Emmet | 6/6 组缩写对照，23/23 个扩展命令 | 另有核心和兼容入口各 1 个。helper 用自有请求。可选内联建议未用真实 Emmet 验收 |
| 开发辅助 | npm 8/8、references-view 21/21 个清单命令 | npm 加 3 个运行时 ID，4 个查询/编辑、7 个仅参数预览，实际任务执行 0/7。另三包无清单命令，extension-editing 6 项注册、configuration-editing 7 补全和 1 符号、search-result 4 个提供器按原记录单列 |
| 额外提供方 | Rust 7/8 个探测有非空结果，外接 CSS 1/1 有颜色结果 | #413、414、417、418、419、421、422、423 的 rust-analyzer 中 #421 列表为空。#424 为 extracted CSS。#425 外接 CSS 双所有者单计诊断 |
| 类型层级 | 内置 0/7 声明支持，额外 clangd 1/1 双向，rust-analyzer 0/1 | #462 的版本与配置下，调用层级、类型定义不作类型层级正例。缺提供方要有正确空态 |
| 非 AI 内联 | 宿主 2/2 子项 | #468、469 为注入候选。没有默认业务提供器，不设成功率。外接 AI 按总计划第 1.2 节 排除 |

### 同一客户端的静态握手对照

[采集脚本](../../../tools/vscode-parity/p08-provider-capabilities.mjs) 向十个独立进程分别发送 initialize、initialized、shutdown、exit，等待正常退出，单进程限 15 秒。版本、请求配置与逐键交集和差集见 [机器可读快照](p08-provider-capabilities.json)。以固定端返回的顶层 `*Provider` 中非 false、非 null 的键为分母，空对象计入。分子仅计两端同名键。每个服务独立计，不合并同名能力。

| 服务 | 共有 / 上游 | 仅上游（省略 Provider 后缀） | 仅 Alula |
|---|---:|---|---|
| HTML | 7/16 | definition、diagnostic、documentHighlight、documentSymbol、foldingRange、references、rename、selectionRange、signatureHelp | 无 |
| CSS | 9/15 | codeAction、diagnostic、documentHighlight、documentSymbol、foldingRange、selectionRange | 无 |
| JSON | 5/11 | color、diagnostic、documentLink、documentSymbol、foldingRange、selectionRange | definition、references |
| Markdown | 5/11 | codeAction、diagnostic、foldingRange、hover、selectionRange、workspaceSymbol | completion |

本次开启 formatter 和 snippet 支持。声明受客户端配置、注册时机与协议方向影响。例如已有推送诊断仍可能缺 `diagnosticProvider`，固定版 Markdown 真补全在 #449 有结果。27 个仅上游键和 3 个仅 Alula 键按 [#562][562] 追踪实际行为。PHP、Emmet 参考端直接注册，tsserver 使用独立协议，均不放入这四组分母。完整原子行为覆盖率仍无法确定。

## 逐行复核

下表每行对应 `parity-lng-NN`。点行号可查该行每个子项、PR、受测提交、CI、夹具和原始复测步骤。入口链接指向当前实现或采集工具。上游标识按 [Code-OSS 固定提交](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e) 解析。实测列摘录 Windows 证据，阶段重跑另列。除 LNG-02 的两项桌面记录外，其余只计测试进程、原生协议或文件系统，Linux 和 macOS 的逐行原生桌面均待验。

| 行 | 上游标识与本地入口 | 夹具、操作与期望 | 实测与边界 |
|---|---|---|---|
| [LNG-01](p08-delivery.md#lng-01) | `contributes.languages`、`files.associations` · [bundled_language_associations.dart](../../../app/lib/editor/bundled_language_associations.dart) | 按路径或首行判定，切根和另存为后重算。无显示名仍可注册 | 74/74，另 21 个关联样本分别用 POSIX 和 Windows 路径通过。未逐 ID 做原生另存为 |
| [LNG-02](p08-delivery.md#lng-02) | `contributes.grammars`、`injectTo`、`embeddedLanguages` · [bundled_textmate.rs](../../../crates/editor-lang/src/bundled_textmate.rs) · [editor_highlight_tokens.dart](../../../app/lib/editor/editor_highlight_tokens.dart) | HTML 脚本/样式、Markdown 围栏/数学注入，改闭合符再撤销，应恢复准确的语言、范围、scope 和主题 | 11 个嵌入快照、89 条声明对拍。#383 Windows Release 资产探针、#386 Debug 分屏与大文件。逐模式工作台启用率仍未知 |
| [LNG-03](p08-delivery.md#lng-03) | `LanguageConfigurationFileHandler`、`InsertSnippetAction` · [bundled_language_editing.dart](../../../app/lib/editor/bundled_language_editing.dart) · [user_language_snippets.dart](../../../app/lib/workbench/user_language_snippets.dart) | 手选模式、切 Profile，检查括号、注释、折叠、词边界及嵌入光标片段 | 75 份规则含 plaintext，16 个光标位置通过。切换模式清掉旧折叠。超限与窗口外场景未穷尽 |
| [LNG-04](p08-delivery.md#lng-04) | `editor.detectLanguage`、`status.languageDetectionStatus` · [language_detection.rs](../../../crates/editor-lang/src/language_detection.rs) · [local_language_detection.dart](../../../app/lib/editor/local_language_detection.dart) | 截取首 10,000 UTF-16 单元。短输入应拒绝、旧版本不得覆盖手选 | 本地模型 13/13，状态栏接受与过期取消通过。未覆盖另行分发的可选模型和 Notebook |
| [LNG-05](p08-delivery.md#lng-05) | `LanguageFeatureRegistry`、`didChange`、`$/cancelRequest` · [language_provider_registry.dart](../../../app/lib/editor/language_provider_registry.dart) · [lib.rs](../../../crates/editor-lsp/src/lib.rs) | 双根切信任，回放 UTF-8/16/32 增量与迟到响应，关根清空队列 | 14 个评分、7 组排序。32 个在途时拒绝第 33 个，超时 4、取消 28 后归零。协议宿主单计 |
| [LNG-06](p08-delivery.md#lng-06) | `editor.action.triggerSuggest`、`completionItem/resolve` · [editor_suggest.dart](../../../app/lib/workbench/editor_suggest.dart) · [editor_completion_edit.dart](../../../app/lib/workbench/editor_completion_edit.dart) | 同名片段与单词聚合，切行取消旧解析。提交字符、主编辑与附加导入应保持一致 | 重复词合并、同名片段分别保留。重叠编辑无写入。详情浮层的并发失败见门禁记录 |
| [LNG-07](p08-delivery.md#lng-07) | `textDocument/hover`、`signatureHelp` · [editor_hover.dart](../../../app/lib/workbench/editor_hover.dart) · [editor_signature_help.dart](../../../app/lib/workbench/editor_signature_help.dart) | 在 Emoji 后触发，切重载、取消、验证参数范围及链接 | 夹具验证 UTF-8 到 UTF-16 的范围。#431 真实重载的第二个参数为 `style`。外部链接策略另受信任限制 |
| [LNG-08](p08-delivery.md#lng-08) | `references`、`rename`、`WorkspaceEdit.documentChanges` · [resource_edit.rs](../../../crates/editor-workspace/src/resource_edit.rs) · [workbench_typescript_rename.dart](../../../app/lib/workbench/workbench_typescript_rename.dart) | 多根、双视图、未开文件，按序移动及写入。第三步失败应撤销前两步 | 路径与字节恢复，草稿保留。真实 TS/Markdown 的移动冲突和内部批次故障分开计。跨卷和崩溃恢复待验 |
| [LNG-09](p08-delivery.md#lng-09) | `editor.defaultFormatter`、`semanticTokens`、`codeLens`、`inlayHint` · [language_formatting.dart](../../../app/lib/editor/language_formatting.dart) · [workbench_typescript_decorations.dart](../../../app/lib/workbench/workbench_typescript_decorations.dart) | 换格式器、保存、刷新语义层、色块和提示。过期响应不得写回 | #423 外接 Rust 整篇 19→39 词元、范围 10，#437 TS 提示可跳转。#420 字符串尾空白与延迟失焦设置未齐 |
| [LNG-10](p08-delivery.md#lng-10) | `js/ts.tsserver.automaticTypeAcquisition.enabled`、`projectInfo` · [workbench_typescript_projects.dart](../../../app/lib/workbench/workbench_typescript_projects.dart) · [typescript_services.rs](../../../crates/editor-core/src/typescript_services.rs) | 嵌套配置、推断 JS、切 SDK、重启左根。右根与左侧未保存内容应不变 | 6.0.3 和 5.3.3 仅后者报 TS6046。错 SDK 无残留。自动获取使用受控 npm |
| [LNG-11](p08-delivery.md#lng-11) | `getCodeFixes`、`getEditsForFileRename`、`organizeImports` · [workbench_typescript_code_actions.dart](../../../app/lib/workbench/workbench_typescript_code_actions.dart) · [workbench_typescript_navigation.dart](../../../app/lib/workbench/workbench_typescript_navigation.dart) | 路径别名、重导出、未保存调用、JSX/TSX。自动导入随主编辑一次撤销，批量修复和提取先预览 | 同类 TS2304 只加入一次导入。冷目标改写拒绝提交。需额外目标的交互重构未启用，不透明服务端命令禁用。多光标自动闭合待验 |
| [LNG-12](p08-delivery.md#lng-12) | `html.validate.scripts`、`html.validate.styles` · [server.mjs](../../../scripts/html-language-server/server.mjs) · [workbench_html.dart](../../../app/lib/workbench/workbench_html.dart) | 嵌入 JS/CSS 诊断须落回 HTML，独立关闭开关，检查联动标签和格式化 | 两类诊断及版本通过，事件和脚本中的 `body` 编辑位置有效。静态能力仍有 9 个上游独有键 |
| [LNG-13](p08-delivery.md#lng-13) | `css.validate`、`scss.validate`、`less.validate` · [stylesheet_server.mjs](../../../scripts/html-language-server/stylesheet_server.mjs) · [stylesheet_navigation.mjs](../../../scripts/html-language-server/stylesheet_navigation.mjs) | 三种方言补全、导航、改名、格式化、颜色。检查冲突和撤销 | 补全/悬浮 12/12，格式与颜色 15/15。本轮导航与改名 12/14 相符，冲突时拒绝同名捕获，见下文 |
| [LNG-14](p08-delivery.md#lng-14) | `json.schemas`、`json.schemaDownload.enable` · [json_server.mjs](../../../scripts/html-language-server/json_server.mjs) · [json_remote_schema.mjs](../../../scripts/html-language-server/json_remote_schema.mjs) | 同名相对 schema、HTTP 重验、切 Profile。Settings、任务、调试和包清单按来源校验 | 本地 13/13，302→200、304 和禁用断流有证。缓存每 Profile 64 槽。本地动态贡献已抽验，企业代理及其余贡献待验 |
| [LNG-15](p08-delivery.md#lng-15) | `markdown.findAllFileReferences`、`markdown/getReferencesToFileInWorkspace` · [markdown_server.mjs](../../../scripts/html-language-server/markdown_server.mjs) · [workbench_markdown_rename.dart](../../../app/lib/workbench/workbench_markdown_rename.dart) | 重复标题、围栏、改名移动、链接插入。忽略伪标题并更新引用 | 路径补全 8/8、诊断 11/11，改名涉及 3 文件 5 处。源编辑器与 P12 预览分开 |
| [LNG-16](p08-delivery.md#lng-16) | `php.suggest.basic`、`php.validate.run` · [php_server.mjs](../../../scripts/html-language-server/php_server.mjs) · [workbench_php_lint.dart](../../../app/lib/workbench/workbench_php_lint.dart) | 补全、悬浮、签名。启用可信解释器后制造并修复语法错误，取消慢进程 | 内置对照 7+7+4。外部 PHP CLI 与慢进程夹具单列，不推及完整 PHP LSP 或调试 |
| [LNG-17](p08-delivery.md#lng-17) | `editor.emmet.action.*` · [emmet_engine.mjs](../../../scripts/html-language-server/emmet_engine.mjs) · [workbench_emmet.dart](../../../app/lib/workbench/workbench_emmet.dart) | 缩写、包裹、拆合、平衡、编辑点、计算及 CSS 同步应保持全文和选区 | 23/23 扩展命令映射，65 次标签变换、139 次选择、13 次计算等对照通过。包裹预览在输入框下方，固定版原位显示。不加载远程 URL 或绝对路径图片 |
| [LNG-18](p08-delivery.md#lng-18) | `problems.defaultViewMode`、`problems.action.showQuickFixes` · [problems_table.dart](../../../app/lib/workbench/problems_table.dart) · [document_symbol_problems.dart](../../../app/lib/workbench/document_symbol_problems.dart) | 左右根同名 JS 加 TS/JSON，多页筛选、F8、双视图修复、清根 | 总数 133→4→3。另一组 2→1→0。复制使用测试通道。排序限已加载页，系统剪贴板待验 |
| [LNG-19](p08-delivery.md#lng-19) | `references-view.showCallHierarchy`、`typeHierarchyProvider` · [workbench_references_view.dart](../../../app/lib/workbench/workbench_references_view.dart) · [workbench_hierarchy_view.dart](../../../app/lib/workbench/workbench_hierarchy_view.dart) | 真实 TS 自调用与 55 个调用者分页，切换方向。类型树有服务才出现 | 首批 50，续取可见 caller54。类型层级内置 0/7，外接 clangd 双向通过 |
| [LNG-20](p08-delivery.md#lng-20) | `npm.runScript`、`references.preferredLocation`、extension-editing、configuration-editing、search-result · [workbench_npm.dart](../../../app/lib/workbench/workbench_npm.dart) · [workbench_search_result.dart](../../../app/lib/workbench/workbench_search_result.dart) | 固化激活集合，切 peek/view，搜索结果保存重开。脚本核对工作目录与参数 | 5 包、29 个清单命令映射。真实 rg。脚本预览、扩展 API 替身分别待 P11、P13 |
| [LNG-21](p08-delivery.md#lng-21) | `editor.action.inlineSuggest.commit`、`acceptNextWord`、`acceptNextLine` · [inline_suggestions.dart](../../../app/lib/editor/inline_suggestions.dart) · [workbench_inline_suggestions.dart](../../../app/lib/workbench/workbench_inline_suggestions.dart) | 无 provider 空态，注入多行候选后切换、取消、逐步接受再撤销 | 预览 12/12，正文 19/19，部分回调 15/16。首次 ZWJ 长度 7 对 5，保留 UTF-16 契约，行末插入以外待验 |

## 基线复验

Windows x64，Flutter 3.47.8、Dart 3.13.7、Node 24.22.1、TypeScript 6.0.3 与 5.3.3。原始日志目录为 `E:/temp/alula-470-evidence/`。工作台测试使用真实临时项目和磁盘上的配置、源码、依赖及多根目录。测试输入为可重建的受控样本。

| 层次 | 输入和观察 | 本次结果 |
|---|---|---|
| 固定版与着色 | [识别](parity-lng-01-catalog.md#复测)、[嵌入](parity-lng-02-inject.md)、[两轮着色](p08-colorize.md) | 90 份 Git manifest，识别 74/74，语法 89 和 notice 4。重建的快照解析后与提交版完全相同。两轮各 89/89。HTML/Markdown 嵌入、增量及撤销通过 |
| 桌面窗口 | [#386](parity-lng-02-paint.md) 的两组窗口用例 | Windows Debug 2/2。分屏共享语言，远端窗口 69338..85465 得到 530 个词元。首次与组件测试并发时构建无法替换 icu4x.dll，独立构建后通过 |
| 原生内置服务 | 真实 tsserver 12、HTML 3、CSS/SCSS/LESS 3、JSON/JSONC 2 | 20/20。专门启用常规 cargo test 跳过的用例。嵌套项目、未保存别名导航、批量修复、移动导入、JSX、双根 schema 和嵌入诊断均有真实返回。TS 取消序号 12 对应 requestCompleted，重启代次 1→2，重新同步 Unicode 正文 |
| 进程、请求和文件 | [双根进程](../../../crates/editor-core/tests/p08_lsp_process_lifecycle.rs)、[迟到与取消](../../../crates/editor-core/tests/p08_lsp_request_lifecycle.rs)、[双所有者](../../../crates/editor-core/tests/p08_workspace_markers.rs)、[文件事务](../../../crates/editor-workspace/tests/resource_edit.rs) | 2+2+1+2 项通过。关根隔离、启动中取消、拒绝退出及崩溃回收、旧发布丢弃、部分执行失败与逆序恢复。这里的服务对端受控 |
| 工作台与核心库 | 下面列出的 9 个测试文件，包含真实外部 PHP 8.6.0、慢 CLI 夹具与 clangd 20.1.8 | 串行 21/21。真实 PHP 保存/输入、限制信任、替换在途和超时关闭均通过。clangd 跨根双向层级通过，shutdown 响应后退出码 0 |
| 服务和参考脚本 | 6 个随包 Node 测试文件及识别与着色比较器。另调用 Emmet、引用树和内联参考脚本 | 42/42。Emmet 65、139、13 组对照。引用树 21 个命令、40 个菜单、4 个键位。内联 12 次渲染、19 步接受，首个 ZWJ 通知差异重现 |
| 能力快照 | 相同配置、所有进程正常结束后比较 JSON | `--check` 通过。将 Alula checkout 误作参考时，脚本报告固定提交与实际提交并以失败退出 |

### 样式服务的行为差异

重放 [#442](parity-lng-13-cssnav.md) 的三方言双端探针。CSS、SCSS、LESS 各请求定义、包含声明的引用、合法改名和文档链接，再向 CSS、LESS 各请求一次冲突改名。归一临时根，按 URI 将 documentChanges 还原成文本编辑列表。只比较两端都调用的 14 次，排除 Alula 的 3 次 prepareRename。前 12 个常规结果相符，两个冲突均有差异。日志为本次复验目录中的 `css-upstream.log` 与 `css-alula.log`。

| 在使用处发送 textDocument/rename | 固定版 UTF-16 编辑范围（零基、右开） | Alula |
|---|---|---|
| CSS 根已有 `--occupied`，将 `--ink` 改为该名 | 第 0 行 [8,13)，第 1 行 [25,30) | null，避免捕获已有声明 |
| LESS 内层已有 `@taken`，将同层 `@ink` 改为该名 | 第 1 行 [15,19) 与 [48,52) | null，未更改文件 |

该差异与 #435 的重构限制、#455 的包裹预览位置、#457 的图片来源限制和 #469 的通知长度一起转 [#563][563]。

### 保存与回滚

- [#415](parity-lng-08-workspace.md) 从工作台测试打印的 Base64 字节重算 SHA-256。左根初始和应用后均为 `cb4b90f2fcf0d4d72665ef21c0b467b3527e07999719c6d9d3f76218dde0813e`，右根两次均为 `65e9f12b95c10846b8b331e17187f4c1b81fda982162d0cbbf89e27bcb25628f`，右根显式保存后为 `e846d7cb5c307a7505fd7eb3a4293b05d8ad6142b6ee083781efcc843273a9f7`。三者与原记录一致，覆盖 UTF-8/UTF-16LE BOM、CRLF、代理对、双视图和 dirty 状态。
- [Emmet 多光标用例](../../../app/test/parity_lng_17_emmet_workbench_test.dart) 同时编辑包含 ZWJ 表情 👩‍💻 和组合字符 `e\u0301` 的两个标签。取消后正文和选区不变，改名、去标签、拆合及注释后分别单次撤销，原文恢复。此项只验证同一文档。
- [#416](parity-lng-08-files.md) 重放操作日志、第三步失败和反向恢复。另用 [#434](parity-lng-11-tsrename.md) 的真实 TS 改名、询问/自动/禁用与关闭工作区变体，及 [#450](parity-lng-15-mdrename.md) 三种移动策略验证同名冲突或预览后改变目标不覆盖磁盘，撤销恢复原路径和草稿。没有把人工构造的第三步错误统计成真实服务器主动发送的混合失败。
- [#458](parity-lng-18-problems.md) 的双根同名 JS、未打开 batch.ts 及 JSON 必填字段复验 131/133、5/133、筛选 2/133，更新后 133→4→3。[#459](parity-lng-18-problemnav.md) 的 TS2322、TS2304 在 F8、快速修复和分屏编辑后降到零，未保存文件磁盘字节不变。

### 复跑入口

以下从根目录使用 PowerShell 7.3 或更高版本。`$ref` 指向固定提交的已编译 Code-OSS（含各扩展锁定依赖）。复现 21/21 须先用绝对路径设置环境变量 `ALULA_TEST_PHP`、`ALULA_TEST_PHP_LINT_FIXTURE`、`ALULA_TEST_CLANGD`，按 [PHP](parity-lng-16-lint.md#复测) 编译慢进程、按 [层级](parity-lng-19-types.md) 选择 clangd。`npm_config_offline` 在安装依赖后设置。完整实验还需执行[着色采集](p08-colorize.md#复跑)。

~~~powershell
python scripts/install_tsserver.py
python scripts/install_tsserver_test_sdk.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
$env:npm_config_offline='true'
bash scripts/build_core.sh
Push-Location app
flutter pub get
Pop-Location
node tools/vscode-parity/parity-lng-01-catalog.mjs --check --source=$ref --replay
node tools/vscode-parity/generate-bundled-grammars.mjs $ref --check
app/native/tsserver/node.exe tools/vscode-parity/p08-provider-capabilities.mjs $ref --check
$tests=(Get-ChildItem scripts/html-language-server/*.test.mjs).FullName
node --test @tests tools/vscode-parity/compare-textmate-colorize.test.mjs tools/vscode-parity/parity-lng-01-catalog.test.mjs
foreach ($case in 'tags','balance','math') { node "tools/vscode-parity/parity-lng-17-$case.mjs" $ref }
node tools/vscode-parity/parity-lng-20-refmap.cjs $ref --check
node tools/vscode-parity/lng-21-ghost.mjs $ref
node tools/vscode-parity/lng-21-accept.mjs $ref
cargo test -p editor-lang injection_scopes_and_metadata_match_fixed_code_oss
cargo test -p editor-workspace --test resource_edit
cargo test -p editor-core --test p08_workspace_markers --test p08_lsp_process_lifecycle --test p08_lsp_request_lifecycle
cargo test -p editor-core --test p08_tsserver --test p08_html_service --test p08_stylesheet_service --test p08_json_service -- --ignored --nocapture --test-threads=1
Push-Location app
flutter test --no-pub -d windows integration_test/token_scope_inspector_desktop_test.dart --plain-name parity-lng-02-paint
$cases='02_colors','16_php_lint_workbench','19_types_workbench','18_problems_workbench','18_problemnav_workbench','11_tsrename_workbench','15_markdown_rename_workbench','08_workspace_files','08_workspace_edit'
$files=$cases | ForEach-Object { "test/parity_lng_${_}_test.dart" }
flutter test --no-pub --concurrency=1 @files
Pop-Location
~~~

## N.2 与后续责任

1. **原子映射有余项。** [#562][562] 逐个区分协议差异、客户端替代和能力缺失。[#563][563] 补工作台加载、编辑、保存、建议、Problems 和外部条件。P11 跟进任务/调试执行，P12 跟进预览和 Notebook，P13 跟进扩展宿主。
2. **视觉与交互未完成。** [#564][564] 分平台补同字体、DPI、主题、尺寸下的 golden、差分、掩膜、≤1 逻辑像素几何误差和原生 IME、键鼠、焦点与剪贴板。
3. **状态对拍覆盖部分场景。** 上述磁盘、UTF-16、撤销与项目恢复有证据。首次 ZWJ 部分接受差异归 [#563][563]，通知与正文分别验收。
4. **门禁。** Windows 基线 `bash init.sh --fast` 默认并发时 Flutter 3,269 通过、12 跳过、3 失败，涉及建议详情、TS 提取、Problems 首页。隔离缓存和临时目录串行重跑三文件含四个 TS 变体共 7/7，未更改断言。全套首次尝试与专项同时占用 DLL，复制失败，退出后重新构建成功。[#565][565] 跟踪并发稳定性。分组复跑使用独立的 TEMP、TMP、LOCALAPPDATA。TS 修复的 4 个变体各单独启动，Problems、建议详情、配置 schema、保存、TS 自动导入各完整单跑，另外 500 个文件按名称排序轮转到 4 组，每组并发度 7。详见下面的 Windows 门禁记录。
5. **资源生命周期。** 探针一次启动一个服务，目录和连接在退出后释放。Windows 对本次能力探针运行 `mem-probe tree`，32 次采样覆盖探针、10 个先后启动的 Node 服务和 conhost。进程树同时最多 3 个进程，Private Bytes 采样峰值 128.1 MiB，退出后 12 个观测 PID 均不再存在（`cap-memory.json`）。这组数值仅描述探针。应用现有 [TS 上限](parity-lng-10-ts.md)、[诊断批次](parity-lng-10-tsdiag.md)、[schema 缓存](parity-lng-14-remote.md) 与 [Problems 采样](parity-lng-18-problems.md) 有原始证据。#458 历史测试进程树 88 次采样，去重峰值 788.5 MiB、结束残留 0，不能与 Release 空窗直接相减。
6. **性能目标。** 本次无产品常驻路径变更。历史数值仅作基线，整体预算由 P14/P15 复查。
7. **异常恢复未完成。** 本次覆盖进程退出、双根隔离、延迟响应与磁盘冲突。跨卷、强杀后的恢复、磁盘满、真实断网和内存压力下的完整三平台回放归 [#564][564]。
8. **同步。** [里程碑](../../03-里程碑计划与验收标准.md)、[矩阵](../../11-VSCode功能对照矩阵.md)、[功能清单](../../../feature_list.json)、[进度](../../../progress.md)、[交接](../../../session-handoff.md) 同步记录。提交前检查工作树全部变更，新增文件和测试入口另做路径与结果核对。

### Windows 门禁记录

首轮隔离分组将临时目录及缓存的盘符写作 `e:`。TS 提取通过，Quick Open 的 [父目录显示测试](../../../app/test/quick_open_query_test.dart) 在第 200 行失败。预期路径以 `e:` 开头，实际为 `E:`，其余相同。第二轮统一用 `E:`，Quick Open 所在的 125 个文件通过 989 项，TS 提取却再次找不到命名输入框。两轮使用不同的临时目录和缓存，不能据此断言 TS 的根因是盘符大小写。

这两轮各 3,274 通过、9 跳过、1 失败。每次都从头执行 `bash init.sh`。Windows 采用 `FLUTTER_BIN` 指向本地分组执行脚本，调用同一 SDK 的 `flutter test --no-pub --reporter expanded`。分组规则如下。

- 从 `app/test` 递归枚举 `*_test.dart`，以相对路径排序。前述 6 个文件先单跑（并发 1）。仅 `parity_lng_11_tsfix_workbench_test.dart` 按 `--plain-name "variant: …"` 拆成 extract、batch、member、stale，核实各执行 1 个用例。
- 其余 500 个文件按从 0 开始的序号除以 4 取余数。最终复跑中第 2 组含 Quick Open，用 `E:`，其余含 TS 单跑用 `e:`。各次调用使用新的临时和缓存目录。使用前述 PHP、慢 CLI 和 clangd，先完成桌面专项再执行门禁。
- 汇总前核对 506 个文件与测试目录的差集为空。保留全部跳过项和失败项，隔离执行的结果不替代默认环境的失败记录。

最终分组复跑 `bash init.sh` 退出码 0。Rust 工作区 272 通过、22 忽略，其中 20 个真实服务用例另行启用并全部通过。Clippy 以 `-D warnings` 通过，核心库构建成功。Flutter 的 6 个独立文件通过 25 项，第 0～3 组依次通过 720、857、989、684 项，合计 3,275 通过、9 跳过、0 失败。没有在这次运行中用局部重试替换失败结果。另跑 `cargo fmt --check`、`flutter analyze --no-pub` 通过，`node scripts/validate_harness.mjs` 得分 100/100。日志在本机 `E:/temp/alula-470-evidence/` 的 `fast.log`、`final.log`、`gate3.log`、`gate4.log` 和分组目录 `gate2/` 至 `gate4/`。

[380]: https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/380
[470]: https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/470
[562]: https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/562
[563]: https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/563
[564]: https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/564
[565]: https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/565
