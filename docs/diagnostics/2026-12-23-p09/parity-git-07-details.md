# parity-git-07-details · 提交详情与逐文件只读差异（#652）

2026-12-23，基于 main `dde930bf`。Windows x64，Git 2.56.0.windows.3，Code - OSS 1.145.0 Development，Alula Flutter 3.50.3 Release，ABI 124。两端在独立的真实仓库生成相同的 6 个提交，核对 7 组父版本比较、13 项文件变更、16 份单侧快照。[逐项记录、操作前后状态和采样](git-details/observations.json)。

## 入口与预期

| 上游 | Alula |
| --- | --- |
| [git.viewCommit、git.copyCommitId 和 git.copyCommitMessage](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L5103-L5144)、[图上菜单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2727-L2736) | [提交图](../../../app/lib/git/git_graph_pane.dart)单击或 Enter 查看，Space 选择。右键提供查看、复制 ID、复制消息。[工作台](../../../app/lib/workbench/workbench_page.dart)注册同名命令，目标限定在活动根的真实提交行。图上的传入和传出标记没有对象菜单。没有新增全局快捷键。 |
| [元数据与逐文件资源](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/historyProvider.ts#L304-L368) | [GitCommitDetails](../../../app/lib/git/git_commit_details.dart)按完整对象 ID 取作者、邮箱、作者时间、完整消息、父 ID 和增删统计。初始提交用 Git 的空树语义，浅克隆边界另查原始父 ID。合并默认第一父版本，可切换。标题使用 git.commitShortHashLength，改名检测使用 git.similarityThreshold，默认 7 和 50%。 |
| [历史行逐文件打开](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmHistoryViewPane.ts#L2044-L2086) | [详情窗口](../../../app/lib/git/git_commit_dialog.dart)按选定父版本和提交的历史路径，按需从对象库读取。新增只显示新侧，删除只显示父侧，修改和改名使用 [SnapshotComparePreview](../../../app/lib/editor/snapshot_compare_preview.dart) 的只读模式。没有暂存、还原、保存或打开工作树文件的回退。 |

## 夹具和复测

1. 隔离 Git 配置，main，关闭自动换行转换和签名。作者 SCM Fixture，邮箱 fixture@example.invalid，作者和提交时间固定为 2026-01-02T03:04:05Z。初始版本包含 old name.txt（UTF-8 BOM、中文、👩‍💻、组合字符、两行 CRLF）、keep.txt 和 remove.txt（各一行 LF）。
2. 第二次提交将 old name.txt 改名为中文 😀.txt，增加 added.txt、删除 remove.txt、追加 keep.txt。消息为 `rename 😀`、空行、`full message`、空行、`body line 2`。side 和 main 各自增加同名 .txt，使用 --no-ff 合并。最后移除中文 😀.txt 并将 added.txt 改名为 now.txt。再把 keep.txt 改为一行未提交内容。
3. 进入[固定版提交图](git-details/reference-graph.png)和 [Alula 工作台](git-details/alula-workbench.png)。固定版临时扩展调用 Git 历史提供器，对每个父 ID 分别请求文件资源，读取 git URI 的文本和 EOL。调用 git.viewCommit 捕获画面。Alula 临时 Release 入口在真实工作台派发命令、点击提交并打开文件行，再用相同生产读取器及原生 Git 执行器导出全部结果。两端按完整 ID 对齐，UTF-8 BOM 按文本解码语义消除，保留正文中的 CRLF、组合字符和末尾换行。
4. 校验每一项的作者、时间戳、标题、正文、父顺序、文件数及增删行数。按每个父版本核对文件顺序、路径、存在侧、版本、完整文本与 EOL。以上字段在这组夹具中相同。

| 操作 | 固定版 | Alula 实测 |
| --- | --- | --- |
| 初始提交 f4903f1 | [空树到三个新增文件](git-details/reference-first.png) | [初始提交](git-details/alula-first.png)，三个新增文件，共四行 |
| 普通提交 10b40e2 | [四个文件](git-details/reference-ordinary.png) | [完整消息、父版本与变更](git-details/alula-ordinary.png)，+2、−1。即使磁盘已无原文件，仍显示[新增](git-details/alula-added.png)、[修改](git-details/alula-modified.png)、[删除](git-details/alula-deleted.png)、[改名两侧](git-details/alula-renamed.png) |
| 合并 bc0c65c | [默认第一父版本](git-details/reference-merge.png) | [相对 3cf146d](git-details/alula-merge.png) 只有 side.txt。[相对 090ae84](git-details/alula-second.png) 只有 main.txt。第二组与固定版提供器显式传第二父 ID 比较 |
| 复制和失效 | 固定版从历史行取 id 与 message | [组件测试](../../../app/test/parity_git_07_details_test.dart)拦截 Clipboard.setData，断言完整 40 位 ID 和含空行的多行消息。检查右键、Enter、返回焦点、错误根、缺失对象、浅克隆、二进制和刷新过程中迟到的结果。另用真实 Git 制造不同的作者和提交时间，确认显示作者时间 |

## 生命周期与限制

- 前后 HEAD `9df4f58a`，索引树 `05a0a6dd`，本地分支指向未变，keep.txt 和 side.txt 的 SHA-256 样本一致，工作树始终仅 keep.txt 已修改。21 项定向测试通过。首轮完整门禁发现单文件快照硬编码字体。改用工作台编辑器字体和回退字体后，字体与详情合计 19 项复测通过。
- 详情拥有独立的可取消读取器和一组当前父版本结果，关闭、刷新或切仓时释放。限制为元数据 1,048,576 个 UTF-16 单元、128 个父版本、4,096 个文件、变更清单 4,194,304 个 UTF-16 单元、每侧 1,000,000 字节。两侧合计超过 32,768 个单元时在独立 isolate 计算差异。二进制、子模块、非 UTF-8、超限和对象缺失有明确反馈。常规 Release 空窗 30 秒采样稳态 219.3 MiB，仅作阶段基线。

## 差异及未验证项

固定版 git.viewCommit 打开 Multi Diff，Alula 当前为详情窗口与逐文件预览。Multi Diff 由 #654 单独交付。固定版窗口 1280×900，Alula 内容区 1266×683，结构、字体、图标和语言不同，未作像素等价判断。固定版复制入口核对源码与消息字段，Alula 核对平台通道载荷，未改写系统剪贴板。未验证上游第三方消息链接、短码 emoji 替换、超大仓库压力、完整编辑器撤销栈和多视图输入法、全套故障注入、Linux/macOS 原生桌面。阶段审查留给 #710。
