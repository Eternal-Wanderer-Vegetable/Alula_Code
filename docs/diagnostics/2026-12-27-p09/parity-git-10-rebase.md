# #680 · 执行变基并恢复多步冲突现场

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。将 `$ref` 指向 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，在 app/native 准备 TypeScript，仓库根执行以下复测。

~~~powershell
node tools/vscode-parity/fixtures/git-10/rebase.cjs $ref
cargo test -p editor-git rebase_
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_10_rebase_test.dart test/parity_git_10_rebase_ui_test.dart test/parity_git_10_merge_test.dart test/parity_git_10_merge_ui_test.dart test/parity_git_10_operation_test.dart test/parity_git_10_operation_actions_test.dart test/parity_git_10_operation_ui_test.dart test/parity_git_15_complete_test.dart test/parity_git_15_complete_ui_test.dart test/parity_git_15_complete_manual_test.dart test/parity_git_09_checkout_test.dart test/parity_git_09_refs_test.dart test/parity_git_09_manage_ui_test.dart test/parity_git_09_tags_ui_test.dart test/parity_git_20_lock_test.dart test/parity_git_20_runner_test.dart test/parity_git_02_actions_test.dart test/text_diff_test.dart
~~~

## 固定版入口与行为

[对照夹具](../../../tools/vscode-parity/fixtures/git-10/rebase.cjs) 执行固定版 Git 扩展的实际 TypeScript。Git 返回值、工作树元数据、诊断钩子和 UI 宿主由替身提供。下列路径均相对 `extensions/git`。

| 场景 | 入口和固定版预期 |
| --- | --- |
| 选择 | `package.json:556–559,1525–1526,3107–3108`、`src/commands.ts:286–300,3412–3448`。git.rebase 在命令面板与 SCM 分支菜单可达。远端上游单独置顶，本地和远端分组排除当前、上游和 origin/HEAD，不含标签。沿用引用详情配置。取消不执行。 |
| 仓库 | `package.json:1075–1078,1845–1846,2193–2195`、`src/commands.ts:5224–5230`。git.repositories.rebase 使用本地分支的完整引用，跳过选择器。 |
| 运行 | `src/git.ts:2184–2223,2575–2599`、`src/operation.ts:180–182,245–285`。普通入口执行 rebase 加分支。开始、继续和中止都报告进度。未暴露 --onto、交互变基或 --rebase-merges。 |
| 冲突 | `src/commands.ts:881–923,5610–5616,5656–5665`。合并编辑器交换输入方向，左侧为 HEAD，右侧为 REBASE_HEAD。首次冲突给出打开 SCM 的警告，继续遇到下一次冲突经 handleCommitError 走普通错误提示。 |
| 恢复 | `src/repository.ts:804–820,1442–1454,2875–2900,3287–3303`、`src/statusbar.ts:51–52`。刷新当前工作树的变基目录和 REBASE_HEAD，显示变基状态与重放消息。继续走 git.commit，使用 GIT_EDITOR=true 和 rebase --continue。中止从命令面板或提交菜单执行 git.rebaseAbort，见 `src/commands.ts:4941–4947`。 |

## Alula 和复测

- [命令与合并编辑器](../../../app/test/parity_git_10_rebase_ui_test.dart) 用隔离工作台验证 F1 选择器、置顶上游仅出现一次、取消、仓库分支菜单、两步冲突的界面状态及输入内容，另测途中重开、外部解决和第二步中止。第一条消息切换到第二条，场景中保留原始消息文本和各行 CRLF。
- [实仓客户端](../../../app/test/parity_git_10_rebase_test.dart) 验证远程跟踪引用、关联工作树隔离、旧步骤拒绝、标签、变动目标、错误仓库和无初始提交。逐步核对临时 HEAD、原始引用、索引、消息、父序、未跟踪文件与暂存修改。两种后端的步骤字段由当前工作树读取，缺失、超长或格式错则省略数字。
- [变基执行](../../../app/lib/git/git_rebase.dart) 重读 head-name、orig-head、onto、重放对象及索引。非零退出后必须确有未合并文件，且现场仍对应本次目标。继续时还要求变更重放对象才报告新冲突。成功要求变基结束，原分支恢复，目标为当前提交的祖先或自身。
- [原生测试](../../../crates/editor-git/tests/rebase.rs) 拒绝过期目标。执行器只放行一个本地或远端分支并核对 HEAD、符号分支与引用对象。两种变基目录下即使无法读取操作头也拒绝普通提交，保留暂存结果。单独残留的 REBASE_HEAD 不阻止后续操作。
- 新增 11 项 Flutter 测试。97 项定向回归通过，含原有进行中操作、索引锁失败重试、合并、检出、分支列表和 UTF-16 对拍。

## Windows 桌面实测

