# parity-git-03-unlines · 从暂存差异中按选区取消暂存（#631）

2026-12-22，基于 main `13131dbf`。Windows x64，Git 2.56.0.windows.3，固定版 Code - OSS 1.145.0 Development 与 Alula Windows Release（Flutter 3.50.3，ABI 123）。两端使用隔离配置、独立仓库和真实 Git。[逐步记录](unlines-observations.json)包含 HEAD、操作前索引、派发时索引、操作后索引、工作树、两份补丁、选区、活动编辑器和内存采样。

## 入口和预期

| 原子映射 | 本轮处理 |
| --- | --- |
| [git.unstageSelectedRanges](../2026-10-27-p00/atomic-contributions.json#L1362357) | [命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2063-L2118)读取[HEAD 到索引的比较](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/staging.ts#L210-L215)。只对右侧命中的行反转修改。保留未选中的暂存片段与之后产生的工作树编辑。 |
| [默认键位](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L1209-L1214) | 暂存比较的右侧文本聚焦时按 Ctrl+K、Ctrl+N，macOS 映射为 Cmd+K、Cmd+N。使用工作台组合键调度。普通文件、HEAD 侧和工作区比较不启用此操作。 |
| [命令面板](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L1324-L1327)与[右侧菜单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2812-L2833) | Alula 在源代码管理的暂存差异中点「索引」打开只读右侧，选择文本后使用快捷键或「取消暂存所选行」按钮。命令按比较上下文注册，按钮和键位执行同一命令。当前为右侧独立对话框，没有复刻全部菜单位置。 |

[行计算](../../../app/lib/git/git_selected_lines.dart)先按索引侧选区与 HEAD 到索引的差异求交，再反转选中的片段。端点所在行计入。等长修改按行映射，纯删除可由相邻位置命中，光标按当前行处理。与 [#630](../2026-12-21-p09/parity-git-03-lines.md) 共用行边界和补丁编码。写入前核查比较身份、选区、仓库状态、HEAD、两侧资源及真实索引原文。仅调用 `git apply --cached --reverse`，不保存工作树。成功后更新[只读编辑器](../../../app/lib/git/git_index_selection_dialog.dart)，保留 UTF-16 偏移及方向，超过新文本长度时截断。

## 复测步骤

1. 在 main 初始化仓库并禁用 core.autocrlf。每个场景使用同名 .txt。UTF-8 BOM、CRLF、末行不带换行，初始八行依次为「首行、旧甲、旧乙、间隔、旧丙、旧丁、工作、旧尾」。全部提交。
2. 常规文件改为「新首、新甲、中😀e\u0301、间隔、新丙、旧丁、工作、新尾」，其中 e 后为 U+0301。remove 和 insert 从初始八行只替换末行为「新尾」，再分别删除旧甲与旧乙、在间隔之前插入插A和插B。binary 在两版文件开头均以 NUL 替代 BOM。暂存各文件后，仅在磁盘把「工作」改为「另有编辑」。
3. 设 git.closeDiffOnOperation=false。固定版扩展用 vscode.diff 比较 git URI 的 HEAD 和空 ref，设置右侧选区后调用命令。Alula 隔离 Release 入口挂载 WorkbenchPage，经 SCM 打开暂存行和索引侧，设置相同行列并执行命令。wrong 在固定版打开普通文件，Alula 打开工作区比较。stale 在命令派发前先从外部执行 `git add -- stale.txt`。
4. 用 `git show HEAD:文件名`、`git show :文件名`、`git diff --cached -- 文件名`、`git diff -- 文件名` 和磁盘原始字节复查。Alula 的 head、original、atDispatch 为 Dart UTF-8 解码文本，省略首个 BOM。headAfter、index、disk 从原始字节读取并保留 BOM，另附 SHA-256。编辑器内 Alula 使用 LF，固定版使用 CRLF。
5. 执行 `bash scripts/build_core.sh`，在 app 下运行 `flutter test --no-pub test/parity_git_03_unlines_test.dart`。[自动化](../../../app/test/parity_git_03_unlines_test.dart)使用真实 Git、中文与 Emoji 路径，同时检验 HEAD 侧、二进制、失效回调、外部索引更新、首尾删除、剩余修改、实际键位事件和按钮焦点。

## 结果

| 场景 | 索引变化 |
| --- | --- |
| [single](alula-git-unlines-single.png) 选第 3 行的 😀 | 恢复旧乙。第 1、2、5、8 行的改动仍暂存。 |
| [cross](alula-git-unlines-cross.png) 从第 5 行反向选到第 3 行 | 同时恢复旧乙、旧丙，跨过的间隔行不变。 |
| [remove](alula-git-unlines-remove.png) 选删除处的间隔行 | 恢复旧甲、旧乙，末行仍为新尾。 |
| insert 选插B | 移除插B，保留插A。 |
| first 选首行第一个字，last 在最后一行放光标 | 分别恢复首行、旧尾。首个 BOM 和末尾无换行均保留。 |
| none 在间隔行放光标，wrong 在错误侧调用 | 均未改索引。 |
| [stale](alula-git-unlines-stale.png) 外部暂存新内容后再执行 | 固定版在本次时序下把第 3 行恢复旧乙，且覆盖了外部暂存的「另有编辑」。Alula 拒绝过期选择，保留外部暂存的全文。 |
| [binary](alula-git-unlines-binary.png) | Alula 隐藏命令，索引和磁盘不变。固定版未复测此二进制场景。 |

前八组文本场景的 HEAD、索引、工作树、cached 和剩余补丁在两端一致。所有案例的 HEAD 与磁盘均未因本命令改动。右侧场景执行前后选区偏移及方向保持不变，固定版活动编辑器仍为索引侧，Alula 右侧输入框仍持有焦点。固定版在命令后 1.6 秒读到的编辑器文本仍为旧索引，Alula 在成功后已显示新内容。此读数只代表采样时刻。

## 限制和未验证项

- 仅开放有 HEAD 及索引版本的普通已修改文本。新增、整文件删除、改名、冲突、链接工作树比较、混合换行及超预算差异不开放或拒绝。行比较沿用 2,000,000 UTF-16 单元、单侧 8,192 行等预算，单侧 Git 文本读取限 2,000,000 字节。未验证自定义过滤器和外部进程在派发后的所有交错。
- 普通 Release 空窗 mem-probe 每秒一次，共 30 秒。进程树 Private Bytes 峰值 233.0 MiB，末段 40% 中位数 221.0 MiB。#630 的稳态为 217.6 MiB，历史空窗参考 189.9 MiB。启动时 media_kit 报媒体库缺失，未验收媒体功能或长时压力。
- 未验证 Linux/macOS 原生桌面、物理键鼠和 IME、统一主题字号尺寸下的逐像素 golden、复杂多选的 UI 交互及全部异常恢复场景。P06 前置和阶段审查 #710 保留。
