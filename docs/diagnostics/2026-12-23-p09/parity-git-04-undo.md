# parity-git-04-undo · 撤销上次提交并恢复 SCM 输入（#648）

2026-12-23，基于 main `1f4be30b`。Windows x64、Git 2.56.0.windows.3，固定版 Code - OSS 1.145.0 Development，Alula Flutter 3.50.3 Windows Release，ABI 124。[双仓数据](undo-observations.json)含 9 个场景的 18 对前后快照、对话框、引用变动、锁、命令摘要与内存采样。8 个场景的仓库结果与草稿一致，另一个在合并确认期间模拟外部更新，Alula 停止并保留了外部提交。

## 入口和行为

| 固定版 Git 扩展 | Alula |
| --- | --- |
| [命令面板](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L1468-L1471)、[提交菜单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2956-L2959)、[git.undoCommit](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2787-L2815) | [工作台](../../../app/lib/workbench/workbench_page.dart)在仓库可用时注册命令。没有 HEAD 时直接调用提示不可撤销。[下拉菜单](alula-git-undo-menu.png)仅在有提交且仓库可写时启用该项。没有新增快捷键或开关。合并提交需显式确认，无额外上游确认。 |
| [读取说明](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L3397-L3405)并[去掉末尾一个换行](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L945-L977) | [撤销操作](../../../app/lib/git/git_undo_commit.dart)按完整提交 ID 读取父链及正文。成功后回填，原草稿放入当前仓库的有界输入历史。后来的输入或切仓不会被异步结果覆盖。浏览历史期间或无法容纳原文的超长输入先停止。 |
| [有父提交时软重置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2380-L2383) | 由 Git 以预期旧 ID 更新当前引用到该 ID 的第一父提交，保留索引、磁盘和打开文档。与固定版 reset --soft HEAD~ 的区别是不会随移动后的 HEAD 重新选择父提交，也不更新 ORIG_HEAD。[Rust](../../../crates/editor-git/src/write_guard.rs)约束目标为选中分支或分离的 HEAD，禁止删除分离的 HEAD。 |
| [首个提交删除引用](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2255-L2258)并[取消暂存](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2393-L2411) | 检查真实提交头排除浅克隆边界，预检索引锁、另行暂存和路径。使用旧 ID 校验后删除当前分支引用，复查分支仍未产生新提交及索引不变，再用单次按字面路径取消暂存。拒绝目录、链接祖先、异常路径和超过 24,000 单位的参数预算，保留首个提交。首轮临时构建用目录路径取消暂存被写入保护拒绝，改为具体文件路径后从头复测。 |

## 复测步骤与结果

1. 两端各创建 left、right 两个 main 仓库，禁用系统和全局配置。作者与提交者为 `SCM Fixture <fixture@example.invalid>`，时间固定为 `2026-01-02T03:04:05Z`。关闭 core.autocrlf、commit.gpgsign 和 git.autorefresh。左仓初始无 HEAD，右仓按 [#645](parity-git-05-hooks.md) 的右仓配置保留暂存 other 和 right draft。固定版通过临时扩展和 CDP 操作，Alula 临时入口驱动真实工作台命令和按钮。
2. 按下表顺序准备左仓，文件内容均以 LF 结尾。每次刷新后将草稿设为 draft、空格及场景编号，调用 git.undoCommit。读取本地分支、上游跟踪引用、父链、提交和索引树、状态、文件各层、活动缓冲区和输入。比较时仅统一草稿与文档换行。Report 是最近一次引用写入记录，取消时可能保留前次值，截图也可能含旧通知。
3. 操作均在隔离仓库进行。upstream 使用本地仓库作为模拟远端并写入跟踪引用，不发起网络推送。locked 仅在测试仓库独占创建 main.lock，读取仍为 sentinel 后由夹具移除。右仓 HEAD、暂存状态和草稿均未变。

| 场景 | 夹具与预期 | 实测 |
| --- | --- | --- |
| [unborn](alula-git-undo-unborn.png) | 空仓库不可撤销 | 固定版警告，Alula 提示没有可撤销的 HEAD，保留输入。 |
| [root](alula-git-undo-root.png) | 提交 tracked.txt 的 seed，消息 root 😀、空行及 body | 5d56ef45 回到无 HEAD 的 main，索引为空，文件变为未跟踪，说明回填。 |
| [ordinary](alula-git-undo-ordinary.png) | 重新提交 seed 为 base，再提交 second | 8e0fe597 回到 70474885，second 仍在索引和磁盘，回填 ordinary 😀 与正文。 |
| [partial](alula-git-undo-partial.png) | 将 second 提交为 partial 😀 与正文，暂存 tracked.txt 的 index 和 other.txt 的 extra，磁盘改成 disk。新建未跟踪 new.txt，在编辑器首行插入 unsaved 😀 | 4433502d 回到 70474885，索引树仍为 5853d1fe。other.txt 暂存，tracked.txt 同时有暂存和未暂存变化。磁盘为 disk，编辑器仍有未保存首行。快照后恢复夹具编辑器到磁盘内容再关闭。 |
| [cancel](alula-git-undo-prompt.png)、[merge](alula-git-undo-merge.png) | 提交当前 disk 及 other.txt，side 分支提交 side.txt，main 提交 tracked.txt 的 main，再以 --no-ff 合并。先取消，再同意 | 取消保留 03536cfa 及草稿。确认后回到第一父提交 edebe736，side.txt 仍暂存，回填 merge 😀 与正文。 |
| [upstream](alula-git-undo-upstream.png) | 提交 side.txt 为 published，令 origin/main 指向该提交，配置上游 | 无确认，本地从 7eac780f 回到 edebe736，跟踪引用仍为 7eac780f，索引未变。 |
| [locked](alula-git-undo-locked.png) | 再提交为 locked，预置分支锁 | 两端都保留 f068bb7f、索引树、文件、锁内容和 draft locked。固定版显示原始错误，数据中以占位符替换绝对路径。Alula 提示引用被锁定。 |
| [moved](alula-git-undo-moved.png) | 再合并 side，确认框打开时用 commit-tree 生成同树的新提交 external，以 update-ref 核对旧值后推进 HEAD，随后同意撤销 | 固定版从 710ba9b1 回退至 a756aa59，回填 second merge。Alula 停止，保留外部 710ba9b1 和 draft moved，提示状态已变化。 |

[工作台测试](../../../app/test/parity_git_04_undo_test.dart)另验证草稿历史前后切换、首个提交后的部分暂存保护、索引锁、含空格和方括号的中文 Emoji 路径及合并竞争。[Rust 测试](../../../crates/editor-git/src/runner.rs)覆盖目标分支、第一父提交和分离状态的参数约束。

撤销只在调用期间保留提交与索引快照，无新增常驻服务。恢复普通 Release 入口后使用 [mem-probe](../../../tools/mem-probe) 每秒采样空窗进程树，共 30 秒。Private Bytes 峰值 235.3 MiB，末段 40% 中位数 221.3 MiB，#647 为 219.7 MiB，历史基线为 189.9 MiB。启动报告 media_kit 媒体库缺失。

## 未验证项

引用删除与首个提交的取消暂存是两个 Git 操作。若中间遭遇故障，可能已删除引用而尚未取消暂存，工作台提示核对结果。未验证所有外部竞争时序、强杀、磁盘满、重写引用的钩子、实际远程服务、浅克隆与分离 HEAD 的原生交互、Linux/macOS 原生桌面、逐像素 golden、物理 IME 和媒体播放。阶段审查留给 #710。
