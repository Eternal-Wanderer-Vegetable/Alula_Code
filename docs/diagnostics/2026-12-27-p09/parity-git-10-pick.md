# #681 · 从提交图拣选提交并处理冲突或中止

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。将 `$ref` 指向 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，在 app/native 下准备 TypeScript。从仓库根执行下列复测。

~~~powershell
node tools/vscode-parity/fixtures/git-10/pick.cjs $ref
node tools/vscode-parity/fixtures/git-10/operation.cjs $ref
cargo test -p editor-git cherry_pick
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_10_pick_test.dart test/parity_git_10_pick_ui_test.dart test/parity_git_10_rebase_test.dart test/parity_git_10_rebase_ui_test.dart test/parity_git_10_merge_test.dart test/parity_git_10_merge_ui_test.dart test/parity_git_10_operation_test.dart test/parity_git_10_operation_actions_test.dart test/parity_git_10_operation_ui_test.dart test/parity_git_15_complete_test.dart test/parity_git_15_complete_ui_test.dart test/parity_git_15_complete_manual_test.dart test/parity_git_09_checkout_test.dart test/parity_git_09_refs_test.dart test/parity_git_09_manage_ui_test.dart test/parity_git_09_tags_ui_test.dart test/parity_git_20_lock_test.dart test/parity_git_20_runner_test.dart test/parity_git_02_actions_test.dart test/text_diff_test.dart test/quick_input_async_test.dart test/quick_input_focus_cycle_test.dart test/quick_input_groups_test.dart test/quick_input_history_test.dart test/quick_input_steps_test.dart
~~~

## 固定版入口与行为

[拣选夹具](../../../tools/vscode-parity/fixtures/git-10/pick.cjs)用替身提供宿主、链接工作树元数据和 Git 进程响应，执行固定版提交图菜单与 Git 扩展的 TypeScript。[操作夹具](../../../tools/vscode-parity/fixtures/git-10/operation.cjs)覆盖后续提交。下表扩展路径相对 `extensions/git`。

| 操作 | 固定版入口和预期 |
| --- | --- |
| 命令面板 | `package.json:711–727,1497–1502,1801–1802`，`src/commands.ts:4176–4203`。git.cherryPick 打开提交哈希输入，忽略外部点击，取消或空值不运行。git.cherryPickAbort 仅在拣选中可见。 |
| 提交图 | `package.json:2708–2710`，工作台 `src/vs/workbench/contrib/scm/browser/scmHistoryViewPane.ts:2096`。git.graph.cherryPick 只出现在真实提交行的上下文菜单，使用该行的完整 ID。 |
| 写入 | `src/git.ts:2669–2689`，`src/repository.ts:838–851,1750–1755,3042–3071,3313–3315`。执行一次 cherry-pick。Git 明示空拣选时在同一操作中自动中止。失败保留操作头，手动中止用 --abort。 |
| 反馈与继续 | `src/commands.ts:5644–5655`。空变更显示信息。冲突通知可转到 SCM，解决并暂存后运行普通 git.commit。未注册 git.cherryPickContinue。 |

## Alula 验证

[Rust 执行器](../../../crates/editor-git/src/runner.rs)只放行带预期状态的单个完整提交 ID，临近写入复查暂存、HEAD、符号引用、目标和进行中的操作。[诊断](../../../crates/editor-git/src/diagnostic.rs)对退出码、首行完整提示与权限错误优先级作断言，保留现有脱敏输出。两项 Rust 定向测试通过。

[客户端](../../../app/test/parity_git_10_pick_test.dart)和[工作台](../../../app/test/parity_git_10_pick_ui_test.dart)新增 18 项用例。歧义前缀用多匹配响应替身，其他场景使用临时 Git 仓库，覆盖同名十六进制分支、根提交、游离 HEAD、无效对象、同 HEAD 切分支、提交前新增暂存、空拣选中切换分支、prepare-commit-msg 钩子失败和再次拣选。钩子失败时保留操作头和已暂存内容。首次定向测试发现阻止对话框关闭也导致 Esc 不可用，改为拦截外部点击。修复后以上定向回归共 159 项通过。

## Windows 桌面复测

每项从独立仓库开始。关闭自动保存、autocrlf 和签名，启用 Git 自动刷新、合并编辑器。main 和 topic 从相同基点分叉，main 跟踪本地 topic，main.txt 只改在 main。topic 修改含中文、Emoji、ZWJ 和 CRLF 的「拣选 😀.txt」，消息有标题、空行和正文。另留一份未暂存的带 BOM、CRLF 的「本地保留.txt」。核对每步的 git status、ls-files --stage、ls-files -u、符号引用、操作标记、文件哈希和提交元数据。

