# parity-git-05-empty · 区分空提交、无可提交更改和空消息（#646）

2026-12-23，main `948b7d53`，Windows x64、Git 2.56.0.windows.3。固定版 Code - OSS 1.145.0 Development，Alula Flutter 3.50.3 Windows Release，ABI 124。[记录](empty-observations.json)包含 15 个场景、30 对快照、对话框、Git 摘要和空窗采样。两端有 8 次命令生成相同的提交，6 次共同停止，一次纯空白说明按 #646 的保护要求单独处理。

## 入口及预期

| 固定版 Git 扩展 | Alula |
| --- | --- |
| [命令面板](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L1372-L1411)、[资源设置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L3572-L3577)、[显式空提交](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2706-L2730)及[跳过验证变体](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2777-L2780) | [工作台](../../../app/lib/workbench/workbench_page.dart)在仓库可用时注册 git.commitEmpty，另按 git.allowNoVerifyCommit 提供 git.commitEmptyNoVerify。没有新增快捷键和提交按钮菜单项。读取仓库有效的 git.confirmEmptyCommits，默认 true。可取消、确认或将用户设置写为 false。随后仍执行已启用的跳过验证确认与诊断检查。 |
| [跳过保存和自动暂存](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2391-L2459)、[没有更改时另行选择](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2477-L2505) | 显式空提交使用现有索引。普通 git.commit 在干净仓库提供“创建空提交”，只有选择该操作才继续，无第二次空提交确认。保留仅暂存命令原有的无暂存提示。固定版使用通知，Alula 用[对话框](../../../app/lib/git/git_empty_commit.dart)。等待用户时复查仓库、输入、HEAD、分支和索引，空提交失败不重放普通提交。 |
| [提交说明来源](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2580-L2615)、[参数](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2118-L2177) | [GitCli](../../../app/lib/git/git_cli.dart)分别支持 SCM 文本和受监督的 Git 编辑器。只为获准的空提交添加 --allow-empty。草稿为空且关闭 git.useEditorAsCommitInput 时用输入框询问，取消终止，确认的文字回填草稿以便失败后重试。[Rust 校验](../../../crates/editor-git/src/write_guard.rs)限定参数顺序，[测试](../../../crates/editor-git/src/runner.rs)拒绝重复参数和 --allow-empty-message。 |

## 双仓复测

1. 关闭系统和全局 Git 配置，left 和 right 各自初始化 main。作者和提交者均为 `SCM Fixture <fixture@example.invalid>`，时间均为 `2026-01-02T03:04:05Z`。core.autocrlf、commit.gpgsign 关闭。左仓没有 HEAD。按 [#645](parity-git-05-hooks.md) 准备右仓 base、暂存 other、草稿 right draft，并为左仓安装四个记录钩子。每轮清空 .git/observed。failed、cancelSkip、bypass 设为 pre 模式，其余成功。
2. 打开双根工作区，关闭 git.autorefresh 和 git.useEditorAsCommitInput。固定版用临时扩展执行命令，CDP 选择对话框和通知。Alula 用临时 Release 入口给工作台填入同样的草稿，调用命令及按钮回调。按数据文件 cases 顺序读取编号、命令后缀、输入，刷新状态后调用加 git. 前缀的命令。
3. 在 dirty 前另建 seed 提交 f716aa4d，内容为 tracked.txt 的 seed 加 LF。写入 dirty 加 LF，新增未跟踪的 new.txt，内容 keep 加 LF。cancelSkip 前开启 git.allowNoVerifyCommit。staged 前仅暂存 tracked.txt，再写 later 加 LF。其余各步不额外写入。
4. 对比 HEAD、父提交、树、消息、工作区状态、tracked.txt 的提交版、索引版、磁盘版、设置、钩子和锁。只对跨端草稿换行统一为 LF，停止时逐端比较原文。每轮 Report 是最近一次 Git 提交报告，未执行时可能沿用旧值。截图中的前次通知不作为本次结论。

## 结果与差异

| 场景 | 预期 | 实测 |
| --- | --- | --- |
| cancelRoot、[root](alula-git-empty-root-empty.png) | 取消保持无 HEAD，确认生成根提交 | 草稿 cancel root 保留。确认后 7203f306 无父提交，树为 4b825dc6，消息含 Emoji、空行和正文。 |
| cancelClean、clean | 取消不动，确认仅增加历史 | 81aabf6f 的唯一父提交为 7203f306，树相同。 |
| [noChanges](alula-git-empty-noChanges-empty.png)、fallback | 普通提交无更改时等待选择 | 关闭保留 ordinary empty。选择创建后 323757f3 的父提交为 81aabf6f，树相同。 |
| [dirty](alula-git-empty-dirty.png)、[failed](alula-git-empty-failed.png) | 不自动加入未暂存文件，失败不丢草稿 | 32d0fc0c 的父提交为 f716aa4d，树均为 b7c043d8。pre-commit 拒绝后 HEAD 未变，failed 草稿保留。固定版显示原始错误，Alula 只显示脱敏提示。 |
| cancelSkip、bypass | [先确认空提交](alula-git-empty-cancelSkip-empty.png)，[再确认跳过验证](alula-git-empty-cancelSkip-no-verify.png) | 第二步取消保留 skip，无钩子。两次同意生成 837a6a47，仅运行 prepare-commit-msg 和 post-commit。 |
| [remember](alula-git-empty-remember-empty.png)、silent | 记住选择后关闭后续询问 | a3dcea72、e78cc29b 依次承接前一个提交，设置变为 false，后者无弹窗。树仍为 b7c043d8。 |
| [staged](alula-git-empty-staged.png) | 允许树不变也允许提交现有索引 | 78e3a33e 的父提交为 e78cc29b，树变为 754c5280。提交和索引均为 dirty，磁盘仍是 later，new.txt 未加入。 |
| [missing](alula-git-empty-missing-empty-message.png) | 无说明时请求输入，取消停止 | 固定版快速输入和 Alula 对话框分别取消，无钩子，HEAD 不变。 |
| [blank](alula-git-empty-blank.png) | 根据票面要求禁止意外生成无说明提交 | 固定版将纯空白草稿作为非空输入传递并允许空消息，生成 30aa0be2，提交说明为空。Alula 提示说明不能为空，无钩子，保留空白草稿、索引及 78e3a33e。该项有意与固定版不同。 |

两端右仓 HEAD 与状态不变，切回后草稿仍为 right draft。未遗留 index.lock。[自动化测试](../../../app/test/parity_git_05_empty_test.dart)另验证开启智能提交时文件不被自动加入、输入说明期间变更索引会中止且保留说明、真实 Git 编辑器的 Emoji 和 CRLF 消息以及空白失败。

没有新增后台轮询。确认状态随提交命令结束释放。切回普通 Release 入口后用 [mem-probe](../../../tools/mem-probe) 每秒采集一次空窗进程树，共 30 秒。Private Bytes 峰值 233.8 MiB、末段 40% 中位数 219.7 MiB。#645 为 220.4 MiB，历史基线 189.9 MiB。启动报告 media_kit 媒体库缺失。

## 未验证项

Linux/macOS 原生桌面、同尺寸像素 golden、物理键鼠与 IME、媒体播放、合并和变基中途、外部进程所有竞争时序、签名与全部变体的组合，以及独立提交编辑器在固定版的本轮双端录制均未验证。阶段审查留给 #710。
