# #685 · 探测并打开子模块的独立仓库

Windows x64，Git 2.56.0.windows.3，Flutter 3.50.3。将 `$ref` 指向 [Code-OSS 固定版](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e)，准备 app/native 下的 TypeScript。从仓库根执行以下命令。

~~~powershell
node tools/vscode-parity/fixtures/git-18/submodule.cjs $ref
cargo test -p editor-git --test gitlink_stage
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_18_submodule_discovery_test.dart test/parity_git_18_submodule_status_test.dart test/parity_git_18_submodule_ui_test.dart test/parity_git_01_discover_test.dart test/parity_git_01_repos_test.dart test/parity_git_01_refresh_test.dart test/parity_git_01_trust_test.dart test/parity_git_02_actions_test.dart test/parity_git_02_groups_test.dart test/parity_git_02_reveal_test.dart test/parity_git_02_tree_test.dart test/parity_git_03_batch_test.dart test/parity_git_03_file_test.dart test/parity_git_06_diff_test.dart test/parity_git_12_worktree_test.dart test/parity_git_12_openwork_test.dart test/parity_git_17_delete_ui_test.dart test/parity_git_20_runner_test.dart test/text_diff_test.dart
~~~

## 固定版和测试入口

[固定版夹具](../../../tools/vscode-parity/fixtures/git-18/submodule.cjs)检查扩展清单和提交号，提取固定版 TypeScript 的实际解析、状态命令、仓库发现、打开和关闭逻辑。临时目录使用真实 Git，宿主、信任选择、SCM 事件和 500 ms 队列使用替身。Windows 执行通过，未启动完整上游桌面。

| extensions/git 下的入口 | 预期 | Alula 实测路径 |
| --- | --- | --- |
| package.json 3708–3719、3787–3792，src/model.ts 770–805、841–849 | 三个资源设置。git.detectSubmodules 默认 true，git.detectSubmodulesLimit 默认 10。每个父仓按 .gitmodules 顺序取前 N 项，未初始化项占位，超限提示。 | [扫描计划](../../../app/lib/git/git_repositories.dart)读取有效资源设置，区分工作树、子模块和普通目录三种入口。[发现测试](../../../app/test/parity_git_18_submodule_discovery_test.dart)覆盖 0、1、2、关闭探测、不同根的设置、忽略列表和二级模块。 |
| src/git.ts 568–599、910–920、1410–1414、3473–3485，src/model.ts 456–465、600–629、982–1028 | 声明需要名称、路径和 URL。未初始化时 Git 可能返回父根，不应再开一个父仓。普通子目录扫描和编辑器入口独立。 | [子模块探测](../../../app/lib/git/git_submodule_discovery.dart)交叉核对声明、父索引 160000 条目、物理路径、工作树标记和 Git 根。初始化后按独立物理根去重，子仓内容按最近的已打开根归属。未打开的模块内部文件不能落到父仓。 |
| src/repository.ts 1040–1047、3042–3067、3118–3124，src/git.ts 893–898、2846–2847 | git.ignoreSubmodules 默认 false，开启后给 status 加 `--ignore-submodules`，不关闭子仓。普通嵌套目录的 `?? ordinary/` 不作为父仓文件行。 | [Git 客户端](../../../app/lib/git/git_cli.dart)按根发起状态查询。[状态测试](../../../app/test/parity_git_18_submodule_status_test.dart)核对未跟踪、忽略和子模块各自可见性。资源设置变化可在自动刷新关闭时重读。 |
| package.json 104–107、1241–1242，package.nls.json 9，src/commands.ts 1216–1234、5765–5768，src/repository.ts 959–976 | 命令面板的 git.openRepository 接受目录选择或显式路径。子仓有独立提供方和归属，gitlink 资源由父仓操作。 | [工作台](../../../app/lib/workbench/workbench_page.dart)保留手动打开，子仓行以归档图标和父路径提示区分。[变更行](../../../app/lib/git/git_changes_list.dart)增加“打开子模块仓库”，点击后重新读取声明、索引和标记。无新增快捷键。 |
| src/model.ts 470–488、764–766，src/repository.ts 3339–3363 | 关闭父仓释放子仓订阅，自动刷新设置控制文件事件。 | [状态存储](../../../app/lib/git/git_status_store.dart)按打开根保留监听，子仓 HEAD、索引或引用变化使父仓重新读取 gitlink。声明或索引变化触发重新发现。移除父根或关闭仓库时停止监听并淘汰旧的排队事件。 |

