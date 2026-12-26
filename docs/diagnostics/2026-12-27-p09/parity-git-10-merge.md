# #679 · 合并指定分支并在冲突后继续或中止

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。将 `$ref` 指向 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，在 app/native 准备好 TypeScript。仓库根复测命令如下。

~~~powershell
node tools/vscode-parity/fixtures/git-10/merge.cjs $ref
cargo test -p editor-git merge_
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_10_merge_test.dart test/parity_git_10_merge_ui_test.dart test/parity_git_10_operation_test.dart test/parity_git_10_operation_actions_test.dart test/parity_git_10_operation_ui_test.dart test/parity_git_15_complete_test.dart test/parity_git_15_complete_ui_test.dart test/parity_git_15_complete_manual_test.dart test/parity_git_09_checkout_test.dart test/parity_git_09_refs_test.dart test/parity_git_09_manage_ui_test.dart test/parity_git_09_tags_ui_test.dart test/parity_git_20_lock_test.dart test/parity_git_20_runner_test.dart test/parity_git_02_actions_test.dart test/text_diff_test.dart
~~~

## 固定版入口和预期

[固定版夹具](../../../tools/vscode-parity/fixtures/git-10/merge.cjs) 执行扩展实际 TypeScript 的命令、引用解析、选择、合并、刷新和错误分派。宿主、状态及 Git 进程用替身，以下路径均相对 `extensions/git`。

