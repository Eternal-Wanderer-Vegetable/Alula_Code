# parity-git-05-template · 载入和恢复提交模板并浏览输入历史（#639）

2026-12-22，基于 main `53127f5e`，Windows x64，Git 2.56.0.windows.3。固定版 Code - OSS 1.145.0 Development 使用测试扩展和 CDP，Alula Windows Release（Flutter 3.50.3，ABI 123）使用临时入口挂载 WorkbenchPage。两端分别使用隔离配置目录和真实仓库。[原始记录](template-observations.json)包含根路径的区分名、每步输入、102 次后退序列和普通入口内存读数。

## 入口与范围

| 固定版 | Alula |
| --- | --- |
| [读取模板及剔除注释](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L3347-L3395)、[自动载入顺序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L1135-L1143) | [Rust 执行器](../../../crates/editor-git/src/runner.rs)在原有写策略之外只新增精确、可取消的 `git config --get commit.template` 读取。[GitCli](../../../app/lib/git/git_cli.dart)自动载入先看 MERGE_MSG、SQUASH_MSG，再读模板。手动只读配置文件。按 UTF-8 解码，去除以可选空白和 # 开头的注释、两端空白及 BOM，保留行中 #。 |
| [可见时更新空框或旧模板](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmInput.ts#L507-L523)、[手动恢复](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2782-L2785) | [工作台](../../../app/lib/workbench/workbench_page.dart)只在可信工作区对活动仓库可见输入自动读取。刷新或显示输入框会尝试载入。编辑、切仓、关闭或组词后不应用过期结果。Alula 在命令面板提供 `git.restoreCommitTemplate`，固定版将其从命令面板隐藏。 |
| [历史更新与当前草稿](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/common/scmService.ts#L110-L185)、[上下键条件](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scm.contribution.ts#L510-L538) | [输入历史](../../../app/lib/git/git_input_history.dart)分仓保存消息，键入不逐字入栈。手动恢复、成功提交保留原消息。首位置 ↑ 对应 `scm.viewPreviousCommit`，末位置 ↓ 对应 `scm.viewNextCommit`，Alt+↑/↓ 对应 `scm.forceViewPreviousCommit` 和 `scm.forceViewNextCommit`。后退定位开头，前进定位末尾。 |

## 双仓复测

1. 打开 `left/same` 与 `right/same` 组成的多根工作区，分支 left 和 right，选择模式 multiple，关闭 Git 自动刷新。每仓提交一行 shared.txt 后追加 staged 并暂存。左仓模板以相对路径、右仓以绝对路径配置，文件名均为 `commit 文本.txt`。左仓为带 BOM 的 UTF-8，内容为 `  左仓😀\r\n  # 模板\r\n正文 # 保留\r\n`。右仓为 `# 头注\n右仓\n\n   # 注释\n第二行🙂\n`。
2. 初载时[左仓](alula-git-template-left.png)正文前留一个空行，CRLF 保留，[右仓](alula-git-template-initial.png)只有两行，LF 保留。Alula 按仓库逐个聚焦，固定版同时显示两仓。
3. 在右仓将模板改为 `新模板\n# 注释\n行二 # 尾注\n`。两端输入框在显式刷新前保留原文，执行 `git.refresh` 后替换为两行。输入“当前草稿😀”，再将模板改为 `第三版\n  # 不保留\n第二行\n` 并刷新，两端均保持编辑。执行[手动恢复](alula-git-template-restored.png)，显示第三版。
4. 输入“浏览草稿”，Alt+↑ [回到“当前草稿😀”](alula-git-template-previous.png)，Alt+↓ [返回“浏览草稿”](alula-git-template-next.png)。聚焦另一仓再切回，值分别是左仓原模板与右仓草稿。Release 两端由命令触发，按键路径另有 Flutter 测试。
5. 手动恢复缺失路径和不可作为文件读取的目录 `.git`。固定版两次清空，Alula [保留输入](alula-git-template-missing.png)并在状态栏提示，仍可继续编辑。改用字节 `41 e4 42 0a 43`，两端均得到 `A�B\nC`。
6. 依次赋值 message-1 到 message-103，再赋值 message-99，最后手动输入“返回草稿”。固定版走 Git 输入 API，Alula 每次重写模板并执行恢复。连续后退 102 次，两端所有读数相等。第一个是 message-103，重复项 message-99 已被移到最新位置并被草稿覆盖，[最旧是 message-4](alula-git-template-oldest.png)。99 个不同旧值加当前草稿共 100 条。前进 102 次后均回到“返回草稿”。
7. 除左仓单列初值外，记录中 16 个同名步骤的目标仓库文本一致。missing 与 directory 两步差异如上。固定版 API 的 selected 表示仓库选择，Alula focused 是输入焦点，二者分别记录。

## 边界与未验证项

- [回归测试](../../../app/test/parity_git_05_template_test.dart)另测历史去重与容量、会话编码恢复、工作区隔离、普通与强制方向键、合并和压缩消息优先级、超长或含 NUL 的文件。模板只读取不超过 64 KiB 的非空普通文件，支持相对路径、绝对路径和当前用户的 `~/`。未实现固定版的其他用户主目录展开。用户主动清空后不自动回填。浏览旧消息且另有草稿时须先返回草稿再手动恢复。
- [Git 通知用例](../../../app/test/operation_notifications_test.dart)在 #638 基线和本轮全量检查均出现同一超时。暂存失败后需先读取真实 Git 状态，再发布通知。该用例改为至多轮询 300 次，每次 40 ms，就绪立即返回，保留消息、去重和刷新不重复暂存的断言。
- 每仓历史上限 128 Ki 个 UTF-16 单元，至多 64 仓，持久化时与草稿共享 1,048,576 单元，草稿优先。超出单仓历史预算时取消手动替换，避免丢失原文。未增加常驻轮询。
- 普通入口空窗每秒采样一次，共 30 秒。进程树 Private Bytes 峰值 229.5 MiB，末段 40% 中位数 215.5 MiB。#638 为 223.7 MiB，历史基线为 189.9 MiB。未测满历史负载的内存差值。启动报告 media_kit 媒体库缺失。
- 未验证 Linux/macOS 原生桌面、真实 ACL 拒绝、外部修改到达的全部竞争时序、物理键盘与输入法、跨窗口历史合并、逐像素 golden 和媒体播放。阶段审查留给 #710。
