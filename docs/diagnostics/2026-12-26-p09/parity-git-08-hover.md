# parity-git-08-hover · 状态栏和行尾提交详情（#657）

2026-12-26，Windows x64，Git 2.56.0.windows.3，Alula 基于 `fb5bac18`，Flutter 3.50.3，ABI 124。Windows Release 截图为 1582 × 891 物理像素，120 DPI。本次参考端为 Code - OSS 固定提交的 Git 扩展代码，未做两端桌面像素验收。

## 入口与对照

| 固定版入口 | 预期与 Alula 行为 |
|---|---|
| [设置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L4087-L4116)与[命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L5153-L5169) | 命令面板 `git.blame.toggleStatusBarItem` 切换用户设置 `git.blame.statusBarItem.enabled`，默认开启。未增加默认快捷键。行尾标注沿用 #656，默认关闭。设置 `git.blame.editorDecoration.disableHover` 默认关闭，开启后保留行尾文字及状态栏功能。 |
| [状态栏](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/blame.ts#L675-L762) | 主选区活动端决定行号。默认 `git.blame.statusBarItem.template` 为 `${authorName} (${authorDateAgo})`，复用 [#656 七种变量](../2026-12-23-p09/parity-git-08-inline.md)和仓库短哈希设置。未提交行显示状态，无提交操作。没有行记录时隐藏。 |
| [行尾悬停](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/blame.ts#L558-L588)与[提交动作](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/hover.ts#L162-L176) | 固定版按位置命中行末。Alula 在标注文字范围监听鼠标，点击仍交给编辑器。状态栏和标注共用[提交悬停](../../../app/lib/git/git_blame_hover.dart)。显示作者、邮箱、相对和绝对时间、消息、文件数和增删行。打开提交对应 `git.viewCommit`，复制完整哈希对应 `git.copyContentToClipboard`，齿轮对应 `workbench.action.openSettings` 搜索 `git.blame`。Alula 通过现有提交读取、多文件比较、Clipboard 和设置界面实现这些操作，不依赖提交图已加载该行。 |

[固定版结果](git-hover/ref657.json)来自在 Node 中转译并执行该提交的 `extensions/git/src/blame.ts` 与 `hover.ts`。模拟编辑器、状态栏、配置、仓库和取消令牌，日期相对值替换成占位符。输入为 Alice 的提交、40 个 a 的哈希、文件路径 `/repo/中文 😀.txt`，第 1 行末列为 7，第 2 行未提交。验证末列命中、列 6 与未提交行不返回详情、读取期间取消、禁用后解除注册和无行记录隐藏。结果中的 2 个插入行来自模拟统计。该记录不代表桌面渲染、真实 Git 读取或远端服务。

## Windows 复测

1. 隔离 HOME，初始化 main，关闭 core.autocrlf、commit.gpgsign。作者及提交者 Alice，alice@example.invalid，时间均为 2026-01-02T03:04:05Z。文件名 `中文 😀.txt`，UTF-8 BOM，每行以 CRLF 结束。依次写入 👩‍💻、空格和 e 加 U+0301 组成的首行、second、third。提交 base，正文为 Committed line details。创建空提交 newer。将第二行改成 staged 并暂存，再把第三行改成 working。
2. 设置 `git.blame.editorDecoration.enabled=true`，状态栏模板为 `${authorName} · ${hashShort}`，`git.commitShortHashLength=10`，禁用自动刷新。Release 恢复该文件后依次移动鼠标和光标。

| 操作 | 预期与实测 |
|---|---|
| 悬停第一行的标注和状态栏 | 均为 Alice、26ba97f110、base、提交正文和 1 个文件 +3 −0。[行尾](git-hover/line.png) · [状态栏](git-hover/status.png) |
| 光标移到第 2、3 行 | 分别显示[尚未提交（已暂存）](git-hover/staged.png)与[尚未提交](git-hover/working.png)，不保留旧作者。 |
| 光标移到末尾空行 | [两个入口均隐藏](git-hover/empty.png)。 |
| 返回首行，点击状态栏悬停卡片中的短哈希 | [Git Diff](git-hover/opened.png) 打开 base，定位该文件的原始三行。当前缓冲区仍显示 staged 和 working。 |

关闭窗口后复查，操作前后 HEAD 均为 `6eccb15a7cd230868556c139df2dd8bd69df66a1`，第一行归属于 `26ba97f11033fcc6e1c483349f67fafd68099f94`。索引仍为 100644、stage 0、`763bb2e7f2cb80fca7537b367ef9b8a0283ae932`。状态 MM，磁盘 SHA-256 均为 `c0c48e13c196a3ac1f07fa9bd3bce0410f788ce8c640ce9172f1bd930bcb956d`。

## 回归与资源

在 app 运行 `flutter test test/parity_git_08_hover_test.dart test/parity_git_08_inline_test.dart test/parity_git_08_blame_test.dart`。8 项通过。[新增用例](../../../app/test/parity_git_08_hover_test.dart)使用真实仓库断言完整剪贴板参数、状态栏点击目标、模板、独立开关、未提交行、代理对中间的临时选区和状态栏方向键导航、两次 Esc 回到编辑器。另用可延迟的 Git 响应覆盖 Esc、跨根同名文件、禁用后旧响应抵达。原订阅测试显式关闭状态栏以验证最后一个订阅者离开后释放数据。

[Blame 提供器](../../../app/lib/git/git_blame_host.dart)共享当前版本数据。悬停延迟 300 ms，移出 180 ms 后关闭。每个已打开的卡片只保留一次读取结果，离开、取消、换行或失效时关闭专用读取器。沿用[提交详情](../../../app/lib/git/git_commit_details.dart)的 1 MiB 消息、4 MiB 变更清单和 4,096 文件上限，无轮询。

使用 mem-probe 以空白配置启动常规 Windows Release，各采 30 秒，每秒一次。进程树 Private Bytes 尾段中位数从[改前 213.4 MiB](git-hover/657-before.json)到[改后 215.9 MiB](git-hover/657-after.json)，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 36.7 MiB。两次均为一个进程。单次空窗差值不能推断打开仓库后的悬停开销。

## 差异与未验证项

悬停展示本地纯文本，消息面板最多显示 8 行。与上游在行末命中区域、文案、日期格式、作者链接、远端头像和远端操作上有差异。未做 Linux/macOS 桌面、同条件逐像素、系统剪贴板读回、设置齿轮实机、完整 IME、远程服务、强杀和磁盘满验收。
