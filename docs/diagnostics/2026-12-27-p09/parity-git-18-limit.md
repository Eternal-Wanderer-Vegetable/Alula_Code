# #687 · 大量变更超过阈值时提示并允许继续操作

Windows x64，Git 2.56.0.windows.3，Flutter 3.50.3。[固定版 Code-OSS](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e) 在以下命令中记作 `$ref`。准备好 app/native 中的 TypeScript，从项目根执行。

~~~powershell
node tools/vscode-parity/fixtures/git-18/limit.cjs $ref
cargo test -p editor-git
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_18_limit_ui_test.dart test/parity_git_18_limit_status_test.dart test/parity_git_18_submodule_discovery_test.dart test/parity_git_18_submodule_status_test.dart test/parity_git_18_submodule_ui_test.dart test/parity_git_18_gitlink_test.dart test/parity_git_18_gitlink_ui_test.dart test/parity_git_01_refresh_test.dart test/parity_git_01_repos_test.dart test/parity_git_02_actions_test.dart test/parity_git_02_badge_test.dart test/parity_git_02_groups_test.dart test/parity_git_02_tree_test.dart test/parity_git_03_batch_test.dart test/parity_git_04_discard_test.dart test/parity_git_05_commit_test.dart test/parity_git_05_smart_test.dart test/parity_git_20_runner_test.dart test/parity_git_20_output_test.dart test/git_changes_list_test.dart test/text_diff_test.dart test/git_integration_test.dart
~~~

## 固定版入口、预期与实测

[固定版夹具](../../../tools/vscode-parity/fixtures/git-18/limit.cjs)校验提交、命令和设置。提取 TypeScript 的状态解析、模型更新、分组、警告、输入校验和命令逻辑，用真实临时仓库和可控分块输入执行。宿主、配置更新、提示选择、取消事件和部分操作用替身。未启动上游桌面。

| extensions/git 下的入口 | 实测行为 |
| --- | --- |
| package.json 3510–3514、4017–4022，src/repository.ts 3111–3127 | git.statusLimit 按资源读取，默认 10000，0 关闭条数上限。git.ignoreLimitWarning 默认 false，窗口作用域，读取时不带 URI。 |
| src/git.ts 2830–2926，src/repository.ts 3028–3033、3075–3089、3204 起 | 解析 NUL 分隔的完整记录，严格超过上限才终止进程。4 条路径含一个 MM，阈值 5、4、3、0 分别返回 4、4、3、4 条，分组后分别 5、5、4、5 行。受控输入上限 2 时，恰好 2 条继续读，再收到 3 条时仅返回前 2 条。statusLength=5 只是当时解析量，不当作完整总数。预取消不启动，运行中取消终止进程并移除监听，后请求替代旧请求只发布一次。 |
| src/repository.ts 1115–1121、3010–3026、3161–3204、3348–3351，src/commands.ts 808–811 | 超限时提交框提示仅显示前 N 条，停止因文件事件自动刷新，仍可手动刷新。普通通知可确认或选择不再显示。根目录含未忽略的 node_modules 时可同意添加到 .gitignore。夹具确认调用和参数，未替上游写入。关闭提示或否定后本仓实例不重复弹出。不再显示写入工作区设置，保留范围提示。 |
| src/commands.ts 1583–1593、1630–1647、2058–2061、2229–2255、2644–2647，src/git.ts 2011–2026、2393–2411 | 仓内 4 条、可见 3 条时，stageAll 只暂存可见 3 条。另暂存隐藏项后 unstageAll 重置全部 4 条。只有一条已跟踪变更可见时，stageAllUntracked 传入空数组导致 `git add -A -- .` 暂存全部 4 条。放弃和提交仅核对传参。 |

## Alula 路径

