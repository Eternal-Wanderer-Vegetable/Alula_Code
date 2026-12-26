# #677 · 完成合并并核实保存、暂存与未解决状态

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。将 `$ref` 指向 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，准备 app/native 的 TypeScript，在仓库根运行以下命令。

~~~powershell
node tools/vscode-parity/fixtures/git-15/complete.cjs $ref
cargo test -p editor-git merge_hash
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_15_complete_test.dart test/parity_git_15_complete_ui_test.dart test/parity_git_15_complete_manual_test.dart test/parity_git_15_mergeeditor_test.dart test/parity_git_15_mergeeditor_ui_test.dart test/parity_git_15_mergeeditor_projection_test.dart test/parity_git_06_diff_test.dart test/parity_git_06_dirty_test.dart test/merge_editor_surface_test.dart test/merge_ffi_test.dart test/merge_result_session_accept_test.dart test/merge_result_session_test.dart test/workbench_merge_accept_test.dart test/workbench_merge_result_close_test.dart test/workbench_merge_editor_open_test.dart test/parity_git_15_conflictdiff_test.dart test/parity_git_15_conflictdiff_ui_test.dart test/parity_git_15_accept_test.dart test/parity_git_15_accept_ui_test.dart test/parity_git_15_markers_test.dart test/parity_git_15_markers_ui_test.dart test/parity_git_15_decorations_test.dart test/text_diff_test.dart test/parity_git_20_output_test.dart
~~~

## 固定版入口与预期

[固定版夹具](../../../tools/vscode-parity/fixtures/git-15/complete.cjs) 执行指定提交的 TypeScript。文档、宿主对话框、磁盘、Git 调用及重试等待使用替身。一次准备两个冲突文件，在第一个文件构造两处冲突。下表所列入口断言通过。

| 入口 | 固定版行为 |
| --- | --- |
| `src/vs/workbench/contrib/mergeEditor/browser/commands/commands.ts:620–663` | 编辑器命令 `mergeEditor.acceptMerge` 从 F1 或 Ctrl/Cmd+Enter 触发。在有未处理块时先确认，接受结果后关闭当前编辑器。该命令自身不暂存。 |
| `view/viewModel.ts:143–186`、`mergeEditorInputModel.ts:418–421` | 单块手改可计为已处理，支持撤销。多块改写不直接清零。关闭冲突结果另有确认和保存路径。 |
| `extensions/git/package.json:937,2842`、`src/model.ts:830–839` | Git 完成按钮只对合并结果及所属仓库冲突组中的路径显示。 |
| `extensions/git/src/commands.ts:1837–1860`、`src/git.ts:2011–2027` | `git.acceptMerge` 取活动合并页结果，忽略额外传入的 URI。编辑器报告成功后对结果执行单路径 add，成功后显示源代码管理。 |

## Alula 复测

- [工作台](../../../app/test/parity_git_15_complete_ui_test.dart) 同时制造两个 UU 文件，关闭自动刷新。选中一块后取消，文档保持脏状态，磁盘和全部索引对象不变。再次确认保留另一块时，第 0 阶段包含剩余标记。传入其他 URI 仍只处理活动结果。改写最后一块后执行编辑器完成命令无提示，文件按 CRLF 保存，索引仍为 UU。
- [手动编辑](../../../app/test/parity_git_15_complete_manual_test.dart) 以 UTF-16 比较最后一次投影与实际文本。单块完整替换、块外文本一致且无残留标记才减少一块。跟踪撤销及重做，拒绝用过期范围继续替换。仅 Git 标记会话采用此规则。
- [Git 客户端](../../../app/test/parity_git_15_complete_test.dart) 比较保存内容与实际字节，包含 BOM、换行和 Emoji。检查原始索引和合并头，用 `git hash-object -- <path>` 取得经 Git 归一化的预期对象。[Rust 写保护](../../../crates/editor-git/src/write_guard.rs) 将读取前后的文件、索引和 HEAD 状态绑定到同一路径的字面 add。只允许单个普通文件，拒绝链接、越界、额外参数和写对象选项。
- 暂存后重新检查磁盘、`git ls-files -u`、`:0:<path>`、合并头及状态。即使采纳当前侧后状态行消失，仍核对实际对象。使用真实仓库覆盖暂存前磁盘变化、外部解决、暂存后替换对象和索引锁。Git 失败时保留已落盘结果，刷新 SCM，避免把关闭编辑器当作合并成功。没有自动创建提交或执行继续变基。

