# parity-git-07-compare · 引用、上游和共同祖先（#653）

2026-12-23，基于 main `939215a8`。Windows x64，Git 2.56.0.windows.3，Code - OSS 1.145.0 Development，Alula Flutter 3.50.3 Release，ABI 124。[完整 SHA、方向、文件统计、预览文本、前后状态和采样](git-compare/observations.json)。

## 固定版入口与预期

[三个命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L3190-L3291)和[历史行菜单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2713-L2727)都以选中的历史提交作右端。固定版按[三点比较](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L1241-L1253)计算文件集合与增删行数，打开文件时[使用两个端点的版本](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/uri.ts#L65-L90)。因此在分叉历史中，清单的起点可能与预览的左侧不同。

| 工作台命令 | 左端来源 | Alula 入口 |
| --- | --- | --- |
| git.graph.compareRef | [分支、远程分支或标签](git-compare/reference-pick-direct.png) | [提交图](../../../app/lib/git/git_graph_pane.dart)右键「与引用比较…」，可筛选、Enter 选择、Esc 取消。[工作台](../../../app/lib/workbench/workbench_page.dart)也接受目标 id 和完整 ref。git.showReferenceDetails 控制作者与摘要，git.commitShortHashLength 控制缩写 |
| git.graph.compareWithRemote | 当前分支跟踪的引用 | 右键「与上游比较」，读取本地跟踪引用，无需联网 |
| git.graph.compareWithMergeBase | [历史提供器的基准分支](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/historyProvider.ts#L116-L152)的 tip | 右键「与合并基准分支比较」。先读 branch.&lt;name&gt;.vscode-merge-base，未设置才查 origin/HEAD，排除当前上游。[Rust 执行器](../../../crates/editor-git/src/runner.rs)新增此配置键的单值只读查询 |

[比较动作](../../../app/lib/git/git_ref_compare.dart)可传入已有提交元数据，校验根、选择和完整引用。工作台写入期间禁用菜单入口，无新增全局快捷键。[比较窗口](../../../app/lib/git/git_commit_dialog.dart)默认「提交图」遵循上述固定版规则。「两端」用两端各自的树计算清单和预览。「共同祖先」把清单和预览左端都设为实际祖先。三种模式均显示完整左右 ID，沿用 git.similarityThreshold，默认 50%。

## 夹具和复测

1. 分别建独立临时仓库，禁用自动换行与签名，固定作者和提交者 SCM Fixture、fixture@example.invalid，时间 2026-01-02T03:04:05Z。main 初始提交 base 包含 keep.txt 的 same 和 shared.txt 的 base，各一行 LF。打轻量标签 v1。
2. 从 base 分出 feature，shared.txt 改为 feature，添加 UTF-8 BOM 的「中文 😀.txt」，正文 feature 和 CRLF，提交 feature。main 独立把 shared.txt 改为 main，增加同内容 main.txt，提交 main。从 base 分出 tracking，增加 side.txt，正文 upstream，提交 upstream。另建孤立分支 unrelated，仅有 orphan.txt，正文与提交消息均为 orphan。除上述 CRLF 文件外均为一行 LF。
3. 切回 feature。推送 main 和 tracking 到本地裸库 origin 的 main 和 feature，设置 origin/HEAD 指向 main，feature 跟踪 origin/feature，配置 branch.feature.vscode-merge-base 为 origin/main。把 keep.txt 改为 disk stays dirty，保留未暂存。
4. 固定版临时扩展将 feature 历史项传给三个真实命令，记录 diffBetweenWithStats 的入参、返回值和错误，捕获选择器、编辑区和通知。Alula 临时 Release 入口打开[真实工作台](git-compare/alula-workbench.png)，通过命令服务传入相同目标和引用，切换模式并打开 shared.txt。用生产读取器导出相同夹具上的每个结果，按完整版本、路径、顺序、状态和增删行数核对。交互选择与取消另见[组件及真实 Git 测试](../../../app/test/parity_git_07_compare_test.dart)。

## 实测

右端均为 feature `12741d28`，共同祖先为 base `a848d44d`。下表前四项的默认清单一致，均修改 shared.txt（+1、−1）并新增「中文 😀.txt」（+1）。上游与基准分支的 tip 均不同于共同祖先。

| 场景 | 固定版 | Alula |
| --- | --- | --- |
| 上游 | [origin/feature](git-compare/reference-remote.png) `241f0e95` | [提交图](git-compare/alula-remote.png)，[预览](git-compare/alula-remote-diff.png)为 base → feature。[两端](git-compare/alula-remote-endpoints.png)另有删除 side.txt，[共同祖先](git-compare/alula-remote-ancestor.png)仅两项 |
| 合并基准分支 | [origin/main](git-compare/reference-merge.png) `fede0e81` | [基准分支](git-compare/alula-merge.png)，左侧 main |
| 手选分叉分支 | [main](git-compare/reference-direct.png) `fede0e81` | [提交图](git-compare/alula-direct.png)的[预览](git-compare/alula-direct-diff.png)为 main → feature。[两端](git-compare/alula-direct-endpoints.png)另有删除 main.txt，[预览](git-compare/alula-direct-endpoints-diff.png)仍为 main → feature。[共同祖先](git-compare/alula-direct-ancestor.png)仅两项，[左侧变为 base](git-compare/alula-direct-ancestor-diff.png) |
| 手选标签 | [v1](git-compare/reference-fork.png) `a848d44d` | [标签](git-compare/alula-fork.png)，左侧 base |
| 相同版本、孤立历史 | [空结果通知](git-compare/reference-same.png)和[执行失败](git-compare/reference-orphan.png) | [无更改](git-compare/alula-same.png)和[无共同祖先](git-compare/alula-orphan.png)，均无文件可打开 |
| 删除远程引用、取消跟踪 | 刷新后提供器上游均为空，直接调用无新增比较 | 在隔离夹具分别删除 origin/feature、取消上游，再恢复。显示[引用不存在](git-compare/alula-removed.png)或[没有跟踪分支](git-compare/alula-untracked.png)，未打开工作树文件 |
| 取消或失效 | 选择器 Esc 后没有比较调用 | 组件测试断言取消后未调用 diff、未开详情、焦点回到提交图。刷新后迟到结果失效。真实 Git 测试另核对反向选择非 HEAD、读取途中移动引用、默认基准、配置失效和磁盘与提交内容不同 |

## 状态与资源

- Alula 夹具前后 HEAD `12741d28`，索引树 `4e60d81d`，8 个引用、keep.txt 和 shared.txt 的 SHA-256 保持一致，工作树始终保留 keep.txt 的修改。故障注入修改引用和配置后由夹具恢复。定向 Flutter 测试 24 项通过，editor-git 测试 23 项通过。
- 比较窗口持有一组当前结果。每次读取前后复核来源，切换模式、关闭、刷新或换仓使旧结果失效。引用最多 1,024 个，摘要每批最多 128 个提交，沿用[提交详情](parity-git-07-details.md)的清单和单侧快照上限。常规 Release 空窗 mem-probe 采样 30 秒，1 个进程，峰值 235.2 MiB，稳态 222.1 MiB。比[历史 MVP 空窗](../../baselines/2026-10-26/README.md)高 42.9 MiB，较 #652 样本高 2.8 MiB。构建和采样条件不同，未归因于比较功能。

## 差异与未验证项

固定版在缺少提供器引用时禁用对应命令，Alula 允许请求并解释原因。固定版另有 reflog 等基准推断，当前仅支持明确远程基准及 origin/HEAD。两端和共同祖先的显式模式为 Alula 补充入口。固定版 Multi Diff 和 Alula 逐文件窗口布局不同，#654 单独接入多文件视图，仓库视图菜单留给 GIT-09。固定版 1280×900，Alula 内容区 1266×683，未验收同字体、同 DPI 像素差异。未验证多重最佳祖先、大仓库压力、全套强杀与资源故障、多视图输入法和撤销栈、Linux/macOS 原生交互。阶段审查留给 #710。
