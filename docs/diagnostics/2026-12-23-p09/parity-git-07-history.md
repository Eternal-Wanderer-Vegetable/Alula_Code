# parity-git-07-history · 仓库提交历史分页（#649）

2026-12-23，基于 main `c7bd511f`。Windows x64、Git 2.56.0.windows.3、固定版 Code - OSS 1.145.0 Development 和 Alula Flutter 3.50.3 Windows Release，ABI 124。[双端记录](history-observations.json)保留 5 组查询、20 页、54 条提交记录和 53 条父边。逐组比较分页位置、完整 ID、顺序、父 ID 数组、引用数组、摘要、作者和毫秒时间戳，全部相同。组内无重项、漏项或先于子提交出现的父提交。

## 入口与范围

| 固定版 | Alula |
| --- | --- |
| [SCM Graph 请求页](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmHistoryViewPane.ts#L1268-L1275)按引用、已加载数和 scm.graph.pageSize 取历史 | [GitGraphHistory.open / next / close](../../../app/lib/git/git_graph_history.dart)按仓库和有序起点建立读取，页大小默认 50，限制 1–1000。页含仓库根、当前分支、起点 ID、skip、行和 hasMore。第 0 页替换旧序列。#650 接入视图及其配置读取，本票不增加菜单、命令或快捷键。 |
| [provideHistoryItems](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/historyProvider.ts#L250-L330) 和 [git log](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L1487-L1550) | 去重输入，按解析出的完整提交 ID 用 --topo-order 查询，取一条额外记录判断是否还有下页。保留 Git 给出的父顺序。按 NUL 字段解码，从正文提取首行。文件时间线继续使用 [fileLog](../../../app/lib/git/git_cli.dart) 的单路径 --follow，不与仓库分页共用游标。 |
| [引用处理](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/historyProvider.ts#L490-L539) | 保留本地、远端跟踪分支和标签的完整名称，忽略孤立 HEAD 标记和 refs/remotes/origin/HEAD。按命名空间和字符串排序。固定版同类名称使用 localeCompare，混合大小写、重音等排序可能不同。 |

## 复测

1. 各自在空目录建 left，初始分支 main。隔离系统和全局配置，关闭 core.autocrlf、commit.gpgsign 和 git.autorefresh。作者和提交者设为 `SCM Fixture <fixture@example.invalid>`，两个日期均为 `2026-01-02T03:04:05Z`。以下普通提交均向对应文件追加摘要和 LF，以摘要、空行、`body ` 加摘要为说明。
2. tracked.txt 提交 root、base，打轻量标签 base-1。在 side 分支向 side.txt 提交 side 1、side 2，打附注标签 side-tag，说明 tag。切回 main，向 tracked.txt 提交 main 1、main 2，执行 `git merge --no-ff -m "merge side" side`。从合并点创建 other，在 other.txt 提交 other，切回 main。用 update-ref 令 refs/remotes/origin/side 和 refs/remotes/origin/HEAD 都指向 side。再向 tracked.txt 提交 line 0 至 line 4 和 终点 😀。用 `git clone --no-local --depth=3 left right` 创建浅克隆。
3. 固定版打开双根工作区，临时扩展激活 vscode.git 并刷新，调用真实仓库 historyProvider.provideHistoryItems，传入解析后的 historyItemRefs、limit、skip 和取消令牌。设置 scm.graph.pageSize 为 3，另显式传入 4 和 2 测试分页。Alula 临时 Release 入口用实际 GitCli 和 Rust 执行器驱动提供器。每页连续请求 32 次并检查返回同一个 Future。两端分别记录全部页，保留重复查询中相同提交的不同引用状态。
4. 前三组读完后，仅在夹具内用旧 ID 作条件将 main 指向 HEAD~2，刷新固定版。Alula 在 HEAD 首次取页后移动引用，直接请求下一页。随后两端分别从旧 ID 和新 HEAD 取完整序列。比较时保留每页 skip 及行序，检查每条可见父边均指向后续记录。

| 查询 | 预期与实测 |
| --- | --- |
| main | 3、3、3、3、1。首条 362d73d，末条 ab90089 为根。合并点 148d6fb 的父顺序为 5cdfa98、5178051。后者的引用依次为 side、origin/side 和 side-tag。 |
| multi | main 与 other 同查，4、4、4、2。未合入的 3d603d6 位于合并点之前，共同祖先只出现一次。 |
| shallow | 2、1。第三条 7039b05 的可见父数组为空。right 的 tracked.txt 前后 SHA-256 相同。 |
| pinned | 从旧 ID 仍可读 13 条，原首条不再标为 main。 |
| reloaded | 3、3、3、2。改写后从 7039b05 开始，共 11 条。Alula 的动态 HEAD 请求检测到变化，返回 skip 0 和新首条。 |

[自动化测试](../../../app/test/parity_git_07_history_test.dart)另在真实 Git 下覆盖空库首次提交、文件历史、整页结束、非 HEAD 起点改写和删除、游离 HEAD。注入执行器覆盖 64 位十六进制 ID、读中改写与连续改写、旧请求晚到、关闭后错误、非法引用和损坏输出重试。初次测试将 NUL 写成了普通字符，改用显式十六进制转义后复测通过。

## 资源和差异

- 图的所有者每次只持有一个会话、一个未完成请求及最近一页，至多 1000 行。最多 64 个输入引用，参数预算 24,000 个 UTF-16 单位。沿用 [执行器](../../../crates/editor-git/src/runner.rs)的单命令 4 MiB 标准输出上限，单次读取命令超时 15 秒。超限或数据破损报错，游标不前进。固定版提供器捕获异常后返回空数组。
- 每页前后核对当前分支及所选起点，读取中发生变化时最多重试一次。切仓与关闭立即清除缓存并取消独立执行器。固定版预先取消返回 0 条，Alula 切仓旧请求、关闭时的请求和关闭后缓存均为 0 条。Windows 这次 20 页每页耗时 165–204 ms，未测大库深页的遍历成本。
- 恢复常规 Release 入口，用 [mem-probe](../../../tools/mem-probe) 每秒采集空窗进程树，持续 30 秒。Private Bytes 峰值 228.3 MiB，尾段 40% 中位数 214.3 MiB，上次 #648 为 221.3 MiB，历史基线为 189.9 MiB。结束时只有应用进程。启动报告 media_kit 媒体库缺失。空窗数据不能代表历史加载峰值。

## 未验证项

本次对照限于仓库历史提供器。未验证图形滚动、像素 golden、主题、物理键鼠和 IME、头像、悬停统计、消息链接与 Emoji 短码转换。未选中的标签单独移动或浅克隆加深时，既有页需要重新打开刷新。未实测真实 SHA-256 仓库、全部并发时序、大库资源压力、强杀、磁盘满、远端网络、Linux/macOS 原生桌面及媒体播放。阶段审查留给 #710。
