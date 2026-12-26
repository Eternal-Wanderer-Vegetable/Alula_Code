# #676 · 从真实 Git 索引打开三方合并编辑器

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。将 `$ref` 指向 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，准备 app/native 的 TypeScript 后在仓库根运行。

~~~powershell
node tools/vscode-parity/fixtures/git-15/mergeeditor.cjs $ref
cargo test -p editor-git merge_stages
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_15_mergeeditor_test.dart test/parity_git_15_mergeeditor_ui_test.dart test/parity_git_15_mergeeditor_projection_test.dart test/parity_git_06_diff_test.dart test/parity_git_06_dirty_test.dart test/merge_editor_surface_test.dart test/merge_ffi_test.dart test/merge_result_session_accept_test.dart test/merge_result_session_test.dart test/workbench_merge_accept_test.dart test/workbench_merge_result_close_test.dart test/workbench_merge_editor_open_test.dart test/parity_git_15_conflictdiff_test.dart test/parity_git_15_conflictdiff_ui_test.dart test/parity_git_15_accept_test.dart test/parity_git_15_accept_ui_test.dart test/parity_git_15_markers_test.dart test/parity_git_15_markers_ui_test.dart test/parity_git_15_decorations_test.dart test/text_diff_test.dart
~~~

## 固定版入口与预期

[参考夹具](../../../tools/vscode-parity/fixtures/git-15/mergeeditor.cjs) 执行固定版 TypeScript，Git 对象、文档服务和保存使用内存替身。以下入口断言通过。

| 固定版入口 | 预期与 Alula 对应路径 |
| --- | --- |
| `extensions/git/package.json`、`src/repository.ts:518–560`、`src/commands.ts:1419–1449` | 列表点击默认打开更改。`git.openDiffOnClick=false` 和显式打开文件保留普通文本。显式 `git.openChange` 单独解析版本对。仅在 `git.mergeEditor=true` 且为 UU 或 AA 时自动进入三方，默认关闭。 |
| `src/commands.ts:842–961`、`model.ts:568–597` | `git.openMergeEditor` 隐藏于命令面板，支持本地文件 URI 或活动文本。在冲突资源的文本编辑器提供解决按钮。工作文件是唯一结果，stage 1 为 Base，默认左 Incoming 对应 3，右 Current 对应 2。rebase 反转两侧位置，首段传入标记为 Stashed changes 时显示 Stashed Changes。 |
| `src/commands.ts:3509–3523`、`repository.ts:2968–2975,3103–3104` | `git.openWorktreeMergeEditor` 供工作树迁移冲突使用，左 Workspace 对应 2，右 Worktree 对应 3。迁移标记限定当前窗口、仓库和工作区代次，无冲突时清除。 |
| `src/git.ts:1622–1664`、`fileSystemProvider.ts:159–243`、`mergeEditorInputModel.ts:296–352` | 固定版解析可用提交和改名前路径，失败回退到索引。缺失版本的文件大小可能取第一条记录，但内容不能以其他 stage 冒充。AA 允许空基线。DU、UD 只读比较 1↔3、1↔2。 |

## Alula 复测

- [读取层](../../../app/test/parity_git_15_mergeeditor_test.dart) 在真实仓库构造 UU、AA、DU、UD、rebase、stash、分离改名及二进制。Rust 只放行单个字面路径的 `ls-files -u -z` 读取。Dart 逐项核对模式、相对路径和阶段，用完整对象 ID 取 blob。缺输入、越界、链接、非 UTF-8 或 NUL 拒绝三方打开。
- [投影测试](../../../app/test/parity_git_15_mergeeditor_projection_test.dart) 将每个 Git 标记内的两侧、可选祖先及块外全文与 P04 对齐。多块中只采纳指定一块，保留另一块的原始标记，撤销和重做仍能对齐。覆盖 UTF-16、Emoji、BOM、CRLF、diff3 及缺少末换行。不匹配时保持结果不动。
- [工作台测试](../../../app/test/parity_git_15_mergeeditor_ui_test.dart) 检查普通文本到合并会话复用同一个 Rust 文档，打开没有产生脏状态。采纳后显式保存保留 CRLF，索引仍为 UU。只改写第 3 阶段且保留 UU 和原文件时，保存被拒绝，缓冲区仍为脏状态。另测 AA 空祖先、缺侧命令拒绝、两种删除方向的只读差异、迁移命令和 rebase 下的编辑器按钮。
- 每个输入及结果限 2,000,000 字节，P04 三个输入合计限 8 MiB。每个会话保留一组冻结对象和最多 4,096 段标记，分屏共享。会话关闭后解除引用，不新增轮询。保存前复查仓库、索引对象与模式、HEAD、合并或变基头、结果路径及磁盘保存点。

