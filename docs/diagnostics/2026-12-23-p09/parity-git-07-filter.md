# parity-git-07-filter · 按引用筛选提交图并定位当前提交（#651）

2026-12-23，基于 main `74fb982d`。Windows x64，Git 2.56.0.windows.3，Code - OSS 1.145.0 Development，Alula Flutter 3.50.3 Windows Release。两端使用 Dark Modern、比例 1、每页 3 条。12 组 298×400 图面板共 112 个可见行样本，逐行摘要、顺序、节点中心、行高和图线宽度吻合。工具栏、文字、选择器和焦点外观有差异。[原始行、筛选勾选、状态、RGB 差分和内存采样](git-filter/observations.json)。

## 行为映射

| 固定版入口 | Alula 与复测要点 |
| --- | --- |
| [选择引用](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmHistoryViewPane.ts#L1494-L1625) | 源代码管理 → 提交图 → 分支图标，命令 `workbench.scm.action.graph.pickHistoryItemRefs`。默认自动。全部、自动各自独占选择。选具体引用清掉预设，已选项排在分组前。可键入筛选，空格勾选，Enter 确定，Esc 或空选不更改条件。仅此类互斥选项隐藏通用的全选框。[固定版](git-filter/reference-pick-multi.png)和 [Alula](git-filter/alula-pick-multi.png)均选中 base-1。 |
| [历史引用提供器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/historyProvider.ts#L113-L247)、[工作区保存](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmHistoryViewPane.ts#L1394-L1450) | [GitGraphHistory](../../../app/lib/git/git_graph_history.dart)按本地、远端、标签的全名匹配，解析附注标签，去重指向相同提交的起点。自动取 HEAD、可见的上游与 origin/HEAD 符号引用指向的基准分支。全部在刷新时重新枚举。[GitGraphFilters](../../../app/lib/git/git_graph_filters.dart)用工作区内物理根路径保存全名，删除仅剩的引用后移除条件。 |
| [刷新和定位](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmHistoryViewPane.ts#L1928-L1978) | [工作台](../../../app/lib/workbench/workbench_page.dart)注册 `workbench.scm.action.graph.refresh` 与 `workbench.scm.action.graph.revealCurrentHistoryItem`，图标题提供刷新和靶心。自动、全部或包含当前分支时可定位。按需取至当前提交，滚动到可用范围内的中央并选中、聚焦。切仓、刷新、取消均使旧读取失效。[工作台调用](git-filter/alula-target.png)。没有新增全局快捷键。 |
| [图设置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmHistoryViewPane.ts#L1265-L1311) | [GitGraphPane](../../../app/lib/git/git_graph_pane.dart)按活动根读取 `scm.graph.pageSize`（默认 50，1–1000）、`pageOnScroll`（默认开）、`badges`（默认 filter，all 另显示未选引用）。`showIncomingChanges` 与 `showOutgoingChanges` 默认开，跟踪引用和当前引用在筛选内时分别按共同祖先显示标记，标记不占 Git 页大小。 |

## 复测

1. 用[仓库历史夹具](parity-git-07-history.md)重建同时间戳的 main、side、other 和浅克隆。建立轻量标签 base-1、附注标签 side-tag 及指向 side 的 origin/side 与 origin/HEAD。此处 origin/HEAD 为直接引用。隔离 Git 全局配置，关闭自动刷新。固定版临时扩展调用命令，用 CDP 勾选和派发 Enter/Esc，保存 1280×900 窗口内图面板、可见行和 SVG。
2. Alula 隔离 Release 入口先在真实工作台调用聚焦、刷新、选择和定位，再固定生产组件尺寸，经原生执行器读相同仓库，触发快速选择行和键盘事件，保存渲染边界、提交 ID、父线、焦点和选择。选择标签前取消勾选 origin/side，避免误测双选。对照按面板相对位置核查摘要、首个圆心、行高和图线宽度，最大偏差 0 逻辑像素。整图按任意 RGB 通道不同计数，每组 119,200 像素中 4,504–19,377 不同。未掩盖文字、边缘或抗锯齿。
3. 依次执行下表步骤。固定版和 Alula 的可见提交集合与顺序相同。三条一页时预期跳过量从 0 每次加 3，末页不足 3 条时停止。固定版截图验证最终行，不据此推断内部 Git 调用次数。

| 操作 | 固定版 | Alula | 实测 |
| --- | --- | --- | --- |
| 自动 | [图](git-filter/reference-auto.png) | [图](git-filter/alula-auto.png) | 13 条，从终点 😀 到 root |
| side | [图](git-filter/reference-branch.png) | [图](git-filter/alula-branch.png) | 4 条，side 2、side 1、base、root |
| 全部 | [图](git-filter/reference-allBefore.png) | [图](git-filter/alula-allBefore.png) | 14 条，包括未合并的 other |
| origin/side | [图](git-filter/reference-remote.png) | [图](git-filter/alula-remote.png) | 4 条，与 side 同序，徽标改为远端名 |
| base-1 | [图](git-filter/reference-tag.png) | [图](git-filter/alula-tag.png) | 2 条，base、root |
| 再选 other | [图](git-filter/reference-multi.png) | [图](git-filter/alula-multi.png) | 8 条，other 在首行 |
| 删除 other 并刷新 | [图](git-filter/reference-deletedOne.png) | [图](git-filter/alula-deletedOne.png) | 2 条，保留 base-1 |
| 删除 base-1 并刷新 | [图](git-filter/reference-deletedLast.png) | [图](git-filter/alula-deletedLast.png) | 13 条，恢复自动 |
| 全部 | [图](git-filter/reference-all.png) | [图](git-filter/alula-all.png) | 13 条，已删除的引用不再出现 |
| 定位当前提交 | [图](git-filter/reference-revealed.png) | [图](git-filter/alula-revealed.png) | 选中并聚焦终点 😀 |
| 勾选 side 后 Esc | [图](git-filter/reference-cancel.png) | [图](git-filter/alula-cancel.png) | 保持全部和原选择 |
| 切回自动 | [图](git-filter/reference-reset.png) | [图](git-filter/alula-reset.png) | 13 条，Alula 焦点回到图内 |

## Alula 补充验证与边界

- 从 side 切到[未出生分支](git-filter/alula-unborn.png)无行，切回后[恢复 4 条](git-filter/alula-restored.png)，已删除的 base-1 没有恢复。[取消读取](git-filter/alula-cancelLoad.png)清空行，迟到数据无效。关闭自动翻页后[首屏 3 条](git-filter/alula-explicit.png)，第 4 条需加载更多。临时恢复 other 并设为 main 的本地上游。[两个标记开启](git-filter/alula-tracking.png)共 16 行，[关闭](git-filter/alula-noMarkers.png)剩下 14 个真实提交，顺序不变。复测后撤销临时跟踪配置并删除 other。
- [自动化测试](../../../app/test/parity_git_07_filter_test.dart)覆盖真实 Git 分页、附注标签、引用删除后同名重建、保存恢复、切仓和异步失效。手动分页模式下定位三页的 skip 为 0、2、4。选择排除当前分支时禁用靶心。另与历史、绘图、通用快速选择及通知共 76 项通过。Rust 只接受固定投影的引用读取，以及两个完整对象 ID 的共同祖先读取，测试覆盖取消和拒绝额外参数。
- 前后 HEAD 仍为 `362d73da`，索引树 `16b6e380`，工作树均干净。两份跟踪文件及浅克隆样本的 SHA-256 一致。引用集合仅移除夹具预定的 other 和 base-1。筛选本身不改编辑器、文件或 Git 引用。
- 工作区保留至多 64 个根，超限移除最早保存的根，移除目录或切换工作区时清理。手选最多 64 项、合计 24,000 个 UTF-16 单元。引用目录上限 1,024，超出明确报错。图沿用 3,000 行及线位置和元数据预算。图与选择器各自拥有可关闭的读取器。常规 Release 空窗进程树采样 30 秒，稳态 221.8 MiB，仅作架构阶段基线。

## 差异和未验证项

- 分组标题、类别图标、语言、焦点框、字体、选择器滚动高度和工具栏不同。未证明整图像素相同。自动基准分支没有完整复刻上游从 vscode-merge-base 配置与 reflog 推断并回写配置的逻辑。嵌套附注标签与超限大型仓库未验证。
- 传入和传出标记、手动翻页、切仓与加载中取消有 Alula 测试或实测，未逐场景完成固定版同尺寸视觉复测。IME、脏编辑器及撤销栈、强杀、断网、磁盘满、内存压力、长期子进程观测和 Linux/macOS 原生桌面未验证。阶段审查保留给 #710。
