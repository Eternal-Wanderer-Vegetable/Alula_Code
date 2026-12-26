# #663 · 重命名和删除本地分支并校验保护条件

本地平台为 Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。固定版 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。将 `$ref` 指向该提交的干净检出，准备项目固定版 TypeScript 服务。

~~~powershell
node tools/vscode-parity/fixtures/git-09/manage.cjs $ref
cargo test -p editor-git
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_09_manage_test.dart test/parity_git_09_manage_ui_test.dart test/parity_git_09_checkout_test.dart test/parity_git_09_branch_test.dart test/parity_git_09_refs_test.dart test/parity_git_07_compare_test.dart test/parity_git_07_filter_test.dart test/parity_git_01_refresh_test.dart test/parity_git_01_repos_test.dart test/parity_git_02_actions_test.dart test/git_cli_test.dart
~~~

## 固定版入口和复测

[固定版夹具](../../../tools/vscode-parity/fixtures/git-09/manage.cjs)提取并执行真实命令、列表处理器、仓库层调用和错误分类。Git、编辑器界面及保护匹配器使用内存替身。命令断言通过。Alula 的 [Git 集成测试](../../../app/test/parity_git_09_manage_test.dart)与[工作台测试](../../../app/test/parity_git_09_manage_ui_test.dart)从临时目录初始化真实仓库，在 main 的前一提交创建 stable，另建未合并分支 topic，使用本地模拟的远端跟踪引用。CLI 测试另外设置暂存内容、未暂存内容、未跟踪文件、同一提交的标签和不同名的上游。

| 操作与预期 | 实测结果 |
| --- | --- |
| [git.renameBranch](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L3355-L3378) 预填当前分支，复用创建时的名称规则 | 预填 main，已有名称、无效名称、父子路径冲突和取消不改引用。输入 `dev/new name` 后工作台显示 `dev/new-name`，原 HEAD 提交和 origin/demo 跟踪关系不变。Git CLI 另核对配置项 remote、merge、vscode-merge-base 已移动 |
| [git.deleteBranch](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L3297-L3353) 选择其他本地分支 | 过滤当前分支、origin/HEAD、与当前上游同名的本地分支、标签和远端。取消选择不改引用，合并状态由 Git 按上游或 HEAD 判定 |
| [git.graph.deleteBranch](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L3150-L3187) 拒绝当前分支，对非当前本地分支执行普通删除 | 提交行按完整引用与提交 ID 路由，删除已合并的 stable，无额外确认。删除后刷新提交图，当前分支、标签和其他引用不变 |
| [git.repositories.deleteBranch](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L5303-L5317) 先确认永久删除，未完全合并时再次确认 | 删除 topic 首次取消、第二次取消均保留原引用。两次同意后移除该分支。Git 自动清理分支配置，实测删除后读取 vscode-merge-base 返回 1 |
| [保护设置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L3530-L3555) 与[提交提示](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2548-L2569) | 以仓库资源读取 `git.branchProtection`，使用区分大小写的 POSIX 通配规则。受保护名称在分支选择、引用行和操作中可见。与固定版一致，`git.branchProtectionPrompt` 仅针对提交，改名和删除没有额外的强制阻止策略 |
| [Git 调用](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2235-L2243) 被其他工作树占用、当前分支或引用已变化 | 拒绝跨仓库、非本地引用、当前分支删除和工作树占用。强删确认期间外部移动 topic 后，旧选择失效，保留新提交与跟踪配置。暂存索引、带 BOM / Emoji / CRLF 的磁盘文件和未跟踪文件不变 |

[执行器](../../../crates/editor-git/src/runner.rs)限定选定工作树及一次一个名称的 `branch -m/-d/-D`，拒绝覆盖重命名、远端选项、多目标和修订表达式。改名显式传入旧名与新名。[诊断层](../../../crates/editor-git/src/diagnostic.rs)仅对退出码 1 和 Git 的指定未合并消息返回分类，输出仍隐藏原始错误和参数。[分支管理](../../../app/lib/git/git_branch_manage.dart)在确认后再次核对仓库、工作树占用、HEAD 和所选引用，只有未合并拒绝且用户确认才能重试强删。工作集记录按仓库和名称迁移或清除。

## Windows Release 实机

在独立仓库按 [#660 的三次提交和未暂存更改](parity-git-09-refs.md)准备文件，另设 `origin/demo` 与 main 指向 latest，stable 指向 rename，topic 比 main 多一个提交。保护规则为 `["main","stable","topic*"]`。关闭自动刷新，打开随机名称按钮。

1. [引用列表](git-manage/refs.png)标出三个受保护的本地分支。对 main 执行[重命名](git-manage/rename.png)，点击随机生成并提交。[工作台和提交图](git-manage/renamed.png)更新为 quiet-orca-322，Git 回读上游仍为 refs/remotes/origin/demo。
2. 对 topic 同意[首次确认](git-manage/delete.png)，出现[未合并警告](git-manage/unmerged.png)时取消，回读 topic 仍指向 1023135380。对已合并的 stable 同意[首次确认](git-manage/merged.png)后直接删除。[列表](git-manage/result.png)保留 topic 和当前分支。
3. 再对 topic 完成两次确认，[工作台报告已删除](git-manage/forced.png)，Git 回读仅有 quiet-orca-322 和 origin/demo。全程当前提交 b4633b596f、索引对象 763bb2e7f2 和文件 SHA-256 `c0c48e13c196a3ac1f07fa9bd3bce0410f788ce8c640ce9172f1bd930bcb956d` 不变。

Windows Release 空白工作区每秒采样一次，共 30 秒。[本次记录](git-manage/663-after.json)进程树 Private Bytes 峰值 231.7 MiB，尾段中位数 212.6 MiB，比[上次](git-checkout/662-after.json)低 3.2 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 33.4 MiB。未测大规模分支目录的交互峰值。

首版专项与回归测试共 49 项通过。`cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过，Rust 315 项通过、31 项忽略，Clippy 零警告，Flutter 3,541 项通过、13 项跳过。Harness 100/100。GitNexus 重建后全量分析 28 个文件、63 个符号和 4 条流程，整体风险中等，没有部分结果或截断。共享的 Git 客户端和工作台状态类单独评估仍为极高风险。

### 提交图删除测试的 CI 复测

[首版 Linux Shard 6](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/51907311828/job/160484737997) 在取消选择后接着使用提交图删除 stable，等待分支消失时超时。同任务其余 231 项通过。原断言无法区分选择器是否已关闭、命令是否派发和 Git 是否实际写入。拆为两个独立仓库，先单独验证取消和同名上游筛选，再检验提交图只派发一次命令、操作记录中对应 Git 退出码为 0、最终分支确实消失。保留所有原有引用和确认断言。Windows 复跑 50 项专项与回归测试全部通过。完整提交检查再次通过，Flutter 3,542 项通过、13 项跳过，Rust 和静态检查结果不变。GitNexus 复测修改覆盖 2 个文件、3 个符号，未发现受影响流程，结果完整。

## 差异和未验证项

分支保护使用 Dart 的 glob 匹配，未覆盖 picomatch 所有扩展语法和第三方扩展贡献的远端保护规则。Alula 在引用菜单和删除弹窗中额外显示保护标记，重命名沿用本地平台分支路径及大小写冲突检查。验证到发起 Git 命令之间仍有外部写入窗口，未验证此时并发改写、进程崩溃或异常钩子。未实测固定版桌面、同条件像素对照、Linux/macOS 桌面与完整 IME。
