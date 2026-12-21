# parity-git-03-batch · SCM 多选与分组暂存（#625）

2026-12-21，基于 main `3f998df7`。固定版 Code - OSS 1.145.0 Development，英文、Default Dark Modern。Alula 为 Flutter 3.50.3 Windows Release，ABI 123。两端 Windows x64、Git 2.56.0.windows.3，使用隔离配置并关闭自动 CRLF 转换。[观测数据](batch-observations.json)保留两端逐步状态、索引、选择集、截图哈希及普通入口内存采样。

## 固定版入口

[资源动作分发](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmViewPane.ts#L467-L486)对选中行传入选择集，对未选行只传入右键或行内目标，文件夹展开为资源。分组与文件选择分开处理。[命令面板](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L1277-L1323)以 Git 启用、可用且有打开的仓库为前提。复用已有键鼠选择和键盘菜单，未引入独立快捷键。

| 命令 | 作用范围 |
| --- | --- |
| [git.stage](../2026-10-27-p00/atomic-contributions.json#L1359046) | [选中项](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1523-L1581)中过滤掉索引侧。工作区和未跟踪行可以混选。 |
| [git.unstage](../2026-10-27-p00/atomic-contributions.json#L1361886) | [仅索引侧](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2034-L2057)。MM 同路径双行按组判断后再去重。 |
| [git.stageAll](../2026-10-27-p00/atomic-contributions.json#L1359283) | [混合显示](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1583-L1593)暂存工作区及未跟踪文件。独立或隐藏时只更新已跟踪项。 |
| [git.stageAllTracked](../2026-10-27-p00/atomic-contributions.json#L1359520) | [已跟踪](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1630-L1638)排除未跟踪和忽略项。 |
| [git.stageAllUntracked](../2026-10-27-p00/atomic-contributions.json#L1359757) | [未跟踪](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1639-L1647)从可见资源取目标。Alula 排除忽略项。 |
| [git.stageAllMerge](../2026-10-27-p00/atomic-contributions.json#L1359994) | [合并组](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1648-L1682)按[冲突类型和标记](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L396-L411)区分已解决、仍有标记和删除选择。 |
| [git.unstageAll](../2026-10-27-p00/atomic-contributions.json#L1362123) | [取消全部暂存](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2058-L2061)。Alula 仅对快照中的索引组按路径执行，不向 Git 发送空集合或全树路径。 |

[组标题](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2270-L2363)的菜单和行内按钮分别对应合并、索引、混合工作区、独立工作区及未跟踪组。Alula 的[列表](../../../app/lib/git/git_changes_list.dart)只在非空组提供动作，折叠不缩小组内范围。[命令注册与写入](../../../app/lib/workbench/workbench_page.dart)使用当前仓库，显式请求属于其他根时拒绝。分组操作不继承多选。无资源参数的单项命令优先使用列表焦点，其次使用活动文件。

## 可复现步骤

1. 在新仓库 main 中提交 a、b、c 三个 txt 文件，各写入 `base 字母` 和 CRLF。创建 other 分支，a、b 写入 theirs 并提交。回到 main，两者写入 ours 并提交。a 写入 index 并暂存。再将 a 至 d 分别写成 UTF-8 BOM、`work 字母 👩‍💻 e\u0301` 和 CRLF。a 同时有暂存及工作区版本。d 未跟踪。
2. 固定版通过本地扩展刷新 Git 状态，使用 SCM 树的选择、右键菜单和行内按钮。Alula 在隔离 Windows Release 入口挂载 WorkbenchPage，向控件发送组合键和指针事件，并通过行内按钮、分组按钮或命令执行。每步读 `git status --porcelain -z` 和 `git ls-files --stage -z`，保留索引模式、对象 ID、冲突阶段及原路径。
3. 依次 Ctrl 选择 a 的索引和工作区行，再 Shift 选择工作区 b。[这三行](alula-git-batch-unselected.png)按组区分。右键未选的 c 并暂存，仅 c 进入索引，原选择保留。点工作区 a 的加号，a 和 b 暂存，原选择[仅剩索引 a](alula-git-batch-unstage.png)。Ctrl 加选索引 b，再点 a 的减号，a、b 取消暂存，选择清空，c 仍暂存。
4. 暂存已跟踪项后 d 仍未跟踪，暂存未跟踪项后索引包含四项。取消全部暂存，再执行混合组全部暂存。固定版切换 `git.untrackedChanges` 到 separate，点击分组按钮后再改回 mixed。Alula 原生记录直接执行两个分类命令，组件另测 separate 的标题按钮和右键入口。
5. 将 a 至 c 的索引及工作树还原至 HEAD，只取消 d 的暂存。合并 other，手工将 a 和 b 写成 resolved 加空格和各自字母，保留 CRLF。[两项均在合并组](alula-git-batch-merge.png)，执行合并组暂存。两端均只暂存 a、b，d 仍未跟踪。上述十个共同检查点的 porcelain 与索引记录逐项相同。
6. Alula 追加故障步骤。取消暂存，选择工作区的 a、b，在写入前移走 b。只有 a 暂存。[失败列表](alula-git-batch-partial.png)显示 b 的相对路径和单独处理入口，d 的字节哈希始终不变。
7. 构建核心后在 app 运行 [flutter test test/parity_git_03_batch_test.dart](../../../app/test/parity_git_03_batch_test.dart)。测试 Ctrl 或 Cmd、Shift、键盘菜单、右键未选行、双仓库同名路径、锁由外部持有再释放、仅重试 c、保留带标记的冲突和单独处理。检查原始字节含 BOM、CRLF、ZWJ、组合字符，核对 HEAD 及非目标仓库索引。首次测试中字符串解码剥离 BOM，改为直接读取 Git 标准输出字节后通过。

## 差异及边界

- [批量执行](../../../app/lib/git/git_index_batch.dart)只对发起仓库的所选路径串行写入，保留 #624 的单文件检查。使用同一仓库写入锁，在批次前后各读一次状态。核对根、分支、HEAD、XY、来源、资源侧和祖先路径。失败不回滚已成功的文件，按项显示原因，当前组仍有该路径时可以再次单独操作。没有自动重试。Git 的逐文件写入不提供整批原子性，预检与实际写入之间仍有外部竞争窗口。
- 固定版支持对未解决冲突批量确认。按本票已解决冲突范围，Alula 仅自动处理没有常见冲突标记、无 NUL 且可解码的 UU 和 AA 文本，读取上限 4 MiB。其余冲突在失败列表单独核对，保留既有单项确认。没有复刻删除冲突的所有上游选项。
- 目标列表、路径映射和错误清单限于当前批次与既有状态输出，关闭对话框后释放，窗口只新增一个批次版本号。无轮询。普通 Windows Release 空窗进程树 Private Bytes 每秒一次采样 30 次，峰值 226.9 MiB、末尾 40% 中位 212.3 MiB，#624 为 219.5 MiB，历史基线为 189.9 MiB。

## 未验证

Linux 与 macOS 原生窗口，物理键鼠、完整 IME、跨窗口视图和撤销链、像素级 golden、远程仓库、过滤器、稀疏检出、超大选择集耗时和压力故障未验。三种 TargetPlatform 只代表组件测试。保留 P06 缺口和 #710 阶段审查。
