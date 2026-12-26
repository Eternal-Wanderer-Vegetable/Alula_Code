# #675 · 只读比较冲突的当前侧与传入侧

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。将 `$ref` 指向已准备 TypeScript 的 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，在仓库根目录执行以下命令。

~~~powershell
node tools/vscode-parity/fixtures/git-15/conflictdiff.cjs $ref
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_15_conflictdiff_test.dart test/parity_git_15_conflictdiff_ui_test.dart test/parity_git_15_accept_test.dart test/parity_git_15_accept_ui_test.dart test/parity_git_15_markers_test.dart test/parity_git_15_markers_ui_test.dart test/parity_git_15_decorations_test.dart test/text_diff_test.dart test/diff_view_model_test.dart test/workbench_new_editor_group_test.dart test/workbench_saved_compare_test.dart test/workbench_explorer_compare_test.dart test/workbench_clipboard_compare_test.dart test/workbench_focus_active_editor_group_test.dart
~~~

## 固定版入口与预期

[固定版夹具](../../../tools/vscode-parity/fixtures/git-15/conflictdiff.cjs) 在替身宿主内执行合并冲突扩展和工作台 TypeScript。脚本断言通过，含第二块定位、标题、关闭、旧选区、源文档丢失与内容变更。

| 入口 | 预期行为 |
| --- | --- |
| `extensions/merge-conflict/src/commandHandler.ts` 的 compare 和 `contentProvider.ts` | 当前命令使用活动选区，CodeLens 指向指定块。标题为“文件名: Current Changes ↔ Incoming Changes”。左侧用每块当前侧替换整个冲突，右侧对应传入侧。非冲突文本、单个空行、末换行按原内容保留。排除祖先。 |
| `merge-conflict.diffViewPosition` | 默认 Current，Beside 打开旁侧组，Below 先执行 `workbench.action.newGroupBelow`。组内两侧均只读。 |
| `editorOptions.ts`、`diffEditorWidget.ts`、`editorGroupView.ts` | 右侧按前面各块删去的行数折算到选中冲突的传入侧起点，居中显示。夹具中右侧第 5 行对应左侧第 4 行。关闭后回到组内前一输入，临时组为空时按配置关闭并恢复焦点。 |

## Alula 复测

- [投影单元测试](../../../app/test/parity_git_15_conflictdiff_test.dart) 比较两侧全文和各自的目标行，包含空侧、单空行、相邻块、diff3、多个祖先、中文、Emoji、BOM、LF、CRLF 和无末换行。拒绝另一次解析产生的块对象。
- [工作台测试](../../../app/test/parity_git_15_conflictdiff_ui_test.dart) 从真实 Git UU 的第二块打开 Current。两个块相隔 90 行，前一块两侧行数不同。按传入侧行号查找差异行，检查高亮落在视口中央。关闭后源文档身份、选区、焦点和干净状态均恢复，文件字节和索引不变。
- 从第二块 CodeLens 打开 Beside 和 Below，按组的实际位置断言。焦点在比较内时采纳命令不可用。回到源文件后分别编辑和采纳，旧比较保留原内容并显示过期，重新打开使用新正文。切换到另一份有相同标记的文件，旧动作不能打开比较。

## Windows 实机

1. 沿用 [#673 的普通标记和 UU 文件](parity-git-15-markers.md)。从第 8 行开始的第二段 diff3 块点击 Compare Changes，配置依次取 [Current](git-conflictdiff/compare.png)、[Beside](git-conflictdiff/beside.png)、[Below](git-conflictdiff/below.png)。标题包含源文件名，左右两侧保留普通区和所有块各自的一侧，剔除祖先。该夹具的第一段两侧各一行，第二段定位到投影后的第 4 行。
2. 让焦点回到上方文本，采纳第二段的传入侧。下方[快照已过期](git-conflictdiff/stale.png)提示出现，原比较内容未被重算或写回。图片来自临时入口调用同一应用 main 后导出的 Flutter 渲染层。
3. 标准入口构建 Release 后在新仓库将位置配置为 Below。连续两次下一处，点击第二段比较，关闭。[打开状态](git-conflictdiff/compare-group.json)含两个编辑器组，焦点在 editor-2。[关闭状态](git-conflictdiff/close-group.json)只剩 editor，源选区均为 UTF-16 [70, 70]，无脏文档。比较[初始状态](git-conflictdiff/baseline.json)和[关闭后状态](git-conflictdiff/after.json)，两个磁盘文件 SHA-256、HEAD、MERGE_HEAD、合并基点、索引与冲突三阶段不变。两构建的 Rust DLL 与 app/native 一致。

本项 9 个新增用例和相关回归共 91 项通过，覆盖 Escape、关闭按钮和关闭活动编辑器命令。标准构建空载每秒采样一次，共 30 秒。[进程树 Private Bytes](git-conflictdiff/675-after.json) 峰值 228.5 MiB，尾段中位数 213.5 MiB，比[上次](git-accept/674-after.json)低 0.9 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 34.3 MiB。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 323 项通过、31 项忽略，Clippy 零警告，Flutter 3,662 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 21 个文件、76 个符号、4 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台和命令上下文仍为极高风险，分组与焦点路径为高风险。

## 差异和未验证项

- 固定版虚拟 URI 包含原文区间，未携带源版本，重新加载可能按旧坐标读到新值。Alula 在内存中保留一份按文档身份、版本、URI 和来源组关联的不可写快照，令其过期后由用户重新打开。单窗口一次保留一个冲突比较，关闭或替换即释放，不持久化比较内容。
- 本项沿用 [#673](parity-git-15-markers.md) 的解析限制。两侧合计超过 2,000,000 个 UTF-16 码元、行差异退化或行投影超限时拒绝展示部分结果。词级预算不足时保留完整行。
- 固定版的 DOM 和组服务使用替身。未实测 Linux、macOS 桌面、远程文件系统、辅助窗口和超大冲突集合的峰值。
