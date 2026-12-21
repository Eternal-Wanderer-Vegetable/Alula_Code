# parity-git-03-lines · 按行和多段选区暂存修改（#630）

2026-12-21，main `80bab79e`，Windows x64，Git 2.56.0.windows.3。固定版 Code - OSS 1.145.0 Development 与 Alula Windows Release（Flutter 3.50.3，ABI 123）分别使用独立配置和真实 Git 仓库。[原始记录](lines-observations.json)保留两端每步的 UTF-16 选区、文本、未保存状态、索引和磁盘内容与哈希、cached 和剩余补丁。

## 固定版原子映射与预期

| 入口 | 固定版与 Alula |
| --- | --- |
| [git.stageSelectedRanges](../2026-10-27-p00/atomic-contributions.json#L1360228) | [活动编辑器命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1777-L1809)和[默认快捷键](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L1203-L1209)。在普通编辑器或工作区比较右侧依次按 Ctrl+K、Ctrl+Alt+S，macOS 映射为 Cmd+K、Cmd+Alt+S。Alula 也提供命令面板入口。 |
| [git.diff.stageSelection](../2026-10-27-p00/atomic-contributions.json#L1360700) | [比较工具栏](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1703-L1745)可传入已合成的内容。Alula 工作区比较标题栏按钮在执行时读取右侧当前选区和左侧索引快照。没有复刻全部菜单位置与参数调用形式。 |

按[固定版选区计算](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/staging.ts#L60-L144)，先按行排序，重叠取交集，相邻合并。每处连续修改仅取首个相交范围。等行数替换保留未选原行，行数不等时用选中的新行替换整段旧行。纯删除可由两侧邻行命中。端点所在行计入，空选区按光标所在行处理。预期磁盘不变，原来暂存的首行保留。

## 复测

1. 初始化 main，设 core.autocrlf=false。按下表场景名各建一个 .txt，UTF-8 BOM、CRLF、末行有换行。依次写入「基线、旧甲、旧乙、旧丙、间隔、旧尾、锚点」七行并提交。把所有文件首行改成「索引」后暂存。
2. 将各文件「旧尾」改成「新尾」。常规场景再将第 2 至 4 行改为「新甲」「中😀e\u0301」「新丙」，其中 e 后为 U+0301。insert、remove、unequal、dirty 四项仅按表中说明改动中段。
3. 固定版用测试扩展设置活动文档选区并执行命令。Alula 在隔离 Release 入口挂载 WorkbenchPage，通过命令服务操作，关闭 git.closeDiffOnOperation 便于读回。多选时选择「新」，通过添加下一个匹配及移动末个匹配定位所需行。两端选择列可不同，分别按各自换行计数。完整偏移见记录中的 before 和 selection。
4. 每步取 `git show :文件名`、`git diff --cached -- 文件名`、`git diff -- 文件名` 与磁盘原始字节。比较两端索引、补丁、磁盘内容及归一化换行后的编辑器全文，核对未保存状态和选区。
5. 执行 `bash scripts/build_core.sh` 后在 app 下执行 `flutter test --no-pub test/parity_git_03_lines_test.dart`。[自动化用例](../../../app/test/parity_git_03_lines_test.dart)另覆盖相邻和重叠范围、无末尾换行、超预算拒绝、中文和 Emoji 路径、旧索引、两个编辑面的组合快捷键与比较按钮。

## 对拍结果

| 场景与操作 | 实测索引 |
| --- | --- |
| single 选第 2 行，partial 只圈第 3 行的 😀 | 分别更新第 2 行和完整第 3 行，组合字符未拆开。partial 的 UTF-16 偏移在固定版为 9 到 11，Alula 内部 LF 为 7 到 9。 |
| [reverse](alula-git-lines-reverse.png) 从第 4 行向上选到第 3 行，end 选到第 3 行行首 | 反选更新第 3、4 行，end 更新第 2、3 行。 |
| [multi](alula-git-lines-multi.png) 分选第 2、6 行，split 分选第 2、4 行 | 跨两处修改时两行均生效。同一处连续修改内的分离选区仅第 2 行生效。 |
| empty 光标在第 3 行，none 在第 5 行 | 前者暂存第 3 行，后者没有写入。 |
| insert 在旧乙前插入插A、插B、插C，只选插B | 只插入插B。 |
| remove 删除旧乙、旧丙，选间隔行 | 删除这两行。 |
| unequal 用短A、短B 替换原第 2 至 4 行，只选短B | 三行替换为短B。 |
| [dirty](alula-git-lines-dirty.png) 仅在缓冲区改第 3 行并选中 😀 | 索引为新第 3 行，磁盘仍为旧乙，文档保持未保存。 |
| diff 在比较右侧执行普通命令，[toolbar](alula-git-lines-toolbar.png) 执行比较命令 | 均只更新第 3 行。 |

以上 14 组两端索引字节、磁盘字节、cached 和剩余补丁均相同，各自选区前后不变。[stale](alula-git-lines-stale.png) 在 Alula 命令等待期间把第 3 行再改成「改后」，拒绝旧操作，索引保留旧乙。固定版测试扩展在编辑后显式传入先前合成的内容，索引写入「中😀é」。这组调用时序不同，未证明固定版正常点击时也会出现此竞态。

## 写入边界与未验证项

- [工作台](../../../app/lib/workbench/workbench_page.dart)复核仓库、比较身份、文档版本、选区及输入状态。[行选择逻辑](../../../app/lib/git/git_selected_lines.dart)以最新索引为原文，在派发前重读校验，沿用 #629 的 `git apply --cached`。没有选中修改时不写入，不回退到整文件暂存。无新增后台任务。
- 索引读取限 2,000,000 字节，文档限 2,000,000 UTF-16 单元，逐行比较每侧最多 8,192 行。超出精确差异预算、二进制和混合换行拒绝操作。仅验证有索引版本、统一换行的 UTF-8 文本。未覆盖任意编码、过滤器、写入派发后外部并发修改的全部时序、超大仓库与长时使用。
- 普通入口 Windows Release 空窗 mem-probe 每秒采集一次，共 30 秒。进程树 Private Bytes 峰值 231.8 MiB，末段 40% 中位数 217.6 MiB。#629 为 223.7 MiB，历史基线为 189.9 MiB。采样期间主机负载高，单次结果不足以推断性能变化。启动时 media_kit 报媒体库缺失，未验收媒体功能。
- 未验证 Linux/macOS 原生窗口、物理键鼠与 IME、统一字体尺寸下的逐像素 golden。历史 P06 缺口保留，阶段审查留给 #710。
