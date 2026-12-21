# parity-git-03-file · 单文件暂存和取消暂存（#624）

2026-12-21，基于 main `6c1a6870`。固定版 Code - OSS 1.145.0 Development，Windows x64，英文、Default Dark Modern。Alula Windows x64 Release，Flutter 3.50.3，ABI 123。Git 2.56.0.windows.3。两端使用独立本地仓库与隔离的 Git 配置，关闭 CRLF 自动转换。[逐步记录](file-observations.json)包含固定版行内操作、状态和内容，Alula 行、原始字节的 Base64、截图和构建哈希，以及普通入口采样。

## 固定版入口与预期

| 命令 | 单文件入口 | 索引和工作树 |
| --- | --- | --- |
| [git.stage](../2026-10-27-p00/atomic-contributions.json#L1359046) | [工作区](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2559-L2576)、[未跟踪](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2634-L2651)资源行的菜单与行内加号，调用[单项命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1523-L1577) | [add](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2011-L2027)将文件当前磁盘内容或删除写入索引。 |
| [git.unstage](../2026-10-27-p00/atomic-contributions.json#L1361886) | [暂存区](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2499-L2507)资源行的菜单与行内减号，按[索引组](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2034-L2056)筛选 | [revert](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2393-L2418)有分支时按路径 reset，无分支时 rm --cached -r。预期只恢复所选路径的索引，保留磁盘内容或缺失状态。 |

Alula 复用[行内、键盘和上下文菜单](../../../app/lib/git/git_changes_list.dart)及[单仓写入锁](../../../app/lib/workbench/workbench_page.dart)，未扩展到命令面板无参调用、目录、批量、选区、块或行。未引入新快捷键。独立未跟踪组用 `git.untrackedChanges=separate`，默认 mixed 并入更改组。

## 复测步骤与差异

在新建空仓 main 下创建 `-中 😀 [ab].txt` 与 `-中 😀 a.txt`，两者初始字节均为 UTF-8 BOM、`base 👩‍💻 e\u0301` 和 CRLF。下表操作只点第一个文件。固定版通过本地测试扩展刷新内置 Git 状态，触发 SCM 行内按钮。Alula 在临时副本的 Windows Release 入口挂载真实 WorkbenchPage，触发 IconButton 回调并显式刷新。用 `git status --porcelain -z`、字面路径的 `ls-files -z` 和 `git show :路径` 对照。固定版删除后 show 的空输出以 D· 状态判读，Alula 用 ls-files 复核条目缺失。下表的空位用点表示，两个字母分别代表索引和工作区。

| 步骤 | Alula 结果 | 固定版观测 |
| --- | --- | --- |
| 两个文件均未跟踪，暂存目标 | 目标 A·，另一个仍 ?? | 两项都变为 A·，路径里的方括号匹配了邻居。 |
| 目标磁盘改为 am，保留 BOM、ZWJ、组合字符和 CRLF，取消暂存 | [AM 两组](alula-git-file-am.png) → [?? 单组](alula-git-file-afterAm.png)，索引无目标，磁盘仍为 am | 仍为 AM。使用同一 Git 单独复测 rm --cached，已暂存版本与工作树不同，命令失败。 |
| 重置两文件内容为初始字节，提交为 base。目标写 staged，邻居写 neighbor，均以 CRLF 结尾。暂存目标 | 目标 M·，邻居 ·M 且索引仍为 base | 两个索引 blob 都更新。 |
| 目标再写 mm，保留特殊字符和行尾。取消暂存 | [MM 两组](alula-git-file-mm.png) → ·M，索引恢复 base，磁盘保留 mm | 目标相同，邻居也被取消暂存。 |
| 删除目标，暂存再取消 | ·D → D· → [·D](alula-git-file-end.png)，索引恢复 base，磁盘上未重建文件。邻居始终 ·M | 目标同样恢复，邻居也经历暂存与取消。 |

按本票精确路径要求保留上述差异。[GitCli](../../../app/lib/git/git_cli.dart)在原生和注入执行器均显式使用 `--literal-pathspecs` 与 `--`。原生监督器原已有字面路径环境变量。保留按路径 `reset -q HEAD`，在所测 Git 的未出生分支上按空树恢复，避免丢失后续工作树编辑。

## 失败、恢复和资源

- 构建核心后在 app 运行 [flutter test test/parity_git_03_file_test.dart](../../../app/test/parity_git_03_file_test.dart)。另测切换仓库后旧按钮、关闭自动刷新后打开右键菜单再从外部删除、暂存删除后原路径又有未跟踪文件、空仓锁冲突后外部改写、目录取代单个文件。校验索引、HEAD、邻近文件和逐字节工作树。锁由夹具持有和释放。
- 写前通过状态存储重读仓库根、分支、HEAD、原始路径、分组和 XY。失效时刷新并提示，不能取得当前根时停止。路径与祖先或后代变化冲突时拒绝写入。[监督器](../../../crates/editor-git/src/runner.rs)在启动前单独[检查路径类型](../../../crates/editor-git/src/write_guard.rs)，避免 Git 字面路径仍递归处理目录。重试沿用绑定参数、HEAD、索引和工作树字节的凭据。此检查无法消除外部进程在检查和 Git 读取之间的竞争。首次暂存的同状态内容更新以磁盘为准。
- 复用既有仓库锁、取消、输出上限和状态缓存，额外读取只在操作时发生，无新增轮询或常驻集合。普通 Windows Release 空窗 mem-probe 每秒一次共 30 次，进程树 Private Bytes 峰值 233.5 MiB，尾部 40% 中位 219.5 MiB。#623 为 220.7 MiB，历史基线为 189.9 MiB。未测大仓写前刷新延时。

## 未验证

Linux、macOS 原生窗口，远端工作区，其他 Git 版本，子模块、稀疏检出和自定义过滤器，物理键鼠、IME、跨视图选区及撤销链、像素级 golden 和极端资源压力未验。P06 的缺口保留。其他 Git 切片与 #710 阶段审查不在本票范围。
