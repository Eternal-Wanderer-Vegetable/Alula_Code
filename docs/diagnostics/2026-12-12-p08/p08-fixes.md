# P08 差异复测

Windows x64，主线起点 `bc27e1a1`，随包 Node 24.22.1。参考 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e)。[阶段账本](p08-stage-exit.md) 和 [历史对照](p08-provider-behavior.md) 的分母保留。#568–579 和 #581–599 共 31 项，#580 是已合并 PR。各节从服务对照到工作台逐项记录。局部 Windows 原生测试另列。三平台原生交互、同条件视觉、资源与故障恢复仍由 #564 跟踪。

| 问题 | 工作台范围 | 对照入口 |
|---|---|---|
| #568–579 | HTML、样式、JSON、Markdown | 服务注册与请求，设置、编辑、撤销和文件状态 |
| #581–586 | 着色、括号、折叠、改名、保存与 CodeLens | 语法夹具、固定编辑器模型、外接 rust-analyzer |
| #587–593 | TS、JSX、样式改名、网络、Emmet | TS 6.0.3、回环代理与固定扩展处理器 |
| #594–596 | Problems 与 npm 脚本视图 | 260 条诊断、F8、双根清单及缓存 |
| #597–599 | 内联建议 | 三种匹配方式、工具栏及 19 次逐步接受 |

```powershell
$ref = 'E:\_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e'
app/native/tsserver/node.exe tools/vscode-parity/p08-provider-capabilities.mjs $ref --check
app/native/tsserver/node.exe tools/vscode-parity/p08-provider-behavior.mjs $ref --check
app/native/tsserver/node.exe tools/vscode-parity/p08-editor-behavior.mjs $ref
app/native/tsserver/node.exe tools/vscode-parity/p08-ts-actions.mjs $ref
app/native/tsserver/node.exe tools/vscode-parity/p08-npm-tree.mjs $ref
app/native/tsserver/node.exe tools/vscode-parity/p08-json-network.mjs $ref
app/native/tsserver/node.exe tools/vscode-parity/lng-21-accept.mjs $ref
python tools/vscode-parity/p08-ra-ffi.py
$targets = @(Get-ChildItem crates/editor-core/tests/p08_*.rs | ForEach-Object { '--test'; $_.BaseName })
cargo test -p editor-core @targets --no-fail-fast -- --ignored --test-threads=1
```

