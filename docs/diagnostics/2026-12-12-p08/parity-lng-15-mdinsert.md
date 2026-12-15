# parity-lng-15-mdinsert · Markdown 源编辑器的链接插入、粘贴与拖放

2026-12-15，Issue #451。固定版 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 提供从工作区插入链接、插入图片命令，支持剪贴板文本 URL、URI 列表及文件拖放。Alula 的 Markdown 源编辑器沿用 EDT-11 粘贴选择和资源拖放，按 `editor.pasteAs.preferences` 匹配 `markdown.link` 及下层格式，读取 Markdown 的资源级 URL 粘贴、文件粘贴及拖放设置。[上游命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/markdown-language-features/src/commands/insertResource.ts) · [上游 URL 粘贴](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/markdown-language-features/src/languageFeatures/copyFiles/pasteUrlProvider.ts) · [上游资源粘贴和拖放](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/markdown-language-features/src/languageFeatures/copyFiles/dropOrPasteResource.ts)

| N.2 试例 | 预期与实测 |
|---|---|
| 选区和 URL | 无选区时普通粘贴仍插入 URL；选中含 Emoji 的标题后以原标题生成超链接，代码围栏内仍为普通文本。Paste As 明确选择链接时可以用默认标题。URL 参数、括号、百分号编码和 fragment 保留 |
| 工作区命令 | 从工作区选择两个文件后按顺序生成以源文档目录为基准的相对路径。强制链接格式可引用图片，图片命令支持多文件并以换行分隔。路径包含空格、中文或不配对括号时使用尖括号，保留 Markdown 标签的方括号转义 |
| 拖放和冲突 | Flutter 工作台通过 Explorer 拖放手势及模拟系统文件数据入口插入链接。多文件系统拖放只接受复制操作，源文件和已存在的同名目标保持原样。拒绝过期文档版本，直接插入、文件拖放及连续切换粘贴类型各以一条编辑历史撤销 |
| 设置、取消与只读 | 优先种类可使图片文件先以链接格式插入，然后切回图片。关闭粘贴或资源选择面板后源文本不变。只读文件的工作区插入命令不可用，文件拖放关闭 |
| 固定版对照 | 单独执行固定版渲染及 smart 条件函数，4 个文本结果与 5 个上下文选择结果逐项匹配。相对 file URI 的锚点在 Alula 继续保留，文件名内的字面 `#`、`?`、`%` 转义以保持其作为路径的一部分 |

选区、版本和撤销共用 EDT-11 的编辑路径，避免为 Markdown 另建写盘逻辑。资源复制、目标路径选择、冲突策略和预览交互由 P12 MDK-07 使用 [共享样本](../../../scripts/html-language-server/fixtures/markdown_link_moves.json) 联调。本切片验收的是现存资源的源文字链接。

GitNexus 编辑前将粘贴应用和选区快照列为 HIGH，将编辑器输入控件列为 CRITICAL。新增文档上下文读取上限为 64 Ki UTF-16 code units，粘贴缓存随现有编辑器会话保存候选及原选区，单种格式生成结果受 1 Mi UTF-16 code units 上限约束。Windows 工作台测试进程树采样 33 次，Private Bytes 峰值 408.3 MiB，测试进程全部退出。[Windows 空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md)是不同负载的 Release 进程。

## 复测

~~~sh
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/markdown_insert_test.dart test/parity_lng_15_markdown_insert_workbench_test.dart test/workbench_paste_as_test.dart test/editor_native_text_drag_drop_test.dart)
bash init.sh
~~~

Windows x64 工作台日志见 `E:/temp/alula-451-widget-final.log`，固定版对照见 `E:/temp/alula-451-upstream-parity.log`，进程树采样见 `E:/temp/alula-451-memory.json`。本地真实桌面系统文件拖放、macOS 原生桌面、ARM64 实机、同负载 Release 内存及控件像素待复验。[文本测试](../../../app/test/markdown_insert_test.dart) · [工作台测试](../../../app/test/parity_lng_15_markdown_insert_workbench_test.dart)
