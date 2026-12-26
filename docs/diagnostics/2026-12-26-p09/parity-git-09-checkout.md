# #662 · 检出分支、远端引用与游离提交

平台为 Windows x64、Flutter 3.50.3、Git 2.56.0.windows.3。固定版 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。准备项目固定的 TypeScript 服务，将 `$ref` 指向该提交的干净检出。

~~~powershell
node tools/vscode-parity/fixtures/git-09/checkout.cjs $ref
cargo test -p editor-git --lib switch_never_forces
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_09_checkout_test.dart test/parity_git_09_branch_test.dart test/parity_git_09_refs_test.dart test/parity_git_07_compare_test.dart test/parity_git_07_filter_test.dart test/parity_git_01_refresh_test.dart test/parity_git_01_repos_test.dart test/parity_git_02_actions_test.dart test/git_cli_test.dart
~~~

## 入口、预期和实测

[固定版夹具](../../../tools/vscode-parity/fixtures/git-09/checkout.cjs)执行[命令和 Graph](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2817-L2864)、[仓库菜单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L5197-L5212)、[检出参数与冲突分类](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2083-L2116)、[工作集恢复](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/workingSet.ts#L141-L161)，由内存宿主记录 Git 调用和编辑器状态。命令断言通过。[Alula 测试](../../../app/test/parity_git_09_checkout_test.dart)使用临时仓库与实际 Git。专项和回归共 36 项通过。

| 固定版行为 | Alula 结果 |
| --- | --- |
| 状态栏、`git.checkout` 和 `git.checkoutDetached` 打开选择器或使用给定目标 | 按 [#660](parity-git-09-refs.md) 的配置筛选，状态栏无须先打开 SCM。限定名区分同名分支和标签，模糊短名拒绝执行 |
| `git.repositories.checkout`、`git.repositories.checkoutDetached` | 本地切换保留分支，标签按提交游离检出。检出前验证原仓库、HEAD 和所选引用 |
| `git.graph.checkout`、`git.graph.checkoutDetached` | 提交行提供所指引用及游离操作，核对原提交 ID。历史行取消后分支、HEAD 和未保存编辑不变 |
| 首次检出远端创建跟踪分支，再次检出优先用已跟踪的本地分支 | origin/topic/part 创建 topic/part，上游为 refs/remotes/origin/topic/part。改名为 renamed 并移动远端后，再次选择远端切换到 renamed，保留本地提交。游离操作使用远端的提交 |
| 工作树冲突与其他工作树占用 | 可携带的修改保留。覆盖冲突时 Git 拒绝，分支、索引和磁盘内容不变。解除工作树占用、解决本地修改后可再检出。未保存文本可以取消或保留，选择保留时磁盘切到目标版本，编辑器仍为 `dirty 👩‍💻` |
| `scm.workingSets.enabled` 默认关闭，`scm.workingSets.default` 默认 current，支持 empty | 打开工作集并设 empty，切入首次使用的 older 后离开原文件，返回 main 恢复文件及内容。默认 current 在没有记录时保留现状。工作集不关闭脏文档、冲突或其他仓库文件 |

[Rust 执行器](../../../crates/editor-git/src/runner.rs)按参数形状放行只读工作树列表和三种检出，禁止强制覆盖、绕过工作树保护和按路径还原。[检出逻辑](../../../app/lib/git/git_checkout.dart)使用 `--no-overwrite-ignore`，检出后核对符号引用与 HEAD。工作台复用外部文件变更处理，干净编辑器重载，脏缓冲区保留并标记冲突。[工作集](../../../app/lib/git/git_working_sets.dart)随工作区会话保存文件路径、组和激活状态，最多保留最近保存的 32 项，每项最多 64 个标签、路径与组名合计 32,768 个 UTF-16 单元。只关闭已成功记录的普通干净标签，关闭设置清除缓存。

额外复现了一个仓库边界问题。在临时父仓库子目录执行普通 `git checkout`，子目录没有 .git 时会向上查找，实际切换父仓库的 HEAD。Rust 现检查选定根的 .git 目录或关联工作树文件，拒绝重定向 Git 环境变量，并显式传入 `--git-dir=.git --work-tree=.`，阻止向上发现。新增原生测试和跨层回归。将父仓克隆到子目录，选择历史提交后移走子仓 .git，实测写入被拒绝，返回 `writeChanged`，父仓分支、HEAD 与文件内容不变。在独立关联工作树中用上述 Git 参数游离检出和返回 main 均成功。

## Windows Release 实机

独立本地仓库沿用 [#660 的三次提交及未暂存更改](parity-git-09-refs.md)。添加 origin 配置但不连接服务，令 origin/demo 指向 latest，older 指向 rename。`git.checkoutType` 只包含 remote。[从状态栏选择 origin/demo](git-checkout/status.png)后，Git 回读 `## demo...origin/demo`，上游为 `refs/remotes/origin/demo`。[仓库列表](git-checkout/refs.png)标记当前分支 demo。点击 [older 的检出菜单](git-checkout/menu.png)后，[冲突通知](git-checkout/refusal.png)提示检查本地更改。当前分支仍为 demo，提交仍为 b4633b596f，索引对象仍为 763bb2e7f2，磁盘 SHA-256 仍为 `c0c48e13c196a3ac1f07fa9bd3bce0410f788ce8c640ce9172f1bd930bcb956d`。

Windows Release 空白配置每秒采样一次，共 30 秒。[本次记录](git-checkout/662-after.json)进程树 Private Bytes 峰值 230.8 MiB，尾段中位数 215.8 MiB，比[上次](git-branch/661-after.json)低 1.0 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 36.6 MiB。未测大型工作集切换峰值。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 313 项通过、31 项忽略，Clippy 零警告，Flutter 3,528 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 22 个文件、72 个符号、3 条流程，未出现 partial 或 truncated，整体风险中等。单独评估共享工作台和 Git 执行器仍为高风险。

## 差异和未验证项

工作集聚焦当前仓库文件与现有编辑器组。空组可能显示默认未命名页。外部终端切换、跨窗口和完整布局恢复没有覆盖。保护未保存编辑使用明确确认，拒绝覆盖时不提供强制切换或自动 stash。远端跟踪在本地夹具完成，未接入 `git.pullBeforeCheckout` 的远端快进。未实测固定版桌面、Linux/macOS 桌面、同条件像素对照、完整 IME 和撤销栈、并发外部写入、异常钩子或故障压力。
