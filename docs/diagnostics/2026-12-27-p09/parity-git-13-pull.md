# #695 · 从上游或指定分支拉取并处理变基与冲突

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3，Node v24.22.1。固定参考为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)。`$ref` 指向该提交的独立检出。仅在隔离的临时用户目录和本地仓库执行。

## 固定版入口、预期与观测

[固定版夹具](../../../tools/vscode-parity/fixtures/git-13/pull.cjs)执行该提交的 Git 扩展逻辑。界面、仓库快照及进程适配器由夹具提供，提交、标签、分叉、冲突、中止和储藏使用本地 Git。以下断言通过。

| 固定版位置 | 预期及实测 |
| --- | --- |
| extensions/git/package.json 637–660、1505–1515、1765、1937、2016、2676、3059–3069，src/commands.ts 3954–4028 | git.pull、git.pullRebase 和 git.pullFrom 进入面板和拉取推送菜单，SCM 标题与仓库菜单另有拉取。git.pullRef 仅图标题，当前分支在筛选中、有远端且无操作进行时可用。默认用上游，也接受指定远端引用。 |
| src/repository.ts 2441–2501、2607–2653，src/git.ts 2522–2572 | 从指定分支拉取时单远端跳过远端选择，多远端按配置顺序选择。选择已有远端跟踪引用，保留 topic/one 的完整分支名。没有上游时普通拉取交给 Git 报错，从指定分支拉取不写入上游设置。普通拉取保留 Git 的分叉策略，显式变基附加 -r。设置 pull.rebase=false 时合并有两个父提交，变基后父提交为上游。两种冲突都保留索引，可中止恢复原分支。 |
| package.json 3515–3519、3595、3827–3855，src/repository.ts 2441–2501、2607–2653 | git.fetchOnPull 默认关，开启后先获取所有远端并遵循 git.pruneOnFetch。随后检测上游补丁等价提交，git.ignoreRebaseWarning 默认关，可继续、取消或始终拉取。git.autoStash 默认关，Git 2.27 起用 --autostash。恢复冲突时实测退出码为 0，HEAD 已快进，索引未合并，原编辑在 refs/stash。旧版本分支用版本判断替身验证，运行命令仍使用本机 Git。 |
| src/repository.ts 3488–3527 | git.pullTags 默认开，关时仅省略 --tags，远端 tagOpt 仍可能获取标签。git.replaceTagsWhenPull 默认关。标签被拒时可以取消、替换本次冲突标签或设为始终替换。取消时原标签和 HEAD 未改，远端跟踪引用可能已经更新。确认后只强制获取冲突标签，再重试原拉取一次。 |
| src/commands.ts 145–196、2817–2864，src/repository.ts 1730–1748、2301–2319 | git.pullBeforeCheckout 默认关。打开后，选择已有本地跟踪分支时先尝试非强制快进，失败继续按原目标检出。显式传入 treeish 和新建跟踪分支不走这一步。 |

## Alula 实现与复测

- [工作台](../../../app/lib/workbench/workbench_git_pull.dart)使用被选中的仓库、信任状态和资源设置，复用提交图过滤器、远端选择器和 QuickInput。手动操作先结束同根后台获取，写入期间保留仓库操作锁。拉取后包含失败或取消在内都重新检查索引和磁盘变化，保留编辑器内未保存文本。合并与变基冲突走已有的解决、提交或中止入口。恢复自动储藏冲突单独提示，不提供无效的合并中止。
- [Git 客户端](../../../app/lib/git/git_pull.dart)固定仓库、当前提交、分支、远端和上游。按资源读取拉取前获取、自动储藏、标签策略。选择“始终”才写用户设置。显式从远端分支拉取不改上游设置。拉取成功后核对分支和未解决冲突。检出前只尝试更新未被占用的本地跟踪分支，成功后重新读取引用并重建检出目标。
- [Rust 执行器](../../../crates/editor-git/src/runner/pull.rs)复用配置快照和传输限制，按已验证的远端名执行，拒绝任意 URL、额外参数及未经确认的强制更新。冲突仅返回经核对的短标签名和一次性凭证，绑定配置、HEAD、分支、标签集合和旧对象。最多 64 个标签，进程内最多 32 张凭证，5 分钟到期。Git 输出不记录拉取正文，ABI 不变。

```powershell
node tools/vscode-parity/fixtures/git-13/pull.cjs $ref
cargo test -p editor-git --test remote pull::
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_git_13_pull_test.dart test/parity_git_13_pull_ui_test.dart
Pop-Location
```

