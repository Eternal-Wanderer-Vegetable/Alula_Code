# parity-git-04-revert · 只还原选区或单个差异块（#636）

2026-12-22，基于 main `768eceb9`，Windows x64，Git 2.56.0.windows.3。固定版 Code - OSS 1.145.0 Development 与 Alula Windows Release（Flutter 3.50.3，ABI 123）分别运行在独立配置及真实仓库中。[逐步记录](revert-observations.json)含操作前、执行后、撤销后的文本、UTF-16 选区、脏状态、磁盘和索引内容、SHA-256 及空窗采样。

## 入口和边界

| 固定版 | Alula |
| --- | --- |
| [git.revertSelectedRanges](../2026-10-27-p00/atomic-contributions.json#L1360936) 的[实现](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1975-L2032)、[快捷键](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L1216-L1219)和[比较右侧入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2818-L2838) | 普通文件和工作区比较右侧支持 Ctrl+K、Ctrl+R，macOS 映射 Cmd+K、Cmd+R。命令面板和 P04 Revert Selection 复用同一命令。按固定版 [getModifiedRange](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/staging.ts#L95-L108) 的闭区间选出相交的整个差异块，光标也可命中。 |
| [git.revertChange](../2026-10-27-p00/atomic-contributions.json#L1361646) 的[实现](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1955-L1973)和[单块标题栏](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2892-L2900) | 行号栏预览的工作树来源显示还原按钮，比较窗口复用 P04 Revert Block。命令不列入面板，无默认按键。校验当前预览和块身份，禁止按过期行号猜测。暂存侧、HEAD 来源和跨工作树比较不提供该 Git 写入操作。 |

## 复测与观察

在空仓库设 `core.autocrlf=false`。每例一份 UTF-8 BOM、CRLF、末尾带换行的七行文件，依次为「基线、旧甲、旧乙、旧丙、间隔、旧尾、锚点」。提交后把第一行改为「索引」并暂存。工作树把第六行改为「新尾」，常规样本另将第 2 至 4 行改为「新甲、中😀é、新丙」。按记录的 initial.selection 设置选区，固定版以扩展 API 调用命令，Alula 用工作台命令和比较按钮。文本有变化时撤销一次，陈旧请求分开处理。两端偏移分别含 CRLF 和内部 LF，按行及 UTF-16 列核对。

| 样本 | 结果 |
| --- | --- |
| single、partial、reverse、end、empty、diff | 选第 2 行、只选 😀、反选、终点在行首、只有光标及比较右侧操作均还原第 2 至 4 行，保留「新尾」。短行列号夹到行尾。 |
| [multi](alula-git-revert-multi.png)、split | 选第 2 和 6 行的「新」还原两个块，选第 2 和 4 行的「新」只还原同一块一次。multi 的固定版连续三次均折叠到两个单字的末端，Alula 保留两段范围。两端一次撤销均恢复原选区。 |
| none、previous | 间隔行光标或纯删除前一行内部选区未命中，无编辑。 |
| insert、unequal、remove | 在旧乙前插入三行，或用两行替换三行，只选中其中一行会还原整个块。删除旧乙和旧丙，在间隔行开头选一个字会恢复被删两行。 |
| [block](alula-git-revert-block.png)、delblock | 明确选择第一个修改块或纯删除块，保留尾部修改。固定版传入当前变更列表和块号 0，Alula 点击对应箭头。 |
| [dirty](alula-git-revert-dirty.png)、[cross](alula-git-revert-cross.png) | 在缓冲区把旧乙改成含 😀 的文本，分别在同一视图及分屏右侧输入后切回第一组还原。两端均恢复旧乙，选区夹到行尾，一次撤销恢复草稿。固定版调用保存时实际将还原前草稿写入磁盘，Alula 只提交编辑事务，保留原始磁盘内容，仍沿用用户的自动保存设置。 |
| [stale](alula-git-revert-stale.png) | 固定版传入旧块前先把第 3 行改为「改后」，该行随后被还原，撤销恢复「改后」。Alula 在命令等待索引时输入「改后」，拒绝过期操作，未另发撤销，undo 栏为复读。两端注入时序不同。 |

18 组索引均不变，17 组非陈旧样本文本和撤销后全文一致。Alula 的 18 组磁盘字节均不变。[自动化用例](../../../app/test/parity_git_04_revert_test.dart)另覆盖工作树预览、来源切换、快捷键、重做、读取取消、旧索引、末行换行与代理对截断保护。

## 限制与未验证项

- [工作台](../../../app/lib/workbench/workbench_page.dart)在两次读取索引前后检查视图、输入和版本，复用 [P04 范围](../../../app/lib/editor/diff_revert_plan.dart)提交一次带版本的 Rust 操作。索引读取上限 2,000,000 字节，两侧共 2,000,000 个 UTF-16 单元，每侧最多 8,192 行。拒绝近似差异及超过 256 个选区的请求。撤销选区跟随最多 100 条的历史帧回收。行号栏共享每视图已有的 512 KiB 索引基准，未新增常驻轮询。
- 普通入口空窗采样 30 秒，Windows 进程树 Private Bytes 峰值 233.9 MiB，末段 40% 中位数 218.9 MiB。#635 为 219.1 MiB，历史基线 189.9 MiB。单次采样不能推断性能改善。启动时 media_kit 报媒体库缺失，未验证媒体功能。
- 未验证 Linux/macOS 原生桌面、统一字体和 DPI 下逐像素 golden、物理键鼠与 IME、第三方过滤器、非 UTF-8、长时压力及索引最后一次读取之后的全部外部竞争时序。P06 历史缺口保留，阶段审查留给 #710。
