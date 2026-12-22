# parity-git-04-clean · 安全清理未跟踪文件和目录（#635）

2026-12-22，main `f5d09bde`。Windows x64，Git 2.56.0.windows.3，Code - OSS 1.145.0 Development、Alula Windows Release（Flutter 3.50.3，ABI 123）。[实测数据](clean-observations.json)含两端确认、状态、索引、文件内容、回收站原始相对路径及结束时保留文件的 SHA-256。三种场景各五步，逐项匹配索引、Git 状态、文件文本、符号链接和嵌套仓库状态。

## 入口和执行范围

| 固定版入口 | 行为与 Alula 范围 |
| --- | --- |
| [git.clean](../2026-10-27-p00/atomic-contributions.json#L1363070) · [未跟踪文件夹](../2026-10-27-p00/atomic-contributions.json#L1462823)和[文件](../2026-10-27-p00/atomic-contributions.json#L1472928) | [所选项](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2192-L2227)按相对路径去重。文件行、右键、文件夹与命令面板复用当前仓库。文件夹按已展开的 Git 资源列出叶子，不递归清除目录。 |
| [git.cleanAll](../2026-10-27-p00/atomic-contributions.json#L1363307) 和 [git.cleanAllTracked](../2026-10-27-p00/atomic-contributions.json#L1363544) | [混合组](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2258-L2300)可仅放弃已跟踪文件的工作树更改，或处理全部列出的文件。已跟踪项沿用 [#634 的索引还原](parity-git-04-discard.md)。独立分组的工作树组只还原已跟踪文件。 |
| [git.cleanAllUntracked](../2026-10-27-p00/atomic-contributions.json#L1363781) · [命令面板](../2026-10-27-p00/atomic-contributions.json#L1406315) · [组右键](../2026-10-27-p00/atomic-contributions.json#L1459063)和[行内](../2026-10-27-p00/atomic-contributions.json#L1459768) | [独立组操作](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2246-L2257)只清理已列出的未跟踪项。Alula 隐藏未跟踪项时没有清理目标。无新增快捷键。 |
| [git.discardUntrackedChangesToTrash](../2026-10-27-p00/atomic-contributions.json#L1528330) · [默认值](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L4149-L4153) · [文案](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2338-L2375) | 本地桌面默认 true。Windows 使用回收站，macOS 使用废纸篓，普通 Linux 使用系统回收站。显式 false、Linux Snap 或无支持的平台在确认前提示永久删除。当前实现仅处理本地仓库，未接入远端文件系统。 |
| [处置与失败确认](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L1647-L1681) · [永久删除](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2349-L2365) | 先用第一项探测回收站。失败时列出剩余路径，再次确认后才永久删除。固定版调用 Git clean 并限制路径，Alula 对已确认的单个文件或链接执行非递归删除。固定版可并发回收多个项，Alula 串行核对每一项。 |

[分组与去重](../../../app/lib/git/git_index_batch.dart)沿用当前快照和选择身份。Git 展开所有未跟踪项后，仍带末尾斜杠的目录不进入清理列表。[Rust 校验](../../../crates/editor-git/src/write_guard.rs)检查祖先目录、嵌套 .git 标记、文件或链接类型，绑定仓库、索引、引用、路径及文件内容或链接本身的目标文本。确认前后用 [ls-files](../../../crates/editor-git/src/runner.rs) 对单个字面路径检查 --others --exclude-standard -z，只接受完全一致的一条记录。拒绝不可确认的路径，单文件和索引校验上限 64 MiB。

[确认与处置](../../../app/lib/git/git_discard.dart)仅保留本次清单、校验值和失败列表。通过后台 isolate 核对父目录及叶子类型，回收复用现有工作区系统接口，Windows 先规范化路径分隔符。已处理项不再参加永久删除确认。二次确认后再次校验，取消则报告剩余项。没有新增常驻进程或轮询。

## 复测

1. 为每端每个场景分别建独立 main 仓库，关闭 core.autocrlf 和 git.autorefresh。提交 .gitignore（*.keep）和 tracked.txt（head）。将 tracked.txt 改为 index 后暂存，再在磁盘写 disk。文本均带 CRLF。
2. 写入 a-clean-635.txt（a）、folder/b-635 😀 [1].txt（b）、folder/c.keep（ignored）。nested 内单独初始化 Git，提交 inner.txt（other）。在仓库父目录写 outside-635.txt（outside，无换行），创建文件符号链接 link-635.txt 指向它。根仓库仅应展示三个可清理的未跟踪项。
3. 分三次运行，分别启用回收站、禁用回收站、启用并在单项确认时以 FileShare.Read 持有 a-clean-635.txt 至组操作结束。固定版通过 SCM 组和行内操作，采集英文对话框和 Git/API 读数。Alula 隔离 Release 工作台通过同一组命令与实际对话框按钮操作，采集截图。按初始、混合取消、仅还原已跟踪、单项清理、剩余整组顺序逐步回读。锁定场景两次永久删除确认均取消。
4. 用 Windows Shell 回收站命名空间按本次夹具原目录过滤，核对原始路径、数量和文件名。分别用 git status --porcelain --untracked-files=all -z、ls-files -s、读取原文件及链接状态、逐文件哈希核对结果。
5. `cargo test -p editor-git --test clean` 的[路径测试](../../../crates/editor-git/tests/clean.rs)核对忽略规则变更、外部改写、暂存、嵌套、父目录与目录本身。构建核心后在 app 运行 `flutter test --no-pub test/parity_git_04_clean_test.dart test/parity_git_04_discard_test.dart`。[清理测试](../../../app/test/parity_git_04_clean_test.dart)覆盖混合全部处理、确认期间新增文件、单列和隐藏模式。模拟先回收成功再失败，核对二次取消、同意、文件已改写及权限拒绝。[双仓库工作台](../../../app/test/parity_git_04_discard_test.dart)覆盖仅放弃已跟踪项。

## 实测

| 操作 | 两端实测 |
| --- | --- |
| [混合清单](alula-git-clean-trash-tracked.png) | 1 个已跟踪、3 个未跟踪。取消全不变。仅放弃已跟踪更改后 tracked.txt 从 disk 还原为 index，HEAD 仍为 head。 |
| [移入回收站](alula-git-clean-trash-single.png)及[剩余组](alula-git-clean-trash-group.png) | 单项后只移入 a-clean-635.txt，整组完成后回收站内各有 3 条，含子目录 Emoji 文件及链接本身。初测 Windows Shell 未接受混合分隔符，规范化后完整复测通过。 |
| [永久删除单项](alula-git-clean-permanent-single.png)和[整组](alula-git-clean-permanent-group.png) | 确认前提示不可撤销，三条路径移除，回收站没有本次夹具的条目。 |
| [回收失败](alula-git-clean-locked-groupFallback.png)及[取消后](alula-git-clean-locked-groupFailed.png) | 首项被占用。先单项再整组，分别询问是否永久删除 1 项和 3 项。取消后均保留，Alula 另列出剩余路径和检查提示。 |
| 边界 | 三种场景均保留 folder/c.keep、nested 仓库与 inner.txt、仓库外链接目标。Git 仍能列出 nested/，它没有进入清理确认。 |

## 差异与未验证项

- 确认框额外列出相对路径和动作。Alula 保留空父目录，文件夹命令只处理可见的 Git 文件项。未验证固定版空目录回收、所有目录折叠组合、新仓库菜单条件、实际从回收站还原和回收站容量耗尽。永久删除失败为受控模拟，Windows 文件占用为实测。
- 未做 Linux/macOS 原生桌面、Snap 实机、统一字体与尺寸的像素 golden、长时压力和故障恢复。最终校验到系统文件操作之间仍有并发替换窗口，未验证恶意并发重定向父目录。P06 既有缺口及阶段审查 #710 保留。
- 普通 Release 空窗 mem-probe 每秒一次，共 30 秒。进程树 Private Bytes 峰值 233.2 MiB，末段 40% 中位数 219.1 MiB，#634 为 217.8 MiB，历史参考 189.9 MiB。启动提示 media_kit 媒体库缺失。未测大批量清理峰值。
