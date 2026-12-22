# parity-git-05-editor · 在独立编辑器接受或放弃提交消息（#642）

2026-12-22，基于 main `5a41feaa`。Windows x64、Git 2.56.0.windows.3。固定版为 Code - OSS 1.145.0 Development，通过临时扩展和 CDP 操作。Alula 使用 Flutter 3.50.3 Windows Release，临时入口挂载 WorkbenchPage 并驱动命令和编辑器。[对照数据](editor-observations.json)包含两端 19 组同名快照、初始草稿、固定版对话框、Alula 切回两仓的读数和普通入口内存采样。

## 设置、命令和等待过程

| 固定版入口 | Alula 实现 |
| --- | --- |
| [git.useEditorAsCommitInput、git.verboseCommit](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2469-L2475) | [工作台](../../../app/lib/workbench/workbench_page.dart)复用提交前的保存及范围检查。SCM 输入为空且启用编辑器时，使用 [git commit --edit --quiet](../../../app/lib/git/git_cli.dart)。编辑器默认开启，详细补丁默认关闭，开启后追加 --verbose。已有草稿走原提交路径。 |
| [Git 编辑器等待标签关闭](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/gitEditor.ts#L32-L58) | [命令执行器](../../../crates/editor-git/src/runner.rs)启动真实 Git。Git 准备模板、状态和补丁，再等待[编辑结果](../../../crates/editor-git/src/commit_editor.rs)。[Rust](../../../crates/editor-core/src/ffi_git.rs)和 [Dart](../../../app/lib/bridge/alula_git.dart) 的 ABI 同步升至 124，readEditor 和 finishEditor 按命令票号各交接一次。 |
| [接受、放弃命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2659-L2706)及[标题栏](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2851-L2859) | [提交页](../../../app/lib/git/git_commit_editor.dart)显示所属仓库、勾和叉。命令面板的 git.commitMessageAccept 和 git.commitMessageDiscard 仅随活动提交页启用。普通关闭按工作台的脏页流程处理，最后一个视图关闭时交回最近保存的文本。 |

## 双仓复测

1. 每端新建独立配置和 left、right 两仓。关闭系统和全局 Git 配置，分支 main，core.autocrlf 和 commit.gpgsign 为 false。身份 `SCM Fixture <fixture@example.invalid>`，作者与提交时间均为 `2026-01-02T03:04:05Z`。文件为 UTF-8、LF，均有末尾换行。tracked.txt 写入 seed，.gitignore 写入 ignored.txt，提交 base。ignored.txt 写入 keep，左、右分别暂存 one、other。
2. 左仓 commit.template 指向 .git/template.txt，内容为 `主题 😀\n\n# 模板说明\n正文\n`。禁用 git.autorefresh，打开双根工作区，右仓输入 right draft。两端左仓初始草稿均为 `主题 😀\n正文`。每轮清空左仓输入，除 close 沿用前一轮外，将步骤名写入 tracked.txt 并暂存，再调用 git.commit。
3. 仅 accept 启用详细补丁。除 close 外，在原编辑器文本前插入 `步骤名 😀\n\n# local note\nbody\n\n`。accept、switch 和 failure 先保存再接受。固定版切换时打开右仓 tracked.txt，再回到提交页。Alula 用 workbench.scm.action.focusNextInput 切到右仓并保持左仓提交页打开。failure 前只在临时左仓安装向 stderr 输出 fixture-failure 并退出 1 的 commit-msg 钩子，结束后移除。
4. 核对 git rev-parse HEAD、HEAD^{tree}、git log -1 --format=%B、git show :tracked.txt 和 git status --porcelain -z。快照中 head、tree、message、index、status 始终取左仓，other 是右仓 HEAD。focus 是 Alula 当前 SCM 输入框焦点，active 是固定版活动编辑器。done 表示命令已返回，lock 和 msg 分别表示 index.lock 与 COMMIT_EDITMSG 存在。

| 操作 | 两端 HEAD / 树 | 等待、草稿与界面 |
| --- | --- | --- |
| accept | `011678b6 / 288698d5` → `9c731c44 / 097aa867` | [详细补丁](alula-git-editor-verbose.png)逐字符相同，含模板注释、剪刀线和 seed → accept。保存后均为干净页，命令未返回，HEAD 未动。[接受](alula-git-editor-accept.png)后消息为 `accept 😀\n\nbody\n\n主题 😀\n\n正文\n`。Alula 的 SCM 输入框恢复焦点，固定版无活动文本编辑器。 |
| discard | `9c731c44 / 097aa867` | [放弃编辑](alula-git-editor-discard.png)后命令返回，保留 discard 暂存内容，左仓输入为空。Alula 输入框有焦点。 |
| close | `9c731c44 / 097aa867` | 原样关闭模板，Git 拒绝提交。固定版显示未编辑消息，Alula 显示空消息或未改模板提示，采样时 SCM 输入框未获焦。 |
| switch | `b49bd982 / b36e3cab` | [切到右仓](alula-git-editor-switch.png)时仍等待左仓编辑器。接受后仅左仓提交，消息首行变为 switch 😀，其余同 accept。固定版回到 tracked.txt，Alula 保持右仓输入焦点。切回左仓输入仍空。 |
| failure | `b49bd982 / b36e3cab` | [钩子拒绝](alula-git-editor-failure.png)后保留 failure 暂存内容，左仓草稿为空。固定版显示钩子原文，Alula 隐藏原始 stderr，输入框有焦点。 |

五轮结束时提交页均已关闭，命令已返回，无 index.lock，Git 自有 COMMIT_EDITMSG 仍在。右仓保持 `011678b6`、other 暂存内容和 right draft，两个忽略文件仍为 keep。未发现残留的 alula-git-editor-* 临时目录。

## 差异和资源边界

- 固定版保存到磁盘，接受时关闭标签，脏页可出现保存提示。放弃会清空、保存再关页。Alula 以共享缓冲区记录保存点，接受时自动保存并交回，放弃通过关闭管道终止等待。提交页不写进恢复记录。关闭编辑器输入设置时，固定版[另开输入框](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2575-L2612)，Alula 沿用 [SCM 空输入提示](../../../app/test/parity_git_05_input_test.dart)。
- 最多 8 个命令槽，每个交互票限制 4 MiB UTF-8，按仓库串行写入。Dart 仅在等待编辑页出现时每 100 ms 查询一次，收到文本或命令退出即停。编辑限时一小时。等待进程使用 Git 环境中的 sh、head、cmp、cat。回写前核对原文件，比较后到写入间仍存在竞争窗口。[真实 Git 和工作台测试](../../../app/test/parity_git_05_editor_test.dart)覆盖 BOM、CRLF、Emoji、外部改写、取消、迟到回复和排除恢复记录。
- [mem-probe](../../../tools/mem-probe) 对普通 Release 空窗每秒采样一次，共 30 秒。进程树 Private Bytes 峰值 234.3 MiB，末段 40% 中位数 220.3 MiB，与 #641 相同。历史基线 189.9 MiB。启动报告 media_kit 媒体库缺失。

## 未验证项

Linux/macOS 原生桌面、物理键鼠和输入法、固定版 SCM 真实焦点、逐像素 golden、多视图全部关闭顺序、所有编码与撤销组合、超时实等、强杀和磁盘满恢复、所有外部竞争时序、媒体播放尚未验证。阶段审查留给 #710。
