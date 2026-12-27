# #684 · 同步文件删除、恢复与已打开的 Git 比较

Windows x64，Git 2.56.0.windows.3，Flutter 3.50.3。将 `$ref` 指向 [Code-OSS 固定版](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e)，准备 app/native 下的 TypeScript。从仓库根执行以下命令。

~~~powershell
node tools/vscode-parity/fixtures/git-17/delete.cjs $ref
cargo test -p editor-git --test git_delete --test git_move --test discard --test runner
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_17_delete_test.dart test/parity_git_17_delete_ui_test.dart test/parity_git_17_move_test.dart test/parity_git_17_move_ui_test.dart test/parity_fs_02_test.dart test/parity_fs_03_test.dart test/parity_git_06_diff_test.dart test/parity_git_06_dirty_test.dart test/parity_git_20_runner_test.dart test/parity_git_20_lock_test.dart test/parity_git_01_refresh_test.dart test/parity_git_01_repos_test.dart test/parity_git_02_actions_test.dart test/parity_git_02_groups_test.dart test/parity_git_02_reveal_test.dart test/parity_git_02_tree_test.dart test/parity_git_03_batch_test.dart test/parity_git_03_file_test.dart test/parity_git_04_clean_test.dart test/parity_git_04_discard_test.dart test/parity_git_04_undo_test.dart test/text_diff_test.dart
~~~

Windows Flutter 定向回归 93 项通过、1 项跳过。首次工作台用例通过 git.openFile 打开未出现在变更列表中的干净文件，实际仍为无路径编辑器。改从资源管理器打开并断言测试文档内容后重跑通过。

## 固定版与实现

[夹具](../../../tools/vscode-parity/fixtures/git-17/delete.cjs)提取固定提交的命令、仓库操作和命令行生成方法，注入宿主、状态组和编辑器替身，使用实际 Git 和临时文件。另用文件系统操作复现删除和恢复，未运行完整上游桌面。Windows 夹具通过。

| 固定版入口 | 固定版语义 | Alula 行为与证据 |
| --- | --- | --- |
| extensions/git/package.json 330 和 1353、package.nls.json 39、commands.ts 1487–1521 | git.delete 贡献在命令面板，配置启用、Git 可用、有打开的仓库、当前资源为文件，无进行中的操作。显式 URI 优先，回退到活动文件。工作树、暂存、合并和未跟踪任一组命中均提示并返回。 | [工作台](../../../app/lib/workbench/workbench_page.dart)按路径找所属仓库。[删除计划](../../../app/lib/git/git_delete.dart)重新读实际状态，拒绝有更改的路径和未跟踪文件。额外要求信任、仓库没有其他写入和用户确认。 |
| repository.ts 1319–1320、git.ts 2029–2040、operation.ts 178 | 执行 Remove 操作，调用 `git rm -- 路径`。命令成功后只请求关闭相同路径、没有未保存内容的活动文档。 | [客户端](../../../app/lib/git/git_cli.dart)查询普通 stage 0 条目并携带删除凭证派发。成功后关闭原来的干净活动视图。保留草稿与其他文档，等待删除结束后再允许保存，并重新读取磁盘和 Git 状态。 |
| src/vs/workbench/contrib/files/browser/fileActions.ts 87–250 | 资源管理器考虑未保存工作副本、回收站与永久删除，确认后通过文件服务执行。文件系统删除保留索引。 | [资源管理器](../../../app/lib/workbench/explorer_delete.dart)在执行前比对普通文件类型、修改和变化时间、长度与权限。取消或检测到替换则保留编辑器。用户明确确认丢弃草稿的永久删除仍沿用 FS-02。使用原有小文件备份和不覆盖恢复。 |
| repository.ts 618–644、673–674，workbench.editor.closeOnFileDelete 默认 false | 工作树删除与暂存删除都打开只读 HEAD，外部删除后仍保留编辑器。 | 旧的工作树比较无法继续读取已删除文件，关闭该比较，保留仍有效的暂存版本。删除项可重新打开 HEAD。恢复后结束失效的已删除预览。磁盘监视器在同路径出现其他内容时标记冲突，保留未保存文本。 |

[原生写入](../../../crates/editor-git/src/write_guard/file_delete.rs)限一个仓库内普通文件。签发凭证时绑定源文件内容、身份信息、分支及索引。Git 在临时工作树副本上操作真实索引，不使用强制删除。Git 失败时不删除原文件。成功后复读原路径，验证仍匹配才移除。若此时已被外部重建，保留新文件并报告写入结果待核对，索引可能已经记录删除。[Rust 测试](../../../crates/editor-git/tests/git_delete.rs)在 post-index-change 钩子内写入替代内容，验证原路径保留替代内容。另测取消、索引锁、未提交编辑、字面路径和无凭证写入。