启用自动刷新和合并编辑器，关闭自动保存。Git 使用 merge 后端，关闭 autocrlf 与自动储藏。从共同基点创建 topic，同时改写两个含中文、Emoji、ZWJ 和 CRLF 的文件，并修改独立的 topic.txt。main 上连续两个提交分别改写对应行。在 [SCM 菜单](git-rebase/menu.png)选择[变基到 topic](git-rebase/picker.png)。对照 git status、ls-files --stage、ls-files -u、符号引用、各操作标记、提交消息、父序和磁盘哈希。

| 步骤 | 结果 |
| --- | --- |
| [初始](git-rebase/baseline.json)与第一次冲突 | 原 main 为 553bc00c，原第一步为 19c7e094。[冲突 1/2](git-rebase/first.png)时 HEAD 为 topic 0ad157db，REBASE_HEAD 为 19c7e094。[索引](git-rebase/first.json)只有第一个文件含阶段 1、2、3。 |
| 退出并重开同一工作区 | [重开](git-rebase/reopened.png)仍显示第一步的标题和正文，继续按钮禁用。[前后状态](git-rebase/reopened.json)逐字段相同。 |
| [第一步合并编辑器](git-rebase/first-editor.png)选[右侧](git-rebase/first-pick.png)，点完成合并 | [暂存](git-rebase/first-ready.png)时仍为 1/2，[结果对象](git-rebase/first-ready.json)等于原第一步文件，未合并行已清空。 |
| 点击继续 | [第二次冲突](git-rebase/second.png)时主动作重新禁用，消息切换到第二步。[现场](git-rebase/second.json)为 2/2，新 HEAD 6b7bb13e 的父节点为 topic，REBASE_HEAD 指向原第二步 553bc00c。main 尚未移动。 |
| [第二步编辑器](git-rebase/second-editor.png)再次选[右侧](git-rebase/second-result.png)并完成 | [第二步已暂存](git-rebase/second-staged.png)，[索引对象](git-rebase/second-staged.json)等于原第二步文件。点击继续后[工作台](git-rebase/final.png)恢复普通状态。[最终父链](git-rebase/completed.json)从 main 的 c03164e2 回溯到 6b7bb13e、0ad157db。两条消息顺序未变，独立上游文件保留，工作树干净。REBASE_HEAD 仍指向 553bc00c，变基目录已经消失。 |
| 另起相同仓库，第一步解决后在[第二步](git-rebase/stop-two.json)使用[中止菜单](git-rebase/abort-menu.png) | [中止](git-rebase/aborted.png)后[原分支、索引和文件](git-rebase/aborted.json)恢复至变基前，仅元数据有变化。 |
| 额外的带 BOM 和 CRLF 的未暂存修改 | [启动前](git-rebase/dirty-before.json)和[拒绝后](git-rebase/refused.json)记录完全相同。[提示](git-rebase/dirty.png)要求先提交或储藏。 |
| 仅在 topic 修改独立文件，运行标准 Release | [无冲突](git-rebase/stock.json)时 main 依次重放两次，形成 06f9fb52 → 44807222 → 90ae2d79。工作树干净。 |

截图来自临时入口调用同一应用 main 并导出窗口 Flutter 图层。两次 Windows 构建成功，核心 DLL 与 app/native 的哈希一致。构建工具仍输出 AppData 及 media_kit 警告。

## 资源和门禁

标准 Release [空窗进程树](git-rebase/680-after.json)每秒采样一次共 30 秒，Private Bytes 峰值 232.4 MiB，尾段中位数 217.3 MiB，比[上一项](git-merge/679-after.json)高 4.5 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 38.1 MiB。空窗数据不代表变基时的开销。沿用状态监听和引用列表上限，不新增常驻轮询。进度和对象字段各读至多 128 字节并额外探测 1 字节，分支名上限 4096 字节。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 330 项通过、31 项忽略，Clippy 零警告，Flutter 3,740 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 48 个文件、63 个符号、3 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 固定版选择器传短名。Alula 传完整引用，拒绝暂存和已跟踪文件修改并显式关闭自动储藏。SCM 使用视图菜单和本地分支列表。进行中的写操作按仓库互斥。
- Alula 在 SCM 加上可核对的步数，在第二次冲突仍提供显示更改的警告。右下角[通知](git-rebase/notice.png)一度遮住完成合并按钮，关闭通知后操作成功。另一次快速点击继续时仍停留在第一步已暂存状态，确认按钮启用后再次点击，进入第二步。未发现重复提交。
- 未实测完整固定版桌面、Linux 或 macOS 桌面、等尺寸视觉对拍、IME、多窗口同时修改、真实 apply 后端全流程、复杂钩子、崩溃断电及并发重写引用。预检与 Git 获取锁之间仍有外部修改窗口。
