# P08 编辑与内置服务行为复核

2026-12-17 · [#563](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/563) · [交付总览 #380](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/380) · [#470 阶段账本](p08-stage-exit.md) · [服务差异键](p08-provider-behavior.md)

对照固定版 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e)。#470 的历史基线为 60f513b9。本轮使用 Windows x64、Flutter 3.47.8、Node 24.22.1，应用和测试起点为合入 #580 后的 87511fe6。#562 没有更改产品。下表按贡献 ID 和输入分列可重复运行的结果、代码路径和未证范围。原有 89 个功能切片的 PR、CI 和逐项复测见[交付表](p08-delivery.md)。

**结论。** 74 个模式可以在工作台打开和恢复。72 个有直接语法的模式中只有 5 个在当前样本产生本地语法词元。混合保存、交互重构、Problems、Emmet 和内联通知等差异或证据缺口已拆到 #581～#599。#380 统计原交付项，不能把其关闭等同于 G-P08。N.2 的三平台桌面和异常恢复由 [#564](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/564) 长期跟踪，feat-030 仍在进行。

## LNG-01～04 识别、着色、编辑规则与恢复

| 行与贡献 ID | 输入与预期 | 实测 | 处置与归属 |
|---|---|---|---|
| LNG-01 · `contributes.languages`、`files.associations` | [逐 ID 样本](../../../tools/vscode-parity/fixtures/lng-01/recognition.json) 和 [81 条声明](parity-lng-01-catalog.json)。固定版按路径 57、首行 13，另 4 项只注册 | 固定 Git 对象 90 份 manifest，识别重放 74/74。Alula 经打开文件命令加载路径和首行样本。对 `cpp_embedded_latex`、`jsx-tags`、`markdown-math`、`markdown_latex_combined` 用显式关联。标题、状态栏和编辑器 ID 均正确 | 4 项的文件关联为本轮试验输入。上游无路径规则的模式不计作自动识别 |
| LNG-02 · `contributes.grammars` | 每个有直接声明的 ID 取最后一个声明的 [#470 源文本](../../../app/test/fixtures/parity_lng_02_colors.json)，附 Emoji 和组合字符。关语义高亮，检查本地语法请求版本、词元和嵌入语言 | HTML 45、JSONC 23、Markdown 38、Rust 73、Search Result 53。其余 67 项版本为 −1，未发起本地请求。`juliamarkdown`、`jsx-tags` 无直接声明，单列。见[逐项记录](p08-mode-results.json) | [工作台开关](../../../app/lib/editor/editor_highlight_tokens.dart) 与实际结果相符。按 [#581](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/581) 分批核对，强制装载语法的 89 个样本不能充当工作台着色验收 |
| LNG-02 · `embeddedLanguages`、`injectTo` | HTML 含 JS 和 CSS，Markdown 含 JS、YAML、公式与行内代码。固定版范围、scope 栈、语言和类型逐项比较 | 两种根均在工作台出现上述子语言，公式为 LaTeX。Dart FFI 独立读取 [9 例 493 个词元](../../../crates/editor-lang/tests/fixtures/parity-lng-02-inject.json)，逐字段相同。另 2 例 129 个词元由 Rust 在缺失 CSS 和 Markdown 数学注入目标的合成包上校验 | 保留正常与缺失目标两类断言。完整着色、主题和窗口渲染的分母另见 [#470](p08-colorize.md) |
| LNG-03 · `LanguageConfigurationFileHandler`、`wordPattern` | `bibtex`、`juliamarkdown`、`log`、`markdown-math`、`search-result` 加一个未知 ID。检查 `(alpha)`、父子缩进、注释和括号 | 6 种均取得单词 [1,6)，缩进折叠 0～1，无配置注释、配对、自动闭合或包围规则，括号无匹配 | 本地默认回退断言。上游缺失语法的处理另列下文 |
| LNG-03 · `bracketPairs.matchBracket`、`editor.foldingMaximumRegions` | 首尾括号、中间 BOM、Emoji、CRLF，总长 65,535／65,536／65,537 UTF-16 单元。另用首行 parent 与缩进 child 共 4,095／4,096／4,097 行 | 固定版文本模型三种长度均命中首尾，缩进计算各得一整块。Alula 前两种均匹配，第三种跨出单窗。折叠最后 4,096 行可另读，整份超限请求被拒。代理对内部无位置，原文不变 | [#582](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/582) 核对跨窗行为。上游默认上限 5,000 指折叠区域数量。本地另验分隔符 64 单元、规则 128 对、单行 2,048 和总量 262,144 单元的边界 |
| LNG-04 · `workbench.action.editor.changeLanguageMode`、`activeEditorLanguageId` | 所有文件带 BOM、CRLF，打开后固定标签、改纯文本，卸载并重建工作台，逐个关闭。关闭模型猜测以隔离资源识别 | 8 批 74/74 显示纯文本并清除本地词元，不改版本。按存盘资源重算模式，恢复后与初开逐项相同。Rust 规范化全文和磁盘原始字节均相符 | 复核资源恢复与手动切换。未声称显式覆盖会跨会话保留，模型检测单列于 [LNG-04](p08-delivery.md#lng-04) |

### 非静态来源与缺失规则

核对 [P00 原始登记](../2026-10-27-p00/atomic-contributions.json) 中 19 条未静态解析的来源。以下路径以固定版 `src/vs/` 为根。

- 4 条常量分别对应 `code-text-binary`（`workbench/contrib/files/browser/files.contribution.ts` 和 `common/files.ts`）、`plaintext`（`editor/common/languages/modesRegistry.ts`）及 `Log`、`log`（`workbench/contrib/output/browser/output.contribution.ts` 和 `workbench/services/output/common/output.ts`）。大小写有别，仅小写 `log` 与 74 项重合。SCM 输入另计。
- 3 条在 `languageService.ts`、`languagesRegistry.ts` 和 `standaloneLanguages.ts` 转发实参。另 12 条是 `registerTextModelContentProvider`，提供文档内容，不能据此增加模式数。
- [固定语法探针](../../../tools/vscode-parity/parity-lng-02-grammar.mjs) 重跑结果与仓库 JSON 逐值相同。共复核 51 个扩展、89 条声明、84 份文件和 90 条未解析引用。58 条缺 scope 中 56 条有实际查询，另两条 snippets 和 SassDoc 仅静态可见。20 条缺本地规则采用静态清点及合成夹具验证跳过。Julia 缺 1 条 C++ 外部规则。3 条保留有 ID 无语法的 `jsx-tags`，8 条忽略未注册嵌入 ID。逐项来源与实测可达性见[回退表](parity-lng-02-grammar.md)。

## LNG-05～11、18～19 语言服务、编辑和诊断

对照 Code-OSS `4bda7217`。下表带票号的工作台实测来自 Windows x64 历史记录。协议夹具使用可控子进程，随附 tsserver 和 JSON 服务单列。rust-analyzer 与 clangd 均需另备。标为源码差异的分支未做双端桌面重放。

| 行与贡献 ID | 输入、操作和固定版预期 | 实测与差异 | 处置与归属 |
|---|---|---|---|
| LNG-05 · `initialize`、`textDocument/didOpen`、`shutdown` | 可信双根按需启动，同根分屏复用，撤信或退出释放实例 | [#405](parity-lng-05-process.md) 协议夹具从空窗 0 到左根 1、双根 2，撤信后 0。[注册表](parity-lng-05-registry.md) 仅对匹配 URI、语言、信任及已声明能力的文档启用服务 | P08 保留生命周期、[取消和过期响应](parity-lng-05-cancel.md) 回归。P13 另验扩展激活和停用 |
| LNG-06 · `completionItem/resolve`、`additionalTextEdits` | 同名候选按选中项解析，接受带导入的片段后一次撤销 | [#409](parity-lng-06-resolve.md) 复用已解析项。[#408](parity-lng-06-apply.md) UTF-8 协议夹具合并正文与导入，撤销恢复光标和全文，保存保留 BOM、CRLF、Emoji | P08 分开保留协议用例和[真实 TS 自动导入](parity-lng-11-tsimport.md) |
| LNG-07 · `textDocument/hover`、`textDocument/signatureHelp` | Emoji 后先悬停慢目标再切快目标，签名按当前参数范围高亮 | [#410](parity-lng-07-hover.md) 快目标不被旧响应覆盖。[#411](parity-lng-07-signature.md) 夹具按 UTF-8 请求、UTF-16 高亮，非法代理对范围无高亮 | P08 保留协议用例。真实 TS 的 `quickinfo` 见 [#436](parity-lng-11-tsx.md)，不据此推断全部签名行为 |
| LNG-08 · `textDocument/rename`、`WorkspaceEdit.documentChanges` | `pub mod branch;` 第 0 行第 9 列改名为 `renamed`。声明、调用处与模块文件名应同步变化。并发编辑使文本事务失效时，保留草稿和原始路径、字节 | [#416](parity-lng-08-files.md) 人工批次第三步非法范围会自动回滚前两步。本轮真实服务返回 lib.rs 两处编辑和 branch.rs → renamed.rs。改名后注入含 💡 和 CRLF 的并发输入，Rust 拒绝旧版本，显式回滚后复查路径、磁盘字节、并发草稿全文与版本，均保留。无冲突对照成功提交，再撤销资源 | [#583](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/583) 分开报告真实提供者、脚本显式调用 Rust 回滚和工作台自动回滚。仍需三者贯通 |
| LNG-09 · `files.trimTrailingWhitespace`、`files.trimTrailingWhitespaceInRegexAndStrings` | 开启前者、关闭后者。Rust 跨行字符串与普通语句末尾各两个空格。固定版有准确词元时仅清普通行，词元不可靠的行保留 | [保存实现](../../../app/lib/workbench/workbench_page.dart#L35001) 关闭后者时整篇跳过。[#420](parity-lng-09-save.md) 已验清理后哈希可恢复。本轮固定版注入准确的词元类型后只清第 3 行，缺少可靠分词时均不清。Alula 两行均保留，两处尾空白未变。原文可撤销，磁盘为保存时字节 | [#584](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/584) 按行识别词元，保留欠准确时的保护 |
| LNG-09 · `editor.codeActions.triggerOnFocusChange`、`editor.codeActionsOnSave` | `afterDelay`、10 秒、开启失焦触发、`source.organizeImports=always`。窗口失焦时应先整理导入，到期写盘一次 | [#420](parity-lng-09-save.md) 已验独立失焦保存和延时写盘。额外触发键只在生成配置中出现。本轮工作台注入失焦，计时前 0 次请求，最终 0 次请求、0 条命令、1 次 didSave，草稿原样落盘 | [#585](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/585) 补窗口焦点、活动编辑器变更触发。保留普通延时保存跳过语言参与者的回归 |
| LNG-09 · `textDocument/codeLens`、`codeLens/resolve` | 临时 crate 中 `Shape` 由 `Circle` 实现。比较默认能力和额外声明 `experimental.commands.commands` 后的列表、解析目标 | [#421](parity-lng-09-lens.md) 真实服务公布能力但返回空，刷新、可见区解析和点击由协议夹具验证。本轮 Alula FFI 和独立默认客户端均 0 项，声明 4 个客户端命令后 6 项，Shape 的 showReferences 返回第 4 行 1 个实现。服务未声明 executeCommand | [#586](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/586) 区分列表、解析和实际执行。协议探针不执行命令。P11 负责运行与调试，P13 负责客户端扩展命令 |
| LNG-10 · `js/ts.tsdk.path`、`js/ts.tsserver.automaticTypeAcquisition.enabled` | 可信工作区切换 SDK。JS 导入触发获取类型，再以同一 SDK 和缓存重开 | [#428](parity-lng-10-tsversion.md) 可选 5.3.3，坏 SDK 回退 6.0.3。[#430](parity-lng-10-ata.md) 真实 tsserver 调用受控 npm，命中 `@types/alula-example@ts6.0`，重开未重复安装 | P08 保留信任和缓存边界。npm 包由本地脚本提供，公网、企业代理与认证未验 |
| LNG-11 · `navtree`、`references`、`implementation` | 启用引用和实现 CodeLens，点击导出函数及接口上方提示 | [#437](parity-lng-11-tsdecor.md) 随附 tsserver 给出导出函数一处非声明引用，`Shape` 实现定位到第二行的 `Circle`，工作台从 CodeLens 打开 Peek | P08 保留内置正例，通用 LSP 解析与命令另验 |
| LNG-11 · `_typescript.moveToFileRefactoring` | 选中可移动的顶层声明。固定版 TS ≥ 5.2 请求交互动作。收到 `Move to file` 后可选已有文件或输入新路径，将 `targetFile` 传给重构 | 本轮 TS 6.0.3 内存项目移动 twice 到已有 b.ts，源文件引入 ./b，目标新增函数。只有 allowTextChangesInNewFiles 和 includeInteractiveActions 同时开启时提供该动作。[本地请求](../../../app/lib/workbench/workbench_typescript_code_actions.dart#L187) 固定 `includeInteractiveActions=false`。[#435](parity-lng-11-tsfix.md) 真实 `left + right` 提取及命名不能证明目标文件选择 | [#587](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/587) 补目标选择、取消、重名冲突、跨文件编辑和撤销 |
| LNG-11 · `jsxClosingTag` | 两行 `<Foo` 同时键入 `>`。固定版按末次变更请求一次，若返回闭合标签且触发位置在活动光标中，就在全部活动光标插入同一片段 | 本轮 TS 返回 `</Foo>`，固定选择逻辑给偏移 15、31，触发点改为 0 时仅给 0。[本地入口](../../../app/lib/workbench/workbench_typescript_editing.dart#L114) 要求单操作且无额外选区。[#436](parity-lng-11-tsx.md) 真实 TSX 单光标插入 `</Card>`，JSX 片段插入 `</>`，撤销和重开字节通过 | [#588](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/588) 补多光标、变更过期和单次撤销。不能推断每处会独立计算标签 |
| LNG-18 · `problems.defaultViewMode`、`compareResourceMarkers` | 双根同名 JS 文件、JSON 警告、未打开文件 130 条错误。树按文件最高严重性和路径分组，表格按严重性、路径和范围排列 | [#458](parity-lng-18-problems.md) 真实 TS 与本地 schema 的 JSON 服务。首末页 131/133 和 5/133，按来源与 2339 筛出 2/133，修复和删除后 133→4→3。只排序已打开文档及已加载页 | [#594](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/594) 单列跨页全局次序和区域化路径比较。不能把页内排序外推到全量 |
| LNG-18 · `problems.sortOrder`、`editor.action.marker.nextInFiles` | 同 URI 的较早警告和较晚错误，`position` 应先警告，`severity` 应先错误。两种模式均先按资源排序 | [本地导航](../../../app/lib/workbench/workbench_page.dart#L58314) 与固定版比较顺序相符。[#459](parity-lng-18-problemnav.md) 同级 TS2322/2304 正反向回绕，修复后 2→1→0，未保存磁盘不变。本轮随附 CSS 对 colr 报警告，0px 报错误。同一编辑器热切配置，F8 三次和 Shift+F8 两次，severity 从 0px 开始，position 从 colr 开始，10/10 文本与选区正确。另有 0/10 次观察到详情浮层 | [未开文件查询](../../../app/lib/workbench/workbench_page.dart#L58472) 未传排序设置，[候选](../../../crates/editor-lsp/src/diagnostic_navigation.rs#L116) 按严重性再位置。[#594](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/594) 补跨页导航，[#595](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/595) 追踪 CSS 详情。此设置控制编辑器导航，不控制面板排序 |
| LNG-19 · `references-view.showCallHierarchy`、`references-view.showTypeHierarchy` | 对 `coreTask` 展开传入调用，切至 C++ 的 `Service` 查看子类型与父类型 | [#461](parity-lng-19-calls.md) 内置 TS 展开 50 项后可见 `caller54`。[#462](parity-lng-19-types.md) 外接 clangd 20.1.8 区分两个 `Twin`，父类型为 `Interface`、`Base`。内置 TS 与 rust-analyzer 1.97.1 未声明类型层级 | P08 按能力显示。多根节点、晚到与取消另见[模拟协议](../../../app/test/call_hierarchy_test.dart)，clangd 不随包分发 |

固定版保存对照见 `src/vs/editor/common/commands/trimTrailingWhitespaceCommand.ts` 第 102–113 行和 `src/vs/workbench/contrib/codeEditor/browser/saveParticipants.ts` 第 285–316 行。TS 见 `extensions/typescript-language-features/src/languageFeatures/refactor.ts` 第 130–153、178、254–261、556、652 行和 `tagClosing.ts` 第 75、120、134–138 行。导航见 `src/vs/editor/contrib/gotoError/browser/markerNavigationService.ts` 第 51–59 行。面板见 `src/vs/workbench/contrib/markers/browser/{markersModel,markersTable}.ts`。

## LNG-12～17、20～21 内置服务、开发辅助与内联建议

服务对照使用 ab13e137，87511fe6 上重复运行模型、Emmet、Markdown 和 PHP 探针。本轮在 Windows x64 使用随包 Node 24.22.1。标有历史票号的工作台结果取自对应记录。本轮扩展探针调用固定版编译产物，受控替身提供编辑器和注册 API，未驱动独立桌面。

| 行与贡献 ID | 输入、操作和固定版预期 | 实测与差异 | 处置与归属 |
|---|---|---|---|
| LNG-12 · `html.validate.scripts`、`html.validate.styles` | HTML 嵌入 `const x = ;` 与 `colr`，分别禁用验证，只留下另一类诊断。事件属性 `document.bo` 补全为 `body` | [#440](parity-lng-12-embed.md) 各一条 JS 错误和 CSS 警告，开关独立生效。工作台接受并撤销，删除嵌入块后旧诊断消失 | 复用原案例。其余声明差集按 #562 核实 |
| LNG-13 · `textDocument/rename` | [#442](parity-lng-13-cssnav.md) 在已有同名声明的作用域，从使用处将 CSS `--ink` 改为 `--occupied`，LESS `@ink` 改为 `@taken`。固定版各返回两处编辑 | 本轮三种方言的定义、引用、合法改名和链接共 12/12 相符。两次冲突均返回 `null`，合计 12/14。排除 Alula 单端 `prepareRename`。范围见[阶段账本](p08-stage-exit.md#样式服务的行为差异) | [#589](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/589) 单列捕获同名符号时的行为差异，保留冲突保护和无写入回归 |
| LNG-14 · `json.schemaDownload.enable`、`http.proxy`、`http.proxySupport` | 回环 HTTP 代理和源站，`/schema.json` 返回 `{"const":"schema"}`。预期 `override` 经代理、`off` 直连。未信任或禁用时均不发请求 | 本轮调用真实 `createRemoteSchemas` 和 fetch。代理/源站命中分别 1/1、0/1、0/0、0/0，后两项错误码 1、4。[#445](parity-lng-14-remote.md) 另验 302→200、ETag 304、更新与取消 | [#590](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/590) 补固定版同代理对照、企业认证和 TLS。当前只验证 Alula 回环链路 |
| LNG-15 · `markdown.updateLinksOnFileMove.enabled`、`workspace/willRenameFiles` | [共享夹具](../../../scripts/html-language-server/fixtures/markdown_link_moves.json) 移动 `pictures/Image 图.png` 到 `media/deep/New 图.png`，再独立移动 `manual/chapters` 到 `archive/deep/chapters`。固定版分别改 2 文件 2 处、3 文件 5 处 | 本轮 Markdown 服务 3/3，复验移动、排除规则及取消。[#450](parity-lng-15-mdrename.md) 的 `never/prompt/always`、草稿、BOM、CRLF、冲突拒绝和撤销限源编辑器 | P08 保留事务回归。P12 按 MDK-07 联验预览与链接 |
| LNG-16 · `php.suggest.basic`、`php.validate.run` | 无解释器时内置补全、悬浮和嵌套 `substr` 签名仍可用。可信工作区启用 `onType` 后以 `php -l` 验证草稿 | 本轮[内置服务](parity-lng-16-php.md) 1/1，无需 PHP CLI。[#453](parity-lng-16-lint.md) 用 PHP 8.6.0 验证第 3 行报错、修复保存清除和未保存字节不变 | P08 分开保留外部解释器和默认能力的证据。P11 负责调试执行 |
| LNG-17 · `editor.emmet.action.wrapWithAbbreviation` | 全选 `"  one\n  two\n"`，两空格缩进，输入 `ul>li*` 后取消。固定版在编辑器原位预览并恢复 | 本轮固定版替身观察到两次 edit，取消后全文恢复。Alula 引擎包裹全文与预览一致。[#455](parity-lng-17-tags.md) 在输入框下显示预览，取消版本与选区不变，确认后可一次撤销 | [#591](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/591) 补原位预览并保留取消、撤销、磁盘保护 |
| LNG-17 · `editor.emmet.action.updateImageSize` | `<img>` 引用 16×6 SVG，分别使用相对路径、data URI、工作区内绝对路径及回环 HTTP。固定版四种均写入 width、height | 本轮前两项双端相同。绝对路径与 HTTP 仅固定版编辑，HTTP 请求数固定版 1、Alula 0。[#457](parity-lng-17-math.md) 记录读取上限及根目录边界 | [#592](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/592) 单列来源策略。维持现有信任、大小及路径限制，未验公网 |
| LNG-17 · `emmet.useInlineCompletions` | HTML 中关闭再开启，依次输入 `div`、`ul>li*2`、`d`。仅当前文本等于普通首项标签时给内联片段 | 本轮固定版内联注册 0→15，普通注册均为 15。前两项范围为 [0,3)、[0,7)，末项普通首项 `dd`，无内联结果。Alula 有设置元数据及[普通 Emmet](parity-lng-17-emmet.md)，未接入可选内联提供器 | [#593](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/593) 联调范围和片段。P13 负责扩展注册生命周期 |
| LNG-20 · `npm.focus`、`npm:showScriptExplorer`、`npm.openScript` | 双根各有名为 `build app` 的脚本。上游默认隐藏 `npm` 树，以清单发现控制入口，支持全部折叠 | [#463](parity-lng-20-npm.md) 用分组选择器定位脚本并预览 Yarn、pnpm 参数，受限工作区无运行预览。缺持久树、折叠和缓存，执行 0/7 | [#596](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/596) 补视图交互。P11 负责运行、安装、调试。P13 负责扩展宿主 |
| LNG-21 · `editor.action.inlineSuggest.trigger`、`EditorOption.inlineSuggest.mode` | `fooBar` 的 [0,6) 建议 `fooNextBar`，光标 3。`abc` 的 [0,3) 建议 `a_b_c`，光标 1 | 固定版 `computeGhostText` 在 subword、subwordSmart 分别显示 `foo[Next]Bar`、`a[_]b[_]c`，prefix 均不显示。`go()` 在 2 插入 `Now` 三模式均显示。`old`→`new` 三模式均无 ghost。[#468](parity-lng-21-ghost.md) 限行末纯插入 | [#597](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/597) 分开补行内插入、多段预览和 Inline Edits 替换，不能从模型结果推断一般替换 UI |
| LNG-21 · `InlineSuggestionToolbar`、`editor.action.inlineSuggest.toggleAlwaysShowToolbar` | 工具栏主组 `acceptNextWord`、`commit`，次组 `acceptNextLine` 和显示切换。连续切换两次 | 本轮转译固定版动作，替身记录 `editor.inlineSuggest.showToolbar` 从 `onHover`→`always`→`onHover`。Alula 有[接受命令](parity-lng-21-accept.md)，缺工具栏和对应切换动作 | [#598](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/598) 补工具栏与 `InlineEditsActions` 的 commit、jump、hide 菜单。原生交互另验 |
| LNG-21 · `editor.action.inlineSuggest.acceptNextWord`、`reportPartialAccept` | [#469 夹具](../../../tools/vscode-parity/fixtures/lng-21-accept.json) 从 😀 后接受 `👩‍💻á`，UTF-16 [2,9)。区分正文、累计通知和本步增量 | 本轮固定版 19 步正文符合夹具。对照 [Alula 回调](parity-lng-21-accept.md)，16 次部分通知中 15 次累计长度相同。首次固定版 `length` 与 `info.acceptedLength` 均为 5，`stats.characters` 为 7。Alula 累计 7 | [#599](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/599) 单列通知语义。固定版 `TextLength.ofText` 按码点计列再按 UTF-16 取文本。保持 FFI、编辑范围及撤销为 UTF-16，P13 另验回调分发 |

## 复跑与边界

在仓库根的 PowerShell 使用已编译的固定检出。参考 [#470 工具前提](p08-stage-exit.md) 准备随包 Node、TS SDK、语言服务锁定依赖和测试二进制。工作台夹具只信任其新建的临时根。外接对照使用本机 PATH 中的 Cargo 和 rust-analyzer 1.97.1，全部测试项目无外部 crate 依赖。运行前核对固定提交。报告文件使用新路径，因为每个成功恢复的文档都会追加一行。

~~~powershell
$ref = 'E:\_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e'
$node = (Resolve-Path 'app/native/tsserver/node.exe').Path
$env:npm_config_offline = 'true'
bash scripts/build_core.sh
cargo build -p editor-core --bin async_completion_fake_lsp
& $node tools/vscode-parity/parity-lng-01-catalog.mjs --check "--source=$ref" --replay
& $node tools/vscode-parity/parity-lng-02-grammar.mjs $ref
& $node tools/vscode-parity/p08-editor-behavior.mjs $ref
& $node tools/vscode-parity/p08-ts-actions.mjs $ref
& $node tools/vscode-parity/lng-21-ghost.mjs $ref
& $node tools/vscode-parity/lng-21-accept.mjs $ref
& $node --test scripts/html-language-server/markdown_server.test.mjs scripts/html-language-server/php_server.test.mjs
python tools/vscode-parity/p08-ra-control.py default
python tools/vscode-parity/p08-ra-control.py extended
python tools/vscode-parity/p08-ra-ffi.py
$env:ALULA_LNG_MODE_REPORT = Join-Path $env:TEMP ("modes-" + [guid]::NewGuid() + ".jsonl")
Push-Location app
try {
  flutter test --no-pub --concurrency=1 -r expanded test/parity_lng_01_modes_test.dart test/parity_lng_03_limits_test.dart test/parity_lng_09_save_workbench_test.dart test/parity_lng_18_problemnav_workbench_test.dart
} finally {
  Pop-Location
}
Get-Content $env:ALULA_LNG_MODE_REPORT | ForEach-Object { $_ | ConvertFrom-Json } | Sort-Object id | ConvertTo-Json -Depth 8
~~~

- [模式](../../../app/test/parity_lng_01_modes_test.dart) 和 [限制](../../../app/test/parity_lng_03_limits_test.dart) 复测 74 个 ID 和 6 组边界。JSON 按 ID 排序、每行一个对象，`open`、`restored` 是分别读取的结果。API 与工作台使用 UTF-16，字节另验。三轮模式数据逐值一致。第一次使用默认缩略图设置，后两次请求关闭。三轮快速关页均记录 61 行 minimap `UnknownDoc`，需另查关闭后的查询时序。
- [保存](../../../app/test/parity_lng_09_save_workbench_test.dart) 失焦试验在计时器前观察 25 次、每次 12 ms，随后核对到期和下一周期的总数。[导航](../../../app/test/parity_lng_18_problemnav_workbench_test.dart) 首次等待全部动画结束超时，再直接等待详情组件也未出现。最终分别断言 10 次选区起点和文本，单列详情可见性。TS 详情原有断言保持。选区通过不代表 CSS 详情通过。
- [固定模型和 Emmet](../../../tools/vscode-parity/p08-editor-behavior.mjs) 使用真实函数和受控 API，保存的词元类型及精度为注入条件。工具栏用记录设置的替身，代理和源站都在本机回环。[TS 交互](../../../tools/vscode-parity/p08-ts-actions.mjs) 使用内存项目及固定扩展的插入位置选择逻辑。固定源码在 `extensions/emmet/src/{emmetCommon,abbreviationActions,updateImageSize}.ts`、`extensions/npm/src/npmMain.ts` 和 `src/vs/editor/contrib/inlineCompletions/browser/{controller/commands,model/inlineCompletionsModel}.ts`。[接受探针](../../../tools/vscode-parity/lng-21-accept.mjs) 另核对增量统计。[样式对照](p08-stage-exit.md#样式服务的行为差异) 使用 #442 两端相同的 14 个请求。Markdown 与 PHP 服务的 4 项 Node 测试全部通过。
- [外接客户端](../../../tools/vscode-parity/p08-ra-control.py) 首轮索引期间返回 `No references found at position`。在 35 秒语义就绪期限内重试该次改名，必须等到真实资源操作才查询 CodeLens。[FFI](../../../tools/vscode-parity/p08-ra-ffi.py) 校验 ABI 113，核对两处文本范围、资源 URI 和文档版本。脚本显式协调资源事务和文本事务。服务报过监听路径不存在的警告，关根返回 `stopped: true`。未模拟跨卷或进程崩溃。未启用未受信任的项目命令。
- P11 负责脚本、运行与调试，P12 覆盖独立预览，P13 覆盖扩展宿主注册、命令与回调。公网、真实企业代理、证书与认证均未验。离线 npm、外接 PHP、clangd 和原生平台证据按各自前提单列。#564 保持长期开放。

## 本机门禁

两轮 `bash init.sh` 均以 `FLUTTER_BIN` 调用同一 SDK，临时目录和本地缓存按组隔离。首次 11 个套件单独运行，其余 497 个文件按排序下标对 5 取余分组，组内并发 5。Flutter 3,290 通过、9 跳过、2 失败。`parity_fs_07_test.dart` 的 macOS、Windows 模拟平台变体均未找到未跟踪文件的 Git 装饰。完整复跑把 FS-07、三组样式和 PHP lint 也单独运行，16 个单独套件，其余 492 个文件分 5 组，组内并发 6。与 `app/test` 清单逐一核对 508/508，Flutter 3,292 通过、9 跳过，FS-07 三变体全部通过。未改 FS-07 或相关断言。首轮失败原因仍待定位。Rust 272 通过、22 忽略，fmt、Clippy、核心构建、Flutter analyze 与 harness 均通过。另对照当次工作台和探针日志，无产品或 CI 改动。

本机记录在 `E:/temp/alula-followups/` 的 `modes1.jsonl`、`563.jsonl`、`563-recheck.jsonl`、`563-*.log`、`probe563-css*.log`、`563/` 和 `563-recheck/`。此次只改测试、探针和验收记录。设备、故障与常驻内存验收仍按 N.2。