## Windows 实机

1. 在一次性仓库开启 `git.mergeEditor`，将 `topic` 合至 `main`。同时制造双方修改、双方新增、两种删除、二进制及同一文件向不同路径改名。打开 [UU 结果文件](git-mergeeditor/initial.png)，点击右下角“在合并编辑器中解决”，显示 Base。[三方视图](git-mergeeditor/scm.png) 从左到右为传入提交 `87011b2`、共同祖先和当前提交 `f9aac4c`，下方保留标记。
2. 点击合并更改中的 [AA](git-mergeeditor/aa.png)，中间为空。打开 [DU](git-mergeeditor/duMax.png) 和 [UD](git-mergeeditor/ud.png)，两侧均显示锁定，补丁头分别指向索引 1 和 3、1 和 2。另起仓库把 `topic` 变基至 `main`，[左右对调](git-mergeeditor/rebase.png)，仍保留原始结果。
3. 截图来自临时采集入口调用同一应用 main 后导出的 Flutter 图层。标准入口 Release 另开仓库，打开 UU 和 AA 后检查[会话分组](git-mergeeditor/groups.json)，两个文档分别保留 CRLF 和 LF，活动项是 AA。对照普通合并[打开前](git-mergeeditor/baseline.json)和[打开后](git-mergeeditor/after.json)，以及变基[打开前](git-mergeeditor/rebase-baseline.json)和[打开后](git-mergeeditor/rebase-after.json)，每组的 15 条索引对象、7 份工作文件 SHA-256、分支头及基点一致。两构建核心 DLL 与 app/native 一致。

标准空窗 Release 的[进程树 Private Bytes](git-mergeeditor/676-after.json) 每秒采样一次，共 30 秒。峰值 228.9 MiB，尾段中位数 213.7 MiB，比[前一项](git-conflictdiff/675-after.json)高 0.2 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 34.5 MiB。

本项新增 14 个 Flutter 用例。修正删除方向的补丁头后，重新执行上述定向与回归共 119 项，全部通过。首轮全量测试中，P08 语言服务生命周期测试在检查两个进程时读到三个，单独连跑三次均通过。同轮还在更换补丁表头时读到新断言和旧实现。保持最终代码不变，重新从头执行完整门禁。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 324 项通过、31 项忽略，Clippy 零警告，Flutter 3,676 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 30 个文件、117 个符号、6 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险高。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

### 12 月 27 日的 CI 阻塞

[PR #783 首次运行](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/51974370310) 的分片 2 下载构建产物超时，同一提交重跑后恢复。分片 7 [首次](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/51974370310/job/160696816999)和[重跑](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/51974370310/job/160700239052)都在检出回归用例等待第一条历史行时超时。Windows 单跑 5 项通过。日志不能判定提交图内部丢失该行的原因。

[检出测试](../../../app/test/parity_git_09_checkout_test.dart) 先确认 older 历史已加载，等切回 main 的命令完成和工作集恢复，显式请求刷新提交图，同时要求父提交及新 HEAD 可见，再输入未保存文本。保留右键检出、取消、保留修改、真实 HEAD 和磁盘断言，没有放宽原有等待上限或改动产品检出逻辑。

同步后，Windows 检出及本项定向用例 19 项通过，重跑完整门禁仍为 Rust 324 项通过、31 项忽略，Flutter 3,676 项通过、13 项跳过，Clippy、静态分析及格式检查通过。仅针对这次追加提交，GitNexus 全量变更分析覆盖 4 个文件、8 个符号，未匹配到执行流程，无 partial 或 truncated 标记，风险低。

## 差异和未验证项

- Alula 始终读取精确索引对象，标签附可用提交或对象短 ID，未列所有引用名。多个路径上各自不全的改名冲突不猜测来源。仅完整解析的标记显示按钮。对无法与 Rust 投影逐段对齐的标记、已手改的结果或缺一侧的三方请求保留原文并提示。固定版模型可在建立时保存，Alula 打开不写盘。
- 本次仅绑定已有合并会话。显式保存不会顺带暂存、提交或继续变基。最终检查与原子写入之间仍有其他进程改写的竞态。工作树迁移方向用命令测试，未在桌面完整执行迁移失败再解决的链路。
- 固定版夹具不含真实桌面渲染。Linux、macOS 桌面、同 DPI 字体的逐像素比较、辅助窗口、完整输入法、强杀和磁盘满场景均未实测。
