# parity-git-07-multidiff · 提交与 SCM 资源组（#654）

2026-12-23，main `d4d4d7b9`。Windows x64，Git 2.56.0.windows.3，Code - OSS 1.145.0 Development，Alula Flutter 3.50.3 Release，ABI 124。[观察记录](git-multidiff/observations.json)包含固定版输入、编辑区文本、Alula 逐项左右读取、选择、折叠、标签、前后状态和采样。

## 入口和预期

- 固定版[提交和组命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L5064-L5142)分别打开提交快照与 SCM 动态输入。[组菜单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2290-L2353)区分工作区、暂存和单列的未跟踪组。根据[资源定义](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L580-L650)核对左右路径及版本，[动态来源](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/multiDiffEditor/browser/scmMultiDiffSourceResolver.ts#L160-L238)按路径排列，跟随资源组变化。
- Alula 在[提交图](../../../app/lib/git/git_graph_pane.dart)打开提交，或在[资源组](../../../app/lib/git/git_changes_list.dart)用操作按钮、上下文菜单、中键打开比较。[工作台](../../../app/lib/workbench/workbench_page.dart)按提交 SHA 或组保留独立输入。Git Diff 面板可切换和关闭。文件标题折叠单项，工具栏和[对应命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/multiDiffEditor/browser/actions.ts#L144-L205)支持折叠、展开和前后导航。锁图标查看只读版本，铅笔打开与原文档共享的可编辑比较。
- [打开所有更改](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L824-L842)的预期是后台打开工作区和未跟踪组中未删除的文件，保留当前编辑器。单独暂存的文件不在集合中。

## 夹具和复测

1. 在两个临时目录各建 main，关闭 core.autocrlf 和 commit.gpgsign。作者及提交者均为 SCM Fixture、fixture@example.invalid，时间 2026-01-02T03:04:05Z。文本默认单行 UTF-8，以 LF 结束。在 base 提交中，both.txt、old.txt、remove.txt、gone.txt、zap.txt 依次写入 initial、rename、removed、gone、zap，raw.bin 写入字节 01 00 02。
2. both.txt 改为 head，old.txt 改名为 history.txt，删除 remove.txt，提交 ordinary。再把 both.txt 改为 index，history.txt 改名为「中文 😀.txt」，删除 gone.txt，暂存全部。此后将磁盘 both.txt 改为 disk，删除 zap.txt，raw.bin 改为 01 00 04，新增 a.txt（first）及 new.txt（UTF-8 BOM、added、CRLF）。
3. 设置 git.untrackedChanges 为 separate，关闭自动刷新。打开 both.txt，编辑为 dirty，保留未保存状态。固定版用临时扩展调用下表命令并捕获资源定义、编辑区和标签，Alula 用临时 Release 入口调用工作台命令并最大化面板，另用生产读取器记录每项内容。依次打开四个输入，在更改组调用 multiDiffEditor.collapseAll、expandAll、goToNextChange、goToPreviousChange。
4. 仅在夹具内执行 `git add zap.txt` 和 git.refresh，观察工作区列表。再执行 `git reset -q HEAD -- zap.txt`、刷新、关闭比较，最后调用 git.openAllChanges。复核索引、工作区和未保存正文。自动化复测在构建 core 后于 app 下运行 `flutter test test/parity_git_07_multidiff_test.dart`。

## 实测

| 操作 | 固定版 | Alula | 文件顺序、内容与结果 |
| --- | --- | --- | --- |
| 打开工作区 | [固定版](git-multidiff/reference-start.png) | [Alula](git-multidiff/alula-start.png) | both.txt 为 MM，磁盘 disk，未保存正文 dirty。两组分别包含同一路径。 |
| git.viewCommit | [固定版](git-multidiff/reference-commit.png) | [Alula](git-multidiff/alula-commit.png) | 父提交 b32cbbf → c99f635。both.txt 为 initial → head，old.txt → history.txt 保持 rename，remove.txt 删除。全部只读。 |
| git.viewStagedChanges | [固定版](git-multidiff/reference-staged.png) | [Alula](git-multidiff/alula-staged.png) | both.txt 为 head → index，gone.txt 删除，history.txt → 中文 😀.txt。右侧为索引或空，只读。 |
| git.viewUntrackedChanges | [固定版](git-multidiff/reference-untracked.png) | [Alula](git-multidiff/alula-untracked.png) | a.txt、new.txt，左侧空，右侧为可编辑文件。Alula 读取 new.txt 保留 CRLF，正文不含 BOM。 |
| git.viewChanges | [固定版](git-multidiff/reference-working.png) | [Alula](git-multidiff/alula-working.png) | both.txt 为 index → dirty，右侧可编辑。raw.bin 的显示见下方差异。zap.txt 为 HEAD → 空，只读。 |
| 折叠全部 | [固定版](git-multidiff/reference-collapse.png) | [Alula](git-multidiff/alula-collapse.png) | 三个标题仍可见。 |
| 展开全部 | [固定版](git-multidiff/reference-expand.png) | [Alula](git-multidiff/alula-expand.png) | 恢复三个文件，both.txt 的首处差异为导航起点。 |
| 下一处 | [固定版](git-multidiff/reference-next.png) | [Alula](git-multidiff/alula-next.png) | 进入 raw.bin。 |
| 上一处 | [固定版](git-multidiff/reference-previous.png) | [Alula](git-multidiff/alula-previous.png) | 返回 both.txt。 |
| 暂存删除并刷新 | [固定版](git-multidiff/reference-changed.png) | [Alula](git-multidiff/alula-changed.png) | 3 项变为 2 项，移除 zap.txt，保留 both.txt 和 raw.bin。Alula 仍选中 both.txt。 |
| git.openAllChanges | [固定版](git-multidiff/reference-all.png) | [Alula](git-multidiff/alula-all.png) | 前台保留未保存的 both.txt，后台加入 a.txt 和 new.txt。固定版还打开 raw.bin。 |

11 次记录均保留未保存文档。Alula 前后 HEAD c99f635、索引树 e90ab3f7、7 条状态、main 引用以及 both.txt、new.txt 的 SHA-256 一致。最初展开后第一次导航仍在 both.txt，修正首次载入时的差异位置后重新采集了整套截图。

## 容量、失败和编辑验证

- [多文件视图](../../../app/lib/git/git_multi_diff_view.dart)用虚拟列表展示[复用的 P04 差异行](../../../app/lib/editor/bulk_edit_multidiff_preview.dart)。最多保留 8 个输入，保留清单、选择和折叠状态。离屏销毁、折叠、切换和关页释放对应读取器。刷新后校验输入版本并丢弃迟到结果。当前文件仍在时按路径定位，消失时选择邻项。
- [读取器](../../../app/lib/git/git_multi_diff.dart)单独处理每个文件。SCM 每组最多 16,384 个文件，超出时标题提示。历史沿用 4,096 项限制，单侧最多 1,000,000 字节。工作区沿用 Git 预览限制。两侧总长度超过 32,768 个 UTF-16 码元时在独立 isolate 计算行差异。过大、二进制或读取失败在本项提示并提供重试。
- [测试](../../../app/test/parity_git_07_multidiff_test.dart)使用真实 Git 验证改名、删除、同路径不同版本、未跟踪和只读边界。模拟 1,500 项时首屏读取调用少于 24 次。首项报错，第二项往返导航，第三项延迟。刷新移除首项后保留第二项和 scm.multiDiff 焦点，关页后完成延迟读取无异常。工作台测试另外覆盖 BOM、CRLF、组合字符和 emoji，编辑右侧同步到 Rust 共享文档，索引和磁盘不变。
- 常规 Release 空窗 mem-probe 采样 30 秒，1 个进程，峰值 237.0 MiB，稳态 224.1 MiB。比[历史 MVP 空窗](../../baselines/2026-10-26/README.md)高 44.9 MiB，较 [#653](parity-git-07-compare.md) 高 2.0 MiB。构建和负载不同，无法据此归因于 Multi Diff。

## 差异与未验证项

- 固定版对夹具的三字节 raw.bin 显示控制字符，并在打开所有更改时加入标签。Alula 检出 NUL 后在比较内提示二进制，普通文本编辑器返回 BinaryFile，继续打开其他文件。两个工作台均未写回文件。固定版后台标签完成顺序可能不同，Alula 还保留原有空白页。
- Alula 使用 Git Diff 面板，通过铅笔进入共享文档比较，无法在列表行直接输入。引用比较沿用 #653 的逐文件窗口。未覆盖实验性树视图、所有排序及区域设置组合、相同字体与 DPI 的像素对照（固定版 1280×900，Alula 内容区 1266×683）、Linux/macOS 原生交互、超大仓库的峰值内存、完整资源故障和跨视图输入法矩阵。阶段审查留给 #710。