| 场景和步骤 | 实测 |
| --- | --- |
| 冲突仓库的两侧改动同一行，从[初始状态](git-pick/baseline.json)在[提交图右键](git-pick/graph-menu.png)拣选 topic | [冲突](git-pick/conflict.png)警告提供“显示更改”，提交禁用。[操作头](git-pick/conflict.json)是 b2fb2276，main 保持 7928aa5d，阶段 1、2、3 分别是基点、当前和传入。 |
| 打开[合并编辑器](git-pick/editor.png)，[采纳左侧传入](git-pick/accepted.png)，点击完成合并 | [暂存](git-pick/ready.png)后[索引](git-pick/ready.json)仅余阶段 0，内容等于 topic 的对象 3daa724c，CHERRY_PICK_HEAD 和消息仍在。 |
| 关闭并[重开同一仓库](git-pick/reopened.png)，点击提交 | [重开前后](git-pick/reopened.json)采集字段完全相同。[完成](git-pick/completed.png)后[新提交](git-pick/completed.json)为 6e4ec2bc，唯一父提交为 7928aa5d。原作者、邮箱、2024-08-09T10:11:12+08:00 和完整消息不变，提交人为 Alice。topic 不移动，操作头清除，工作树只剩原未暂存改动。 |
| 另起冲突仓库，在[命令面板](git-pick/pick.png)选择拣选，输入 topic 后点外部再按 Esc | [输入和校验信息](git-pick/outside.png)仍在，Esc [关闭](git-pick/cancelled.png)，[仓库未变化](git-pick/cancelled.json)。 |
| 输入[短哈希](git-pick/short.png)后确认，出现[冲突](git-pick/stopped.json)后用[中止拣选](git-pick/abort-menu.png) | [已中止](git-pick/aborted.png)，[索引、分支和文件](git-pick/aborted.json)恢复，未暂存修改保留。 |
| main 上已有相同改动，再拣选 topic | [初始](git-pick/empty-before.json)与[自动中止后](git-pick/empty.json)仅元数据变化，HEAD 保持 1919d5b3，操作头清除。[信息提示](git-pick/empty.png)说明改动已存在。 |
| 把 topic 顶端改为有两个父节点的合并提交，再从图拣选 | [初始](git-pick/merge-before.json)与[拒绝后](git-pick/refused.json)采集字段完全一致，界面[提示需要主线](git-pick/refused.png)。 |
| 标准 Release，main 不改待拣选文件，右键拣选 topic | [初始](git-pick/stock-before.json)与[完成](git-pick/stock.json)对照，main 从 5b559d94 前进至 0e246287，唯一父节点为原 main。来源 74ef10c6 未移动，作者、邮箱、日期、标题和正文一致，提交人为 Alice，内容与 topic 相同，main 独有文件和未暂存改动均保留。 |

截图来自同一应用的临时 Windows Release 入口，调用应用 main 并导出窗口 Flutter 图层。冲突继续的截图采自 Esc 修正前，之后重新构建、复测取消、短哈希启动和中止、空拣选、双亲拒绝与标准 Release 无冲突路径。核心 DLL 与 app/native 的 SHA-256 一致。Windows 构建成功，工具仍输出 AppData 与 media_kit 警告。

## 资源和门禁

标准 Release 的[空窗进程树](git-pick/681-final.json)每秒采样一次共 30 秒，Private Bytes 启动峰值 228.1 MiB，尾段中位数 213.0 MiB，较[上一项](git-rebase/680-after.json)低 4.3 MiB，较[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 33.8 MiB。此项不反映写入瞬时开销。只在操作期间解析对象和对照已跟踪路径状态，结束后释放详情读取器，沿用现有命令输出上限，无新增常驻轮询。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 332 项通过、31 项忽略，Clippy 零警告，Flutter 3,758 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 47 个文件、56 个符号、12 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险高。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 固定版将非空输入原样传递，对无效修订和未指定主线的合并提交也显示冲突。Alula 要求唯一匹配的 4 至 64 位十六进制提交 ID，拒绝模糊值、非提交对象、双亲或更多父节点、无初始提交、已有暂存或进行中的操作。输入框将提示合并为一行。通知提供“显示更改”或“刷新仓库状态”，不复刻全部按钮。
- 自动中止需 Git 明示空变更、操作头匹配、分支和 HEAD 不变、无冲突且跟踪路径状态一致。无法确认时保留现场。预检和 Git 取得锁之间仍有外部修改窗口，状态码相同不能证明外部进程没有改写文件字节。
- 未实测固定版完整桌面、Linux 和 macOS 桌面、等尺寸视觉对拍、IME、真实 SHA-256 仓库、任意钩子、断电恢复及并发外部写入的所有时序。
