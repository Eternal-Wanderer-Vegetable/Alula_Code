# parity-git-03-special · 重命名和二进制暂存（#626）

2026-12-21，main `9287208a`。固定版 Code - OSS 1.145.0 Development，英文、Default Dark Modern。Alula Windows Release，Flutter 3.50.3，ABI 123。两端为 Windows x64 和 Git 2.56.0.windows.3。使用隔离的本地仓库、独立配置和关闭 CRLF 自动转换的工作树。[对照记录](special-observations.json)包含两端的状态、索引、原始字节、实际文件名、UI 和截图哈希。

## 范围及固定版映射

| 入口 | 预期和边界 |
| --- | --- |
| [git.stage](../2026-10-27-p00/atomic-contributions.json#L1359046)、[git.unstage](../2026-10-27-p00/atomic-contributions.json#L1361886) | [资源类型和路径](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L3239-L3257)分别来自索引和工作区。固定版 [add](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L1278-L1286) 和 [revert](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L1333-L1340) 使用传入的 URI。Alula 复用单项和批量入口，按侧绑定改名源和目标。 |
| [git.similarityThreshold](../2026-10-27-p00/atomic-contributions.json#L1525960) | [资源级数值设置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L4079-L4086)，0 至 100，默认 50。[状态查询](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2849-L2854)在 Git 2.18 起且非 0、非默认时追加 --find-renames。Alula 按仓库读取，重载时即使关闭自动刷新也重读受影响的根。 |
| [git.stageChange](../2026-10-27-p00/atomic-contributions.json#L1361175)、[git.unstageChange](../2026-10-27-p00/atomic-contributions.json#L1362596)、[git.stageSelectedRanges](../2026-10-27-p00/atomic-contributions.json#L1360231)、[git.unstageSelectedRanges](../2026-10-27-p00/atomic-contributions.json#L1362360) | [文本行操作](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1686-L1712)要求有效行差异。此票仅核对二进制资源不提供行差异或导航，保留整文件加减号。文本选区与块的写入能力另行验收。 |

## 夹具和复测步骤

1. 新建 main，提交 `src/原 file.txt`，内容为 UTF-8 BOM、👩‍💻、空格、组合形式的 e 加 U+0301 和 CRLF，再接 16 行 same 和 CRLF。提交 `.gitattributes` 的 `*.bin binary`、data.bin（01 00 FF 07）、empty.bin（02 03 00）、Case.txt 与 neighbor.txt。用 git mv 跨目录移动到 `dst/新 😀.txt`，追加 edit 行。data.bin 替换为 05 00 FF 2A，empty.bin 清空，邻居改为 untouched 并保留 CRLF。
2. 固定版在测试扩展内请求 Git 状态，通过 SCM 行内按钮执行操作。Alula 在隔离 Windows Release 中挂载 WorkbenchPage，操作行内按钮和差异回调。逐步以 `git status --porcelain -z --untracked-files=all` 对照 XY 和资源列表，按阈值传入 --find-renames，使用 `git ls-files --stage -z` 记录各路径的模式、对象和阶段。实际字节以十六进制记录。
3. [改名后再次修改](alula-git-special-edited.png)为 RM。暂存工作区行后，索引新路径从 `6568d62ecd4f95723cca61900e352ec5d354e62e` 变为 `1a248f489222210b0e5d37358d14fa388fc21318`。相似度改为 100，显示[新增与删除](alula-git-special-strict.png)，索引不变。改回 50 后重新合为 R。另在工作台测试将 100 改为 0，也回到默认检测。
4. 取消暂存改名，检查[旧名和新名](alula-git-special-reverted.png)。Alula 恢复旧名的原始对象，移除新名的索引项，工作区显示旧名删除和新名未跟踪。固定版仅移除新名索引项，旧名仍为暂存删除。固定版此时另执行 `git reset -q HEAD -- 旧名 新名` 对齐夹具，再在两端分别对新名执行 `git add -N -- 新名`。
5. 两端均出现工作区 R。点击暂存，Alula 将旧名移出索引并写入新名。固定版加入新名，旧名删除仍未暂存。后续二进制和大小写步骤继续保留这一差异。两端新名的工作树字节保持不变。
6. 对 data.bin 和 empty.bin 分别暂存、查看索引再取消暂存。两端对应的索引对象一致，零字节对象为 `e69de29bb2d1d6434b8b29ae775ad8c2e48c5391`。[空二进制资源](alula-git-special-emptyIndex.png)不提供文本行导航，取消暂存不恢复磁盘旧内容。最后用 git mv 将 Case.txt 变为 case.txt 并取消暂存。Alula 的索引重新使用大写 C，磁盘枚举仍为小写 c，所测 Windows 卷的[状态列表](alula-git-special-caseEnd.png)不再列出这一项。固定版索引仍删除大写路径，小写路径未跟踪。
7. 构建核心后在 app 下运行 [flutter test test/parity_git_03_special_test.dart](../../../app/test/parity_git_03_special_test.dart)。测试复制不移除源、缺失源名、字节和对象 ID、原路径和新路径分别被目录占用、索引锁、大小写、动态阈值、差异内容、整文件按钮与批量取消。冲突和锁失败保留原索引，目录里的邻居文件不变。夹具自己持有和释放锁。

## 实现与限制

- [GitCli](../../../app/lib/git/git_cli.dart)仅在操作侧状态为 R 时将源和目标交给同一 Git 进程，保留大小写和字面路径。RM 的工作区侧是 M，旧名已离开索引，实测再次向 add 传旧名会报 pathspec 不匹配。未由 Git 识别为 R 的独立删除和未跟踪项不会自行配对。
- [单项](../../../app/lib/workbench/workbench_page.dart)与[批量](../../../app/lib/git/git_index_batch.dart)检查两端的目录冲突。[原生监督器](../../../crates/editor-git/src/runner.rs)在启动前验证每个路径。双路径不签发仅适用于单文件的重试凭据，锁失败后先刷新。检查与外部进程写入之间仍有竞争窗口。
- 差异先按选中侧执行 numstat，禁用外部 diff 和 textconv。Git 返回两个短横时展示整文件提示，不挂载文本补丁控件。没有新增轮询或常驻缓存。普通入口空窗进程树 Private Bytes 采样 30 秒，每秒一次，峰值 229.5 MiB、末尾 40% 中位 215.5 MiB。#625 为 212.3 MiB，历史基线为 189.9 MiB。

## 未验证

未在 Linux 或 macOS 原生窗口、其他大小写规则的卷、Git 2.18 以前的版本、多重改名链、稀疏检出、超大仓库和自定义过滤器上实测。未完成物理键鼠、IME、跨视图撤销链、逐像素 golden 或全部故障注入。保留 P06 的既有缺口和 #710 阶段审查。
