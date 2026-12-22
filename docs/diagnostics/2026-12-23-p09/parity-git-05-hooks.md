# parity-git-05-hooks · 提交检查和跳过验证（#645）

2026-12-23，main `bd967107`。Windows x64、Git 2.56.0.windows.3。固定版 Code - OSS 1.145.0 Development 与 Alula Flutter 3.50.3 Windows Release（ABI 124）各跑 15 个场景。[对照数据](hooks-observations.json)保留 30 对操作前后快照、对话框、命令摘要、右仓草稿复查和内存采样。两端各产生 6 个提交，哈希逐个一致。其余 9 次操作均保留原 HEAD、暂存内容和草稿。

## 入口与执行顺序

| 固定版 Git 扩展 | Alula |
| --- | --- |
| [开关](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L3877-L3886)、[命令面板](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L1410-L1438)、[菜单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2967-L3031)、[提交变体](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2732-L2779) | [命令清单](../../../app/lib/git/git_commit_hooks.dart)列出普通、暂存、全部以及对应的 Signed（文本尾注）六个 No Verify 入口。git.allowNoVerifyCommit 默认关闭，命令面板和 [SCM 下拉菜单](alula-git-hooks-menu.png)按设置显示。调用时复查。未新增快捷键。空提交和 amend 随 #646、#647 各自的入口核对。 |
| [先确认跳过验证再检查诊断](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2506-L2544) | [工作台](../../../app/lib/workbench/workbench_page.dart)在 git.confirmNoVerifyCommit 默认为 true 时询问。确定只对本次有效，选择“不再询问”写入用户设置 false，取消或关闭立即终止。普通命令不会继承上次选择。[智能提交](../../../app/lib/git/git_smart_commit.dart)先取得暂存授权，在实际 add 前检查。复核输入、仓库、分支与索引。 |
| [资源设置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L4125-L4147)、[来源及级别](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L696-L778) | git.diagnosticsCommitHook.enabled 默认关闭，开启时先看暂存路径，没有暂存再按提交策略选取。读取已打开资源诊断并按页读取服务提供的未打开文件，独立于问题面板筛选。sources 默认匹配所有来源的 error，具体来源 none 优先排除，其余按来源或星号阈值匹配。无来源的标记不参与。可取消、查看问题或仍然提交。 |
| [Git 参数](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2171-L2176) | [GitCli](../../../app/lib/git/git_cli.dart)仅为显式变体传 --no-verify，覆盖草稿和编辑器参数。[Rust 写入检查](../../../crates/editor-git/src/write_guard.rs)限定参数顺序并拒绝重复选项。跳过验证的操作不从锁错误提示自动重放。普通提交仍执行 Git 配置的钩子。 |

## 双仓复测

1. 禁用 Git 系统和全局配置。两端各建 left、right 两个 main 仓库，固定作者与提交者为 `SCM Fixture <fixture@example.invalid>`，时间均为 `2026-01-02T03:04:05Z`。core.autocrlf 与 commit.gpgsign 关闭。提交 .gitignore（ignored.txt）和 tracked.txt（seed），均为 LF 结尾，消息 base，得到 011678b6。写入 ignored.txt（keep）。分别暂存 tracked.txt 内容 one 和 other。打开双根工作区，关闭 git.autorefresh，右仓保留 right draft。
2. 左仓 .git/hooks 安装四个可执行 sh 脚本，各向 .git/observed 追加自身名称。pre-commit 在 .git/mode 为 pre 时向 stderr 写 pre-commit-fixture-canary 后退出 1，commit-msg 在 msg 时同理。其他情况以及 prepare-commit-msg、post-commit 均成功。每轮清空记录，按数据文件 cases 顺序读取编号、命令后缀、模式和是否注入诊断。将编号加 LF 写入 tracked.txt 并暂存，刷新后输入编号、空格、😀、空行和“正文”。执行加上 git. 前缀的命令。
3. 固定版用临时扩展提供来源 fixture 的 error，CDP 操作对话框。Alula 用临时 Release 入口驱动工作台命令，在临时构建副本中向同一路径插入等价诊断，未提交注入逻辑。diagCancel 起开启诊断设置，仅指定场景提供标记。[工作台测试](../../../app/test/parity_git_05_hooks_test.dart)另用实际暂存的 .vscode/settings.json 中非法 editor.fontSize 触发诊断，验证六个命令的开关、真实钩子、设置写回及草稿。测试固定普通编辑器打开设置文件。
4. 对比 HEAD、树、提交正文与身份、暂存内容、工作区状态、草稿、配置、锁和钩子记录。Alula 的 Report 是最近一次 Git 提交报告，取消时可保留旧值。以本轮 observed 和前后快照判定是否执行。切回右仓复查草稿。

