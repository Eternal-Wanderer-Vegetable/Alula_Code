# #683 · 同步重命名和跨目录移动后的 Git 状态

Windows x64，Git 2.56.0.windows.3，Flutter 3.50.3。将 `$ref` 指向 [Code-OSS 固定提交](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e)，在 app/native 下准备 TypeScript。从仓库根目录执行以下命令。

~~~powershell
node tools/vscode-parity/fixtures/git-17/move.cjs $ref
cargo test -p editor-git --lib file_move
cargo test -p editor-git --test git_move --test discard --test runner
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_17_move_test.dart test/parity_git_17_move_ui_test.dart test/parity_git_01_refresh_test.dart test/parity_git_01_repos_test.dart test/parity_git_02_actions_test.dart test/parity_git_02_groups_test.dart test/parity_git_02_reveal_test.dart test/parity_git_02_tree_test.dart test/parity_git_03_batch_test.dart test/parity_git_03_file_test.dart test/parity_git_04_clean_test.dart test/parity_git_04_discard_test.dart test/parity_git_04_undo_test.dart test/parity_fs_06_filter_sort_test.dart test/parity_src_02_ignore_test.dart test/parity_src_08_changed_test.dart test/parity_lng_09_save_workbench_test.dart test/parity_git_15_complete_ui_test.dart test/text_diff_test.dart test/parity_git_17_ignore_test.dart test/parity_git_17_ignore_menu_test.dart test/parity_git_17_ignore_ui_test.dart test/parity_fs_03_test.dart
~~~

Windows 定向测试中，Rust 8 项通过，Flutter 125 项通过、2 项跳过。

## 固定版入口与行为

[对照夹具](../../../tools/vscode-parity/fixtures/git-17/move.cjs)检查固定提交和命令贡献，提取并执行 TypeScript 方法。宿主、计时器、文档及输入框用替身，磁盘和 Git 使用临时仓库。Windows 运行通过。

| 固定版入口 | 预期行为 | Alula 和用例 |
| --- | --- | --- |
| extensions/git/package.json 的 git.rename、package.nls.json 的 Rename、src/commands.ts 1460–1485 和 5527–5550 | 仅命令面板。启用 Git、Git 可用、活动文件属于打开的仓库且没有进行中的操作。使用显式 URI 或活动文件，显示仓库相对路径，选中文件名及扩展名。取消或去掉首尾空白后为空则返回。 | [工作台](../../../app/lib/workbench/workbench_page.dart)注册「Git: 重命名」，按源文件查找已打开的仓库。[输入框](../../../app/lib/workbench/quick_input.dart)接受 UTF-16 初选范围。[工作台测试](../../../app/test/parity_git_17_move_ui_test.dart)从 F1 进入，核对带 ZWJ 的文件名、显式 URI、取消和冲突。 |
| extensions/git/src/repository.ts 1758–1759、git.ts 2245–2247、operation.ts 的 Move | 执行 git mv，即使关闭 git.autorefresh 也更新状态。成功后要求关闭当前编辑器，再在活动组打开目标。夹具让关闭操作返回 false，仍收到打开请求，未要求预存草稿。 | [移动计划](../../../app/lib/git/git_move.dart)和 [Git 客户端](../../../app/lib/git/git_cli.dart)核对前后索引模式、对象和阶段。[Rust 写入校验](../../../crates/editor-git/src/write_guard/file_move.rs)限定单个已跟踪普通文件及两个字面路径，执行 `git mv -- 源 目标`。移动成功即记录，后续读取失败仍让文档跟随，禁止重放。 |
| fileActions.ts 997–1026、1219–1231，bulkFileEdits.ts、workingCopyFileService.ts 398–446、textFileEditorModelManager.ts 201–335 | Explorer 经文件服务移动。保留未保存内容与编码，在新路径恢复。Git 索引不动。repository.ts 3339–3370 的自动刷新受配置、焦点和空闲状态约束。 | 资源管理器重命名和移动复用路径重绑定。关闭失效的工作树比较，保留仍有效的旧路径暂存比较。测试在关闭自动刷新后显式刷新，检查旧路径 MD 和新路径 ??，另在嵌套仓库核对剪切粘贴与保存。 |
| 已暂存后继续编辑的文件 | Git 根据 HEAD 与索引决定是否识别为重命名，工作树和未保存文本各自独立。 | 显式移动期间占住相关文档的保存操作。成功后复用 Rust 文档和撤销历史，按返回的状态重建比较。[工作台测试](../../../app/test/parity_git_17_move_ui_test.dart)逐字检查暂存比较的 HEAD 和索引、工作树比较的索引和草稿，保存后撤销回移动前的磁盘内容。 |

