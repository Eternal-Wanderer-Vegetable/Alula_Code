# #678 · 识别进行中的 Git 操作并路由继续动作

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。将 `$ref` 指向 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，在 app/native 准备好 TypeScript。仓库根复测命令如下。

~~~powershell
node tools/vscode-parity/fixtures/git-10/operation.cjs $ref
cargo test -p editor-git operation_write
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_10_operation_test.dart test/parity_git_10_operation_actions_test.dart test/parity_git_10_operation_ui_test.dart test/parity_git_01_repos_test.dart test/parity_git_02_actions_test.dart test/parity_git_05_amend_test.dart test/parity_git_05_commit_test.dart test/parity_git_05_editor_test.dart test/parity_git_05_empty_test.dart test/parity_git_05_hooks_test.dart test/parity_git_05_input_test.dart test/parity_git_05_signing_test.dart test/parity_git_05_smart_test.dart test/parity_git_05_template_test.dart test/parity_git_20_lock_test.dart test/parity_git_20_output_test.dart test/parity_git_20_runner_test.dart test/parity_git_15_complete_test.dart test/parity_git_15_complete_ui_test.dart test/parity_git_15_complete_manual_test.dart test/text_diff_test.dart
~~~

## 固定版入口和预期

[固定版夹具](../../../tools/vscode-parity/fixtures/git-10/operation.cjs) 以替身提供文件系统、Git 执行、编辑器和 SCM 宿主，实际执行固定版 TypeScript 的状态读取、按钮、命令和取消路径。以下入口断言通过，Git 路径均相对 `extensions/git`。

| 阶段 | 入口和预期 |
| --- | --- |
| 识别 | `src/repository.ts:3042–3071,3287–3315` 使用对应工作树的 Git 目录。MERGE_HEAD 和 CHERRY_PICK_HEAD 表示合并与拣选。变基同时要求 rebase-apply 或 rebase-merge 目录、REBASE_HEAD 和可读提交。 |
| 输入 | `src/repository.ts:802–851,1123–1142`、`src/git.ts:3347–3391`、工作台 `scmInput.ts:507–522`。合并及拣选使用去注释的 MERGE_MSG，回退至 SQUASH_MSG 和配置模板。变基显示原提交正文，改写消息出现警告。 |
| 主动作 | `src/actionButton.ts:123–187,283–316`、`src/repository.ts:1437–1486`、`src/git.ts:2188–2197`。合并及变基显示 Continue，均通过 git.commit。合并创建多父提交，变基使用 `GIT_EDITOR=true git rebase --continue`，沿用原提交消息。拣选保持普通主动作，有已暂存更改时走 commit。 |
| 中止 | `package.json:1397,1501,1521,2961`、`src/commands.ts:3407,4200,4941`。按操作分别提供 git.mergeAbort、git.cherryPickAbort、git.rebaseAbort，调用相应的 --abort。变基额外有菜单入口。 |

## Alula 复测

- [状态读取和命令](../../../app/test/parity_git_10_operation_test.dart) 对照主仓库和关联工作树的独立状态。检查外部结束、操作对象替换、无目录或不可读提交、多头及超限消息。原生执行器只新放行三个中止命令和变基继续，传入完整操作对象 ID，在执行前重新核对本工作树标记。没有单独注册 Continue。
- [主动作](../../../app/test/parity_git_10_operation_actions_test.dart) 检查有冲突时阻止提交、合并和变基无冲突时允许零暂存继续、拣选沿用普通提交条件。操作期间屏蔽修订和撤销，进行中的写入只影响对应仓库。
- [工作台](../../../app/test/parity_git_10_operation_ui_test.dart) 在三个真实冲突仓库分别外部解决并暂存，刷新后核对主动作、提示、消息、父节点和磁盘，另测三个中止命令。清空合并消息后取消 COMMIT_EDITMSG，保留原暂存内容。加索引锁使变基失败，解锁后重试。外部中止合并并暂存无关文件，旧动作不能提交这些更改。
- 初次两个变基用例要求成功后 REBASE_HEAD 消失。使用纯 Git 复现后发现，本机 Git 在返回原分支、索引干净且变基目录已删除时仍保留该引用。现在检查两个变基目录均已消失，残留引用若存在须指向重放前的提交，继续核实操作上下文、父节点和消息。

## Windows 实机

为三种操作分别建立临时仓库。main 与 topic 从同一基点改写 `操作 😀.txt` 的相同行，使用 CRLF、独立 Git 配置和同一时间戳。保持自动刷新开启，对比 `git status --porcelain`、`git ls-files -u`、`git ls-files --stage`、各操作头、`git log -1 --format=%B` 和父节点。