## 预期与实测

下表的四个钩子依次为 pre-commit、prepare-commit-msg、commit-msg、post-commit。两端实测顺序相同。

| 场景及命令后缀 | 预期 | 实测 |
| --- | --- | --- |
| denied · commitNoVerify | 默认禁止 | 无钩子。固定版直接调用提示需开启 git.allowNoVerifyCommit，Alula 禁用命令。 |
| [pre](alula-git-hooks-pre.png) · commit、[msg](alula-git-hooks-msg.png) · commitStaged | 遇到失败钩子中止 | 分别执行第 1 个、前 3 个，退出 1。 |
| good · commit | 成功后清空草稿 | 执行全部，cc141ace。 |
| [cancel](alula-git-hooks-cancel-no-verify.png) · commitNoVerify | 开启允许后取消 | 只出现跳过验证确认，无钩子。 |
| diagCancel、[view](alula-git-hooks-view-diagnostics.png) · commit | 取消或查看问题均停止 | 无钩子。查看问题打开面板。 |
| anyway · commit | 仍然提交还需执行 Git 钩子 | 第 1 个拒绝。固定版仅捕获首个诊断对话框，拒绝由钩子记录与 HEAD 佐证。 |
| confirmCancel · commitStagedNoVerify | 确认跳过验证后仍可取消诊断 | 先确认再取消，无钩子。 |
| confirm · commitSignedNoVerify | 两次确认后跳过第 1、3 个 | [首次确认](alula-git-hooks-confirm-no-verify.png)后[仍然提交](alula-git-hooks-confirm-diagnostics.png)，执行第 2、4 个，33c2af4b。 |
| [never](alula-git-hooks-never-no-verify.png) · commitAllNoVerify、quiet · commitStagedSignedNoVerify | 不再询问后下次免确认 | 设置变为 false，第二次无弹框，均执行第 2、4 个，d9a92c42、09ccb34b。 |
| [ordinary](alula-git-hooks-ordinary.png) · commit | 普通提交继续验证 | 第 1 个拒绝，未改写 HEAD。 |
| all · commitAllSignedNoVerify、[restore](alula-git-hooks-restore.png) · commit | 跳过后恢复普通提交 | 分别执行第 2、4 个和全部，eea2bbb1、14e4c4f9。 |

固定版草稿读回 CRLF，Alula 读回 LF，逐端比较取消前后原文，跨端仅归一化草稿换行。所有提交对象一致。右仓状态及草稿未变，无 index.lock 遗留。固定版可展示原始 stderr 和查看输出操作。Alula 的退出码 1 无法单独确定钩子名称，[输出](../../../app/lib/git/git_output.dart)提示检查钩子和仓库状态，隐藏原始内容。截图可能保留前一轮通知，以本轮 errors 和钩子记录为准。

诊断路径集合只在提交检查期间保留，沿用现有分页，不增加常驻轮询。恢复正式入口和工作台代码，重新构建 Release。用 [mem-probe](../../../tools/mem-probe) 每秒采样空窗进程树，共 30 秒。Private Bytes 峰值 234.6 MiB，末段 40% 中位数 220.4 MiB。#644 为 221.0 MiB，历史基线 189.9 MiB。启动报告 media_kit 媒体库缺失。

## 未验证项

未验证 Linux/macOS 原生桌面、逐像素 golden、物理键鼠及 IME、媒体播放、所有外部竞争时序、跨多页实时 LSP 变动和自定义 hooksPath。临时诊断不用于判定问题面板渲染一致。双仓录制均有暂存内容，未逐项录制无暂存智能提交、独立提交编辑器或密钥签名与各钩子的组合。阶段审查留给 #710。
