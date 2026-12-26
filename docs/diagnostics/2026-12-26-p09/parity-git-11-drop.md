# #668 · 确认删除指定储藏或清空储藏列表

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。用 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 检出目录作为 `$ref`，准备项目固定版本的 TypeScript 服务。

~~~powershell
node tools/vscode-parity/fixtures/git-11/drop.cjs $ref
cargo test -p editor-git
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_11_drop_test.dart test/parity_git_11_drop_ui_test.dart test/parity_git_11_apply_test.dart test/parity_git_11_apply_ui_test.dart test/parity_git_11_stash_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_test.dart test/parity_git_11_stashview_ui_test.dart test/parity_git_07_multidiff_test.dart
~~~

## 固定版入口与对照

[固定版夹具](../../../tools/vscode-parity/fixtures/git-11/drop.cjs) 实际执行 `extensions/git` 的 TypeScript 命令、错误分发、仓库实现和刷新监听。宿主及两个 Git 仓库用替身模拟。四个入口、取消、重排、锁失败、刷新与关页断言通过。

| 场景 | 固定版位置 | 固定版行为 |
| --- | --- | --- |
| 选择一条 | `src/commands.ts` 4638–4648、4685–4698 | `git.stashDrop` 先选择，模态确认显示储藏说明，取消不写入。 |
| 所有条目 | 同文件 4650–4671 | `git.stashDropAll` 先取数量，空仓提示。确认列出数量，区分单复数，警告清理后可能无法恢复。 |
| 只读差异页 | 同文件 4673–4683、4724–4752 | `git.stashDropEditor` 从 URI 获取仓库和序号，只有确认且删除成功才关闭当前页。 |
| 仓库列表 | 同文件 5391–5404 | `git.repositories.stashDrop` 解析行序号，确认显示行名，不自动关闭已打开的页。 |

入口声明及菜单见 `package.json` 847–864、1120、1669–1679、2163、2783、3176–3182。命令面板与储藏菜单提供单删和清空，储藏行与编辑器标题提供单删。写入见 `src/git.ts` 2790–2809、`src/repository.ts` 2712–2714、2863–2901、2987–3007 和 `src/artifactProvider.ts` 109–117。固定版按位置调用 `stash drop` 或 `stash clear`，成败均刷新。模拟确认期间在列表顶部插入一项，单删从预期的第二项变为原第一项，清空从确认的 2 条变为实际删除 3 条。

## 真实仓库复测

[集成测试](../../../app/test/parity_git_11_drop_test.dart) 创建两个不同路径、同名、同储藏对象 ID 的仓库，保留既有暂存、工作树及未跟踪改动。4 项通过。

- 只允许在生成确认数据的仓库执行，单删选中的中间项后重新读取剩余两项，清空仅影响本仓库。取消以及持有 `.git/refs/stash.lock` 时拒绝写入，锁的内容不变，解锁后重新确认可执行。
- 确认期间删除中间一项，或重排底部两项并保留同样的顶端和总数，两种操作都拒绝继续。逐次核对 Git 实际顺序，核对 HEAD、暂存区、工作树、未跟踪文件和日志脱敏。

[工作台测试](../../../app/test/parity_git_11_drop_ui_test.dart) 打开两条储藏，取消保留两页，编辑器入口成功仅关闭对应页。仓库行成功就地更新，不关闭已打开的快照。清空确认期间重排保持顶端与数量，再确认前不得执行，重新确认后应清空并保留已打开页。

## Windows 桌面验证

Release 与测试使用相同核心库，SHA-256 为 `726df0a2bb12f04c8cc43614ac051d3894c52e12bf53ab819840f0b36fcdca65`。关闭自动刷新，打开同一目录下两个独立的 main 仓库 A 和 B。各提交一个含 BOM、CRLF 和 Emoji 的文档，再在 A 先后储藏两个版本，B 储藏一个版本，全部使用相同说明“同名储藏 😀”。分别修改并暂存 `staged.txt`、修改 `working.txt` 并新增未跟踪的 `untracked.txt`。打开 A 的文档，进入[储藏菜单](git-drop/menu.png)。

| 操作与界面 | A 的储藏，从新到旧 | B 的储藏 | 磁盘记录 |
| --- | --- | --- | --- |
| 开始 | 55660ce2、99ac6504 | aa94d25b | [初始状态](git-drop/before.json) |
| [清空 A](git-drop/a-clear.png) 提示共 2 条，取消 | 55660ce2、99ac6504 | aa94d25b | [取消后](git-drop/cancelled.json) |
| [选中第二条](git-drop/a-picker.png)，按 [A 的路径和完整 ID 确认](git-drop/a-confirm.png) | 55660ce2 | aa94d25b | [单删后](git-drop/dropped.json) |
| 切到 B，[确认清空 1 条](git-drop/b-clear.png)，重开后为[空列表](git-drop/empty.png) | 55660ce2 | 空 | [清空后](git-drop/cleared.json) |

各次比对 `git stash list --format=%H`、`git rev-parse HEAD`、`git status --porcelain --ignored --untracked-files=all`、`git ls-files -s` 和 8 个文件的 SHA-256。只有所选仓库内已确认的储藏发生变化，工作区现有修改及索引均保持不变。

专项与回归测试 36 项通过。Windows Release 空白工作区以 1 秒间隔采样 30 秒，[进程树 Private Bytes](git-drop/668-after.json) 峰值 227.0 MiB，尾段中位数 211.8 MiB，比[上次](git-apply/667-after.json)低 7.6 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 32.6 MiB。没有测量大列表校验期间的峰值。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 319 项通过、31 项忽略，Clippy 零警告，Flutter 3,585 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 24 个文件、56 个符号、4 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 单删确认额外显示仓库完整路径、总数、序号和完整对象 ID，清空确认增加仓库路径。取消按钮默认获得焦点。工作台绑定当前仓库实例、工作区和信任状态，Rust 使用原有写入前置字段检查动作和有序对象 ID。预览限 512 条，删除校验另取最多 4,097 条，只在实际数量为 1 至 4,096 时允许提交，超过上限拒绝操作。
- 单删仍由 Git 执行 `stash drop stash@{n}`。清空内部用 `update-ref --no-deref -d refs/stash <确认的顶端对象>`，可以拒绝校验后顶端已变化的情况。没有自动回放旧确认。锁失败后要重新确认。已打开页保持只读快照，后续写入仍要求目标存在。
- 未验证固定版桌面、Linux/macOS 桌面、特殊引用存储后端及对象回收并发。校验列表与调用 Git 是两个步骤，单删在最后校验后仍有外部修改窗口。重复出现的相同对象 ID 不足以识别只改变消息或时间的变化。未做阶段复核。
