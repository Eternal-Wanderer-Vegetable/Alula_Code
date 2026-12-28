# #705 · 克隆完成后在当前窗口、新窗口或工作区打开

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3，Node v24.22.1。固定参考为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)。`$ref` 指向该提交的独立检出。

## 固定版入口、预期与观测

[对照夹具](../../../tools/vscode-parity/fixtures/git-16/afterclone.cjs)从固定版提取并执行 CloneManager.doPostCloneAction 和 CommandCenter.continueInLocalClone。模拟选项、工作区、仓库列表、窗口、遥测和命令分派，核对参数和返回值。10 组完成动作、菜单条件及 4 条继续路径通过。

| extensions/git 下的固定版位置 | 预期与实测 |
| --- | --- |
| package.json 3663–3678、src/cloneManager.ts 137–191 | git.openAfterClone 默认 prompt。空窗提示打开或另开，已打开文件夹时多一个添加选项。取消不派发。always 和 alwaysNewWindow 分别传 forceReuseWindow 和 forceNewWindow，whenNoFolderOpen 只在 workspaceFolders 未定义时复用。定义为空数组时仍询问。在工作区末尾插入，不删除已有根。API 参数 none 跳过动作。 |
| package.json 78、1196–1198、1225 | git.continueInLocalClone 在命令面板恒隐藏。继续编辑会话入口要求启用 Git、Git 可用、已打开仓库且有 remoteName。普通本地窗口不满足。 |
| src/commands.ts 973–1032 | 无仓库直接返回。源码在无远端时可先发布，多个候选时选择。夹具用单个已有远端和上游 team/main，Web 返回带编码 URL 和 ref 的 URI，远程桌面另加 windowId=_blank。本地直接调用方法会请求 clone，不能据此推断本地菜单可达。 |

## Alula 实现与复测

[工作台](../../../app/lib/workbench/workbench_git_clone.dart)在普通和递归克隆成功后读取窗口配置。复用沿用工作台关闭确认，追加沿用工作区根去重，另开沿用独立窗口启动器。选择前后与未保存确认后检查工作区身份、Git 状态、物理目录、HEAD 和 config 的类型、大小及修改时间。切换或追加后再检查信任和目标是否仍在根列表中，显式选择克隆仓库。打开阶段不清理已完成的检出。

```powershell
node tools/vscode-parity/fixtures/git-16/afterclone.cjs $ref
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_git_16_afterclone_test.dart test/parity_git_16_clone_test.dart test/parity_git_16_clone_ui_test.dart test/parity_git_16_cloneprogress_ui_test.dart
Pop-Location
```

[真实 Git 与 Flutter 工作台](../../../app/test/parity_git_16_afterclone_test.dart)使用带空格的源仓、trunk 分支、中文和表情目录及二进制文件。10 项通过。另有[客户端](../../../app/test/parity_git_16_clone_test.dart)、[来源选择](../../../app/test/parity_git_16_clone_ui_test.dart)和[进度与重试](../../../app/test/parity_git_16_cloneprogress_ui_test.dart)共 7 项通过。

| 操作 | Windows 观测 |
| --- | --- |
| 空窗默认选打开，空窗 whenNoFolderOpen，多根 always | 会话只含目标根。空窗无添加按钮。活动仓库路径为新检出，分支 trunk。 |
| 单根 whenNoFolderOpen、多根 prompt 选择添加，再从工作台重复加入同一路径 | 原有根次序保留，目标在末尾仅一次，活动仓库切到目标。单根未保存编辑保留。 |
| 暂不打开、选另开、alwaysNewWindow 注入启动异常、复用时取消 | 只有另开两例向窗口启动器传目标。原窗仍在原根，未保存缓冲和磁盘内容分别保持，检出的 HEAD 与文件字节正确。 |
| always 触发未保存提示，移动目标并在同址创建空目录，再选放弃编辑 | 提示目标变化，不丢弃缓冲。移走的检出仍含原 HEAD 和字节。 |

## Windows 桌面实测

使用隔离的临时配置和带截图入口的 Windows Release。仅在该配置关闭工作区信任询问、自动刷新和自动提取，启用自动发现。通过进程定向窗口消息操作，导出 Flutter 层图像。

1. 单根中文目录打开 sample.txt。创建含单个二进制文件的本地 production 仓库，在目标父目录预建同名文件夹和 original.txt。通过源代码管理克隆到该父目录。
2. [提示实际检出目录](git-afterclone/prompt.png)为 source repo-1。选在新窗口中打开。[新窗源代码管理](git-afterclone/child.png)显示唯一活动仓库、production 分支及干净工作区。
3. [两个进程、两份独立会话及 Git 读回](git-afterclone/states.json)显示原窗保留原根和标题，新窗的根和活动仓库均为目标。独立 Git 核实分支与源提交一致，文件字节为 00EFBBBF0D0AFF，同名目录原文 user 未变。已关闭两测试窗口。

标准版、截图版和 app/native 的核心库及 Askpass 程序 SHA-256 分别一致。[标准 Release 空窗采样](git-afterclone/705-after.json)每秒一次，共 30 次。进程树私有字节峰值 232.0 MiB，尾段中位数 214.8 MiB，比[上项](git-cloneprogress/704-after.json)低 2.3 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 35.6 MiB。未测两窗并存峰值。无新增后台轮询或缓存，目录记录随单次交互释放。

Flutter 定向回归 200 项通过。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 430 项通过、31 项忽略，Clippy 零警告，Flutter 4,064 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 14 个文件、21 个符号、0 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险低。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台、工作区根和仓库选择仍有高到极高风险。零条收录流程不代表没有影响，已用真实工作台操作验证。

## 差异和未验证项

- Alula 明列“暂不打开”，展示实际目录，复用与追加后可立即选择新仓库。新窗口由工作台独立发现仓库。追加沿用当前工作台的会话根列表，不回写原 .code-workspace。目录和元数据复查可发现常见移动、替换或变化，不能保证识别完整复制且保留时间戳的目录，也不能消除最后检查后的文件系统变化。
- 本地无远程窗口提供方，不注册远程继续入口。未提供上游扩展 API 的 none 调用方式。未启动完整 Code-OSS、Web 或远程工作台。Linux 与 macOS 桌面未实测。新窗启动异常由测试注入，未人为破坏系统进程启动环境。未对比同尺寸同字体的像素差、完整 IME 与可访问性矩阵，未新增断电、磁盘满或内存压力实测。