与 [#562](p08-provider-behavior.md) 相同的依赖与固定检出。比对 [映射表](../../../tools/vscode-parity/p08-provider-repairs.mjs) 中指定的修复项与固定端实测值，保留其余字段的历史断言。Flutter 先执行 `bash scripts/build_core.sh`，在 app 目录以 `flutter test --no-pub test/<文件名>` 单跑。

## 568 · HTML 内嵌脚本导航

- [固定版 JS 模式](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/html-language-features/server/src/modes/javascriptMode.ts) 对应 [HTML 请求](../../../scripts/html-language-server/server.mjs) 与 [内嵌 TypeScript 宿主](../../../scripts/html-language-server/embedded_javascript.mjs)。同文档定义、引用与参数提示复用既有服务与版本，按原文 UTF-16 范围返回，不把外部库位置映射进 HTML。虚拟库文档导航未覆盖。
- 两个完整 `--check` 及行为脚本 `--html` 通过。test.html 的 add 返回 1 个定义、2 处引用和 1 条签名。两种 includeDeclaration 均有声明，两个实参分别选中 0、1。标签、错误位置、越界、禁用嵌入 JS 和关闭文档为空。关闭脚本诊断后仍可查询。CRLF 草稿前缀 `/*🌟*/` 将声明与调用右移 6 单元至 2:19–22、3:22–25。
- [工作台](../../../app/test/parity_lng_12_html_navigation_workbench_test.dart) 1/1 通过。真实服务下 F12 回焦声明、Shift+F12 两处 Peek、关闭自动提示后 Ctrl+Shift+Space 仍可用。Escape 退出，草稿版本不变，一次撤销恢复 clean，磁盘 BOM 与 CRLF 字节不变。
- `mem-probe tree` 观测独立 `--html` 的 11 次采样，Private Bytes 峰值 303.8 MiB，观测到的 6 个 PID 均退出。对照 #562 四服务脚本 299.1 MiB 和 [Release 空窗](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 MiB，工作负载不同，不能推算产品常驻增量。日志在本机 `E:/temp/alula-p08fix/568mem.json`、`w568-test.log`。

## 569 · 标签、样式与链接的文档高亮

- [服务探针](../../../tools/vscode-parity/p08-provider-behavior.mjs) 的 `--highlights` 和两项完整对照通过。HTML 的外层 section 两处 Read，嵌套标签及同名纯文本不混入。CSS、SCSS 的 .item 两处 Write 包含点号，LESS 两处 Read 排除点号。另验内嵌脚本及样式。Markdown 的 `markdown.occurrencesHighlight.enabled` 默认关闭，按 URI 开启后引用 Read、定义 Write。动态注册和注销均实测。Rust 客户端显式不支持动态注册，改用静态能力与每文档开关。取消时固定版 Markdown 可命中缓存或返回空数组，Alula 确认取消返回 -32800，后续有效请求仍能恢复。
- [Rust 归一化](../../../crates/editor-lsp/src/document_highlights.rs) 和 [ABI 114](../../../crates/editor-core/tests/p08_document_highlights.rs) 测试通过。每个文档只留最新请求，高亮至多 16 个挂起请求、每次至多处理 2048 个范围。核对 UTF-8/16/32 列、代理对、组合字符、ZWJ、非法范围、超时、停用与关闭。挂起期间按 20 ms 检查，完成或失效即取消。无常驻轮询。
- [真实服务 FFI](../../../app/test/parity_lng_12_document_highlights_ffi_test.dart) 和 [工作台 3/3](../../../app/test/parity_lng_12_13_highlights_workbench_test.dart) 通过。首次 HTML 切换插入点仍绘制旧范围，已在选区变化时清理并重绘。覆盖主题色、未保存 Emoji 位移、撤销、切换语言、配置更新、磁盘字节。三个提供程序返回单文档范围，multiFile 仍显示当前文档，不声称跨文件匹配。
- `mem-probe tree` 观测 `--highlights` 的 11 次采样，Private Bytes 峰值 272.9 MiB，8 个 PID 均退出。该探针与上述空窗及 #562 的负载有别。日志 `569mem.json`、`569unit.log`、`569ffi.log`、`w569-flutter.log`。

## 570 · HTML 语义改名

- [固定服务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/html-language-features/server/src/htmlServer.ts) 和随包实现均声明 `renameProvider: true`。不要求 prepare，独立保留 linkedEditingRange。两端 `--html` 及完整 `--check` 通过，HTML 静态共有键 12/16。改 section 的开头或结尾只编辑当前节点的一对标签，br 一处。内嵌脚本改名跳过字符串、样式和属性。目标标识符已存在仍返回编辑，普通文本与嵌入 CSS 无结果。取消、禁用脚本和未保存的 CRLF 草稿均有对照。
- [F2](../../../app/test/parity_lng_12_html_rename_workbench_test.dart) 复现 my-card 只预填 card，改用 HTML 语言配置后通过。预览中途修改文档时拒绝覆盖新草稿。改为已存在的 article、取消、单次撤销、保留 BOM 与 CRLF 磁盘内容均通过。[联动编辑](../../../app/test/parity_lng_12_html_editing_workbench_test.dart) 最初把语义着色当作联动就绪。现在验证专属色与同范围去重，联动生效期间仅保留联动背景。三套工作台回归 8/8。
- 日志 `w570-before.log`、`w570-linked.log`、`570.out`。完整行为脚本进程树 38 次采样，Private Bytes 峰值 304.4 MiB，20 个观测 PID 均已退出（`570mem.json`）。#562 原四服务脚本 299.1 MiB，本次多跑了三项修复的单独场景。

## 571 · HTML、样式和 JSON 文档符号

- [HTML](../../../scripts/html-language-server/server.mjs)、[样式](../../../scripts/html-language-server/stylesheet_server.mjs) 和 [JSON](../../../scripts/html-language-server/json_server.mjs) 对照固定检出的 `extensions/{html,css,json}-language-features/server/src`。行为脚本 `--symbols` 的 12 个真实服务会话和两项完整 `--check` 通过，按原始响应比对 URI、顺序、范围、类型、父容器和 children。
- #562 档案的 7、2、7 项一致。HTML 平面结果按脚本、样式、宿主模式组合，关脚本后 4 项。样式及方言均返回嵌套符号。JSON/JSONC 层级模式是 4 根、共 7 项，限额 2 时为 2 项。工作台转发 `json.maxItemsComputed` 归一化值加一。强制打开 snippets 时查询得到 2 项，选择器路由仍需单独验收。未保存更新、取消与恢复均复测。
- [大纲与文档符号选择器](../../../app/test/parity_lng_12_14_symbols_workbench_test.dart) 4/4 通过，覆盖 HTML 内嵌来源、CSS 选择器、JSON 父级检索、无服务 Rust 回退，以及修改后 Ctrl+Shift+O 跳转、回焦、一次撤销和磁盘 UTF-8 BOM、CRLF 字节不变。`flutter analyze --no-pub` 无问题。
- `--symbols` 进程树 12 次采样，Private Bytes 峰值 126 MiB，12 个观测 PID 全部退出。负载比 #562 少 Markdown 服务，不能据此认定内存下降。日志 `571mem.json`、`w571-first.log`、`a571.log`。
- [真实 FFI](../../../crates/editor-core/tests/p08_document_symbols.rs) 执行 `cargo test -p editor-core --test p08_document_symbols -- --ignored` 通过，三个服务展平后 7/2/7，取消、版本变化、关闭工作区和磁盘字节均验证。

## 572 · 服务折叠与本地回退

- [折叠对照](../../../tools/vscode-parity/p08-provider-behavior.mjs) 的 `--folding` 在 16 个真实进程核实 HTML、样式、JSON 和 Markdown，固定版基础样本及本地结果依次为 2、1、1、2 段。另核对多层嵌入、region、SCSS、LESS、JSONC 和 Markdown 围栏。固定版 [HTML 聚合](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/html-language-features/server/src/modes/htmlFolding.ts) 排除属性，内嵌范围必须结束于区域终点行之前。JSON 和 JSONC 配置可独立覆盖客户端上限。Markdown 原始服务忽略上限。两项完整对照和 36 个服务脚本测试通过。
- [Rust 归一化](../../../crates/editor-lsp/src/folding_ranges.rs) 和 [真实 Markdown FFI](../../../crates/editor-core/tests/p08_folding_ranges.rs) 通过。ABI 115 使用从零开始的起止行和绝对 UTF-16 行首。至多处理前 65,000 条，过滤越界、重复和交叉，限额内优先保留浅层，再恢复源码顺序。Markdown 四段限二保留两个外层标题。变更、覆盖、取消、关闭和 BOM/CRLF 磁盘字节均验证。服务不可用或 null 允许回退，空数组表示没有折叠。
- `--folding` 进程树 13 次采样，Private Bytes 峰值 140.5 MiB，13 个观测 PID 全部退出。该样本不同于 #562 的全部服务请求。日志 `572mem.json`、`572-node-regress.log`、`572unit.log`、`572ffi.log`、`572shared.log`。
- [工作台](../../../app/test/parity_lng_12_15_folding_workbench_test.dart) 和原折叠、缩进回归 17/17。验证四种文件的折叠按钮、展开、编辑失效、配置限额、indentation 与 auto 切换、区域标记和关闭折叠。单视口仍受本地 4096 行预算约束，超窗行为另由 #582 复核。日志 `w572-flutter.log`。

## 573 · 智能选择

- [选择链对照](../../../tools/vscode-parity/p08-provider-behavior.mjs) 的 `--selection` 在 10 个真实服务进程通过。四个服务按原始范围逐级比较，涵盖空文档、HTML 内嵌脚本及关闭脚本、两种 CSS 方言、JSONC、Markdown 跨行、逆序多光标、取消、修改、关闭。HTML 与 JSON 在服务层保留固定版原有的相邻重复父级。两项完整对照通过。
- [Rust 归一化](../../../crates/editor-lsp/src/selection_ranges.rs) 及 [真实 FFI](../../../crates/editor-core/tests/p08_selection_ranges.rs) 复验 ABI 116。一次最多 256 个位置，各检查 64 层。跳过空叶与相邻重复，数量错配、错位、父范围不包含子范围时整组回退。JSON Emoji 在 [2,4)，半个代理对拒绝，覆盖 CRLF、BOM、三种协商编码、编辑失效与关闭回收。相关单测和真实 FFI 5 项通过，日志 `573unit.log`、`573ffi.log`、`573abi.log`、`573clippy.log`。
- `--selection` 进程树 9 次采样，Private Bytes 峰值 103.9 MiB，10 个观测 PID 全部退出。日志 `573mem.json`，该值只表示此样本负载。
- [智能选择工作台](../../../app/test/parity_lng_12_15_selection_workbench_test.dart) 6/6 通过。键盘扩选和逐级缩回均验，固定样本依次到 `add(1, 2)`、`colr: red`、`"accent": "#aabbcc"`、`(./logo.png)`。CSS Emoji 两光标、无服务纯文本合并和还原、关闭两项 smartSelect 设置均覆盖。

## 574 · CSS、SCSS、LESS 诊断快速修复

- [样式服务](../../../scripts/html-language-server/stylesheet_server.mjs) 对齐固定端 cssServer.ts 的 quickfix 注册与 doCodeActions2。行为对照 `--quickfix` 实测三种样式语言各取当前真实 unknownProperties，`colr` 返回 color、clear、clip。无相交诊断或关闭 lint 都为 0，带 Emoji 和 CRLF 的草稿范围由 1:2–6 移到 1:7–11，旧位置为 0，版本 2 新诊断为 3，改正后 0，恢复后 3。固定服务仍会接受客户端主动重发的旧诊断，须由客户端判断有效性。两项完整对照通过。
- [Rust 真实服务](../../../crates/editor-core/tests/p08_stylesheet_service.rs) 4/4 通过。现有代码操作通路保留诊断和版本信息，拒绝过期请求。日志 `574native.log`、`574clippy.log`。`574mem.json` 为 14 次进程树采样，Private Bytes 峰值 120.2 MiB，4 个观测 PID 已全部退出。
- [工作台](../../../app/test/parity_lng_13_css_quick_fix_workbench_test.dart) 三方言加已有回归 5/5。Ctrl+. 启动三项建议、旧版本拒绝、新草稿预览和应用、撤销与 lint.ignore 均验证。日志 `w574-flutter.log`。#573 的完整键位冲突和多光标组另通过 90/90，见 `w573-flutter.log`。

## 575 · JSON 和 JSONC 颜色与局部引用

- 行为对照 `--json-links` 和两项完整对照通过。关联 color-hex 的 accent 返回包含双引号的范围，半透明红色呈现为 `"#ff000080"`。去掉 schema 不再有服务色块，局部 $ref 仍指到当前 URI 的 #3,17。普通 URL 和不存在的引用不返回服务链接。初测关闭文档后颜色为 null，已改回空列表。客户端给各语言传递对应的颜色上限加一。
- [原生测试](../../../crates/editor-core/tests/p08_json_colors_links.rs) 1/1，区分通用 provider 的两个色块和 schema 的一个，覆盖取消、过期、反向编辑、代理对和磁盘字节。[工作台](../../../app/test/parity_lng_14_color_link_workbench_test.dart) 2/2，改色保留双引号，一次撤销恢复，脏缓冲中目标下移后跳转到新行列，禁用后清空。日志 `575native.log`、`575clippy.log`、`w575.log`。短探针 `575mem.json` 仅捕获 2 次采样、峰值 35 MiB、3 个 PID 退出，不能视为稳态基线。

## 576 · snippets 的 JSON 参与规则

- `--snippets` 读取固定 SHA 的 snippets.contribution.ts 和 configuration-editing 清单，在真实服务上复现 json/schemaAssociations。两端以探针模拟客户端，未启动完整扩展宿主。无关联时注释报 521，关联后注释与尾逗号合法，缺少 body、数值 body 两端均警告，仅全局片段允许 scope。比较诊断范围、格式化四处编辑和全文，两个完整对照也通过。进程树 10 次采样，Private Bytes 峰值 153.5 MiB，4 个观测 PID 已退出，见 `576mem.json`。
- [FFI](../../../crates/editor-core/tests/p08_json_service.rs) 3/3，用户、具名 profile 和全局路径，格式开关、全量和选区格式化、切换后重连与原子保存均测。[工作台](../../../app/test/parity_lng_14_snippets_workbench_test.dart) 3/3，当前 profile 的片段目录和工作区同名目录区分，显式 plaintext 分离，切 JSON 保留文件关联 schema，再切 snippets。撤销、重做与保存保留 UTF-8 BOM、CRLF 及 Emoji。日志 `576native.log`、`576clippy.log`、`w576-flutter.log`。

## 577 · Markdown 链接定义整理

- `--organize` 两端核对 source 和 source.organizeLinkDefinitions、quickfix 阴性、删除未使用定义、未解析引用、排序与无操作。固定样本返回 1 项，resolve 得 2 处编辑。原服务使用 14:0 的文件末尾哨兵和 LF 替换串，本地在 UTF-16 严格校验前映射到实际 13:16 并对齐文档行尾。固定端可按新文档重新计算，本地 data 校验打开实例与版本，旧操作不给编辑。两个完整对照通过。
- [原生测试](../../../crates/editor-core/tests/p08_markdown_organize.rs) 1/1，[工作台](../../../app/test/parity_lng_15_markdown_organize_workbench_test.dart) 3/3。手动指定 kind、预览、一次撤销、已变化草稿、无编辑、显式保存、子项 never 排除父级和磁盘 BOM/CRLF、Emoji 通过。`577native.log`、`577clippy.log`、`577mem.json`。短探针仅 2 次采样，Private Bytes 峰值 53.5 MiB、3 个观测 PID 退出。
- #577 另与最初代码操作和保存用例联跑，14/14。

## 578 · Markdown 图片与视频悬浮

- [PR #601 首轮打包](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49998709343) 中 macOS x64、arm64 均使用 Xcode 16.4。`video_player_avfoundation 2.12.6` 的 `AVFactory.swift:120` 和 `VideoPlayer.swift:565` 调用 `load(_:isolation:)` 时编译报错。Release 和 Platform Availability 的 macOS 应用任务改用镜像预装的 Xcode 26.3，保留原有 SDK 依赖锁和架构参数。打包结果与桌面播放验收分开记录。
- 双端 `--media-hover` 比对 UTF-16 href 范围和服务原文。SVG、缺失且含空格的 PNG、MP4、引用定义正例，WebM、普通链接、alt、标题阴性。远程图片只生成说明，回环 HTTP 服务零请求。[原生 FFI](../../../crates/editor-core/tests/p08_hover.rs) 2/2，[工作台](../../../app/test/parity_lng_15_media_hover_workbench_test.dart) 含原有悬浮回归 6/6，显式命令在关闭自动悬浮时仍可用。实际渲染 SVG，测试越界、缺失、假 MP4、未信任、远程与 Escape。
- [媒体预览](../../../app/lib/workbench/markdown_media_hover.dart) 仅为内置 Markdown 服务的两种描述启用。只读取受信任根内经物理路径核验的文件，图片最多 4 MiB，SVG 512 KiB 且排除外部引用，MP4 32 MiB 且要求 ftyp 头。无法加载给文件名和说明。新增 video_player，Windows 使用 Media Foundation，macOS 用 AVFoundation，Linux 直接管理 media_kit 播放器，避免全局实例被新悬浮替换，构建需 libmpv-dev，运行需 libmpv。
- `flutter build windows --debug --no-pub` 及 [Windows 播放测试](../../../app/integration_test/markdown_media_desktop_test.dart) 1/1。以本机 Pub 缓存的 video_player-2.14.1/example/assets/Butterfly-209.mp4 为输入，在 app 下执行 `flutter test -d windows --no-pub --dart-define=ALULA_LOCAL_MP4=<本机MP4绝对路径> integration_test/markdown_media_desktop_test.dart`。实际验证初始化、静音、循环、时间进度、暂停和关闭。未运行 Linux 和 macOS。Windows 构建中 Linux 专用 media_kit 没有 Windows 解码库，以及既有 cargokit 路径探测均有提示，最终产物构建、播放通过。日志 `desktop578.log`、`w578d.log`、`578native.log`。服务进程树 5 次采样，峰值 79.6 MiB，4 个观测 PID 已退出。

## 579 · Markdown 工作区标题

- 双端 `--workspace-symbols` 验证 Scope 两个标题，双根同名 unopened.md 共 5 项。scope、SCP、阴性、空查询、跨行范围、草稿覆盖均验证。与 Rust 整包上限对齐，本地按原遍历顺序取固定版 2,001 项中的前 2,000。服务进程树 3 次采样，峰值 125.9 MiB，3 个观测 PID 已退出。
- [真实 FFI](../../../crates/editor-core/tests/p08_workspace_symbol_resolution.rs) 首次发现取消后立即搜索可能误报空集。现在同一时刻仅保留最新等待请求，最多等 750 ms，保留 revision 和取消检查。复跑连续 6 轮 2/2 通过。[工作台](../../../app/test/parity_lng_15_markdown_workspace_symbols_test.dart) 联合 17/17 通过，覆盖 Ctrl+T、旧选择拒绝、未打开 BOM/CRLF、Emoji 草稿定位和撤销、关根回收与重启。日志 `579native1.log` 至 `579native6.log`、`w579-flutter.log`。
- #568–579 完整能力、行为两项 `--check` 通过。四个服务共有注册键分别为 HTML 15/16、CSS 14/15、JSON 10/11、Markdown 10/11。尚有推送与拉取诊断注册差异，仍按 #562 记录替代路径。

## 581 · 语法随模式激活

- [语法目录](../../../crates/editor-lang/src/bundled_textmate.rs) 按 registrationIndex 顺序选每个非空 language 的最后一项。89 个声明中有 15 个无 language 的依赖或注入，以及 2 个被覆盖的声明。72 个直接根独立比较 2,848 个词元的范围、作用域、语言、Dark+ 和 Monokai，72 通过。cpp_embedded_latex 原夹具走 LaTeX 注入，已补[独立根基准](../../../crates/editor-lang/tests/fixtures/parity-lng-02-cpp-root.json)。复跑按 parity-lng-02-colors.md 原命令，从 catalog.json 取上述选中声明，以 manifestPath 和 #/contributes/grammars/ 加 declarationIndex 为 id，将 app/test/fixtures/parity_lng_02_colors.json 中 cases[id].source 填入 samples.sources[language]，samples.cases[id] 设为仅 file 等于 language，省略 host。
- [真实工作台](../../../app/test/parity_lng_01_modes_test.dart) 8 批 74 模式逐个打开、转纯文本、再恢复。72 根共 3,008 词元，两个无根模式 syntaxVersion 保持 -1，仍遵守 4 个注册模式的选择器边界。[真实 FFI](../../../crates/editor-core/tests/p08_textmate_modes.rs) 覆盖共享 scope 的 ini/properties、yaml/dockercompose、旧版本和关闭。主题、语义与 TS 20/20 通过。日志 `581direct-compare.json`、`581modes-1.jsonl`、`m581.log`。快速切换仍见原有 minimap UnknownDoc 提示，在后续会话跟进。
- 工作台 74 模式独立复跑以 mem-probe tree 跟踪 83 次，测试进程树 Private Bytes 峰值 1,585.8 MiB，含 Flutter 编译器及测试框架，flutter_tester 单进程峰值 501.1 MiB，10 个观测 PID 均退出。与 [W2](../../baselines/2026-10-26/alula-w2-empty.md) 空窗口 Release 204.7 MiB 峰值、189.9 MiB 稳态负载不同，不能将差值判作语法常驻开销。日志 `581mem.json`。

## 582 · 跨窗括号与缩进折叠

- [工作台](../../../app/test/parity_lng_03_cross_window_test.dart) 验证 65,537 UTF-16 首尾双向跳转、整段选择、代理对分页、迟到结果不移动新光标。每页 65,536，聚合预算 262,144，超时 500 ms。缩进单块 4,097 行完整，折叠独立最多 8,192 行，每行 2,048 前缀，额外长空白累计 262,144，超时 1.5 秒。重缩进保留 4,096 行限制。跨页使用后台隔离任务，复核版本、代次和选区。
- Rust 4/4，工作台回归 27/27，包括 2,049 单行和聚合预算超限、#572 服务折叠。初次编译 Dart 类型错已改，ABI 不变。日志 `w582-rust.log`、`w582-flutter.log`、`w582-analyze.log`。

## 583 · 模块改名冲突自动回滚

- `python tools/vscode-parity/p08-ra-ffi.py` 与 [工作台](../../../app/test/parity_lng_08_module_rename_test.dart) `flutter test --no-pub --dart-define=ALULA_REAL_RA=true test/parity_lng_08_module_rename_test.dart` 2/2。rust-analyzer 1.97.1 实际返回 lib.rs 的 0:8–14、3:46–52 和 branch.rs 改为 renamed.rs。实服提示 notify watch 警告，仍完成两轮查询与退出。另有联动回归 5/5。
- 工作台从 reviewWorkspaceEdit 开始验证取消、目标冲突、成功后撤销重做。测试用调试断言在文件提交后通过第二视图插入草稿，触发 VersionMismatch。产品自动回滚文件和释放暂存，原始字节、输入窗口版本、未保存标记和 UnknownResourceEdit 均核实。F2 入口另有测试，未模拟操作系统级并发打字。日志 `probe-583-live.log`、`probe-583-focus.log`。

## 584 · 尾空白清理

- `p08-editor-behavior.mjs` 对照固定版 trimTrailingWhitespace，原样本 [3]、[]、[1,3]；混合标准词元与光标为 [[3,3,4],[4,3,6],[5,1,3]]。工作台仅在当前版本的 Other 或 Comment 词元上清理，String、RegEx 或未知区间保留。延时保存按该行最右 UTF-16 光标保护。
- [保存](../../../app/test/parity_lng_09_save_workbench_test.dart) 和 [尾空白](../../../app/test/workbench_trim_trailing_whitespace_test.dart) 15/15。跨行 Emoji 字符串走真实 Rust 语法，正则、未知区间及多光标在两侧注入标准词元类型。覆盖 CRLF、磁盘字节、撤销和光标。

## 585 · 延时自动保存时的焦点事件

- `p08-editor-behavior.mjs` 直接转译固定版 saveParticipants.ts 的构造器和 triggerCodeActionsCommand。失焦、回焦、切换活动编辑器只对当时活动的 first.rs、first.rs、next.rs 各发一次 source.organizeImports。非 afterDelay、设置关闭、explicit 和数组均不发请求。
- [工作台](../../../app/test/parity_lng_09_save_workbench_test.dart) 及尾空白 20/20。10 秒到期前 1 个 action、1 条命令、0 次 didSave，到期只保存一次。另测更换活动页、输入取消后回焦只整理新稿及撤销。使用工作台焦点事件，未验三平台外部应用切换。

## 586 · Rust CodeLens 客户端命令

- [直接协议对照](../../../tools/vscode-parity/p08-ra-control.py) 分别用 default、references、extended 调本机 rust-analyzer 1.97.1，得到 0、2、6 项。Alula 仅声明可本地处理的 showReferences，不声明运行、调试和测试。初轮停服时后台 cargo_metadata 报 SendError，控制脚本留 1 秒释放期后退出码均 0。
- [真实 FFI](../../../tools/vscode-parity/p08-ra-ffi.py) 得 2 项。Shape 锚 1:10、实现 3:0–66，停服确认。editor-lsp code_lens 2/2，LNG-09 lens 与 LNG-08 references 共 6/6。模拟服务带真实参数，点击打开本地 Peek，workspace/executeCommand 为 0，过期结果、取消、设置关闭及其余 rust-analyzer.* 被拒绝。

## 587 · TypeScript Move to file

- TS 5.2+ 请求 interactive actions 与新文件编辑。工作台从真实 tsserver 获取建议，选择目标前校验路径、目标冲突及版本，预览后应用。取消无写入，单次撤销清理新建的空占位文件。
- [工作台](../../../app/test/parity_lng_11_tsmove_workbench_test.dart) 6/6，相关 TS 回归 13/13。未接入扩展宿主。

## 588 · JSX/TSX 多光标闭合

- `p08-ts-actions.mjs $ref` 加载固定版 PieceTreeTextBuffer、TagClosing 类和 TS 6.0.3，8/8。实际编辑事件按 [29,14] 降序发布，提供器使用末次变化对应的触发点 15。两个活动光标 15、31，无论同名还是异名 <Foo>/<Bar> 都插入 `</Foo>`，逆序选择也保留。触发点不在选区时只在该点插入，过期结果不写入。HTML 仍只处理单点。
- [工作台](../../../app/test/parity_lng_11_tsx_workbench_test.dart) 按事件顺序修正后 14/14，含禁用、异名、反向选择、移动触发点及撤销重做。`<𐐀>` 用例先复现读取前缀切断低代理项，后验证完整生成 `</𐐀>`。追加光标快照随对应撤销记录释放。

## 589 · 同名变量冲突

- `p08-provider-behavior.mjs $ref --style-rename` 比对 CSS 的 --ink → --occupied、LESS 的 @ink → @taken。固定版各返回 2 处编辑，重新解析后各自把第三个同名声明并入引用组。Alula 拒绝这类冲突，保留外层遮蔽。安全的新名各返回 2 处带版本编辑。
- [CSS 工作台](../../../app/test/parity_lng_13_cssnav_workbench_test.dart) 与 HTML 改名合跑 2/2。冲突提示且不弹预览，版本、正文、磁盘不变。安全改名预览、应用、一次撤销，覆盖 BOM、CRLF、外层声明。探针进程树 2 次采样，峰值 69.4 MiB，3 个进程均退出。

## 590 · JSON Schema 网络策略

- `node tools/vscode-parity/p08-json-network.mjs $ref` 连跑 3 轮，每轮双端各 14 个场景。固定端加载 VSCodeContentRequest、JSONSchemaCache、request-light 与 @vscode/proxy-agent。使用本机临时 CA、回环 HTTP/HTTPS 及 Basic 认证代理。限制模式、禁用下载和域名拒绝均 0 请求。补齐 127.0.0.1 和 [::1] 直连。127.0.0.2 分别经过显式代理或直连。
- 验证证书拒绝、导入 CA、302、407、认证头不传源站、ETag/304。取消后固定端仍等待响应，Alula 断开。服务单测 5/5，[工作台](../../../app/test/parity_lng_14_remote_workbench_test.dart) 1/1。未测公网和真实企业网络。

## 591 · Emmet 包围实时预览

- 固定版 `p08-editor-behavior.mjs` 的 one/two 与 ul>li* 样本。预览按原输入窗口投影选中区域，限 65,536 单元，不写入 IME、Rust 文档或撤销栈。预览层展示文字，不重做语法着色。
- [工作台](../../../app/test/parity_lng_17_emmet_workbench_test.dart) 12/12。含 Emoji、多光标、清空、无效选择、Escape、接受与一次撤销。取消保留版本与选择。

## 592 · 图片尺寸来源

- `p08-editor-behavior.mjs` 图片 10 组连跑 3 轮。相对、data、根内绝对、批准的回环均得到 16×6。固定端另读取根外、未信任的本地文件、未确认回环、正文自身为 SVG 的 302、524289 字节及取消后送达的响应。Alula 对这些情况不编辑。
- 根内文件需信任。HTTP 仅允许逐次确认的 127.0.0.1 或 [::1]，最多 8 个精确 URL，不跟随重定向，总预算 1 秒。网络及内联 512 KiB，本地仅读等长头。拒绝或未确认时 0 请求。工作台图片 2/2，覆盖撤销、过期、Emoji、BOM、CRLF、原始磁盘字节。Node 服务 40/40，含真实 worker 的 IPv6 取消后断连及下次请求。未测公网。

## 593 · Emmet 可选内联补全

- 固定端 `p08-editor-behavior.mjs` 关闭时普通 15、内联 0，开启后两者均为 15。Alula 从普通结果的首项构建候选，只有缩写完整匹配标签才展示。div 和 ul>li*2 提供全范围片段，d 不会直接展开首项 dd。
- [工作台](../../../app/test/parity_lng_17_emmet_workbench_test.dart) 与内联展示、接受合计 34/34。覆盖默认关闭、热切换、普通补全、Tab 停靠点、过期拒绝和取消。P13 另验扩展宿主。

## 594 · Problems 全局排序与导航

- `p08-editor-behavior.mjs` 对照固定版 MarkersModel、表格及导航比较器。双根 alpha 和 éast 同名资源各 130 条，树、表的 0、127、128、255、256、259 六个位置及按 severity 或 position 的首尾分别核对。
- ABI 117 同步 `sortOrder`、`viewMode`。树按资源最高严重度聚合，表按行严重度全局排序，地区比较使用解码路径，游标绑定排序快照，资源删除或切换模式后拒绝旧游标。打开文件与当前页合并，保留分页和文字限额。
- `cargo test -p editor-lsp diagnostic_navigation` 3/3。在 app 下 `flutter test --no-pub --dart-define=intl4x.brittle_i18n_testing=true test/unopened_diagnostics_ffi_test.dart test/parity_lng_18_problems_workbench_test.dart test/workbench_paged_problems_test.dart test/workbench_unopened_diagnostics_test.dart` 9/9，含真实地区排序。普通 Flutter 测试模式默认替换地区比较器。

## 595 · CSS 诊断详情

- `p08-editor-behavior.mjs` 运行固定版 MarkerController 和 MarkerList，记录 showAtMarker 调用边界，覆盖锚点更新、移除和关闭，未驱动固定版 DOM。Alula 的选区、焦点和导航状态原先都正确。CSS 色块启用 inlay 后，非折行编辑器每帧把占满视口的浮层空隙纳入文本测宽并增加 24 像素，反复使布局失效。测宽现保留真实换行与装饰，排除浮层空隙。
- [工作台](../../../app/test/parity_lng_18_problemnav_workbench_test.dart) 加上 diagnostic_anchor_refresh、diagnostic_navigation_snapshot、diagnostic_terminal_overlay 共 23/23。F8 与 Shift+F8 在严重度和位置两组共 10/10 到达且显示详情，覆盖 TS2322、关闭和保焦、colr → color 快速修复及撤销、过期拒绝、UTF-16、BOM、CRLF 与磁盘不变。

## 596 · npm 脚本视图

- [固定版探针](../../../tools/vscode-parity/p08-npm-tree.mjs) 加载 npmMain、tasks、readScripts、npmView。模拟编辑器、磁盘与可执行文件查找。核对入口和折叠选项注册、双根同名脚本第 2 行 UTF-16 列 11、嵌套显示名、二次访问新增 0 次读取及 6 种失效事件。可信与受限时查找可执行文件次数分别为 1 和 0。未运行真实扩展宿主。
- 发现清单时提供入口，默认隐藏。多根按显示名排序，根内清单沿用发现顺序。单根扁平并按相对路径排序。隐藏时发现首个清单即停止，激活后删除全部清单仍保留空树。最多 64 个清单、512 个脚本，保留截断提示。按工作区世代和缓冲版本拒绝旧结果。设置、清单热增删改和手动刷新使缓存失效。
- [工作台](../../../app/test/parity_lng_20_npm_workbench_test.dart) 与 workspace_watcher、workspace_watcher_recovery 合跑 17/17。双根同名 build app、折叠、缓存、脏文档定位、设置过滤、信任降级与撤销均覆盖。仅预览受信任任务参数，执行、安装和调试归 P11，扩展宿主归 P13。

## 597 · 行内及分段建议

- `p08-editor-behavior.mjs` 用固定版 computeGhostText 在 prefix、subword、subwordSmart 下对照。fooBar → fooNextBar 和 abc → a_b_c 仅后两种显示，go() 插 Now 三种均显示，old → new 不生成普通 ghost。显式 Inline Edit 单独显示替换预览。
- [工作台](../../../app/test/parity_lng_21_edits_workbench_test.dart) 12/12，联合旧展示与接受 32/32。预览不改输入值，支持分段后续接受、一次完整撤销、焦点、Escape、迟到和代理对边界。候选以当前窗口、单段 4,096 UTF-16 单元、最多 32 个插入片段和 16 个候选为限。模式为编辑器选项，现有纯字符串提供器仍只在行尾触发。未接 P13。

## 598 · 工具栏

- 固定端 `p08-editor-behavior.mjs` 调用 toggleAlwaysShowToolbar。onHover → always，always → onHover，never → always。[工作台](../../../app/test/parity_lng_21_toolbar_workbench_test.dart) 5/5，验证鼠标悬停、固定后写入 settings.json、整条/下词/下行、跳转、关闭、禁用与空候选。
- Alula 使用 Alt+F10 打开建议菜单，方向键或 Tab 选择，Enter 确认，Escape 先关菜单再关建议。编辑器保持焦点。跳转时先同步选区再恢复候选。该快捷键是本地入口，未作为固定版默认键位登记。

## 599 · ZWJ 部分接受通知

- `node tools/vscode-parity/lng-21-accept.mjs $ref` 与[工作台](../../../app/test/parity_lng_21_accept_workbench_test.dart) 共用 3 个样本、19 步、16 次部分通知。😀 后接受 👩‍💻á，固定版 length 和 info.acceptedLength 均为 5，stats.characters 是 7。后续接受空格时累计通知为 8。
- 兼容通知仅在部分接受时发出，按该步末行的 Unicode 标量数计算。编辑、累计 UTF-16 长度、光标和撤销保持 7。断言每步正文、剩余建议、统计及撤销，未改核心偏移契约。P13 另验真实分发。

## 复测环境与边界

- 通过 `cargo fmt --check`，Rust 工作区 281 通过、31 默认忽略，Clippy 全工作区所有目标零告警，`bash scripts/build_core.sh` 已同步 ABI 117。另运行 P08 的 29 项依赖随包环境的集成测试，29/29 通过。余下 2 项为 PHP 进程监督测试的子进程入口。Node 40/40。真实 rust-analyzer 在 ABI 117 复验引用镜头、资源冲突回滚与正常提交撤销。
- 首次全量发现 ABI 测试常量遗漏、Windows 动态库复制时占用，分别修正数字断言和隔离并发复测。另一次 P05 symbol_locations 取消线路缺少 $/cancelRequest，单跑连续 3 次通过，保留原有断言。全量重跑设置 RUST_TEST_THREADS=2。前两轮均在 Rust 或构建阶段失败后停止后续分组。
- Windows 使用 Git Bash 和 E:/flutter/bin，PATH 增加 E:/flutter/bin/cache/dart-sdk/bin。沿用 #563 的隔离方式，设置 FLUTTER_BIN 指向本机分组入口。对 app/test 的 *_test.dart 递归排序，单跑 parity_fs_07、parity_lng_01_modes、06_resolve、09_save、11_tsfix、11_tsimport、11_tsorganize、13_css 系列、14_config_schemas、16_php_lint、18_problems、18_problemnav、19_calls 和 19_types 共 17 文件。余下按从 0 开始的序号除以 5 取余分组，使用独立 TEMP、TMP 和 LOCALAPPDATA，保留 PUB_CACHE。每组执行 `flutter test --no-pub --reporter expanded --concurrency=6`，单文件并发 1。先核对枚举与分组文件一一对应。
- `bash init.sh` 最终通过。Flutter 22 组共 526 个文件，3,370 通过、13 跳过。npm 树最后的顺序和缓存调整晚于对应分组，提交前在同一工作树复跑该文件和两个监听测试，17/17 通过。`flutter analyze --no-pub` 无问题。日志 `commit-npm.log`、`commit-analyze.log`。
- `mem-probe tree` 在 Flutter 分组期间采样 128 次，进程树 Private Bytes 峰值 4,149.4 MiB，含并行测试、编译器和服务进程。复查观测到的 769 个 PID，未发现原实例存活。该负载与 W2 空窗不同，不据此判断产品常驻内存。日志 `suite117mem.jsonl`。
- 本机日志目录 `E:/temp/alula-p08fix/`，包括 stable117.log、stable117/、native117.log、nodefinal.log、desktop578final.log、last-ra.log、last-p08-editor-behavior.log、last-p08-ts-actions.log 和 last-npm-tree.log。日志及本机依赖不随仓库提交。
