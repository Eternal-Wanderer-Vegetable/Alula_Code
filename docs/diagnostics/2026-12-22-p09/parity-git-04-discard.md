# parity-git-04-discard · 确认并丢弃已跟踪文件的工作区修改（#634）

2026-12-22，main `2d0479c0`。Windows x64，Git 2.56.0.windows.3，Code - OSS 1.145.0 Development、Alula Windows Release（Flutter 3.50.3，ABI 123）。[实测数据](discard-observations.json)保存每步索引项、磁盘内容、porcelain 状态、确认框和缓冲区读数，并列出三次运行结束时 HEAD、索引和磁盘各文件的 SHA-256。固定版按 UTF-8 读入 BOM，Alula 的字符串解码移除 BOM，哈希直接使用原始字节。

## 固定入口及边界

| 固定版 | 行为与本票范围 |
| --- | --- |
| [git.clean](../2026-10-27-p00/atomic-contributions.json#L1363070) · [命令面板](../2026-10-27-p00/atomic-contributions.json#L1405613) · 工作树[文件](../2026-10-27-p00/atomic-contributions.json#L1469403)和[文件夹](../2026-10-27-p00/atomic-contributions.json#L1461413) | [工作树行、选区、当前资源](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2192-L2227)。相同路径去重，选中两侧只还原工作树一侧。Alula 支持行内、右键、文件夹展开和命令面板。限当前仓库。 |
| [git.cleanAll](../2026-10-27-p00/atomic-contributions.json#L1363307) · [面板](../2026-10-27-p00/atomic-contributions.json#L1405847) · [混合组](../2026-10-27-p00/atomic-contributions.json#L1457183) · [更多操作](../2026-10-27-p00/atomic-contributions.json#L1491477) | [组和已跟踪子集](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2229-L2300)。Alula 混合组行内和右键只提供已跟踪路径。未接入更多操作子菜单以及混合组中删除未跟踪文件的分支。 |
| [git.cleanAllTracked](../2026-10-27-p00/atomic-contributions.json#L1363544) · [面板](../2026-10-27-p00/atomic-contributions.json#L1406081) · [单列或隐藏未跟踪文件](../2026-10-27-p00/atomic-contributions.json#L1458123) | 工作树组的行内与右键操作。三个命令均需可用仓库。忽略、未跟踪、仅暂存、冲突项不进入本票确认清单，无新增快捷键。 |
| [确认文案](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2296-L2331) · [还原来源](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L1570-L1642) · [checkout](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2083-L2108) | 固定版传入空 treeish，实际执行 `git checkout -q -- 路径`，从索引恢复。全删除用 Restore，含修改用 Discard，多项有不可逆警告。Alula 增加相对路径、索引来源和未保存编辑说明。 |

[工作台](../../../app/lib/workbench/workbench_page.dart)在仓库级串行写入期间锁定已选资源，复核仓库、分支、状态及当前视图。[确认框和执行](../../../app/lib/git/git_discard.dart)只持有本次操作的目标、校验值和失败清单。取消不写入，成功后按路径关闭对应的工作树差异，失败逐项列明且不自动重试。[Rust](../../../crates/editor-git/src/discard.rs)通过既有命令通道对单一路径读取 ls-files --stage -z，要求 stage 0 普通文件。沿用[写入校验](../../../crates/editor-git/src/write_guard.rs)绑定工作树、路径、磁盘字节或缺失状态、索引和引用。使用 [checkout-index](../../../crates/editor-git/src/runner.rs) 将目标先写入工作树内的独立临时目录，重新核对后替换。已删除项用不覆盖现有文件的硬链接还原，临时目录随操作结束释放。逐项执行后刷新 Git 状态并核对剩余更改。没有增加常驻轮询或修改 ABI。

## 夹具与复测

1. 三个独立目录分别创建 main 仓库，关闭 core.autocrlf。a.txt 至 h.txt 各含一行，例如 `a head 😀 é`，e 后为 U+0301，UTF-8 BOM、CRLF。提交全部。把 a、b 的 head 换为 staged 并暂存，再删除 b，其余七个文件在磁盘使用 disk。初始 a 为 MM、b 为 MD、其余六项为工作树 M。两端均关闭 git.autorefresh。
2. 固定版从源代码管理行内按钮操作，多选用 Ctrl，开启自定义对话框采集英文文案、按钮和选区。Alula 隔离 Release 入口挂载工作台，打开 e.txt，经工作台命令服务传入工作树资源，执行下表并按对话框按钮。每步等待刷新，回读实际仓库与缓冲区。
3. 固定版第二次运行在整组确认期间额外以 FileShare.Read 持有 g.txt，阻止替换。Alula 在外部改写被拒绝后保持 f.txt 改动，整组再次明确确认 f、g、h 三项。固定版组内只剩 g、h。
4. `cargo test -p editor-git --test discard` 的[真实仓库用例](../../../crates/editor-git/tests/discard.rs)覆盖拒绝无校验写入、越界参数、索引改变、同状态外部改写、删除后重建、父目录消失与 Unicode 路径。构建核心后，在 app 执行 `flutter test --no-pub test/parity_git_04_discard_test.dart`。[双仓库测试](../../../app/test/parity_git_04_discard_test.dart)经过行内按钮、右键多选与整组入口，核对跨仓库参数、相邻未跟踪文件、取消、部分失败及暂存内容。另用 [widget_test](../../../app/test/widget_test.dart) 的 Git changes list 用例核对 200 像素侧栏内的空格预览、回车聚焦和 Ctrl 多选。将三个行内按钮的点击区域由每个 48 像素收至 24 像素，避免文件行中心落在按钮上。

## 预期与实测

| 步骤 | 观察结果 |
| --- | --- |
| [单项](alula-git-discard-single.png)先取消，再确认 | 固定版 Discard File 与 Cancel，提示含 a.txt。取消后逐项未变。确认后两端 a 磁盘为 staged，HEAD 仍为 head，MM → M。 |
| [删除](alula-git-discard-restore.png) | 固定版 Restore File，Alula 还原文件。b 从索引取回 staged，MD → M。 |
| [选择 c、d](alula-git-discard-selected.png) | 固定版 Discard All 2 Files 并警告不可逆。两端只恢复 c、d 至 head，e 至 h 保留。 |
| [脏缓冲区](alula-git-discard-dirty.png) | 在 e 内容前加 unsaved 和一个空格。确认后磁盘恢复 head，编辑器仍有 unsaved 与 disk。固定版随后在测试中显式从磁盘重载，Alula 保留未保存编辑并提示磁盘已变化。 |
| [确认期间另写 f](alula-git-discard-externalFailed.png) | 在确认框打开后写入 external edit 和 LF。固定版仍覆盖，Alula 拒绝旧确认并回读到外部内容。再次列入确认前保持原样。 |
| [整组](alula-git-discard-group.png)和[失败清单](alula-git-discard-groupFailed.png) | 设 g 只读。固定版替换 g、h。额外加锁后固定版报告 g 无法替换，h 已还原。Alula 对只读 g 保留 disk，列为失败，f 与 h 按本次确认还原。三次运行全程索引条目不变，最终磁盘除未加锁固定版的 g 外完全一致。 |

## 资源和未验证项

- 普通 Release 空窗 mem-probe 每秒一次，共 30 秒。进程树 Private Bytes 峰值 229.8 MiB、尾部 40% 中位数 217.8 MiB。#633 为 219.7 MiB，历史参考 189.9 MiB。启动时提示 media_kit 媒体库缺失。未测大规模还原峰值。
- 只支持能安全确认的普通路径。单个校验文件和索引上限 64 MiB。链接、子模块、复杂改名、无硬链接文件系统及特殊过滤器未做完整验证。复核与最终替换之间仍有极短的外部写入竞态，未覆盖强杀、断电、磁盘满或并发修改父目录。
- 未做 Linux/macOS 原生桌面、统一主题与几何的像素 golden、完整 IME 和键盘路径、超大组与多根压力。文件夹和非混合分组只核对接线，未做逐项实机对照。P06 既有缺口和阶段审查 #710 保留。