| 复测范围 | 结果 |
| --- | --- |
| [Rust 实仓](../../../crates/editor-git/tests/remote/pull.rs)与诊断 | 拉取实仓 5 项，另验证 HTTPS 诊断优先级。含错误参数、已占用分支、变基中止、未跟踪文件保护、自动储藏恢复、标签清单被换或过期、非快进拒绝。remote、runner、HTTPS、SSH 共 19 项通过，editor-core Git FFI 3 项通过。 |
| [Dart 实仓](../../../app/test/parity_git_13_pull_test.dart) | 两个本地裸仓，检查目标提交及父提交关系、上游、索引各阶段、原始编辑和储藏。复测无上游、远端选择、取消、重放警告、断开、过期和无效配置、标签取消及一次重试、检出前尝试快进和拒绝回退。 |
| [工作台](../../../app/test/parity_git_13_pull_ui_test.dart) | 从两个选择器分别取消，选择 mirror/topic/one，图标题拉取清除落后计数，双根仅更新指定仓库并持久化替换选择，变基冲突后中止，自动储藏冲突时不提供无关中止命令。检出同一跟踪分支，显式调用保留旧提交，选择器路径快进至新提交。 |

## Windows 桌面实测

在临时目录将 main 推到裸仓，保留独立的未跟踪文件。普通启动入口外增加截图探针，只导出 Flutter 层。通过 Windows 窗口鼠标消息操作真实工作台，并用独立 Git 读取以下现场。

1. 两端 v1 指向不同提交，另有本地标签 keep。[初始读回](git-pull/before.json) 后点 [SCM 拉取](git-pull/menu.png)，[替换窗口](git-pull/tag.png)只列 v1。[取消](git-pull/cancel.png)后 [origin/main 前进](git-pull/cancel.json)至 b2f05ea，本地 HEAD 和 v1 仍为 791ff2c，索引和工作树保持原值。
2. 在提交图中拉取，选择仅本次替换。[提交图和编辑器](git-pull/ff.png)更新为 remote update 与 Remote first。[读回](git-pull/ff.json)显示 v1、HEAD 与上游均为 b2f05ea，keep 仍为 791ff2c。
3. 开启 git.autoStash，同一文件首行分别改为 Local saved 和 Remote second。[拉取前](git-pull/dirty.json)本地有未提交编辑。拉取后 [通知、合并更改与编辑器](git-pull/detail.png)显示恢复冲突。[独立读回](git-pull/stash.json)中 HEAD 已到 29e039a，索引保留三阶段，refs/stash 可读取 Local saved，没有合并或变基正在进行。五次未跟踪文件内容哈希一致。

普通 Release、截图入口和 app/native 的核心库及 askpass 可执行文件 SHA-256 分别一致。[普通 Release 空窗采样](git-pull/695-after.json)每秒一次，共 30 次。进程树私有字节峰值 235.6 MiB，尾段中位数 212.6 MiB，较[上项](git-autofetch/694-after.json)低 3.1 MiB，较[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 33.4 MiB。单次空窗不代表整合大型仓库时的开销。

首次 Flutter 定向执行加载了新增本地修改诊断前的动态库，19 项通过，1 项返回通用错误。重新执行核心构建、复制和哈希核对后，含本次 14 个实仓与 6 个工作台用例在内的 156 项定向回归全部通过。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 389 项通过、31 项忽略，Clippy 零警告，Flutter 3,926 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 34 个文件、113 个符号、4 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

首次 Linux CI [分片 7](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52110140893/job/161131422520)在第二个仓库确认替换后超时，收到通用 Git 进程错误。原测试在工作台执行期间每轮都启动 git rev-parse，存在与 Rust 监督子进程并发回收的风险，日志不足以确定具体系统错误码。改为先等目标仓库的工作台完成信号并检查拉取退出码，随后用独立 Git 核对两端 HEAD 和标签。未给写入增加重试。本地重新执行本项 20 个用例全部通过，完整门禁重跑结果同上。修订仅涉及测试和本记录，GitNexus 全量变更分析返回 2 个文件、2 个符号、0 条已识别流程，未标记 partial 或 truncated。

## 差异和未验证项

- 普通拉取缺上游时提前提示用户明确选择，不执行 Git 的无参拉取。手动选择只列出地址可用的远端，分支选择显示短名和提交缩写。拉取和获取遵守当前根、工作区信任、受限传输和引用校验。禁用自动递归子模块更新，拉取本身不隐式清理远端引用。旧于 Git 2.27 或版本未知时，若请求自动储藏则在写入前提示升级，不执行旧版的手动储藏回退。
- 原生拉取包含对工作树和索引的写入。选择、重放警告、替换确认和拉取前获取可以取消，已经开始的整合、标签替换和检出前更新不提供进程级强制取消。连接中断或工作区关闭后须刷新核对现场。标签凭证超时、引用列表受限或原对象变化时拒绝强制更新。
- 真实传输使用临时本地裸仓。离线由不可达地址模拟，未验证公网服务、真实断网恢复、老版本 Git、跨进程同时写入、完整上游桌面、Linux 和 macOS 桌面、输入法或长时间运行。
