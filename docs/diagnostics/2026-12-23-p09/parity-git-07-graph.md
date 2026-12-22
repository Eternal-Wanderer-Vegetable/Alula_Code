# parity-git-07-graph · SCM 提交图（#650）

2026-12-23，基于 main `78901380`。Windows x64，Git 2.56.0.windows.3，Code - OSS 1.145.0 Development，Alula Flutter 3.50.3 Windows Release，ABI 124。[工作台实测](git-graph/alula-workbench.png)和[逐行记录](git-graph/observations.json)覆盖分叉合并、游离 HEAD、引用、键盘、滚动及加载状态。11 组等尺寸对照共 106 个可见行样本。节点中心、行高及图线区域宽度的最大偏差为 0 逻辑像素。文字、工具栏及悬停仍有差异。

## 入口和行为

| 固定版 | Alula |
| --- | --- |
| [SCM 中的 Graph](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scm.contribution.ts#L130-L145)、[刷新](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmHistoryViewPane.ts#L233-L251) | [工作台](../../../app/lib/workbench/workbench_page.dart)在活动 Git 仓库的更改列表下挂载[提交图](../../../app/lib/git/git_graph_pane.dart)。支持 workbench.scm.history.focus、workbench.scm.action.graph.refresh、标题折叠和刷新按钮。可用高度不足 470 时默认折叠。没有新增全局快捷键。 |
| [拓扑和颜色](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmHistory.ts#L297-L390)、[节点绘制](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmHistory.ts#L124-L275) | [图线布局和绘制](../../../app/lib/git/git_graph_layout.dart)按父 ID 构造下一行的分支线，保留指向共同祖先的两条线，遇到祖先才汇合。使用 scmGraph.* 主题颜色、22 高行、11 间距。HEAD 空心，合并为双圈，普通节点实心。 |
| [徽标](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmHistoryViewPane.ts#L510-L585)、[配置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scm.contribution.ts#L385-L406) | 读取当前资源的 scm.graph.pageSize、scm.graph.pageOnScroll 和 scm.graph.badges。默认每页 50、自动翻页、显示当前分支。all 时按本地、远端、标签分组显示其余引用，同类显示计数。[历史提供器](../../../app/lib/git/git_graph_history.dart)按悬停请求正文和 shortstat。 |
| [列表焦点和悬停](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmHistoryViewPane.ts#L439-L509) | 上下、Home、End、PageUp、PageDown 移动焦点，点击、空格或 Enter 选择。按完整提交 ID 记录焦点和选择。悬停不改变选择。切仓、HEAD 或分支变更时重新取页，主题切换保留已加载行和选择。 |

## 复测和证据

1. 按 [#649](parity-git-07-history.md) 创建相同的隔离仓库。只打开 left，关闭自动刷新和后台抓取。main 可达 13 条，合并点 148d6fb，第二父 5178051 同时有 side、origin/side、side-tag。另取无提交的 main 独立复测首次提交。
2. 固定版打开源代码管理并调用 workbench.scm.history.focus，设置页大小 3。通过临时扩展变更设置，用 CDP 记录可见行、SVG 节点、焦点、徽标和截图。视口为 1280×900，窄窗为 880×500 并连续三次减小视图宽度。Alula 临时入口先在真实工作台打开、聚焦和刷新，再以同一个生产组件、GitCli 和原生执行器在固定尺寸下复测。按键由 Flutter 的硬件按键与焦点消息通道派发。使用渲染边界导出逻辑像素截图，比较 298×400、167×200、218×200 三种图面板。两端截图比例均为 1。
3. 将固定版的可见行位置减去面板原点，比较摘要与位置、SVG 首个圆心、行高、SVG 宽度和 Alula 绘制记录。逐行检查上一行输出等于下一行输入，含分页交界。整图按同位置 RGB 任一通道不同计一像素，不排除文字、焦点、边缘抗锯齿或工具栏。逐组统计和图线区域单独计数均在 JSON 中。

| 操作 | 固定版 | Alula | 实测 |
| --- | --- | --- | --- |
| Dark Modern，默认徽标 | [参考](git-graph/reference-dark.png) | [实测](git-graph/alula-dark.png) | 主线蓝、侧线黄。合并点分出两线，base 汇合，根为终点。整图 14,008 / 119,200 像素不同。 |
| 徽标改为 all | [参考](git-graph/reference-all.png) | [实测](git-graph/alula-all.png) | side 2 出现分支、云、标签，base 出现标签。 |
| Home 后下移七次 | [参考](git-graph/reference-keys.png) | [实测](git-graph/alula-keys.png) | 焦点均为 side 2。Alula 的提交图未显示固定版行内操作。 |
| 悬停 side 2 | [参考](git-graph/reference-hover.png) | [实测](git-graph/alula-hover.png) | 作者、本地时间、正文、单文件新增一行和三项引用一致。Alula 用完整 ID、绝对时间和文本提示，固定版含短 ID、相对时间、徽标和操作。 |
| 切换 Light Modern | [参考](git-graph/reference-light.png) | [实测](git-graph/alula-light.png) | 主线变为深蓝，焦点保留。整图 16,178 / 119,200 像素不同。 |
| Default High Contrast | [参考](git-graph/reference-hc.png) | [实测](git-graph/alula-hc.png) | 黑底和橙色焦点轮廓，焦点仍为 side 2。整图 14,848 / 119,200 像素不同。 |
| 在相同 ID 游离 HEAD | [参考](git-graph/reference-detached.png) | [实测](git-graph/alula-detached.png) | 保留 HEAD 圆环，main 变为普通分支图标，主线黄、侧线粉。 |
| 窄窗下移四次，滚到底，再返回 | [前](git-graph/reference-before.png) · [底](git-graph/reference-end.png) · [返回](git-graph/reference-back.png) | [前](git-graph/alula-before.png) · [底](git-graph/alula-end.png) · [返回](git-graph/alula-back.png) | 固定版用滚轮，Alula 另按空格选中后滚至最大偏移。两端返回时焦点均为 line 1。Alula 前后 PNG 字节一致，选择仍为 c5feef4。 |
| 关闭自动翻页并刷新 | [参考](git-graph/reference-explicit.png) | [实测](git-graph/alula-explicit.png) | 三行后显示加载更多。Alula 缺少固定版占位渐隐线。 |
| 新空库，再创建 root | [空](git-graph/reference-unborn.png) · [首次](git-graph/reference-first.png) | [空](git-graph/alula-unborn.png) · [首次](git-graph/alula-first.png) | 两端先提示没有历史，首次提交后显示单行。Alula 另以不存在的根触发[读取失败](git-graph/alula-error.png)，组件测试覆盖失败后原地重试成功。 |

[回归测试](../../../app/test/parity_git_07_graph_test.dart)另检查 20 条记录分七页滚动、徽标配置变化、悬停按需读取、延迟响应在切仓后退役、手动加载和折叠恢复。最初的 Release 采集只派发硬件按键，未将消息送至焦点管理器，窄窗还多取了 50 像素。已修正采集入口并从空配置重新运行。未采用这次初测截图。

完整门禁首轮的 Git 分组用例未找到独立未跟踪行。隔离复现确认设置已生效，列表头和文件需要 432 像素，高窗口等分后只有 357.5 像素，目标行未创建。将提交图限制为最多 400 逻辑像素，剩余高度留给更改列表。原用例未改，单独连续通过三次。复测 [1040 高的面板](git-graph/alula-tall.png)，图高为 400，以上 11 组等尺寸图均与调整前逐字节相同。高窗口的占比因此可能与固定版不同。

## 资源、差异和未验证项

图面板最多持有 3,000 行、4 Mi 个 UTF-16 元数据单位和 64,000 个输出线位置，另有提供器最近一页。达到任一上限提示已达显示上限。悬停正文最多取 2,048 个单位，关闭或切仓回收读取，折叠清空行和当前页。恢复普通入口后用 [mem-probe](../../../tools/mem-probe) 每秒采样空窗进程树共 30 秒，Private Bytes 峰值 229.6 MiB、尾段 40% 中位数 216.3 MiB。#649 为 214.3 MiB，历史基线 189.9 MiB。结束时只有应用进程，启动报告 media_kit 媒体库缺失。空窗未衡量大库加载峰值。

两端工具栏、字体、语言、文本截断、悬停位置、键盘与鼠标焦点样式不完全相同。固定版由已有历史切到孤立空分支的一次运行仍展示旧行，空仓对照取自独立新建仓库。未验证物理输入、逐像素整体一致、极宽合并图、长期压力、强杀、磁盘满、真实远端、Linux/macOS 原生桌面和媒体播放。引用过滤与当前提交定位留给 #651，阶段审查留给 #710。