| 场景 | 固定版和预期 |
| --- | --- |
| 选择 | `package.json:544–553,1517–1523,1841–1842,2188–2190`、`src/commands.ts:277–284,472–545,3380–3405`。git.merge 可从命令面板和 SCM 分支菜单进入，沿用引用次序与 git.showReferenceDetails。分组依次为本地、远端、标签，按短名排除当前分支、其跟踪分支和 origin/HEAD。取消不写。 |
| 仓库 | `package.json:1069–1072,3103–3104`、`src/artifactProvider.ts:131–146`、`src/commands.ts:5215–5222`。git.repositories.merge 只在本地分支的上下文菜单中出现，包括当前分支。传完整引用，跳过选择器。 |
| 结果 | `src/repository.ts:1932–1938`、`src/git.ts:2272–2289`、`src/commands.ts:5600–5616`。一般入口执行 git merge。已最新、快进和自动合并不弹成功消息。冲突警告可打开 SCM，其他失败保留错误消息。未暴露策略选择或自动储藏选项。 |
| 继续和中止 | `src/commands.ts:3407` 和 [#678 操作路由](parity-git-10-operation.md)。解决后使用 git.commit。合并期间可在命令面板执行 git.mergeAbort，失败后重读仓库。无独立 git.mergeContinue。 |

## 实现和回归

- [原生命令](../../../crates/editor-git/src/runner.rs) 只接受固定参数和一个完整引用。复用 Git 写进程管理，拒绝根目录丢失及仓库环境重定向。[执行测试](../../../crates/editor-git/tests/merge.rs) 检查符号分支、HEAD、目标对象和操作目录，包含同提交换分支、游离 HEAD 和变基刚开始的情况。
- [客户端](../../../app/lib/git/git_merge_branch.dart) 在派发前核对目录快照与用户选择，派发后重读实际分支、目标、索引冲突和操作状态。用共同祖先或提交父序确认结果。非零退出、相符的 MERGE_HEAD 和冲突行同时成立才显示冲突提示。[实仓测试](../../../app/test/parity_git_10_merge_test.dart) 包含同名分支和附注标签、同提交替换标签、远程跟踪引用、派发时切换目标、暂存和未暂存重叠、未跟踪和忽略文件冲突。还检查 Git 输出不包含夹具路径或正文标记。
- [工作台测试](../../../app/test/parity_git_10_merge_ui_test.dart) 关闭自动刷新，验证 F1 选择、取消、快进、仓库菜单、冲突提示打开 SCM、三方编辑完成、继续和锁失败后重试。git.checkoutType 限定 local 时合并选择器仍有远端和标签。打开的普通文档沿用磁盘变更检测，不自动保存脏编辑。新增 Flutter 用例 13 项，连同操作、合并编辑器、引用、检出、锁、运行器与 UTF-16 对拍等共 86 项通过。

## Windows 实机

以独立仓库和用户目录复测。启用 git.autorefresh、git.mergeEditor，关闭自动保存，Git 禁用 autocrlf。main 初始提交含 `合并 😀.txt`、`main.txt` 和 `本地保留.txt`。从同一基点创建 topic。改用 CRLF 和含 ZWJ 的文本，每轮在 main 留下带 BOM 的未暂存修改。核对 `git status --porcelain`、`git ls-files --stage`、`git ls-files -u`、提交父序、引用、操作标记、文件对象和 SHA-256。无关文件磁盘 SHA-256 始终以 `2ED8C394` 开头，索引保持 `7e07366a`。

| 复测步骤 | 实测和证据 |
| --- | --- |
| [SCM 菜单](git-merge/menu.png) → [合并选择器](git-merge/picker.png)，取消 | [初始](git-merge/baseline.json)和[取消后](git-merge/cancel.json)没有字段差异。 |
| topic 保持基点，main 修改另一文件后选择 topic | 已是最新。[之前](git-merge/current-before.json)与[之后](git-merge/current.json)仅 ORIG_HEAD 有变化，main 仍为 32111cf4，[SCM](git-merge/current.png)保留无关修改。 |
| main 保持基点，topic 改第二行，标准 Release 选择 topic | [快进](git-merge/fastforward.json)从 21cb174e 到 65e91331，唯一父节点为原 main。无未合并行。 |
| main 改另一文件，topic 改第二行 | [分叉](git-merge/clean-before.json)后得到[合并提交](git-merge/clean.json) 79e4e4e8，父序 32111cf4、65e91331。[提交图和编辑器](git-merge/clean.png)显示合并和重载。 |
| 合并前另在目标文件改写同一行 | [原始内容](git-merge/overlap-before.json)与[拒绝后](git-merge/overlap.json)相比只有 ORIG_HEAD 变化。两份工作区改动、索引和分支均保留，[通知](git-merge/overlap.png)允许刷新。 |
| main 和 topic 改同一行，选择 topic | [冲突](git-merge/conflict.png)时禁用继续，[阶段 1/2/3](git-merge/conflict.json)分别为基点、main、topic，MERGE_HEAD 为 65e91331。 |
| 在测试仓库创建 index.lock，命令面板执行中止合并 | [错误](git-merge/locked.png)后[仅锁字段变化](git-merge/locked.json)。移除本次测试创建的锁并[再次中止](git-merge/retry.png)，[恢复](git-merge/aborted.json)原 main 7902e922、索引与工作区，保留 ORIG_HEAD。 |
| [仓库分支菜单](git-merge/context.png)重新合并 topic | [现场](git-merge/again.json)与第一次冲突相同。[三方编辑器](git-merge/editor.png)选择[传入版本](git-merge/incoming.png)，点击完成合并。[SCM](git-merge/staged.png)切到可继续，[索引](git-merge/staged.json)只有阶段 0，结果对象为 9ca4123a。 |
| 点击继续 | [提交](git-merge/final.json) 663dc1d5 首父 7902e922，次父 65e91331，目标分支未移动，结果对象仍为 9ca4123a。MERGE_HEAD 和未合并行均清除，[SCM](git-merge/result.png)仅剩无关修改。 |

截图由临时入口执行相同应用 main 并导出窗口 Flutter 图层。快进单独使用标准 Release 核对仓库读回。两份构建和 app/native 的核心 DLL SHA-256 一致。两份 Windows 构建均成功，工具仍输出 AppData 路径及 media_kit 警告。

## 资源和门禁

标准 Release 的[空窗进程树](git-merge/679-after.json)每秒采样一次，持续 30 秒。Private Bytes 峰值 227.8 MiB，尾段中位数 212.8 MiB，比[上一项](git-operation/678-after.json)低 4.5 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 33.6 MiB。单次空窗采样不用于推断合并操作开销。引用沿用已有数量限制，选择结束释放读取器，复用现有状态监听，无新增后台轮询。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 328 项通过、31 项忽略，Clippy 零警告，Flutter 3,729 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 44 个文件、54 个符号、3 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 固定版选择器传短名，同名分支和标签可能向 Git 传相同参数。Alula 两入口均传完整引用，因此默认消息和冲突标记可能含 `refs/heads/`。固定版普通命令无附加选项，Alula 用 `--no-edit` 避免启动外部编辑器，`--no-overwrite-ignore` 保护忽略文件。无初始提交、存在操作或未解决冲突时不启动合并。
- SCM 入口放在视图菜单和分支列表，未逐像素复刻固定版的分支子菜单。固定版脏工作树提示提到检出。Alula 显示合并失败和脱敏诊断，当前重叠场景只显示退出码及刷新入口。中止失败通知保留至关闭，重试从命令面板执行。
- 未实测完整固定版桌面、Linux 或 macOS 桌面、等尺寸视觉对拍、IME、多窗口共享脏文档、异常中断、复杂钩子、子模块及非默认合并策略配置。外部进程仍可能在最后一次核对与 Git 自身加锁之间修改仓库。