[工作台测试](../../../app/test/parity_git_18_submodule_ui_test.dart)使用真实父子孙仓、未初始化项和单独的第二根。各级文件同名，内容含 BOM、CRLF 和 Emoji。逐一核对输入草稿、旧回调、子仓文件暂存、父仓 gitlink 暂存和取消暂存、临时移走子仓标记、重建及移除工作区根。另将上限设为 1，第一项未初始化时仍可手动打开后项，切换忽略设置不移除子仓，关闭其他仓库后保留指定子仓。

第一轮工作台暂存子仓文件成功，但父仓单项暂存 gitlink 时遇到 WriteChanged。原有单文件写入保护拒绝目录。现在[原生写入](../../../crates/editor-git/src/write_guard/gitlink.rs)只接受已登记、无冲突、可复核的单个 gitlink。核对父索引、目录和 Git 元数据身份、子仓提交及重试凭证后，在内部用不带 `--add` 的 `update-index --cacheinfo` 写入一个现有条目。取消暂存恢复父仓 HEAD 中的 gitlink。保留原有单文件路径检查和命令白名单，未新增 FFI 命令。[Rust 测试](../../../crates/editor-git/tests/gitlink_stage.rs)覆盖锁冲突、替换标记、父仓索引或子仓提交变化和无关文件保护。

## Windows 桌面复测

在隔离的配置目录关闭自动保存和普通目录探测，始终显示仓库列表。创建主仓 repo 和三个依次声明的 gitlink。alpha 有独立分支，包含二级模块 deep，pending 未初始化，beta 处于分离 HEAD 并领先父仓记录一次提交。普通嵌套仓库 ordinary 没有 gitlink。主仓、alpha、deep 和 ordinary 分别修改各自的“中文 😀.txt”。另备不相关仓库 other。用 `git ls-files --stage`、`git rev-parse`、两种 status 和磁盘 SHA-256 交叉核对界面与实际仓库。

| 操作 | 预期和结果 | 证据 |
| --- | --- | --- |
| 显示源代码管理，依次从父仓、alpha 的 gitlink 点击归档按钮，切到 beta | 自动打开 4 仓，pending 和 ordinary 没有独立行。父仓显示 alpha、beta 和同名文本，alpha 显示 deep 和同名文本，deep 只有本仓文本。beta 为分离 HEAD 且干净，右侧编辑器仍是父仓内容。 | [初始状态](git-submodule/baseline.json) · [父仓](git-submodule/scm.png) · [子仓](git-submodule/alpha.png) · [二级](git-submodule/deep.png) · [分离](git-submodule/beta.png) |
| 返回主仓暂存 beta，再取消暂存 | 仅父仓 beta 的 160000 条目从 c73ff2e9 变到 f11c35ca，状态从工作树 M 到暂存 M。子仓、无关索引和文件摘要不变。取消暂存后七个目录的状态与基线完全一致。 | [暂存](git-submodule/staged.png) · [逐仓读回](git-submodule/stage.json) · [还原后读回](git-submodule/limit.json) |
| 将上限改为 2，再关闭探测 | 界面显示上限提示。pending 占第二个名额，保留 repo、alpha 和 deep。关闭后仅 repo，父仓仍显示三项更改。 | [上限](git-submodule/limited.png) · [关闭](git-submodule/off.png) · [设置](git-submodule/off.json) |
| 恢复探测并忽略子模块状态，再恢复默认忽略值并开启 subFolders | 忽略时保留 4 个仓库，父仓只显示文本修改。普通嵌套扫描加入 ordinary，显示 5 仓，普通仓为文件夹图标。上述设置切换均未改动磁盘或索引。 | [忽略](git-submodule/ignore.png) · [读回](git-submodule/ignore.json) · [普通嵌套](git-submodule/nested.png) · [读回](git-submodule/nested.json) |

