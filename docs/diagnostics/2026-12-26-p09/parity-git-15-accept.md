# #674 · 采纳当前、传入、双方或选中侧的冲突内容

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。将 `$ref` 指向已准备 TypeScript 的固定版 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，在仓库根目录运行。

~~~powershell
node tools/vscode-parity/fixtures/git-15/markers.cjs $ref
node tools/vscode-parity/fixtures/git-15/accept.cjs $ref
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_15_accept_test.dart test/parity_git_15_accept_ui_test.dart test/parity_git_15_markers_test.dart test/parity_git_15_markers_ui_test.dart test/parity_git_15_decorations_test.dart test/text_diff_test.dart test/find_replace_undo_test.dart test/workbench_cursor_undo_redo_test.dart
~~~

## 固定版入口与预期

[采纳夹具](../../../tools/vscode-parity/fixtures/git-15/accept.cjs) 复用[标记夹具](../../../tools/vscode-parity/fixtures/git-15/markers.cjs) 的宿主，运行 `extensions/merge-conflict/src/commandHandler.ts`、`documentMergeConflict.ts`、扩展宿主 `extHostTextEditor.ts` 和主线程 `mainThreadEditor.ts` 的 TypeScript。两个夹具均通过。编辑器模型、历史记录和多视图使用替身。

| 操作 | 固定版与 Alula 实测 |
| --- | --- |
| `merge-conflict.accept.current`、`.incoming`、`.both` | CodeLens 绑定原块，键盘命令按选区活动端取块。替换范围含尾标记及其末换行。单侧仅含一个 LF 或 CRLF 时替换为空，空格或多个换行保留。双方按当前、传入顺序原样拼接，不额外加换行，排除祖先。 |
| `merge-conflict.accept.selection` | 活动端在首个祖先或分隔起点前取当前，严格越过分隔行末取传入。祖先标题与内容、分隔整行及其末列、块外均不改正文。 |
| `merge-conflict.accept.all-current`、`.all-incoming`、`.all-both` | 整份文档一次编辑，单次撤销恢复全部冲突。固定版在一次编辑前后各设一次撤销边界。Alula 按 UTF-16 从后向前提交同一批替换，逆操作从前向后回放。 |
| `merge-conflict.autoNavigateNextConflict.enabled` | 默认关闭。开启时仅单块当前、传入、双方在采纳后继续导航。按选区和整文件不触发。 |

## Alula 复测

- [文本和选区测试](../../../app/test/parity_git_15_accept_test.dart) 用中文、BOM、Emoji、多祖先、LF、CRLF、无文件末换行和相邻冲突核对字符串及首尾位置。
- [工作台测试](../../../app/test/parity_git_15_accept_ui_test.dart) 创建真实 UU，光标在块外通过 CodeLens 采纳双方。保持磁盘字节、Git 状态与未合并索引三阶段，编辑器变脏。撤销后即便正文相同，旧按钮和排队的原参数仍然失效。
- 在两个视图中连续采纳当前、传入，再连续撤销和重做，剩余块数为 2 → 1 → 0 → 1 → 2 → 1 → 0，两个编辑器和 Rust 权威文本每步一致。另用正反向选区、祖先、分隔首尾以及三块的整文件选择核对拒绝、跳转和整批撤销。

## Windows 实机

沿用 [#673 的仓库与文件布局](parity-git-15-markers.md)。关闭自动保存，开启冲突自动跳转，每个入口使用新临时仓库。

1. 普通文件第一个块[采纳当前](git-accept/accept-current.png)，第二个 diff3 块[采纳传入](git-accept/accept-incoming.png)。检查第一段保留本地文本、第二段保留传入文本且不带祖先。第三段空侧仍待处理，光标位于第 5 行首，内部 UTF-16 偏移 35。BOM 和 CRLF 设置保留。
2. 打开另一个真实 Git 冲突文件并[采纳双方](git-accept/both.png)。当前分支文本在前，传入分支在后，两个文件均显示未保存。编辑菜单[撤销](git-accept/undo.png)恢复冲突标记、CodeLens 与未保存计数 1，[重做](git-accept/redo.png)恢复拼接正文和计数 2。
3. 临时入口调用应用 main 并导出 Flutter 渲染层。标准 Release 独立重复两文件的三次采纳。从会话读回的[编辑器正文、选区和文件属性](git-accept/edited.json)与临时入口重做后完全相同。对照[初始仓库](git-accept/baseline.json)及[编辑后仓库](git-accept/unchanged.json)，两个磁盘文件 SHA-256、HEAD、MERGE_HEAD、合并基点、4 条逻辑索引记录和 UU 三个阶段均不变。两个构建的 Rust DLL 与 app/native 哈希一致。

本项 9 个新增测试及相关回归共 96 项通过。标准 Release 空载每秒采样一次，共 30 秒。[进程树 Private Bytes](git-accept/674-after.json) 峰值 229.6 MiB，尾段中位数 214.4 MiB，比[上次](git-markers/673-after.json)高 0.2 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 35.2 MiB。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 323 项通过、31 项忽略，Clippy 零警告，Flutter 3,653 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 21 个文件、36 个符号、0 条流程，本次 detect_changes 返回未标记 partial 或 truncated，本次汇总风险低。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与冲突解析调用链仍为极高风险。

## 差异和未验证项

- 固定版已知冲突对象有一次性保护，但没有创建时的完整版本校验。Alula 在写前检查视图、版本和区块，拒绝过期操作、合成输入、只读文档以及超出撤销预算的整批替换。解析沿用 [#673 的上限](parity-git-15-markers.md)。
- 本项接入当前编辑器的七个命令。固定版另有 SCM 多资源参数路径，对照夹具覆盖该入口，本项未扩展跨文件批量编辑。只读比较归 #675。
- 未启动固定版完整桌面，未实测 Linux、macOS 桌面、系统输入法候选框或超大文档的持续操作峰值。
