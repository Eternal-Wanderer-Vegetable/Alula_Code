# parity-git-06-dirty · 工作区比较与共享文档（#628）

2026-12-21，基线 main `1442f60c`。Windows x64、Git 2.56.0.windows.3、固定版 Code - OSS 1.145.0 Development、Alula Windows Release、Flutter 3.50.3、ABI 123。两端使用各自的临时配置和真实仓库。[逐步读数](dirty-observations.json)包含文件 SHA-256、索引对象、分支、两侧文本、UTF-16 选区、dirty 和打开的资源。

## 固定版入口与预期

| 原子入口 | 操作和观察点 |
| --- | --- |
| [git.openChange](../2026-10-27-p00/atomic-contributions.json#L1357865)、[git.autorefresh](../2026-10-27-p00/atomic-contributions.json#L1504504) | 工作树比较右侧复用文件文档。左侧 [Git URI 的 ~](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/fileSystemProvider.ts#L21-L27) 在有暂存更改时取索引，其他情况取 HEAD。[资源失效通知](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/fileSystemProvider.ts#L82-L111)等待窗口获得焦点。 |
| [git.closeAllUnmodifiedEditors](../2026-10-27-p00/atomic-contributions.json#L1387148) | [收集各仓库修改路径](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L4955-L4983)，跨组关闭未修改的普通标签，保留脏文档、Git 有变更的文件及比较。 |
| [git.closeDiffOnOperation](../2026-10-27-p00/atomic-contributions.json#L1520475)、[git.closeAllDiffEditors](../2026-10-27-p00/atomic-contributions.json#L1386912) | [操作后按路径和侧别关闭](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L1683-L1711)默认关闭。本轮显式开启并验证暂存。显式关闭的单资源边界见 [#627](parity-git-06-diff.md)。 |

## 夹具与复测

1. 初始化 main，关闭 core.autocrlf。文本均为 UTF-8 BOM、👩‍💻、空格、e 加 U+0301、CRLF、版本行、CRLF。提交 same.txt（HEAD）以及 clean.txt、neighbor.txt、draft.txt（base）。在 topic 把 same.txt 改为 topic 并提交，切回 main。把 same.txt 改为 index 后暂存，再改为 disk。把 neighbor.txt 改为 changed，保留未暂存状态。
2. 两组打开 same.txt，第一组选中 UTF-16 的 0 至 5。第二组打开工作区更改。固定版通过测试扩展替换版本行并记录可见编辑器、标签、Git 文件系统提供者。Alula 隔离入口挂载 WorkbenchPage，先开索引比较再开工作区比较，使用文本控制器、SCM 列表回调和命令服务。固定版启用自动刷新并调用仓库 status。Alula 关闭自动刷新，用显式刷新控制外部操作的观察时点。
3. 在第二组把 disk 改为 draft 😀，依次撤销、重做、保存。逐步检查两组文本、选区、dirty 和磁盘。应仅在保存时写入，BOM 和 CRLF 保留，索引不动。
4. 继续把版本行改为 pending 🔖，保持未保存。外部执行 `git add same.txt`，刷新。提交已保存版本，切到 topic，再刷新。检查左侧读取到的基准和右侧草稿。执行关闭未修改编辑器。随后把磁盘版本行改回 disk，刷新并从 SCM 暂存该路径。检查工作区比较关闭且普通文档仍脏。
5. 在仓库根执行 `bash scripts/build_core.sh`，进入 app 执行 `flutter test --no-pub test/parity_git_06_dirty_test.dart`。[工作台测试](../../../app/test/parity_git_06_dirty_test.dart)另用 external 作为最后一次磁盘修改，按字节核对文件和索引。控制两个读取任务按相反顺序返回，分别验证旧成功、旧错误、关闭后重开，以及新读取返回前再次编辑。

## 十步对照结果

| 观察点 | Code - OSS 与 Alula 实测 |
| --- | --- |
| 初始、[输入](alula-git-dirty-input.png)、撤销、重做 | 工作区右侧依次为 disk、draft 😀、disk、draft 😀，两组一致。dirty 依次为否、是、否、是。左侧均为 index，索引对象前缀 eb9bd2e1，磁盘 SHA-256 前缀 28f27777。Alula 的文档与预览版本同步为 1、3、5、7。 |
| [保存](alula-git-dirty-save.png)和再次输入 | 磁盘变为 ced17870，两端都保留 BOM 和 CRLF，索引未动。Alula 保存时版本仍为 7，dirty 转否。再次输入后版本 9，dirty 转是。 |
| [外部暂存](alula-git-dirty-stage.png)与[切换分支](alula-git-dirty-branch.png) | 两端索引依次为 ca07825a、e81308a1，磁盘依次为 ced17870、385e128f。固定版窗口失焦，直接读取 Git URI 依次得到 draft 😀、topic，已打开的左侧仍是 index。Alula 收到快照后面板和可编辑比较的左侧均更新到提供者的新文本。右侧始终保持 pending 🔖。 |
| 关闭未修改编辑器、[暂存触发自动关闭](alula-git-dirty-auto.png) | 两端移除 clean.txt，保留有 Git 更改的 neighbor.txt 与脏的 same.txt。固定版额外打开并保留了未保存的 draft.txt。暂存后磁盘回到 28f27777，索引为 d12cf072。工作区比较关闭，两个编辑组仍有未保存的 pending 🔖。Alula 额外打开的索引比较保留，内容为 topic 对 disk。 |

第一组的 ZWJ 选区均保持 0 至 5。第二组的固定版偏移按 CRLF 计算，Alula 编辑窗口按 LF 计算，第二行起点分别为 10、9。输入后光标分别为 18、17。撤销时固定版选择 10 至 14，重做和保存时选择 10 至 18。Alula 分别折叠到 9、17、17。两端用不同的编辑 API 驱动，未证明物理输入时选区相同。再次输入、外部暂存和切分支后光标分别为 20、19。自动关闭后固定版第二个普通视图回到 0，Alula 仍为 19。

[改名回归](../../../app/test/parity_git_03_special_test.dart)使用默认的关闭设置。暂存后工作区比较仍在，工作区与索引相同，补丁组件被空态替换。测试先检查这一状态，再等待暂存区的改名补丁。

## 生命周期

[预览列表](../../../app/lib/git/git_change_preview.dart)沿用 8 项与合计 8,000,000 UTF-16 单元上限。每次打开分配独立身份。同一资源的展示更新不改变最近使用顺序。[工作台](../../../app/lib/workbench/workbench_page.dart)只对有工作区比较的文档合并 90 ms 内的变化，单次比较输入合计最多 2,000,000 UTF-16 单元。输入不会触发 Git 子进程。收到新状态后取消上次读取，串行重取仍打开的资源。发布前校验仓库、快照与资源身份，并从 Rust 文档读取当前版本。释放仓库时取消计时器与读取器。关闭比较时先提交输入到共享文档，不写入磁盘。

## 采样与未验证项

- 普通入口空窗使用 mem-probe 每秒采集进程树 Private Bytes，共 30 个样本。峰值 237.7 MiB，末尾 40% 中位 224.6 MiB。#627 为 219.7 MiB，历史空窗参考 189.9 MiB。启动日志提示 media_kit 缺少媒体库，未验证媒体播放。单次空窗读数未覆盖反复输入、大型仓库和长期驻留，也不能据此归因到本次代码。
- 未验证 Linux/macOS 实机窗口、失焦后重新聚焦的固定版刷新时点、物理键鼠和 IME、笔记本、跨仓库混合标签、全部自动关闭操作、非 UTF-8 编码、超限和完整故障恢复矩阵。未统一两端主题、语言、字体和窗口尺寸，未做逐像素 golden。P06 缺口保留，阶段审查留给 #710。
