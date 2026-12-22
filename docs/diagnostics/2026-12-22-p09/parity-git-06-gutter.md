# parity-git-06-gutter · 从 Quick Diff 预览暂存或还原当前块（#637）

2026-12-22，基于 main `51f5a0cf`，Windows x64，Git 2.56.0.windows.3。Code - OSS 1.145.0 Development 和 Alula Release（Flutter 3.50.3，ABI 123）分别使用隔离配置和真实本地仓库。[原始数据](gutter-observations.json)包含固定版的预览标题、按钮、行文本和编辑器状态，Alula 的焦点、来源、预览序号、UTF-16 位置、索引与磁盘 SHA-256 及内存读数。

## 入口与实现

| 固定版 | Alula |
| --- | --- |
| [scm/change/title](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2892-L2900) 按 Git 原始资源筛选，[Quick Diff 工具栏](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/quickDiffWidget.ts#L243-L254)传入同一来源内的块号，[成功后关闭](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/quickDiffWidget.ts#L369-L381) | [预览工具栏](../../../app/lib/git/git_quick_diff_peek.dart)在工作树来源提供两个按钮，HEAD 来源均隐藏。文档只读、输入待同步、仓库忙碌或版本失配时禁用或拒绝执行。按钮保留构建时的块对象，焦点和目标随当前编辑器核验。 |
| [git.stageChange](../2026-10-27-p00/atomic-contributions.json#L1361172) 的[命令实现](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1685-L1701) | [索引写入](../../../app/lib/git/git_selected_lines.dart)先比对索引全文和块前后内容，沿用 #629 的 git apply --cached 验证和 #630 的选区补丁。只改目标块。光标跳到下一行，文件末尾夹到文档末端。 |
| [git.revertChange](../2026-10-27-p00/atomic-contributions.json#L1361646) 的[命令实现](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1955-L1973) | [工作台](../../../app/lib/workbench/workbench_page.dart)复用 #636 的单次撤销和版本保护。固定版直接执行。Alula 根据本票取消验收增加[文件与行号确认](alula-git-gutter-confirm.png)，确认后复核当前预览和索引，成功才关闭。 |

## 夹具、复测与结果

1. 仓库关闭 core.autocrlf。为 stage、revert、cancel、stale、undo 各建同内容的 .txt 文件。UTF-8 BOM，CRLF，无末尾换行，共 25 行，每行是 `line N`。提交后把第 2 行改成 staged 并全部暂存。工作区第 6、12、13、20 行分别改成 first、second 😀é、second b、last，形成三个工作树差异块。
2. 将光标放在第 12 行，执行 editor.action.dirtydiff.next。固定版用测试扩展获取编辑器，调试协议读取窗口并向工具栏按钮派发按下与释放。Alula 使用隔离 Release 入口操作实际工作台和按钮，关闭 git.autorefresh 以验证主动刷新。每次先读取状态再触发操作。
3. [第二块](alula-git-gutter-stageBefore.png)显示第 12 至 13 行，序号 2/3。暂存后索引含第 2、12、13 行修改，磁盘和编辑器全文不变，预览关闭。再次执行 next，回到第 13 行[暂存来源的第 2/2 块](alula-git-gutter-stageRemaining.png)，无工作树按钮。
4. 在 revert.txt 对同一位置执行[还原](alula-git-gutter-revertAfter.png)。只恢复第 12、13 行，保留第 6、20 行和部分暂存。文档变脏，磁盘和索引不变。再次执行 next 跳到[第 20 行工作树第 2/2 块](alula-git-gutter-revertRemaining.png)。关闭预览并撤销一次，恢复原文和干净状态。
5. 上述两端共 7 个读数的文本（统一 LF 比较）、索引、磁盘、活动行、预览显隐、打开时的来源与序号、焦点和脏状态均一致。还原后固定版停在第 13 行 UTF-16 列 3，Alula 为列 0。列号从 0 起算。
6. Alula 另测三组保护路径。[取消](alula-git-gutter-cancelAfter.png)保留原块、选区与焦点，磁盘、编辑器和索引不变。[外部 git add](alula-git-gutter-staleAfter.png)后点旧暂存按钮，索引保留外部写入的完整版本。把第 13 行改为 draft，保留旧按钮，[撤销输入后再触发](alula-git-gutter-undoAfter.png)，缓冲区没有 draft，索引仍只含第 2 行修改。

## 回归与未验证项

- [自动化测试](../../../app/test/parity_git_06_gutter_test.dart)覆盖第二块、旧基准、跨来源、只读按钮、取消后再确认、还原后撤销和旧回调。基线两次在 FS-07 的 Git 标记等待失败，修正[文件状态测试](../../../app/test/parity_fs_07_test.dart)的精确路径判断，按目标状态有界等待至多 240 次，每次实等 50 ms。三个平台变体均在 Windows 运行。首次 Emmet 临时目录清理遇到 Windows errno 32，重跑通过。
- 沿用 #633 的 512 KiB 比较基准、每侧 8,192 行、视图生命周期和版本限制，无新增常驻任务。普通入口 Windows 空窗每秒采集一次，共 30 秒。进程树 Private Bytes 峰值 236.1 MiB，末段 40% 中位数 220.0 MiB。#636 为 218.9 MiB，历史基线 189.9 MiB。未据单次采样推断性能变化。启动报告 media_kit 媒体库缺失，未验证媒体功能。
- 未验证 Linux/macOS 原生桌面、真实只读卷、物理键鼠与 IME、逐像素 golden、强杀、磁盘满和 Git 最终派发后的全部竞争时序。P06 历史缺口保留，阶段审查留给 #710。