- [Rust 读取器](../../../crates/editor-git/src/runner/status_limit.rs)只为限定的 SCM 分支状态查询解析内部参数。[执行器](../../../crates/editor-git/src/runner.rs)在启动 Git 前剥离该参数。只读到第 N+1 条完整记录来判断是否超限，再终止并等待进程树退出。分支头、重命名和复制的第二个路径及不展开的嵌套目录不单独占额。保留 4 MiB 输出保护和取消入口，未调整 FFI ABI。
- [Dart 解析器](../../../app/lib/git/git_status_parser.dart)与 [Git 客户端](../../../app/lib/git/git_cli.dart)按记录计数，标注仅受显示限制的结果。[快照](../../../app/lib/git/git_status_store.dart)独立记录上限命中状态，跳过仅由文件监听引发的重复查询，手动刷新、设置变化和写入重读仍可执行。窗口缓存按完整快照淘汰，预算 50000 项。单个超预算结果只交给请求方，不入缓存、不逐条截尾、不驱逐其他根。
- [工作台](../../../app/lib/workbench/workbench_page.dart)和[提示条](../../../app/lib/git/git_status_limit.dart)将条数和弹窗分开处理。按已打开的物理根保留临时选择，关闭根或窗口时释放。单项暂存和取消暂存核对完整路径冲突，放弃后对受限结果另做完整检查。多项或整组写入、提交、储藏和关闭未更改编辑器要求先取得完整列表，防止把隐藏条目当成已还原或未修改。
- [Rust 测试](../../../crates/editor-git/tests/status_limit.rs)真实建立 24000 条索引记录，原始状态超过 4 MiB。上限 1 返回头和两条完整记录，无显示上限时仍有输出保护。另用进程监督器检查取消与回收，单元测试覆盖分块、中文、Emoji、重命名和复制。[状态测试](../../../app/test/parity_git_18_limit_status_test.dart)使用 12000 条索引数据复测两侧对接，并检查刷新期间的事件、取消、关根、重开及缓存预算边界。[工作台测试](../../../app/test/parity_git_18_limit_ui_test.dart)验证限制前后、临时加载、恢复、批量保护、提交草稿、静音设置及显式添加忽略规则。

## Windows 桌面复测

Windows Release 使用调用正式 main 的临时截图入口，仅导出 Flutter 帧。每轮使用隔离配置、关闭自动保存。提交 001-tracked.txt 和带 BOM、CRLF 的中文 😀.txt，再修改前者并在 batch 下依序新增 change-00001.txt 等未跟踪文件。打开源码管理，选择混合显示。用 `git status --porcelain=v1 -z -uall`、索引与文件哈希读回实仓。

| 步骤 | 预期及实测 | 证据 |
| --- | --- | --- |
| 上限 3，先有 2 条，外部再添加 1 条 | 自动刷新显示 2、3 条，均无警告。 | [2 条](git-limit/below.png) · [读回](git-limit/baseline.json) · [3 条](git-limit/exact.png) · [读回](git-limit/exact.json) |
| 再加 1 条，点击整组暂存 | 4 条仅列 3 条，提示受限。整组暂存被阻止。 | [4 条](git-limit/over.json) · [范围](git-limit/over.png) · [阻止](git-limit/scope.png) |
| 加载全部，再恢复上限、手动刷新 | 显示 4 条，加载前后两份 state 完全相同，未改动任何索引项。恢复后重新显示前 3 条。 | [全部](git-limit/all.png) · [读回](git-limit/loaded.json) · [刷新](git-limit/refresh.png) |
| 改为 0，再点整组暂存 | 显示 4 条、无上限提示。暂存区和 Git 均读回 1 M、3 A。 | [取消上限](git-limit/unlimited.png) · [读回](git-limit/unlimited.json) · [暂存](git-limit/staged.png) · [索引](git-limit/staged.json) |
| 另开双仓，主仓 3200 条、副仓干净。上限 256，静音开启 | 仍显示范围和加载入口，无弹窗。加载后 3200 条。点击列表，向下 26 次，End 到 change-03199.txt，Home 回到开头。 | [基线](git-limit/multi.json) · [受限](git-limit/limited.png) · [全部](git-limit/expanded.png) · [向下](git-limit/keys.png) · [末行](git-limit/end.png) · [首行](git-limit/home.png) |
| 打开中文文件，在首行末尾输入 ` git-limit-687`，用文件菜单保存，再手动刷新 | Git 和列表均 3201 条。逐字符比对仅首行改变，BOM、13 个 CRLF 及 Emoji 保留。副仓完整状态不变。 | [编辑](git-limit/draft.png) · [保存](git-limit/save.png) · [刷新](git-limit/refreshed.png) · [文件与状态](git-limit/saved.json) |
| 将 git.path 指向用 rustc --edition 2021 编译的 [Git 替身](../../../tools/vscode-parity/fixtures/git-20/runner.rs)，在主仓 .git/runner-mode 写 slow。在恢复受限后加载全部，点击取消，再加载一次并关闭主仓 | 取消返回可重试的 256 条，未将查询中断显示成干净。关根后仅剩干净的副仓和已保存的编辑器。 | [首次加载](git-limit/slow.png) · [取消](git-limit/cancelled.png) · [再次加载](git-limit/slow-close.png) · [关根](git-limit/closed.png) |