[Git 测试](../../../app/test/parity_git_17_move_test.dart)覆盖过期凭证、写入竞争、索引锁、移动后读取失败和分仓边界。[Rust 用例](../../../crates/editor-git/tests/git_move.rs)覆盖链接工作树、伪造工作树指向、路径越界和取消。实测发现目标的父目录若在索引中仍是一个文件，直接 git mv 可能移除它的暂存内容。写入前检查完整的有界索引投影，拒绝目标自身、父路径和子路径的冲突，包含非 UTF-8 子路径。

## Windows 桌面复测

新建 main 仓库 repo 和独立的 other，关闭 autocrlf、自动保存和签名。在 repo 提交「子 目录/中文 😀.txt」、Case.txt、「无关.txt」和「目标/已存在.txt」。文件使用 UTF-8 BOM 和 CRLF，首行 MOVE683 加空格和版本标记（源文件依次为 HEAD、index、working，无关文件为 unrelated HEAD 和 unrelated staged，另两个文件为 case 和 collision），后接 12 行「中文 😀 — stable line」。将源文件与无关文件的第二版一起暂存，再修改源文件的工作树版本。每组从独立仓库开始。每步用 `git status --porcelain -z`、`git ls-files --stage -z`、HEAD、磁盘 SHA-256 和文件内容交叉核对两个仓库。

| 操作 | 结果 |
| --- | --- |
| 禁用自动刷新，打开[初始状态](git-move/normal-baseline.json)，输入「DRAFT 」但不保存，从 [SCM](git-move/normal-scm.png) 打开命令面板并选择 Git 重命名 | [选区](git-move/normal-selected.png)保留父目录。按 [Esc](git-move/normal-cancelled.json)，重试[已有文件](git-move/normal-blocked.png)和[跨仓路径](git-move/normal-outside.png)，[碰撞](git-move/normal-blocked.json)与[越界](git-move/normal-outside.json)均未改变两端索引、磁盘和 HEAD。 |
| 同一草稿改到「目标/改名 😀.txt」，再从文件菜单保存 | [工作台](git-move/normal-renamed.png)保留草稿并显示暂存 R、工作树 M。[两端记录](git-move/normal-renamed.json)显示 HEAD 源对象 58e85366，目标暂存对象 8e57000e，磁盘对象 bb3c79c2，无关暂存对象 096ed4fb。[保存后](git-move/normal-saved.png)仅[新路径内容](git-move/normal-saved.json)变为 9558a76e，仍有 BOM 和 13 个 CRLF。 |
| 从[独立夹具](git-move/case-baseline.json)把 Case.txt 改为 case.txt | [界面](git-move/case-result.png)与[实际路径](git-move/case-result.json)均使用小写。暂存对象 badb9d68 不变，原 MM 文件未被改动。 |
| 启用自动刷新，打开[双根工作区](git-move/cross-baseline.json)，首行输入[未保存内容](git-move/cross-dirty.png)，在资源管理器中重命名为「跨仓.txt」 | [改名](git-move/cross-explorer.png)后旧路径 MD、新路径未跟踪。[两个索引](git-move/cross-explorer.json)保持原样，磁盘没有草稿前缀。 |
| 剪切新文件并粘贴到 other 根目录，再保存 | [SCM 跟随至 other](git-move/cross-changes.png)，[状态](git-move/cross-pasted.json)为 repo 旧路径 MD、other 新路径 ??。[保存](git-move/cross-saved.png)后仅[目标](git-move/cross-saved.json)包含「UNSAVED 」前缀。两仓 HEAD、索引均未变化。 |

截图来自临时 Windows Release 入口，调用应用 main 后导出 Flutter 图层。已重新构建标准 Release，标准版和截图版的核心 DLL 与 app/native 的 SHA-256 一致。构建成功，仍有 AppData 和 media_kit 警告。

## 资源和门禁

[标准 Release 空窗](git-move/683-after.json)采样 30 秒，每秒一次。进程树 Private Bytes 启动峰值 228.4 MiB，尾段中位数 213.3 MiB，较[上一项](git-ignore/682-read.json)低 4.7 MiB，较[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 34.1 MiB。空窗数据无法衡量移动瞬间开销。沿用现有 Git 进程监督和输出上限，不新增轮询，写入占用随命令结束释放。索引投影超过 4 MiB、源文件超过 64 MiB 时拒绝显式移动。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 338 项通过、31 项忽略，Clippy 零警告，Flutter 3,794 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 41 个文件、80 个符号、16 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险极高。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- Alula 在可信工作区按源路径选仓，按仓库串行写入。保护现有编辑器和未保存文档，不复现固定版的关闭确认流程。仅支持普通文件，禁止链接、覆盖、跨仓 Git 写入和不存在的目标目录。Explorer 允许工作区内跨根移动。未完全对齐多仓选择、全部菜单禁用条件、文件事件延迟与宿主错误提示。
- 最后一次检查与 Git 实际写入之间仍可能有外部进程改变文件。未覆盖所有并发、断电、磁盘满、强制终止、子模块或跨卷移动场景。
- 固定版完整桌面、Linux 与 macOS 原生交互、IME、同尺寸像素对拍和全套多视图场景保留未验证。
