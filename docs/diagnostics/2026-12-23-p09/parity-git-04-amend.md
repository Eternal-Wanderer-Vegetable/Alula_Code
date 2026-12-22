# parity-git-04-amend · 修订的确认与失败恢复（#647）

2026-12-23，Windows x64，main `8749316d`。与 [parity-git-05-amend](parity-git-05-amend.md) 使用同一双仓夹具和[实测数据](amend-observations.json)。固定版[修订命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2619-L2657)自身没有额外的通用确认框。普通修订沿用保存、诊断及编辑器选择。跳过验证另有[显式确认](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2506-L2529)。

| 场景 | 操作与预期 | 实测 |
| --- | --- | --- |
| [unborn](alula-git-amend-unborn.png) | 无 HEAD 输入 no head 并执行 git.commitAmend，不能创建根提交 | 固定版显示 Git 的 nothing to amend，Alula 在分派前提示没有可修订的提交。草稿未变，无钩子。 |
| [discard](alula-git-amend-discard.png) | git.commitStagedAmend 打开预填的 COMMIT_EDITMSG，执行 git.commitMessageDiscard | 仍为 6d5e4625，暂存 discard index，磁盘 discard work，保留 new.txt。固定版执行前三个钩子，Alula 中止受监督编辑器后只执行前两个。 |
| [failure](alula-git-amend-failure.png) | git.commitStagedAmend 遇 pre-commit 退出 1 | 两端保留 793e7df4、failure index、failure work、未跟踪文件和 failed 草稿。固定版显示钩子错误，Alula 隐藏原始内容，不从旧通知重放修订。 |
| [cancel](alula-git-amend-cancel.png) | git.commitAllAmendNoVerify 在跳过验证提示取消 | 两端均在 add 前停止。无钩子，部分暂存、磁盘、草稿 cancel 和 HEAD 保持不变。 |
| [move](alula-git-amend-move.png) | git.commitAmendNoVerify 等待确认时，在隔离仓库用 commit-tree 从 29885815 的树和父目标 29885815 创建 external，以 update-ref 比对旧值后推进 HEAD，再确认 | 外部提交均为 b6b2064e。固定版改写为 bfd99cf7，使用 stale draft 和 move index。Alula 检出变化并刷新，保留 b6b2064e、move index、move work、more.txt 和 stale draft，未执行钩子。 |

[工作台](../../../app/lib/workbench/workbench_page.dart)在修订前核对选中仓库、分支、HEAD 和输入。等待确认时再次检查索引。Rust [参数校验](../../../crates/editor-git/src/write_guard.rs)及[用例](../../../crates/editor-git/src/runner.rs)区分 --amend --no-edit、显式消息与编辑器模式，限制参数位置。[自动化测试](../../../app/test/parity_git_05_amend_test.dart)额外在 Git 已打开编辑器时推进 HEAD，再提交旧编辑结果。Git 拒绝更新，外部提交和两版文件均保留，锁已释放。

对比操作前后快照及本轮钩子。Report 是最近一次 Git 提交报告，截图可能保留旧通知。取消和失败后先核对最新状态，确认目标和范围后再发起新命令。应用不会重置分支或以旧副本覆盖用户索引。

## 未验证项

钩子失败用例是仅暂存修订。全部修订沿用先暂存再提交的流程，若已完成 add 再失败，新暂存内容可能保留，未验收自动恢复旧索引。未验证执行进程启动瞬间的所有竞争、任意钩子自行改写文件、强杀、断电、磁盘满、Linux/macOS 原生桌面、逐像素 golden 和物理 IME。阶段审查留给 #710。
