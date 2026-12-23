# parity-git-08-blame · 活动文档的逐行归属（#655）

2026-12-23，main `2d3a9c35`，Windows x64，Git 2.56.0.windows.3，Code - OSS 1.145.0 Development，Alula Flutter 3.50.3 Release，ABI 124。[观察记录](git-blame/observations.json)含固定版逐次查询、完整提交 ID、状态栏读数、Alula 活动文档的逐行结果、磁盘状态和内存采样。

## 固定版入口和预期

- [配置默认值](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L4087-L4116)为 git.blame.editorDecoration.enabled 关闭，git.blame.statusBarItem.enabled 开启，git.blame.ignoreWhitespace 关闭。[控制器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/blame.ts#L272-L328)按消费者启停监听，切换忽略空白时清理缓存。
- [仓库](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L2536-L2541)读取 ignoreWhitespace。[blame2](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2705-L2726)调用 git blame --root --incremental，忽略空白时增加 -w。[解析器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L1262-L1318)按提交组织从 1 开始、含末行的区间。
- [编辑器映射](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/blame.ts#L389-L518)优先判定工作区变化，再识别已暂存行，最后映射回提交。固定版对选中行显示结果，未提交行在光标导航时显示文字。本票交付归属数据，未新增用户命令、菜单和键位。

## 夹具和复测

1. 两端分别在临时目录建 main，禁用 core.autocrlf 和 commit.gpgsign。作者与提交者时间均为 2026-01-02T03:04:05Z，邮箱为小写作者名加 @example.invalid。Alice 提交 base。before.txt 为 UTF-8 BOM，每行以 CRLF 结束。依次为 first、white space、third、stage、work、👩‍💻 后跟空格和 e 加 U+0301、tail。second.txt 为 other 加 CRLF，raw.bin 为字节 01 00 02。
2. Bob 将 before.txt 改名为「中文 😀.txt」，第 2 行内部空格从 1 个改为 4 个，第 3 行改为 third changed，提交 renamed。将第 4 行改为 staged 并暂存，此后将第 5 行改为 working，新增未跟踪 new.txt（untracked 加 CRLF）。
3. 固定版在独立开发宿主中记录 repository.blame2 的实参和结果。先关两个消费者，[第 2 行](git-blame/reference-disabled.png)查询 0 次。开启状态栏并用短哈希、作者和摘要显示结果。先记录[默认空白规则](git-blame/reference-normal.png)，再[忽略空白](git-blame/reference-ignored.png)，然后恢复默认。共查询三次。把 inserted 加 CRLF 插到原第 3 行前，不保存。依次移动到每行，未重查。切到 second.txt、切回并再次切到 [second.txt](git-blame/reference-switch.png)，再打开[未跟踪文件](git-blame/reference-untracked.png)。
4. Alula 两个独立 Release 临时入口分别用[默认](git-blame/alula-normal.png)和[忽略空白](git-blame/alula-ignored.png)配置打开相同文件。用临时监听器订阅 [GitBlameHost](../../../app/lib/git/git_blame_host.dart) 的活动文档，在插入前后导出行号、提交、来源路径、来源行、暂存状态、文档版本与正文，再撤销订阅。截图展示输入，逐行数据见观察记录。构建核心后在 app 下运行 `flutter test test/parity_git_08_blame_test.dart` 可复测[真实 Git、边界、竞态和工作台](../../../app/test/parity_git_08_blame_test.dart)。

## 实测

Alice 为 `9f02ead`，Bob 为 `886bbe0`。两端此两次提交的完整 ID 一致。默认规则下 Bob 负责原第 2–3 行，忽略空白后仅第 3 行。其余行归 Alice。插行后按默认规则逐行对照如下。

| 固定版光标行 | 文本 | 固定版归属 | Alula 归属和来源 |
| --- | --- | --- | --- |
| [1](git-blame/reference-row1.png) | first | Alice | Alice，before.txt 第 1 行 |
| [2](git-blame/reference-row2.png) | white 与 space 间四个空格 | Bob | Bob，新路径第 2 行。忽略空白时为 Alice，before.txt 第 2 行 |
| [3](git-blame/reference-row3.png) | inserted | Not Committed Yet | 未提交，来自未保存的正文 |
| [4](git-blame/reference-row4.png) | third changed | Bob | Bob，新路径第 3 行 |
| [5](git-blame/reference-row5.png) | staged | Not Committed Yet (Staged) | 已暂存，无提交 |
| [6](git-blame/reference-row6.png) | working | Not Committed Yet | 工作区修改，无提交 |
| [7](git-blame/reference-row7.png) | 👩‍💻 é | Alice | Alice，before.txt 第 6 行 |
| [8](git-blame/reference-row8.png) | tail | Alice | Alice，before.txt 第 7 行 |
| [9](git-blame/reference-row9.png) | 末尾换行后的空行 | 无 | 无第 9 条 Git 记录 |

Alula 两次启动前后 HEAD、索引树 d08259a6、main 引用、两条状态、跟踪和未跟踪文件 SHA-256 不变。两端正文按 CRLF 与编辑器 LF 表示换算后一致。单测还覆盖暂存改名、旧版本旧路径、删除后对齐、空正文、乱序区间、重复或缺失区间、无效版本和超限回退。

## 生命周期、回退与差异

- [工作台](../../../app/lib/workbench/workbench_page.dart)按活动文件所属仓库选择快照，排除无 HEAD、未跟踪、忽略、冲突等输入。[读取器](../../../app/lib/git/git_blame_reader.dart)分别读取提交和索引内容。Git 只接收只读参数和完整提交 ID，未保存正文留在编辑器内。[映射](../../../app/lib/git/git_blame.dart)在后台对比索引、提交和活动正文，跳过不精确结果，保留原始行号及改名前路径。
- 每个工作台只缓存当前输入的一份基线和一份行表。根、Git 状态快照、提交、路径或空白设置变化使基线失效，单纯编辑复用基线。固定版另有每仓 100 项缓存。100 毫秒内连续请求会合并。模拟同路径跨仓切换时故意延迟首次读取，第二个仓库先得到结果，首次读取返回后没有覆盖它。最后一个消费者离开时撤销定时器和读取并清空缓存。
- [Rust 执行器](../../../crates/editor-git/src/runner.rs)校验完整只读参数，按可取消查询监督，调用超时 15 秒，标准输出上限 4 MiB。单侧 Git 文本最多 512 KiB，活动正文最多 524,288 个 UTF-16 码元，沿用 8,192 行的比较预算，增量记录上限 2,000,000 个码元。用隔离的测试可执行文件回应 cat-file 并让 blame 启动等待 40 秒的子进程，记录父子 PID 后移除唯一监听器。750 毫秒后发起复查，[两个进程都已退出](git-blame/cancel.txt)，无通知、无缓存、无在途读取。
- 未跟踪路径在固定版无归属。Alula 空仓 HEAD 为空，未跟踪数据直接查询缺少对象，二进制读取检测到 NUL，控制器均回退为空。固定版直接调用底层 blame2 查询三字节二进制文件会给出 Alice 的一行记录。Alula 不向文本编辑器提供二进制行归属。
- 常规 Release 空窗采样 30 秒，1 个进程，峰值 231.5 MiB，稳态 217.5 MiB。比[历史 MVP 空窗](../../baselines/2026-10-26/README.md)高 38.3 MiB，比 [#654](parity-git-07-multidiff.md) 样本低 6.6 MiB。构建与负载不同，无法归因于 Blame。

## 未验证项

标注和状态栏交互分别由 #656、#657 接入。本次未验收原生 Linux/macOS、同字体和 DPI 像素对照（固定版 1280×900，Alula 内容区 1266×683）、全量多光标与输入法、各类冲突及强杀故障、大仓库性能或全部历史编辑器入口。阶段审查留给 #710。
