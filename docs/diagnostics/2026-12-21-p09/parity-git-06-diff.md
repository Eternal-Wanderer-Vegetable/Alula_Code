# parity-git-06-diff · Git 差异的版本选择（#627）

2026-12-21。基线 main `abc15c9a`，Windows x64，Git 2.56.0.windows.3。固定版 Code - OSS 1.145.0 Development，英文 Default Dark Modern。Alula Windows Release，Flutter 3.50.3，ABI 123。两端均使用独立配置和真实临时 Git 仓库。见[两端资源、文本、状态、文件哈希与采样](diff-observations.json)。

## 入口和预期

| 固定版入口 | 复测与结果 |
| --- | --- |
| [git.openChange](../2026-10-27-p00/atomic-contributions.json#L1357865)、[git.openHEADFile](../2026-10-27-p00/atomic-contributions.json#L1358808) | [命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1383-L1458)和[侧别、标题](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L580-L691)均以行资源为准。URI 或当前文件匹配多个组时优先工作区。两端在 MM 上得到相同内容。 |
| [git.compareWithWorkspace](../2026-10-27-p00/atomic-contributions.json#L1357630) | [关联工作树解析](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L565-L578)以共用 .git 所在目录的同名文件为左侧。普通仓库回到打开更改，主工作区缺少该文件时只打开右侧。 |
| [git.openFile](../2026-10-27-p00/atomic-contributions.json#L1358336)、[git.openFile2](../2026-10-27-p00/atomic-contributions.json#L1358572)、[git.openDiffOnClick](../2026-10-27-p00/atomic-contributions.json#L1520711)、[git.showInlineOpenFileAction](../2026-10-27-p00/atomic-contributions.json#L1513368) | [点击解析](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L515-L560)默认打开差异，关闭设置后点击打开磁盘文件，行内按钮提供反向操作。SCM 的 Space 保留焦点，Enter 转入预览。 |
| [git.closeAllDiffEditors](../2026-10-27-p00/atomic-contributions.json#L1386912)、[git.closeDiffOnOperation](../2026-10-27-p00/atomic-contributions.json#L1520475) | [显式命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L4950-L4953)跳过默认关闭的自动选项。[识别条件](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L1683-L1711)为右侧 git 或左侧 git 且右侧 file 的比较。单文件及两侧均为 file 的比较保留。 |

## 夹具、步骤与实测

1. 以 main 初始化并关闭 CRLF 自动转换。文本写入 UTF-8 BOM、👩‍💻、空格、e 加 U+0301、CRLF、版本标识、CRLF。提交 same.txt（HEAD）、gone.txt（gone）、old.txt（rename）和 data.bin（01 00 03）。git mv 将 old.txt 改为 new.txt。把 same.txt 改为 index，新增 add.txt（added），暂存全部。再将 same.txt 改为 disk，删除 gone.txt，写入 other.txt（other），替换 data.bin 为 02 00 04。
2. 打开 SCM。固定版用测试扩展读取活动标签、可见文本、URI 与打开的标签，驱动资源行和命令。Alula 在隔离的 Release 入口挂载真实 WorkbenchPage，调用列表回调和 CommandService，记录组件输入、补丁、标签、状态与索引。URI 比较使用方案、父目录、文件名和 Git 查询的 ref，分离两个临时目录的绝对路径。另用[工作台及真实仓库测试](../../../app/test/parity_git_06_diff_test.dart)验证实际点击、菜单、编辑、关闭和配置热更新。
3. 点击 same.txt [暂存行](alula-git-diff-index.png)，两侧均只读，左 git 的 ref 为 HEAD，右 git 的 ref 为空字符串，分别显示 HEAD、index。点击[工作区行](alula-git-diff-working.png)，左 git 的 ref 为 ~，显示 index，右 file 为 disk。传入文件 URI 执行打开更改也得到这对资源。Alula 点击工作区侧编辑按钮后，右侧复用真实文档，关闭差异后未保存的 Emoji 修改仍在，磁盘与索引字节不变。
4. 对同一 URI 执行[打开 HEAD](alula-git-diff-head.png)。固定版取资源的左 URI，[~ 在有索引更改时指向索引](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/fileSystemProvider.ts#L21-L27)。实测两端标题均写 HEAD，内容均为 index。Alula 额外标出实际来源。没有左 URI 时提示版本不可用。
5. 依次打开新增、[删除](alula-git-diff-deleted.png)、改名、[二进制](alula-git-diff-binary.png)、未跟踪。新增只读索引，删除只读原 HEAD，改名以 old.txt 对 new.txt，未跟踪打开普通文件。固定版二进制仍有两个 URI，测试扩展能读到含 NUL 的字符。Alula 保留两个 URI，按整文件处理并关闭行导航。执行关闭所有 Git 差异后两端均保留新增、删除、HEAD 单资源和 other.txt 普通文件。把点击打开差异设为 false 后点击 same.txt，普通文件标签出现。
6. 在[无 HEAD 仓库](alula-git-diff-unborn.png)中只暂存 first.txt（first），两端均只有索引。另测路径含中文、空格、#、%22、+ 与 Emoji 的首次暂存文件，再编辑后核对索引和磁盘。独立创建[关联工作树](alula-git-diff-linked.png)，主目录与工作树分别改为 workspace 和 linked。在关联工作树上调用与工作区比较，两侧 file 读取对应目录。移除主目录文件的单侧回退由本地测试覆盖。
7. 仓库根执行 `bash scripts/build_core.sh`，进入 app 运行 `flutter test --no-pub test/parity_git_06_diff_test.dart`。启用自动关闭后暂存 MM 的工作区行，只移除匹配的工作区比较，保留索引比较。显式关闭 Git 差异不丢弃编辑器草稿。

## 实现边界和未验证项

- [解析和预览](../../../app/lib/git/git_change_preview.dart)按侧别读取 Git 对象或文件。[Git 面板](../../../app/lib/git/git_change_editor.dart)复用 P04 补丁视图和工作台比较编辑器。固定版使用主编辑区标签，Alula 在独立面板保留只读快照，点击工作区侧进入可编辑比较。重新打开资源读取新内容。预览归当前仓库所有，切换根时清空，最多 8 个且合计至多 8,000,000 个 UTF-16 单元，按最近查看顺序淘汰。每侧读取上限 2,000,000 字节。没有新增轮询。
- 普通入口空窗进程树 Private Bytes 每秒采样一次，共 30 次。峰值 234.1 MiB，末尾 40% 中位 219.7 MiB。#626 为 215.5 MiB，历史基线 189.9 MiB。此项未测大仓库或长期编辑内存。
- 未覆盖 Linux/macOS 原生窗口、其他编码、子模块、笔记本、多文件合并编辑器、并发外部写入、全部自动关闭操作与大文件压力。两端窗口尺寸、主题和语言未逐项统一，未做物理键鼠、IME、逐像素 golden 或全故障验收。P06 缺口保留，阶段审查留给 #710。
