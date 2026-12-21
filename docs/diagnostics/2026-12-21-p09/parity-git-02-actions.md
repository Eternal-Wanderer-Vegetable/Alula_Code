# parity-git-02-actions · 活动仓库的 SCM 按钮和状态栏（#622）

2026-12-21，基于 main `990a4606`。固定版为 Windows x64 Code - OSS 1.145.0 Development，英文，Default Dark Modern。Alula 为 Windows x64，Flutter 3.50.3，ABI 123。两端 Git 2.56.0.windows.3。复用 [#617 的状态快照](../2026-12-20-p09/parity-git-01-refresh.md)及 [#619 的资源分组](../2026-12-20-p09/parity-git-02-groups.md)。

## 入口与规则

- 从活动栏打开 Source Control（Ctrl+Shift+G），观察提交输入框下方的主按钮和下拉菜单。状态栏左侧显示活动仓库的分支和同步项。固定版 [actionButton.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/actionButton.ts#L99-L258) 有提交候选时先选提交，再依次尝试发布分支、同步更改、禁用的提交。普通分支的[提交菜单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/postCommitCommands.ts#L120-L150)列出提交、修改上次提交、提交并推送、提交并同步。
- [scm.showActionButton](../2026-10-27-p00/atomic-contributions.json#L987744) 控制整行，[git.showActionButton](../2026-10-27-p00/atomic-contributions.json#L1524033) 的 commit、publish、sync 控制各候选。计算提交候选时按 [smartCommitChanges](../2026-10-27-p00/atomic-contributions.json#L1510247) 和 [suggestSmartCommit](../2026-10-27-p00/atomic-contributions.json#L1510491) 纳入工作区更改。独立分组的未跟踪文件不参与智能提交，隐藏的未跟踪文件也不贡献星号。
- [git.enableStatusBarSync](../2026-10-27-p00/atomic-contributions.json#L1511434) 仅控制[状态栏同步入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/statusbar.ts#L198-L282)。[标签](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L3390-L3454)在分支名或短提交号后依次添加工作区 `*`、暂存 `+`、合并或变基 `!`。有差额时状态栏先列落后再列领先，主按钮省略为零的方向。

## 夹具和复测

隔离用户目录，关闭自动抓取。固定版在本机开发窗口中由测试扩展调用内置 Git API 的 status，采集实际按钮、菜单及状态栏的文本、类和辅助说明。Alula 在独立副本用临时 Release 入口挂载 WorkbenchPage，关闭自动刷新，每步执行 git.refresh 后读取控件和截图。源码和动态库与普通 Release 同步，入口不同。见[十组对照、设置、控件及文件哈希](actions-observations.json)。两端仓库独立创建，提交号不要求相同。

| 顺序和本地操作 | 固定版预期 | Alula 实测 |
| --- | --- | --- |
| 1. 空目录执行 `git init -b initial`，配置夹具作者 | Publish Branch，initial，Publish to GitHub | [空仓](alula-git-actions-unborn.png) 显示发布分支，禁用 |
| 2. 写 a.txt 为 1，暂存，展开提交菜单 | Commit，initial+，四个菜单项 | [已暂存](alula-git-actions-staged.png) 可提交，菜单仅普通提交可用 |
| 3. 提交为 base，记提交号 B | Publish Branch，initial | 发布分支，禁用 |
| 4. 将 a.txt 改为 2 | Commit，initial* | 显示提交，提示没有暂存的更改 |
| 5. 提交为 next，记提交号 N，`git switch --detach B` | 禁用 Commit，无下拉菜单，提交号前八位 | [游离 HEAD](alula-git-actions-detached.png) 一致 |
| 6. 在 B 创建分支 other，添加名为 origin 的本地路径远端，不设上游 | Publish Branch，状态栏发布分支 | 显示发布分支，禁用 |
| 7. 用 update-ref 将 refs/remotes/origin/other 指向 N，设置上游 origin/other | Sync Changes，1↓ 0↑，提示拉取 1 | 同步更改 1↓，状态栏 1↓ 0↑ |
| 8. 将 a.txt 改为 3 并在 other 提交 | Sync Changes，1↓ 1↑，提示各 1 | [双向分叉](alula-git-actions-both.png)，计数一致 |
| 9. 将上述远端跟踪引用改指 B | Sync Changes，0↓ 1↑，提示推送 1 | 同步更改 1↑，状态栏 0↓ 1↑ |
| 10. 将同一引用指向当前 HEAD | 禁用 Commit，禁用下拉，状态栏无数字 | 一致，保留同步提示 |

固定版另外在步骤 2 依次关闭 commit、状态栏同步和 SCM 总开关。主动作退回发布分支，随后只剩分支标签和发布按钮，最后仅剩分支标签。Alula 在步骤 10 后[切到第二仓库](alula-git-actions-right.png)，仅有已暂存的 sample.txt，标签 second+。同时关闭 commit 和同步得到[禁用的发布按钮](alula-git-actions-hidden.png)。恢复同步并关闭总开关后保留输入框和状态栏。第二仓库文件前后哈希一致。

[自动化复测](../../../app/test/parity_git_02_actions_test.dart) 在构建核心后于 app 下执行 `flutter test test/parity_git_02_actions_test.dart`。双同名仓库交替选中，模拟旧仓库提交中，确认新仓库不继承进度或禁用状态，旧回调失效。用 workbench.action.focusStatusBar 和方向键定位同步项，隐藏时焦点返回分支，后续导航跳过已卸载节点。恢复后提交，核对只有右仓库生成提交且消息来自右仓草稿。另测冲突、变基、智能提交范围、发布和同步中提示及实际本地引用变化。

## 边界、代价与未验证项

- [状态读取](../../../app/lib/git/git_cli.dart) 仅为 SCM 加入 porcelain v1 的分支头和 ahead/behind。沿用 NUL 路径、双读 HEAD 和原取消链。额外执行一次无参数 `git remote`，仅记录有无远端。[Rust 分发](../../../crates/editor-git/src/runner.rs) 拒绝附加参数，[诊断预览](../../../crates/editor-git/src/diagnostic.rs) 跳过分支头，保留已脱敏的文件状态。无 URL 查询、网络访问或新增 FFI。工作树按各自 Git 目录识别合并或变基。
- [主动作和状态栏](../../../app/lib/git/git_actions.dart) 共用活动仓库状态，进度从有上限的现有输出通道按根过滤。按仓库串行写入，完成时释放，窗口输出仍列出所有仓库。沿用最多 64 根，快照仅补跟踪信息与布尔值，无定时轮询。普通入口 Windows Release 空窗 30 秒，进程树 Private Bytes 峰值 233.1 MiB，尾部 40% 中位 219.5 MiB。#621 为 218.7 MiB，历史空窗 189.9 MiB。未测超大仓库引用计算耗时与峰值。
- 现有已暂存提交走原提交和重试路径。未暂存智能提交、修改上次提交、发布、推送、同步、签出、变基继续均不执行。无远端时的 GitHub 提示是禁用占位。图标使用本地组件，进度以沙漏和操作文本表示。未验证真实远端、只读远端策略、标签指向的游离提交、分支保护、记忆提交后操作、真实签出或推送中的动画、合并与变基全流程。未做 Linux/macOS 实机、逐像素对齐、读屏、IME、跨窗口恢复和异常退出。保留 P06、GIT-02 其余票及 #710。