## 资源和门禁

双仓期间按进程 ID、父子关系和创建时间采集工作台进程树，连续段间隔约 350 ms。单位为 MiB，取样峰值可能漏掉瞬时峰值。导航段末尾含切回编辑器。取消及关根期间先后看到两个长等待的父子进程对 29964/4696 和 37708/14772，在等待自行结束前均消失。关闭主仓后仍保留窗口和副仓。单次采样不能证明长期无泄漏。

| 操作 | 样本数 | 私有字节峰值 / 末值 | 最多进程 / 线程 / 句柄 |
| --- | ---: | ---: | ---: |
| [受限](git-limit/sample-limited.json) | 1 | 334.4 / 334.4 | 1 / 59 / 698 |
| [加载与列表操作](git-limit/sample-scroll.json) | 72 | 370.3 / 336.1 | 1 / 62 / 717 |
| [键盘滚动](git-limit/sample-navigate.json) | 69 | 427.7 / 338.3 | 1 / 56 / 703 |
| [保存、刷新](git-limit/sample-save.json) | 38 | 390.3 / 352.2 | 3 / 62 / 917 |
| [取消、重试、关根](git-limit/sample-cancel.json) | 89 | 383.7 / 336.9 | 4 / 66 / 954 |
| [关根后](git-limit/sample-closed.json) | 1 | 338.8 / 338.8 | 1 / 48 / 669 |

GitNexus 上游分析提示 GitCli、_refreshGit 和 _WorkbenchPageState 风险极高，涉及命令注册、读写和共享工作台。状态读取、快照、失效、执行及输出收集风险高。对未能解析的入口和新文件另查实际调用、文件监听和异步回调。定向 Flutter 回归 117 项通过，含新增 10 项。首轮执行器回归发现替身在收到 --branch 时未返回分支头，已补齐夹具协议，保留真实解析校验。新增 5 项 Rust 测试。

[标准 Windows Release 空窗](git-limit/687-after.json)用 mem-probe 每秒采集一次，共 30 秒。进程树 Private Bytes 峰值 230.0 MiB，尾段中位数 215.0 MiB，比[上项](git-gitlink/686-after.json)低 3.4 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 35.8 MiB。空窗和双仓场景不同，不能据此推断性能收益。标准构建、截图构建与 app/native 的核心库 SHA-256 一致。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 359 项通过、31 项忽略，Clippy 零警告，Flutter 3,833 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 52 个文件、79 个符号、4 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 固定版部分批量操作影响可见项，部分可能涉及整个仓库。Alula 明示受限范围并要求完整读取后才执行批量操作，增加“加载全部”和“恢复上限”。未将读到的 N+1 当作真实总数。设置 0 仅关闭条数上限，超过 4 MiB 的完整读取和依赖它的写入仍可失败。受限时不读取全部忽略项装饰。
- 临时展开按仓库保存，恢复限制、变更上限或关闭仓库后释放。无效和负数取默认值，正数约束为 1 至 2147483647 的整数。普通通知只在仓库激活后出现。添加 node_modules 忽略规则只在受信任且可见列表中已有该目录下未跟踪路径时建议，确认时再检查实体，复用忽略文件编辑路径。未完全复刻固定版的目录探测和 check-ignore。
- 未验证上游桌面完整交互、像素一致性、鼠标滚轮滚动、长期内存走势、所有设置热切换和外部写入时序、所有极大仓库及 Linux、macOS 原生交互。
