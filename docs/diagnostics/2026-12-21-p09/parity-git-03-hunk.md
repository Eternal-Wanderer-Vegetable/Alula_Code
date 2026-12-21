# parity-git-03-hunk · 单个差异块暂存和取消暂存（#629）

2026-12-21，main `792a3660`，Windows x64，Git 2.56.0.windows.3。固定版 Code - OSS 1.145.0 Development 和 Alula Windows Release（Flutter 3.50.3，ABI 123）均使用隔离配置、真实仓库和系统 Git。参见[完整读数](hunk-observations.json)。

## 固定版原子映射

| 入口 | 预期与本轮处理 |
| --- | --- |
| [git.diff.stageHunk](../2026-10-27-p00/atomic-contributions.json#L1360464) | [工作区比较边栏](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2878-L2884)要求原版为 Git ~。[工具栏传入合成内容，未传参时匹配光标](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1703-L1775)。Alula 通过差异导航选中块，再由命令定位到投影前的原始行。 |
| [git.stageChange](../2026-10-27-p00/atomic-contributions.json#L1361172) | [SCM 更改标题](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2892-L2905)和[参数入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1685-L1701)选取单个 LineChange。固定版把选中行应用到原版。Alula 从工作区补丁的块首行执行，其他块保持索引内容。 |
| [git.unstageChange](../2026-10-27-p00/atomic-contributions.json#L1362593) | 固定版清单将此菜单项设为 false。[命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2148-L2190)可直接调用，反转目标索引更改并排除工作树其他更改。Alula 在暂存比较上提供反向按钮，直接反向应用选中的索引补丁。两端菜单可见性有差异。 |

## 可复测夹具

1. 初始化 main，设置 core.autocrlf=false，所有文件均用 UTF-8 LF。multi.txt 和 stale.txt 为 line 01 至 line 30，各行含换行。insert.txt 为 a、b，delete.txt 为 a、b、c、d，eof.txt 为 one、two 且末行无换行。提交。
2. 把 multi.txt 第 3 行改为 index，单独暂存。再将第 13 行改为 first 😀、第 24 行改为 second。stale.txt 仅替换第 13 行。另在 insert.txt 中间插入 insert 😀，删除 delete.txt 中间的 b、c，把 eof.txt 末行改为大写 TWO。
3. 关闭 git.closeDiffOnOperation。固定版测试扩展使用真实活动文本编辑器、行号参数和差异工具栏参数。Alula 隔离 Release 入口挂载 WorkbenchPage，使用 SCM 行回调、差异导航和 CommandService。每步记录 `git show :路径`、`git diff --cached`、`git diff`、磁盘全文及块定位。
4. 对 multi.txt 先暂存第 24 行，再暂存第 13 行。打开暂存比较，取消暂存中间一块。三个小文件分别暂存唯一修改。对 stale.txt 保存选择后外部把第 13 行改为 external，再提交旧操作。预期只改变对应索引片段，外部修改后应拒绝旧选择。
5. 运行 `cargo test -p editor-git apply_is_index_only`、`bash scripts/build_core.sh`，在 app 下运行 `flutter test --no-pub test/parity_git_03_hunk_test.dart`。[自动化](../../../app/test/parity_git_03_hunk_test.dart)实际点击内联与并排块操作并断言按钮行与上下两行的左边缘对齐，另覆盖同一 @@ 内的两处修改、中文环境下的 Emoji 路径、BOM、CRLF、空文件、零上下文及外部更新索引。

## 写入边界

[视图](../../../app/lib/git/git_diff_patch_view.dart)复用现有行投影，保留原始补丁行号。[单块重建](../../../app/lib/git/git_hunk.dart)仅保留选中行的增删前缀，将同一 @@ 内未选中的索引侧行还原为上下文，保留无换行标记，重新计算双侧计数。无有效行锚点的非空索引拒绝猜测位置。写入前重读 HEAD、文件状态、两侧资源、文本与真实补丁，工作台再核对当前预览、仓库快照和共享缓冲区。旧按钮不能对新预览执行操作。

[CLI](../../../app/lib/git/git_cli.dart)在临时目录写入单个补丁，结束时移除。[Rust 监督器](../../../crates/editor-git/src/runner.rs)只接受显式 cached 模式、固定选项、至多 8,000,000 字节的常规补丁文件，支持反向。沿用写入监督与 120 秒超时，由 Git 持有索引锁。没有增加后台轮询。投影映射随视图释放，沿用 16,384 行解析上限。

## 实测

| 步骤 | 结果 |
| --- | --- |
| [初始](alula-git-hunk-initial.png) | 已暂存第 3 行，工作区第 13、24 行对应原始补丁行号 8、17（补丁行从 0 计）。 |
| [暂存第二块](alula-git-hunk-stageChange.png) | 选 17 后索引包含第 3、24 行更改。剩余补丁只有第 13 行。再用差异导航选择第 13 行并执行 git.diff.stageHunk，剩余补丁为空。 |
| [暂存比较](alula-git-hunk-beforeUnstage.png)与[取消暂存](alula-git-hunk-unstageChange.png) | 第 3、13、24 行对应原始补丁行 7、16、25。反向操作行 16 后只剩第 3、24 行暂存，第 13 行重新出现在工作区。磁盘哈希始终相同。重新投影后补丁行 16 指向第 24 行，旧按钮持有的预览身份已失效。 |
| 纯插入、整段删除、无末尾换行 | 分别以新第 2 行、旧第 2 行和第 2 行为目标，索引与磁盘一致，eof.txt 末尾仍无换行。以上七组两端索引全文、磁盘全文、cached 和剩余补丁完全一致。 |
| [过期操作](alula-git-hunk-stale.png) | 固定版在测试扩展显式传入旧工具栏内容时仍暂存 first 😀，磁盘为 external。Alula 按 #629 要求拒绝旧选择，索引仍为 line 13，刷新后工作区显示 external。这里测的是命令参数失效，未证明固定版正常鼠标操作会产生同一竞态。 |

## 采样和未验证项

- 普通 Release 空窗 mem-probe 采集 30 秒，每秒一次。进程树 Private Bytes 峰值 233.8 MiB，末尾 40% 中位数 223.7 MiB。#628 为 224.6 MiB，历史空窗参考 189.9 MiB。启动日志有 media_kit 缺少媒体库的警告，未验证媒体功能。未测大仓库压力或长期编辑占用。
- 仅启用能从单个已跟踪文本文件的真实 Git 修改补丁定位的块。未保存缓冲区投影、二进制、冲突、改名元数据、仅模式变化和非 Git 比较不提供该操作。固定版使用编辑器光标，Alula 使用面板导航，未实现相同的编辑器选区恢复。未验证任意选区、过滤器和非 UTF-8 编码、写入派发后外部进程同时改索引的全部交错、掉电与完整异常恢复。
- 未验证 Linux/macOS 原生窗口、物理键鼠和 IME、统一字体与尺寸下的逐像素 golden。历史 P06 缺口保留，阶段审查留给 #710。