## Windows 实机

1. 在一次性仓库配置 `core.autocrlf=false`、`merge.conflictStyle=merge`、`git.mergeEditor=true`，关闭自动保存和自动刷新。用 [BASE、OURS、THEIRS 的索引及原始文件](git-complete/baseline.json) 复现两个 UU 文件，首文件两处改动中间隔 7 行，次文件一处改动。三次独立建仓的基线文件 SHA-256 相同。
2. 从[合并编辑器](git-complete/merge.png)选择第一处 Incoming，点击完成，见[未决确认](git-complete/prompt.png)。点击继续合并，[两份文件与六条未合并记录](git-complete/cancelled.json)均未变。第二处选择 Current，[未决数归零](git-complete/resolved.png)。点击完成后[回到 SCM](git-complete/completed.png)，暂存区与冲突组各一项。[结果对象](git-complete/completed.json)为 `777e5813`，包含 THEIRS-1 和 OURS-2，无残余标记。
3. 重建相同仓库，采纳全部 Incoming，创建临时 `.git/index.lock` 后点击完成。[错误消息](git-complete/locked.png)显示文件已保存且未能确认暂存。[复查磁盘和索引](git-complete/locked.json)确认文件已写入、锁仍在、两个文件依然为 UU。
4. 标准入口 Release 在新仓库只采纳第一处 Incoming，选择“仍有冲突也完成合并”。[结果对象](git-complete/retained.json)为 `f6006707`，和磁盘字节一致，保留第二处完整标记。次文件仍有三个索引对象，各轮的 HEAD、MERGE_HEAD、次文件内容和阶段均保持不变。
5. 截图来自临时入口调用同一个 main 后导出的 Flutter 图层。两次 Release 构建和 app/native 的核心 DLL SHA-256 相同。标准空窗 Release 用 [mem-probe](git-complete/677-after.json) 每秒一次采样 30 秒，进程树 Private Bytes 峰值 232.0 MiB，尾段中位数 216.9 MiB，比[前一项](../2026-12-26-p09/git-mergeeditor/676-after.json)高 3.2 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 37.7 MiB。此为空窗单次观测，无法归因到合并操作。

新增 17 项 Flutter 测试，定向与回归共 139 项通过。通过工作台的 `beforeDocumentWrite` 注入一次 SaveFailed，实际断言错误通知、编辑器脏状态、未改写的磁盘和两个 UU，随后重试成功。确认期间由外部 `git add` 解决的路径保留其原有暂存对象，另测磁盘改写后不覆盖外部文件。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 325 项通过、31 项忽略，Clippy 零警告，Flutter 3,693 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 28 个文件、59 个符号、6 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险高。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与输入路径仍为极高风险。

## 差异和未验证项

- 固定版夹具中，第二次取消关闭未传回 Git 命令，保存返回 false 时甚至可能暂存旧内容。这里使用一次未决确认，保存、文档版本与关闭均成功才继续。外部解决时停止并重新读取。固定版的持续索引锁会尝试 11 次，Alula 报告当前结果，刷新后由用户决定是否重试。
- 手写多个冲突块或留有疑似标记时采用保守提示。输入仍限 UTF-8 和 2,000,000 字节，手动编辑超过检查上限时不能确认暂存。写前检查与 Git 写入之间仍可能有其他进程改写，写后不确定时不会自动回滚他人修改。
- 未实测固定版完整桌面、Linux 或 macOS 桌面、复杂自定义 clean 过滤器、崩溃恢复和输入法组合期间切换窗口。