[Git 实仓测试](../../../app/test/parity_git_17_delete_test.dart)覆盖删除、取消暂存、从索引恢复、无效路径、过期请求和日志脱敏。[工作台测试](../../../app/test/parity_git_17_delete_ui_test.dart)覆盖命令面板、部分暂存、仅暂存、仅工作树和未跟踪文件、取消、同路径替换、撤销时的名称碰撞、原文档身份与比较。仅工作树修改删除后为工作树 D，仅暂存修改和部分暂存均为 MD，未跟踪行消失。撤销恢复原磁盘字节，各阶段均逐项核对索引。外部删除 MM 文件时有效的暂存比较仍在，重建后再打开工作树比较可见原草稿。

## Windows 桌面复测

每组从独立仓库开始。关闭签名、autocrlf 和自动保存。提交「干净 😀.txt」「子 目录/中文 😀.txt」「无关.txt」「目标/已存在.txt」，再暂存中文和无关文件的第二版，单独修改中文文件，添加未跟踪的「新建.txt」。文件含 UTF-8 BOM、13 个 CRLF 和 Emoji。每步记录 HEAD、索引条目、`git status --porcelain -z`、缓存与工作树差异、磁盘 SHA-256 和内容，另设干净对照仓库。

| 场景与步骤 | 实测 |
| --- | --- |
| 关闭自动刷新，打开[初始仓库](git-delete/case-baseline.json)的干净文件，在[命令面板](git-delete/case-filter1.png)选择 Git 删除，先[取消](git-delete/case-confirm.png)再执行 | [取消后](git-delete/case-cancel.json)两仓不变。确认后[干净视图关闭](git-delete/case-deleted.png)，[仅删除目标索引项](git-delete/case-deleted.json)，行状态为暂存 D。点击该行[查看 HEAD](git-delete/case-head.png)。对该文件执行 `git restore --source=HEAD --staged --worktree -- 路径` 并[刷新](git-delete/case-restored.png)，[复读](git-delete/case-restored.json)与基线一致。 |
| 另从[干净版本](git-delete/case-draft-baseline.json)输入「DRAFT 」不保存，再[确认 Git 删除](git-delete/case-draft-confirm2.png) | [删除后](git-delete/case-draft-removed.json)编辑器[保留文本](git-delete/case-draft-removed.png)。独占创建同名文件写入 EXTERNAL 684 并刷新，出现[冲突提示](git-delete/case-draft-recreated.png)。[磁盘](git-delete/case-draft-recreated.json)仍是外部内容，Git 同时报告暂存 D 和未跟踪的新文件。 |
| 给[干净文件](git-delete/case-readonly-baseline.json)设置 Windows 只读属性，执行同一命令 | [报错](git-delete/case-readonly-blocked.png)，[磁盘与索引](git-delete/case-readonly-blocked.json)保持不变。 |
| 开启自动刷新，从[资源管理器](git-delete/normal-menu.png)选择部分暂存文件，[确认永久删除](git-delete/normal-confirm.png)，再执行撤销永久删除 | [原状态](git-delete/normal-baseline.json) MM 变为 [MD](git-delete/normal-deleted.json)。[SCM](git-delete/normal-scm.png)保留暂存更改，索引对象 de367f3a 不变。[撤销](git-delete/normal-restored.png)后[复读](git-delete/normal-restored.json)恢复 MM，两个仓库与初始状态一致。 |

截图使用调用应用 main 的临时 Release 入口导出 Flutter 图层。已重建标准 Release，两份核心 DLL 的 SHA-256 都与 app/native 相同。构建成功，仍有 AppData 和 media_kit 警告。

## 资源和门禁

[标准 Release 空窗](git-delete/684-after.json)采样 30 秒，每秒一次，进程树 Private Bytes 峰值 235.0 MiB、尾段中位数 217.7 MiB，较[上项](git-move/683-after.json)高 4.4 MiB，较[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 38.5 MiB。空窗结果不能代表执行删除时的峰值。沿用 64 MiB 文件检查上限，临时工作树由单次命令持有，命令结束时释放。没有新增轮询或常驻缓存。

首轮全量测试中，parity_lng_12_html_editing_workbench_test.dart 在删除临时目录时报告 Windows 文件占用错误 32，发生在 close 用例清理阶段。保留原测试与断言，单独重跑该文件 4 项通过，随后重新运行全套检查。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 342 项通过、31 项忽略，Clippy 零警告，Flutter 3,804 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 44 个文件、65 个符号、3 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 固定版直接调用 Git。Alula 增加确认及临时副本、身份与权限校验，拒绝只读文件、链接和嵌套仓库越界写入。Git 钩子看到的工作树路径与直接操作不同。未逐项对齐所有菜单启用条件、Explorer 回收站失败后的重试提示以及关闭文件设置。
- 最终核对与系统删除操作之间仍有极短竞争窗口。Explorer 按文件元数据判定变化，无法区分所有保留元数据的替换。未覆盖全部文件系统、ACL、过滤器、文件占用、强杀、磁盘满与并发时序。
- Linux 与 macOS 原生桌面、上游完整桌面、IME、同尺寸截图像素对拍以及所有多视图交互尚未验证。