Windows 使用临时 Release 入口启动实际工作台，通过 Flutter 图层读取图像，未将探针编入交付程序。首轮桌面取证后，双仓定位回归暴露点击仓库被较早的编辑器切换覆盖。日志中左仓已收到点击，随后扫描又选择了右侧文件所属的仓库。刷新时显式传入选中根，后续的编辑器切换仍可改变活动仓库。

修复后重建 Release，关闭自动刷新，再从父仓 gitlink 打开 alpha，再打开该仓同名文件。右侧仍显示 alpha 内容时，手动选择 repo 后左侧分支和更改组保持在 main。切换到父仓文件标签，再点回 alpha 标签，仓库随编辑器回到 alpha。对比 Git 状态、各仓索引和文件摘要均无变化。[子仓文件](git-submodule/childfile.png) · [显式选择父仓](git-submodule/picked.png) · [跟随子仓](git-submodule/follow.png) · [读回](git-submodule/unchanged.json)。

Windows 专项 `gitlink_stage` 5 项通过。最初发现测试在 Windows 覆写 Git 隐藏标记时遇到拒绝访问，改为先移开原件，结束后还原。Flutter 新增 11 项通过。既有双仓定位回归在 Windows 主机运行的三种目标平台变体中均复现活动仓库回跳，修复后单独运行该文件 5 项通过，按开头命令重跑 74 项全部通过。Windows 构建期间仍有既有的 Cargokit 路径和 media_kit 提示，构建成功。探针、标准 Release 和 app/native 的核心 DLL SHA-256 一致。

[标准 Release 空窗](git-submodule/685-after.json)采样 30 秒，间隔 1 秒，进程树 Private Bytes 峰值 232.3 MiB、尾段中位数 220.3 MiB。中位数较[上项](git-delete/684-after.json)高 2.6 MiB，较[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 41.1 MiB。空窗数据不能代表同时打开多仓的峰值。

## 资源和门禁

每个窗口继续限制为 64 个仓库。子模块路径按单次扫描最多保留 4096 项，每个 .gitmodules 读至多 1 MiB，普通跟踪文件沿用命令输出限制。只读父仓的路径表由扫描结果持有，重扫时替换。状态存储只为已打开的根记录反向映射，复用工作区和 Git 元数据监听，不增加轮询。测试中移除子仓后专属监听数归零，全部关闭后仓库数和待刷新项归零。

GitNexus 上游分析中，GitCli 和 _refreshGit 风险极高，涉及命令注册、初始化及读写路径。ownerOf、status、readStatus、changed、invalidate 和 Rust 执行入口为高风险，覆盖文件操作、差异、合并、状态与搜索。保留 single_file 原有检查。图谱未解析的 _openGitRepository、_readGitStatus 与新文件另查命令、视图回调和实际调用，不能用空调用集证明无影响。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 347 项通过、31 项忽略，Clippy 零警告，Flutter 3,815 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 40 个文件、104 个符号、3 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 固定版按声明调度打开，超限可停掉当前状态订阅。Alula 在每次重新发现时读设置、校验 gitlink 和物理路径，超限仍监听，按窗口提示。关闭探测不会禁止普通目录扫描、编辑器或手动入口。负上限按 0 处理。工作台用扁平列表、归档图标与父路径提示表示关系，增加行内打开入口，未逐一对齐固定版通知形式及命令面板启用条件。
- 为避免跨仓操作，特殊转义的声明、外置或无法核对的管理目录、缺少旧提交对象的浅仓及冲突中的 gitlink 可能无法自动打开或暂存。写入仅支持指定单项，最终核对与 Git 获取索引锁之间仍有并发窗口。未验证网络文件系统、所有子模块布局、批量操作或所有并发替换时序。
- 上游完整桌面、Linux 与 macOS 原生交互、同尺寸图像逐像素对照、输入法及极端资源故障尚未验证。
