# parity-git-05-smart · 区分全部提交与智能提交的文件范围（#641）

2026-12-22，基于 main `ec6d3f09`。Windows x64，Git 2.56.0.windows.3。固定版使用 Code - OSS 1.145.0 Development、临时扩展和 CDP。Alula 使用 Windows Release（Flutter 3.50.3、ABI 123），临时入口挂载 WorkbenchPage，调用命令、输入框和弹窗。两端各用独立配置与两个真实仓库。[快照和复测数据](smart-observations.json)含步骤、设置、草稿、HEAD、树、跟踪文件、状态、另一仓库的读数、提示及普通入口内存采样。

## 命令与设置

| 固定版 | Alula |
| --- | --- |
| [git.commit、git.commitStaged、git.commitAll](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2614-L2647) | [工作台](../../../app/lib/workbench/workbench_page.dart)接入命令面板与[提交下拉菜单](../../../app/lib/git/git_actions.dart)。普通提交沿用主按钮和 scm.acceptInput。有暂存时普通提交优先使用索引。明确提交暂存内容始终限制在索引。提交全部跳过智能提交确认并受范围设置限制。 |
| [提交前保存和智能提交提示](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2374-L2459) | 默认 git.enableSmartCommit 关闭、git.suggestSmartCommit 开启。没有暂存内容且有工作区候选时，普通提交询问一次。取消保留输入，“是”仅本次，“始终”写用户级 enableSmartCommit=true 并继续，“从不”写用户级 suggestSmartCommit=false 并停止。设置按活动仓库读取，写入使用现有 JSONC 编辑服务。无暂存时 always 保存提示涵盖当前仓库的已命名脏文件，staged 不提示。 |
| [空候选](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2477-L2507)、[范围限制](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2532-L2538)、[执行](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L1462-L1482) | [候选与校验](../../../app/lib/git/git_smart_commit.dart)复用 GIT-03 的目标选择。只有 git.smartCommitChanges=all 且 git.untrackedChanges=mixed 时纳入未跟踪文件。tracked、separate、hidden 均排除未跟踪文件。忽略文件不进入候选，冲突阻止提交。实际写入使用一次字面路径 add，再按索引提交。 |

## 双仓复测

1. 分别建立 left 和 right 两个 main 仓库，均禁用自动 CRLF 转换和提交签名，配置 `SCM Fixture <fixture@example.invalid>`，固定作者和提交者时间为 `2026-01-02T03:04:05Z`。以 UTF-8 LF 写入内容为 seed 的 tracked.txt 和内容为 ignored.txt 的 .gitignore，消息 base。两仓各放入内容为 keep 的 ignored.txt，右仓 tracked.txt 改为 other，均以 LF 结尾。
2. 在一个双根工作区关闭自动刷新，选择左仓，按 JSON 的 fixtureSteps 顺序执行。每行依次为步骤名、命令（空串为普通提交）、文件列表、可选的用户设置修改。文件写入规则为追加步骤名与 LF，前缀 ? 表示新增，+ 表示行末再加空格及 staged 并立即暂存。刷新后以步骤名作提交消息。每步前后记录 Git 状态、文件树、草稿和设置。文件列表及状态使用 NUL 分隔，Git 输出剥去一个末尾 LF。
3. 比较固定版 30 个快照与 Alula 32 个快照。除 changed 首次确认外，同名步骤的共同字段相同。changed 的固定版结果对应 Alula 的 reconfirm。两个环境共四个仓库均通过 `git fsck --strict --no-dangling`。右仓始终只有初始提交 `011678b6`，tracked.txt 保持未暂存修改，左右仓 ignored.txt 均未入树。

| 操作与预期 | 两端结果（HEAD / 树） | 观察 |
| --- | --- | --- |
| cancel、yes，只有未跟踪的中文空格路径 | `011678b6 / 288698d5` → `111b2371 / 25f6006a` | 取消保留草稿。[选择是](alula-git-smart-yes.png)后仅本次纳入该文件，未写设置。 |
| never、silent，只有 tracked.txt 工作区修改 | `111b2371 / 25f6006a` | 从不关闭建议，再次调用没有弹窗、没有提交。 |
| 重新开启建议，always、auto | `2310e676 / 91d2be6f` → `c51bd3fb / efd8343f` | 始终开启智能提交，下次自动提交。两种记忆选择均未写入工作区。 |
| staged，部分暂存及新文件并存 | `e262ff42 / a07897b9` | [只提交索引](alula-git-smart-staged.png)，后加的一行和 more.txt 保留。 |
| tracked、onlyNew，明确提交全部且仅跟踪 | `87b5b96a / 3d50995b` | [只收 tracked.txt](alula-git-smart-tracked.png)，余下 more.txt 时再次调用不产生提交。 |
| separate、hidden，分别调用提交全部和已启用的智能提交 | `d2663255 / 31cd74d5` → `9bef8358 / 2faafd38` | 两次仅收已跟踪更改。 |
| all，恢复 mixed，关闭两项智能提交开关，明确提交全部 | `39bd5bfa / 857ecc60` | 同一文件的暂存及工作区修改和 more.txt 均入树，未出现智能提交弹窗。 |
| changed，重新开启建议，显示确认后新增内容为 late 的 late.txt | 固定版直接到 `35b388de / 3d823d02` | Alula [首次停止](alula-git-smart-changed.png)，HEAD 仍为 39bd5bfa，保留草稿和两项工作区更改。[重新确认两条路径](alula-git-smart-reconfirm.png)后生成相同提交，左仓共 10 次提交。 |
| stagedOnly、ignored，仅余忽略文件 | `35b388de / 3d823d02` | 无额外提交。固定版的创建空提交通知已关闭，空提交能力留给 #646。 |

## 差异与未验证项

- 固定版按执行时的仓库范围运行 add。Alula 在确认后核对仓库、分支、HEAD、索引、候选、文件元数据和设置，并在暂存后复查。范围变化时须重新发起提交，避免未经确认的新文件入树。[测试](../../../app/test/parity_git_05_smart_test.dart)另覆盖同一路径内容变化、嵌套仓库边界、删除、重命名和六种范围组合。[按钮回归](../../../app/test/parity_git_02_actions_test.dart)覆盖切仓后旧菜单和执行中禁用。
- 弹窗最多列 10 个路径并显示总数。候选和文件元数据仅在操作期间保留。元数据比较无法识别刻意恢复时间、长度及模式的全部替换。最终检查后仍可能发生外部写入。提交失败不会自动撤销已完成的暂存。超长路径列表受进程参数长度上限约束。
- 普通入口空窗每秒采样一次，共 30 秒。进程树 Private Bytes 峰值 235.6 MiB，末段 40% 中位数 220.3 MiB。#640 为 220.5 MiB，历史基线为 189.9 MiB。启动报告 media_kit 媒体库缺失。
- 未验证 Linux/macOS 原生桌面、物理键鼠与输入法、逐像素 golden、所有外部竞争时序、超大仓库、全部配置覆盖组合和媒体播放。阶段审查留给 #710。
