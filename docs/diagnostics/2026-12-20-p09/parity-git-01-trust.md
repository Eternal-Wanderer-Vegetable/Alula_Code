# parity-git-01-trust · 父仓库与所有权授权（#615）

2026-12-20，起点 main `9061d949`。Windows x64，Git 2.56.0.windows.3。对照 Code - OSS 1.145.0 开发快照 [4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)。本票沿用 [#614 的仓库扫描](parity-git-01-discover.md)，仅处理父目录和所有权两个决策。仓库选择、关闭和重新打开由 #616 跟踪。

## 入口和预期

| P00 原子映射 | 固定版路径 | Alula 入口 |
| --- | --- | --- |
| [git.openRepositoryInParentFolders](../2026-10-27-p00/atomic-contributions.json#L1525711) | [资源设置与父仓库判断](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/model.ts#L631-L660)。默认 prompt，另有 always、never。 | SCM 询问是否打开，或仅列出父仓库。设置被限制时读取用户配置。始终打开和从不提示修改用户设置。 |
| [git.openRepositoriesInParentFolders](../2026-10-27-p00/atomic-contributions.json#L1389267) · [命令面板](../2026-10-27-p00/atomic-contributions.json#L1428664) | [选择父仓库](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L4986-L5017)，[按路径记忆](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/model.ts#L131-L140)。 | “打开父文件夹中的仓库”。git.parentRepositoryCount 大于 0 时可用。单独打开的路径记入当前用户配置目录，其他工作区可复用，子仓库不继承。 |
| [git.manageUnsafeRepositories](../2026-10-27-p00/atomic-contributions.json#L1389032) · [命令面板](../2026-10-27-p00/atomic-contributions.json#L1428430) | [选择并标记安全](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L5019-L5062)。 | “管理不安全的仓库”。git.unsafeRepositoryCount 大于 0 时可用。确认框列出单个绝对路径和 Git 全局配置的影响。取消保留候选。 |

两个命令均无默认快捷键，需要可用的 Git。Git 禁用或工具不可用时不发布候选。[Git 配置文档](https://git-scm.com/docs/git-config#Documentation/git-config.txt-safedirectory)说明 safe.directory 的例外范围。仅当用户明确同意时，才用报告该拒绝的 Git 执行 `config --global --add safe.directory`。打开父仓库、允许 Git 读取配置、授予工作区信任是三个独立决定。父仓库也是所有权异常仓库时，先处理父仓库，再处理所有权。

## 夹具与复测

[Windows 观测数据](trust-observations.json)包含固定版 Git API 返回值、初始扫描日志、Alula 工作台候选数和根、命令序列、配置读回、文件与构建哈希、内存样本。路径以临时目录代替。截图只在本地保留，同目录文件名为 alula-git-trust-{candidates,parent,unsafe,reopened}.png。

1. 在临时目录创建空仓库 `parent 👨‍💻`、alpha、beta，分支 main。各自写入 sub/sample.txt，内容为 UTF-8 BOM、e 和组合重音、ZWJ emoji、CRLF。打开父仓库的 sub 目录。另在 parent 下建独立仓库 nested，打开 nested/opened 测试记忆边界。
2. 使用 rustc 将[隔离夹具](../../../tools/vscode-parity/fixtures/git-01/trust.rs)编译到独立用户目录，git.path 指向该程序。只给 alpha 和 beta 创建 .git/test-owner。夹具把 HOME、USERPROFILE、GIT_CONFIG_GLOBAL 定向到临时目录，禁用系统配置，仅在带标记目录的 Git 子进程启用 GIT_TEST_ASSUME_DIFFERENT_OWNER。它调用真实 Git。另在独立临时配置下直接运行 rev-parse --show-toplevel，两仓库起初均返回 128，添加 alpha 后分别返回 0、128。未修改日常 Git 配置。
3. 固定版单独指定用户数据、扩展目录和开发扩展，关闭自动抓取。等 vscode.git 的 getAPI(1) 初始化后记录 repositories，分别在命令面板选择或取消。父目录和双异常根分组测量。扩展测试模式重启未持久化 globalState，故另用普通开发窗口、同一配置和真实 state.vscdb 测量跨进程记忆。后者四次按顺序为选择前、重启、打开内层子目录、never 下重开外层。
4. Alula Windows Release 取证入口挂载 WorkbenchPage，打开含父仓库 sub、alpha、beta 的清单，调用 workbench.view.scm 和表中两个命令，触发对应按钮并读取上下文计数、仓库提示和配置，再关闭并重开。另用三个新目录分别检查三种用户配置。清单、设置与三个样本的 SHA-256 保持不变。三个无提交仓库均未创建索引。
5. 本地运行 `cargo test -p editor-git` 和 `bash scripts/build_core.sh`。在 app 执行 `flutter test --no-pub test/parity_git_01_trust_test.dart test/parity_git_01_discover_test.dart`。[真实仓库和控件测试](../../../app/test/parity_git_01_trust_test.dart)覆盖多根、文件夹覆盖、受限配置、UTF-16 相关样本字节、命令可见性、取消、从不、单项允许与隔离配置。原发现测试显式指定 always，与 #614 固定版夹具一致。

## 实测和差异

| 情形 | 结果 |
| --- | --- |
| 新配置打开子目录 | 两端在 prompt、never 下均未自动打开父仓库，always 下自动打开。Alula 的 prompt 提供问句，never 仍有手动入口。从不提示写回用户级 never，无单仓库授权记录。 |
| 取消、选择及记忆 | 固定版取消后重启仍未打开。明确选择后，重启和切到 never 后均自动打开原路径。内层独立仓库仍为 1 个候选、0 个已打开。Alula 重启保留选中根，真实 Git 测试核对了 never 下精确匹配及内层不继承。 |
| never 下手动选择 | 固定版扩展测试模式和 Alula 均能打开。固定版另一次普通窗口的自动确认后仍为 0 个打开，未观察到目标根探测，该次未能验证选中，原始数据单列为 inconclusiveNeverPick。 |
| 两个所有权错误 | 两端取消均未生成 Git 例外。Alula 初始和取消后均为 1 个父仓库候选、2 个所有权异常候选、0 个已打开。仅有版本和根查询。打开父仓库后两项所有权异常均保留。双方确认 alpha 后配置仅有 alpha。Alula 重启后父仓库与 alpha 打开，beta 仍被拦截，未生成工作区信任文件。 |

固定版提供多项时的全部选择。Alula 每次只确认一条路径，复用[工作区信任确认框](../../../app/lib/workbench/workspace_trust_editor.dart)，默认焦点为取消。Alula 通过 SCM 和命令面板提供入口，尚未复刻固定版在初始扫描后另发的通知、QuickPick 样式及已打开仓库的外部工作树例外。

## 实现边界和资源

- [扫描器](../../../crates/editor-git/src/scan.rs)在后台返回规范化根，缺失目录保留空位，避免把其他资源设置套用到错误路径。ABI 122，Rust 与 Dart 握手同步。[发现逻辑](../../../app/lib/git/git_repositories.dart)先比较所有有效根。候选共享 #614 的每次扫描 64 个仓库上限，未授权者不进入可提交的根列表。切根、刷新和配置变更使旧确认失效。
- 仅在需要比较父仓库时读取独立的 git-parent-repositories/workspace-trust.json。沿用文件锁、原子替换、4,096 条和 1 MiB 上限，读取失败不授予权限。无常驻轮询。[受监督执行器](../../../crates/editor-git/src/runner.rs)固定根探测的诊断语言，识别退出码 128 与所有权错误前缀。写配置时重新核对物理路径、仓库标记及参数，拒绝通配符、控制字符和其他配置键。不会执行错误信息中的建议命令。配置写入不提供重放或中断操作。
- 普通产品入口 Windows Release 的 mem-probe watch 按秒采集 30 秒进程树 Private Bytes，启动峰值 232.5 MiB，尾部 40% 中位数 218.5 MiB。比 #614 低 3.0 MiB，比[历史空窗](../../baselines/2026-10-26/alula-w2-empty.md)高 28.6 MiB。单次空窗样本无法归因到本功能，200 MiB 目标保留到性能阶段。

## 本地验证

首轮全量测试在 [CFG-07](../../../app/test/parity_cfg_07_window_title_templates_test.dart) 发现旧夹具默认使用父仓库。现在先断言未授权时标题只含文件和工作区路径，再显式设置 always，验证原有仓库名、分支、修改状态及焦点。单项和整组复测通过。

最终 cargo fmt、核心构建、Clippy、flutter analyze、bash init.sh 通过。Rust 工作区 294 通过、31 忽略。Flutter 核对全部 531 个文件，Git 串行组 62 项，语言服务组并发 3 通过 64 项，其余五组并发 6 分别通过 630、847、593、552、638 项。共 3,386 通过、13 跳过。GitNexus 预分析覆盖高风险的 GitCli、GitError 和刷新入口，保留通用命令上下文和工作区信任存储实现。提交前全范围分析覆盖 20 个文件，风险中等，报告一条 Scan → Key 流程。

PR #715 的[首个提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/50590515369)中，LNG-18 的诊断计数断言在原提交重跑通过。SRC-08 则连续两次在等待 4 个匹配时失败，本地单项和全量没有复现。搜索路径与 SCM 就绪状态异步发布，旧测试只等待路径。补充等待仓库通过校验，检查按钮选中与 Enter 前的输入焦点，并在失败时输出实际状态。保留等待上限和所有结果断言。调整后本地再次完整通过，计数同上。

## 未验证项

Linux/macOS 实机、真实多用户 ACL 与网络共享、逐像素同环境对照、键鼠与 IME 全矩阵、并发外部改写配置、磁盘满和强杀恢复未验证。所有权测试使用真实 Git 的测试开关，未变更实际目录所有者。本票未修改文本、选区或撤销协议。托管检查按 PR 实际提交另行核对。