| 外部建立的现场 | 实测 |
| --- | --- |
| main 执行 `git merge --no-edit topic` | [三个未合并对象](git-operation/merge-baseline.json)对应[禁用的继续按钮](git-operation/merge-conflict.png)。外部改写同一文件并执行 `git add`，工作台[自动启用继续](git-operation/merge-ready.png)。[暂存对象](git-operation/merge-ready.json)与[完成后](git-operation/merge-completed.json)一致。提交 `f74abe1c` 有两个父节点，消息为 Merge branch 'topic'。 |
| topic 执行 `git rebase --merge main`，外部解决并暂存 | [原提交与索引](git-operation/rebase-baseline.json)。修改输入出现[沿用原消息的警告](git-operation/rebase-edited.png)。持有临时 index.lock 时可见[失败提示](git-operation/rebase-locked.png)，[仍处于待继续状态](git-operation/rebase-locked.json)。移除夹具自己的锁并重试，[回到 topic](git-operation/rebase-ended.png)。[提交 f3c0b4a9](git-operation/rebase-completed.json) 只以 main 为父，未包含临时输入的 modified。首次失败通知需要手动关闭。 |
| main 执行 `git cherry-pick topic`，外部解决并暂存 | [待提交](git-operation/cherry-baseline.json)时显示[普通提交按钮](git-operation/cherry-ready.png)。[结果 2f219aa2](git-operation/cherry-completed.json) 保留原主题和正文，只有一个父节点，工作树干净。 |

截图来自临时入口调用同一应用 main 并导出 Flutter 图层。标准 Release 另起仓库打开待继续合并，实点主动作后得到[相同提交](git-operation/stock.json)。两份构建与 app/native 的核心 DLL SHA-256 一致。两次构建均成功，构建工具仍打印 AppData 路径和 media_kit 警告。

标准 Release 的[空窗进程树](git-operation/678-after.json)每秒采样一次，共 30 秒。Private Bytes 峰值 228.1 MiB，尾段中位数 217.3 MiB，比[前一项](git-complete/677-after.json)高 0.4 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 38.1 MiB。复用已有限额的仓库历史，不新增轮询。变基输入按重放对象隔离，沿用提交预览读取上限，手改缓存最多 128 Ki 个 UTF-16 单元，结束后恢复普通草稿。

新增 23 项 Flutter 用例。修正残留引用断言后，定向与回归 78 项全部通过，包括关闭自动刷新后外部中止、切换仓库、销毁窗口后重开及再次点击原按钮回调的保护。

首轮全量测试中，`widget_test.dart` 的普通暂存提交回归失败，3,715 项通过。单跑复现时 `hello.py` 仍在索引，仅有一个初始提交。本次新增的工作区信任检查误拦截普通提交。将新增检查限定在三种进行中的操作后，未改测试的单跑通过，保留了原来对实际提交数和干净工作树的断言。截图和空窗采样来自修正前的构建。修正后重新构建标准 Release，在新的[变基仓库](git-operation/stock-rebase.json)点击继续，重放后的提交和文件对象与上次一致。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 326 项通过、31 项忽略，Clippy 零警告，Flutter 3,716 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 37 个文件、70 个符号、3 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

### Linux 检出测试的等待条件

[CI 首跑](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/51991533093/job/160751171945)和[原提交重跑](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/51991533093/job/160754655965)均在检出 older 后等待第一条图行时超时。标题和真实 HEAD 断言已通过。Windows 单跑原测试文件 5 项通过，日志不足以判定首次图表未展示节点的原因。

[检出测试](../../../app/test/parity_git_09_checkout_test.dart) 现在等待分支、Git 状态头、刷新结束及图表挂载，再显式请求历史。older 仍要求第一条提交，main 同时要求新 HEAD 和父提交。仅在图表显示失败按钮时允许点击一次重试。每次检查仍限 300 轮，失败日志增加头、挂载、加载和重试状态。保留右键检出、脏缓冲区取消与保留、磁盘全文和真实提交断言，未更改产品的检出或提交图逻辑。

同步后检出、提交图和本项定向用例共 32 项通过。重新执行完整门禁，Rust 326 项通过、31 项忽略，Flutter 3,716 项通过、13 项跳过，静态分析、Clippy、格式及核心构建均通过。本次追加提交的 GitNexus 变更分析覆盖 2 个文件、4 个符号，未匹配到执行流程，无 partial 或 truncated 标记，风险低。

## 差异和未验证项

- 固定版夹具中，未解决冲突与已暂存文件并存时仍可能启用 Continue。旧来源丢失后命令也可能改选其他仓库。Alula 在有任何未解决文件时阻止提交，仓库或操作已变化时要求重新选择。多头合并不放行自动写入。
- 关联工作树消息取本工作树的 Git 目录。变基中止另放在 SCM 的更多操作菜单，合并和拣选从命令面板中止。操作中隐藏修订和撤销菜单。提交输入未配置为使用编辑器且没有消息时沿用已有空消息提示。
- 未实测完整固定版桌面、Linux 或 macOS 桌面、交互式变基脚本、多次连续冲突及复杂钩子。Windows 未运行符号链接分支。写前检查与 Git 实际写入间仍存在外部并发修改窗口。
