# parity-git-05-amend · 修订上次提交（#647）

2026-12-23，基于 main `8749316d`。Windows x64、Git 2.56.0.windows.3。固定版 Code - OSS 1.145.0 Development 与 Alula Flutter 3.50.3 Windows Release（ABI 124）各跑 12 个场景。[双仓记录](amend-observations.json)包含 24 对快照、编辑器原文、确认与错误、外部提交和内存采样。7 次正常修订均生成与固定版相同的提交对象。无 HEAD、放弃、拒绝、取消和外部 HEAD 移动另见 [parity-git-04-amend](parity-git-04-amend.md)。

## 入口及预期

| 固定版 Git 扩展 | Alula |
| --- | --- |
| [命令面板](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L1356-L1440)、[菜单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2979-L3006)和[修订命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2619-L2657) | [工作台](../../../app/lib/workbench/workbench_page.dart)注册 git.commitAmend、git.commitStagedAmend、git.commitAllAmend。[SCM 下拉菜单](alula-git-amend-menu.png)按状态启用，旧菜单需要仓库和目标 HEAD 仍匹配。另有对应 [NoVerify 命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2747-L2775)，受 git.allowNoVerifyCommit 和 git.confirmNoVerifyCommit 限制。未新增快捷键。 |
| [输入来源](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2576-L2612)和[提交参数](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2118-L2178) | [GitCli](../../../app/lib/git/git_cli.dart)有文字时用 --amend 和 -m。SCM 输入为空且 git.useEditorAsCommitInput 关闭时用 --amend --no-edit，让 Git 复用原消息。启用时打开 Git 准备的 COMMIT_EDITMSG，保留作者、日期和注释。纯空白仍拦截。未使用 --reset-author。 |
| [范围选择](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2380-L2459)和[实际暂存](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L1456-L1479) | 默认修订优先用已有索引。没有暂存且未开启智能提交时允许只改消息。全部修订沿用[逐路径暂存](../../../app/lib/git/git_smart_commit.dart)，受 smartCommitChanges 和 untrackedChanges 限制。仅暂存修订始终限于索引。固定版智能提交开启且无暂存时会重算显式 all=false 的范围，Alula 保留仅暂存边界。此差异依据固定版源码和 Alula 工作台测试，未计入双仓对拍。 |

## 双仓复测

1. 关闭 Git 系统和全局配置，建立 left 与 right 两个 main 仓库。关闭 core.autocrlf 和 commit.gpgsign。身份为 `SCM Fixture <fixture@example.invalid>`，作者和提交时间固定为 `2026-01-02T03:04:05Z`。[按 #645](parity-git-05-hooks.md) 设置右仓 base、暂存 other、草稿 right draft，在左仓安装四个记录钩子。初始左仓无 HEAD。
2. 打开双根工作区，关闭 git.autorefresh、git.verboseCommit。固定版以开启 git.useEditorAsCommitInput 的隔离配置启动以注册 Git 编辑器，首项前关闭。首次以关闭状态启动后再开启，固定版报 EDITOR 未设置，改用前述启动顺序后从头重跑。两端在 discard 前开启，failure 前关闭。固定版用临时扩展和 CDP，Alula 用临时入口驱动工作台命令、提交编辑器、按钮与保存。
3. 按数据文件 cases 顺序执行。每步清空 .git/observed，failure、cancel、skip 设置 pre-commit 拒绝，其余成功。按编号准备文件后刷新、输入第三列文字、执行 git. 加第二列命令。unborn 后提交 tracked.txt 的 base，再提交 original，均以 LF 结尾。后者指定 `Original <original@example.invalid>`、`2025-12-01T00:01:02Z`，消息为 original 😀、空行、body。创建未跟踪的 new.txt，内容 keep 加 LF。
4. reuse、staged、discard、failure、tracked、move 操作前写入编号加空格及 index，暂存后再改为编号加空格及 work，均以 LF 结尾。cancel 前开启 git.allowNoVerifyCommit。tracked 前设 git.smartCommitChanges 为 tracked，另建未跟踪的 more.txt。各步读取 HEAD、父提交、树、作者和提交者、消息、write-tree、磁盘、索引、状态、钩子、设置及锁。跨端仅为比较草稿和编辑器文本统一换行。右仓状态和草稿独立检查。

## 预期和结果

以下修订均替换原提交，唯一父提交仍为 de915b78，作者为 Original，时间戳 1764547262，提交者为 SCM Fixture，时间戳 1767323045。右仓 HEAD、状态、草稿不动，未遗留 index.lock。

| 场景及命令 | 提交变更 | 文件及说明实测 |
| --- | --- | --- |
| [reuse](alula-git-amend-reuse.png) · commitAmend | 0031f965 → b0310195 | 空输入复用原文，提交 reuse index，保留 reuse work 和未跟踪文件。 |
| staged · commitStagedAmend | b0310195 → 2f100322 | 提交 staged index，多段 Emoji 消息与正文一致。 |
| text · commitAmend | 2f100322 → 6d5e4625 | 仅改为 message only，树不变，磁盘改动仍在。 |
| [editor](alula-git-amend-editor.png) · commitAmend | 6d5e4625 → 793e7df4 | 放弃操作后再次打开，两端预填原文和作者注释。首段插入 editor 😀 和空行后保存并接受。提交 discard index，保留 discard work。 |
| skip · commitStagedAmendNoVerify | 793e7df4 → 9f5ca683 | 显式确认跳过验证，只运行 prepare-commit-msg 和 post-commit，提交 failure index，保留 failure work。 |
| [all](alula-git-amend-all.png) · commitAllAmend | 9f5ca683 → bd9b2ca5 | 合并当前磁盘内容及 new.txt，工作区干净。 |
| [tracked](alula-git-amend-tracked.png) · commitAllAmendNoVerify | bd9b2ca5 → 29885815 | 只更新受跟踪文件，保留未跟踪的 more.txt。 |

复用现有提交操作和编辑器生命周期，无新增常驻服务。恢复正常入口后以 [mem-probe](../../../tools/mem-probe) 每秒采集一次 Release 空窗进程树，共 30 秒。Private Bytes 峰值 233.2 MiB，末段 40% 中位数 219.7 MiB。#646 为 219.7 MiB，历史基线 189.9 MiB。启动报告 media_kit 媒体库缺失。

## 未验证项

Linux/macOS 原生桌面、逐像素 golden、IME 和物理键鼠、媒体播放、合并提交多父链、签名组合、工作区内所有外部竞争时序未验证。未执行历史重写后的远端推送。阶段审查留给 #710。
