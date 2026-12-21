# parity-git-06-peek · 从行号栏预览并导航修改（#633）

2026-12-22，main `611f968f`。Windows x64，Git 2.56.0.windows.3，Code - OSS 1.145.0 Development 和 Alula Windows Release（Flutter 3.50.3，ABI 123）。[两端读数](peek-observations.json)记录固定版活动编辑器、内嵌比较 DOM、Alula 输入焦点、UTF-16 偏移、滚动、命令与比较块，以及两个文件的 HEAD、索引和磁盘 SHA-256。两端结束时三组哈希分别一致。

## 入口与范围

| 固定版入口 | 操作与 Alula 实现 |
| --- | --- |
| [scm.diffDecorationsGutterAction](../2026-10-27-p00/atomic-contributions.json#L980433) 和 [鼠标行为](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/quickDiffWidget.ts#L713-L764) | 默认 diff，点击行号栏右缘的修改标记展开，再点同块关闭。none 不从行号栏打开。沿用 [#632](parity-git-06-quick.md) 的装饰可用条件与 Git 基准。 |
| [editor.action.dirtydiff.next](../2026-10-27-p00/atomic-contributions.json#L1832925) 和 [previous](../2026-10-27-p00/atomic-contributions.json#L1832978) | [Alt+F3 和 Shift+Alt+F3](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/quickDiffWidget.ts#L769-L834) 首次包含当前块，选中块末行，已打开时在同一来源内循环。工具条也有前后按钮。 |
| [workbench.action.editor.nextChange](../2026-10-27-p00/atomic-contributions.json#L1891702) 和 [previousChange](../2026-10-27-p00/atomic-contributions.json#L1891755) | [Alt+F5 和 Shift+Alt+F5](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/quickDiffWidget.ts#L835-L912) 跳到其他块的起始行，不开预览。[转到菜单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/quickDiffWidget.ts#L914-L931)的[下一处](../2026-10-27-p00/atomic-contributions.json#L981945)和[上一处](../2026-10-27-p00/atomic-contributions.json#L982097)复用命令。 |
| [closeQuickDiff](../2026-10-27-p00/atomic-contributions.json#L1824869)、[toggleQuickDiffWidgetFocus](../2026-10-27-p00/atomic-contributions.json#L1872516) | [Escape、Shift+Escape、Ctrl+K F2](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/quickDiffWidget.ts#L934-L974)，macOS 绑定 Cmd+K F2。关闭或比较结果清空时回到原编辑器，焦点切换不改文本。 |
| [提供者过滤](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/quickDiffModel.ts#L291-L342)、[导航](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/quickDiffModel.ts#L440-L501)、[切换基准](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/quickDiffWidget.ts#L281-L310) | 索引对当前文本为工作树来源，HEAD 对当前文本为暂存来源。相同范围和相同旧文本合并。Alula 的切换按钮通过本地 quickDiff.base.switch 选择另一来源最近的块。只有一个来源时隐藏按钮。 |

[比较模型](../../../app/lib/git/git_quick_diff.dart)复用每个挂载视图的有界后台行差异。单个 Git 版本至多 512 KiB，当前文档至多 524,288 UTF-16 单元，每侧至多 8,192 行。按文档版本和仓库快照校验结果。切换文档或卸载时移除视图记录。保存清除 dirtyDisk 后，有已知修改的视图继续比较，避免 Git 尚未刷新时丢失预览。[内嵌控件](../../../app/lib/git/git_quick_diff_peek.dart)复用编辑器布局，限高 8 至 16 行，按需构建可选择的删除和新增文本行。没有新增常驻进程或轮询。

## 复测与实测

1. 按 [#632 的夹具步骤 1–2](parity-git-06-quick.md)准备 main.txt 等文件。首次提交时再加入 only.txt，共三行 top、old、bottom，UTF-8 BOM、CRLF、无末尾换行。两个独立仓库均不转换换行。Alula 关闭 git.autorefresh，确保保存用例无需依赖 Git 刷新。
2. 固定版通过测试扩展设置活动选区和执行命令，每步等待约 1 秒，再读内嵌视图 DOM 与编辑器状态。后台窗口单独执行 closeQuickDiff 未关闭控件，复测先通过调试协议发送 Escape。Alula 隔离 Release 入口挂载 WorkbenchPage，操作编辑器和命令服务并截取实际窗口。除额外的来源切换外，16 步活动行、预览显隐、打开时的来源与序号一致。逐块核对旧、新文本在固定版显示行中出现。
3. 运行 `bash scripts/build_core.sh`，进入 app 执行 `flutter test --no-pub test/parity_git_06_peek_test.dart`。[回归测试](../../../app/test/parity_git_06_peek_test.dart)覆盖真实 Git、行号栏点击、多行块末行、键盘前后导航、焦点往返、来源按钮、Escape 回焦、编辑后刷新、保存与清空。

| 步骤与预期 | 实测 |
| --- | --- |
| 第 1 行显示下一处，再向前循环，关闭后保持定位 | [首块](alula-git-peek-first.png)为第 2 行暂存来源 1/1，line 2 → index。再向下仍在第 2 行，关闭后两端均在第 2 行第 1 列。 |
| 第 10 行显示当前块，向下到纯删除，再向上 | [工作树 2/5](alula-git-peek-middle.png) 显示 line 9 → 中😀é。[删除 3/5](alula-git-peek-removed.png) 锚定第 12 行，旧行 line 12，无新增行。向上回到第 10 行。 |
| 转换来源 | [Alula 切换后](alula-git-peek-source.png)第 2 行显示暂存来源，外层光标仍在第 10 行。固定版有两种来源的实测，未操作其下拉切换。 |
| 第 85 行打开，向下再向上，确认滚动与首尾循环 | [末块](alula-git-peek-last.png) 5/5 显示 line 85 → far，向下回到新增 insert 的第 6 行 1/5，再向上回到第 85 行。Alula 纵向偏移约 1268 → 95 → 1268。 |
| 关闭后从第 10 行只跳转 | 下一处到第 12 行，上一处到第 10 行，两端均未打开预览。 |
| only.txt 第二行改为 fresh，显示修改，再改为 changed again 并保存 | 两端旧行一直是 old。[保存后](alula-git-peek-saved.png)仍有比较和编辑焦点，磁盘为 changed again。 |
| 在缓冲区恢复 old，再执行显示下一处 | [无差异](alula-git-peek-cleared.png)，两端仍在第 2 行，无预览。磁盘保留已保存内容。Alula 导航不可用，关闭命令随预览消失。 |

## 差异和未验证项

- 固定版内嵌比较含上下文、行号与暂存、还原工具。Alula 本票仅提供修改行、来源和导航，使用双向切换按钮。固定版扩展替换整行后光标仍在行首，Alula 测试入口模拟输入将光标置于新文本末尾，保存后分别为零基列 0 和 13，恢复 old 后为 0 和 3。未对等模拟两端物理输入。
- 普通 Release 空窗 mem-probe 30 秒，每秒一次。进程树 Private Bytes 峰值 233.7 MiB，尾部 40% 中位数 219.7 MiB，#632 为 220.4 MiB，历史参考 189.9 MiB。启动提示 media_kit 媒体库缺失。此样本未测打开大块时的峰值。
- 未验证 Linux/macOS 原生桌面、统一字体与尺寸的像素 golden、IME、复杂折叠、极长行、第三方来源、长时间压力及故障恢复。保留历史 P06 缺口与阶段审查 #710。
