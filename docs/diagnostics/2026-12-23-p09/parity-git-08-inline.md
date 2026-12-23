# parity-git-08-inline · 当前行 Blame 标注（#656）

2026-12-23，Windows x64，Git 2.56.0.windows.3，固定版 Code - OSS 1.145.0 Development，Alula 基于 main `44a1705a`，Flutter 3.50.3 Release，ABI 124。[观察记录](git-inline/observations.json)保留同一组提交、固定版查询和选区、行尾元素、Alula 的版本、焦点与标注坐标、工作区前后状态和内存样本。

## 入口与预期

- [固定版命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L5153-L5169)和 [Alula 工作台](../../../app/lib/workbench/workbench_page.dart)都从命令面板执行 `git.blame.toggleEditorDecoration`，反转用户设置 `git.blame.editorDecoration.enabled`。Alula 命令名为「Git / 切换编辑器行归属标注」，未添加快捷键。[默认配置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L4087-L4116)关闭行尾标注，模板 `git.blame.editorDecoration.template` 默认使用 `${subject}, ${authorName} (${authorDateAgo})`。
- [模板](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/blame.ts#L190-L207)由 [GitInlineBlame](../../../app/lib/git/git_blame_inline.dart) 展开 hash、hashShort、subject、authorName、authorEmail、authorDate、authorDateAgo。未知变量原样保留。短哈希默认 7 位，读取 `git.commitShortHashLength`。摘要按 50 个 UTF-16 码元截断并在完整字素边界加省略号，再展开[固定版别名](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/resources/emojis.json)。Alula 将换行合为空格，模板和结果分别限制在 2,048 码元加省略号以内。
- [选区和修改状态](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/blame.ts#L389-L518)对应 [#655 的只读提供器](parity-git-08-blame.md)。[固定版行尾装饰](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/blame.ts#L537-L665)对应 [Alula 行尾布局](../../../app/lib/editor/editor_line_ends.dart)。只在活动视图按选区活动端所在行去重，先判定工作区和暂存状态。标注跟随内容末尾，间隔 50 个逻辑像素，颜色取 `git.blame.editorDecorationForeground`。

## 可复测夹具

1. 两端使用独立配置和临时 Git 仓库。关闭 core.autocrlf 和 commit.gpgsign，初始分支 main。作者及提交者时间固定为 2026-01-02T03:04:05Z，邮箱为小写名字加 @example.invalid。固定版关闭状态栏 Blame，隔离编辑器开关。两端均不忽略空白。
2. Alice 提交 base（1dd95b50f1）。before.txt 为 UTF-8 BOM，逐行以 CRLF 结尾。依次写入 first、white space、third、stage、work、👩‍💻 后接空格和 e 加 U+0301、tail、long 后接一个空格和 190 个 x，再追加 item 0 至 item 99 各一行。second.txt 为 other 加 CRLF，raw.bin 为 01 00 02。
3. Bob 将 before.txt 改名为 `中文 😀.txt`，把第 2 行中间改为四个空格，第 3 行改为 third changed，提交 renamed（3f92e168ee）。Carol 对同一棵树用 git commit-tree 建立无父提交 external（4a21a2f3ca），分支名 alternate。将第 4 行改成 staged 后暂存，再把第 5 行改成 working，保留未跟踪 new.txt。
4. 打开改名后的文件。固定版在隔离扩展宿主中设置选区并读取 Git 查询，用浏览器调试协议记录行尾样式。Alula 在独立 Release 副本中驱动工作台命令，采集渲染位置和正文快照。四光标通过文档的附加选区列表设置，主光标在第 1 行。双光标另用真实命令测试。下表按 1 起算，参考端 JSON 选区从 0 起算。

## Windows 实测

| 操作 | 预期及两端观察 | 截图 |
|---|---|---|
| 选第 2 行，保持默认关闭 | 均无标注，固定版读取次数为 0 | [参考](git-inline/reference-off.png) · [Alula](git-inline/alula-off.png) |
| 执行开关，定位第 3 行 | 显示 renamed、Bob 和相对时间 11 个月，颜色 #969696 | [参考](git-inline/reference-on.png) · [Alula](git-inline/alula-on.png) |
| 短哈希改为 10 位，按下方模板选第 1、2、4、5 行 | Alice 对应 base，Bob 对应 renamed。后两行分别为已暂存和工作区未提交，无历史作者 | [参考](git-inline/reference-multiple.png) · [Alula](git-inline/alula-multiple.png) |
| 改用 `${hashShort} — ${authorName}`，通过 workbench.colorCustomizations 改前景为 #ff66aa | 四行文本和颜色同步更新，未提交行继续使用状态文本 | [参考](git-inline/reference-theme.png) · [Alula](git-inline/alula-theme.png) |
| 定位第 8 行行首附近 | 标注保留在长行末尾，屏内无覆盖。Alula 标注横坐标约 1970 | [参考](git-inline/reference-long.png) · [Alula](git-inline/alula-long.png) |
| 到第 8 行末尾并横滚 | 标注进入视口，Alula 约为 x=1017。参考端 revealRange，Alula 主动滚至最右端 | [参考](git-inline/reference-end.png) · [Alula](git-inline/alula-end.png) |
| 纵滚至第 86 行 | 只有第 86 行的 Alice 可见，Alula 约为 y=632 | [参考](git-inline/reference-scroll.png) · [Alula](git-inline/alula-scroll.png) |
| 右分屏并定位首行 | 仅右侧 Alice，旧侧清空 | [参考](git-inline/reference-split.png) · [Alula](git-inline/alula-split.png) |
| 切回左组第 2 行 | 仅左侧 Bob，右侧清空 | [参考](git-inline/reference-left.png) · [Alula](git-inline/alula-left.png) |
| 第 3 行前插入 inserted 和换行，不保存，再定位插入行 | 版本 2，dirty，显示未提交 | [参考](git-inline/reference-dirty.png) · [Alula](git-inline/alula-dirty.png) |
| 撤销，定位首行 | 版本 3，恢复原文和干净状态，显示 Alice | [参考](git-inline/reference-undo.png) · [Alula](git-inline/alula-undo.png) |
| 外部 git switch alternate，执行 git.refresh 后选第 2 行 | 同一路径、相同文件内容，归属从 Bob 变为 Carol，旧提交已消失 | [参考](git-inline/reference-branch.png) · [Alula](git-inline/alula-branch.png) |
| 切回 main，刷新并关闭标注 | 标注清空，文档仍为版本 3。Alula 的 HEAD、索引树、引用、状态和磁盘摘要与开始时一致 | [参考](git-inline/reference-closed.png) · [Alula](git-inline/alula-closed.png) |

多选模板为 `${hashShort} | ${authorName} | ${authorEmail} | ${subject} | ${authorDate} | ${authorDateAgo} | ${other}`，最后一项原样可见。两端均为 UTC+8，参考端呈现 1/2/2026, 11:04:05 AM 和 11 months ago，Alula 呈现 2026-01-02 11:04:05 和 11 个月前。逐项核对提交、版本、dirty、行号、数量、颜色后，归一日期和未提交文案，13 组文本一致。参考端在编辑前关闭右组，Alula 保留分屏。

## 稳定性与差异

- [两项自动测试](../../../app/test/parity_git_08_inline_test.dart)覆盖七种变量、未知项、Emoji 别名与截断、BOM、CRLF、ZWJ 和组合字符。用 editor.addCursorBelow 和 editor.cursorUndo 增减选区。实测行尾与标注相隔 50 个逻辑像素（容差 1.5），点击标注中心仍落在原行尾。切换开关和分屏不写正文，关闭后一次撤销恢复磁盘版本，核对了文件字节和索引记录。
- [编辑器接入](../../../app/lib/editor/rust_text_input_field.dart)在文本外单独绘制标注，不参与指针命中。换文件、窗口版本失配或隐藏的折叠行不绘制，输入法合成、替换预览和末行不完整时暂避。关闭后撤销对提供器的监听。无新增后台轮询或跨文档缓存，布局随输入窗口和选区更新。
- 固定版在非导航事件中抑制文件起点的单光标标注，输入工作区变更后也等待导航。Alula 按有效选区和文档版本更新，首次打开或刚输入时可能更早显示。本次编辑后显式移动光标，外部切分支后显式刷新，未量化自动刷新时延。
- 常规 Release 入口另测空窗 30 秒，1 个进程，Private Bytes 峰值 235.4 MiB，稳态 220.4 MiB。比 [#655](parity-git-08-blame.md) 高 2.9 MiB，比[历史 MVP 空窗](../../baselines/2026-10-26/README.md)高 41.2 MiB。空窗样本无法分离标注开启后的增量。

## 未验证项

固定版 1280×900，Alula 内容区 1266×683。未验收相同字体、DPI 和窗口下的逐像素差异、原生 Linux/macOS 交互、全部输入法与多光标组合、历史虚拟资源、故障注入和大仓库性能。本票仅覆盖普通文件的编辑器标注，阶段审查留给 #710。
