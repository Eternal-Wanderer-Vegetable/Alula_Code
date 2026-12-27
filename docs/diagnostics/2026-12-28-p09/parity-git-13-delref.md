# #699 · 明确确认并删除远端分支或标签

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3，Node v24.22.1。固定参考为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)。`$ref` 指向该提交的独立检出。仅在隔离的临时用户目录和本地仓库执行。

## 固定版入口、预期与观测

[夹具](../../../tools/vscode-parity/fixtures/git-13/delref.cjs)提取 Git 扩展的 TypeScript 命令及 Git 调用实现，替身提供 UI、事件、历史元数据和匹配器。在两个隔离的本地裸仓运行八次删除，其中四次报错。

| 固定版位置 | 预期及实测 |
| --- | --- |
| extensions/git/package.json 532、605、1489、1561、1977–1992、2056–2071、2745、3127、3213 | git.deleteRemoteBranch 和 git.deleteRemoteTag 进入面板、SCM 和仓库的分支及标签菜单。提交图 git.graph.deleteBranch 同时处理本地与远端跟踪分支，git.graph.deleteTag 仅处理本地标签。 |
| src/commands.ts 3126–3188、3292–3353，src/repository.ts 1879–1887 | 按 git.branchSortOrder 列举跟踪分支，默认按提交时间，受 git.showReferenceDetails 控制。夹具中排除了 origin/HEAD 与当前上游 origin/main，仍有 backup/HEAD。删除 backup/topic/one 后相应跟踪引用消失。图上选择 origin/graph 直接删除。 |
| src/commands.ts 3815–3877，src/git.ts 3072–3107 | 仅从有推送地址的远端中选择。单个远端直接进入标签列表，多个先选远端。ls-remote --tags 结果去除 ^{} 行并去重。删除 backup 的 release/v1 保留本地附注标签。 |
| src/git.ts 2338–2346，src/commands.ts 5561–5575、5656–5668、5689–5695 | 选择后直接执行 `push <remote> --delete <短名>`。same 同时存在分支与标签，两次都因歧义失败。origin/race 选择期间被推进后，固定版仍删除了新对象。已消失的 gone 及受钩子保护的 blocked 失败，跟踪引用仍在。四次错误均提供 Git 日志和命令输出入口。 |

## Alula 实现与复测

- [工作台](../../../app/lib/workbench/workbench_page.dart)复用远端操作的仓库选择、当前窗口、信任、写入互斥和刷新。SCM 和仓库菜单提供删除远端分支及标签子菜单。[提交图](../../../app/lib/git/git_graph_pane.dart)按选中的跟踪引用和提交进入分支确认。原有本地删除入口保持独立。
- [选择和确认](../../../app/lib/workbench/workbench_git_delref.dart)显示仓库路径、远端名称、脱敏地址、完整引用、完整对象号及本地影响。分支命中 git.branchProtection 时提醒，取消为默认焦点。取消不发送写请求。
- [Dart 客户端](../../../app/lib/git/git_remote_delete.dart)排除符号引用和当前上游。分支先查本地跟踪再核对远端。标签直接查接收端的原始对象，支持本地不存在的标签。删除成功后检查本地跟踪是否已移除。确认之后远端被替换、权限不足或钩子拒绝时分别提示，不自动重试。
- [Rust 执行层](../../../crates/editor-git/src/runner/delete_ref.rs)核对目录快照、推送目标、抓取映射与引用类型，分支另查当前上游和精确跟踪对象。只发送一个完整的删除 refspec，使用 `--force-with-lease=<完整引用>:<预期对象>` 固定确认时的原始对象，禁用随标签推送、递归及清理，根据 Git 的 porcelain 结果判定。删除与强推命令分别校验。

```powershell
node tools/vscode-parity/fixtures/git-13/delref.cjs $ref
cargo test -p editor-git --test remote delete_ref
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_git_13_delref_test.dart test/parity_git_13_delref_ui_test.dart
Pop-Location
```

| 证据 | 观测 |
| --- | --- |
| [Rust](../../../crates/editor-git/tests/remote/delete_ref.rs) | 8 项实仓用例检查同名引用、远端独有附注与 blob、对象变化、畸形请求、保护及钩子拒绝、不同地址和危险的引用映射。 |
| [Dart 客户端](../../../app/test/parity_git_13_delref_test.dart) | 9 项覆盖中文与 Emoji 名称、两个远端、原始标签对象、取消、确认后对象或当前上游变化、权限拒绝、地址差异和映射检查。 |
| [工作台](../../../app/test/parity_git_13_delref_ui_test.dart) | 7 项覆盖面板命令、SCM、仓库与图菜单、确认和取消、保护提示、提交不变但标签对象被换、分支被推进、钩子拒绝及刷新，检查两端和本地全部引用及工作树。 |

## Windows 桌面实测

在隔离的用户目录启动 Release。客户端 main 跟踪 origin/main。客户端与两个本地裸仓 origin、backup 各有 topic/one 分支及同名附注标签，分支指向 f025ebf8，附注标签为 37ba63fb。客户端同时有暂存、未暂存和未跟踪文件，git.branchProtection 设为 topic/*。通过 Windows 窗口消息操作并导出 Flutter 层截图，独立 Git 进程检查引用。临时 pre-push 钩子等待两秒，便于记录测试工作台直接启动的 Git 参数。

1. 在 [SCM 菜单](git-delref/menu.png)选择删除远端分支。[列表](git-delref/branches.png)有 backup/main 及两条 topic/one，排除当前上游和两个符号 HEAD。[确认框](git-delref/confirm.png)标明保护提示及将消失的本地跟踪引用。取消后对比[初始](git-delref/before.json)与[读回](git-delref/cancel.json)，没有变化。
2. 在临时 backup 配置 receive.denyDeletes=true。重新选择并确认，[实际参数](git-delref/denied.txt)指向 backup 的完整分支，[界面报告拒绝](git-delref/denied.png)，[读回无变化](git-delref/denied.json)。在该测试仓撤销此配置后再次手动选择，[相同请求](git-delref/branch.txt)得到[成功反馈](git-delref/branch.png)。[再次读回](git-delref/branch.json)只少了 backup 的 refs/heads/topic/one 和客户端的 refs/remotes/backup/topic/one。
3. 命令面板选择删除远端标签，选择 [origin](git-delref/dest.png) 和 [topic/one](git-delref/tags.png)。停在[原始对象确认框](git-delref/tagconfirm.png)，用独立 Git 在 origin 重建指向同一提交的附注标签，[对象改为 ee82a041](git-delref/changed.json)。按原确认框删除，[收到引用变化提示](git-delref/stale.png)，[读回仍是新对象](git-delref/stale.json)。
4. 重新进入命令，核对[新的对象号](git-delref/freshconfirm.png)。[实际参数](git-delref/tag.txt)只删除 origin 的 refs/tags/topic/one。[状态栏](git-delref/tag.png)和[最后读回](git-delref/tag.json)确认成功，origin 分支、backup 标签和本地同名分支及标签都在。七次快照的当前分支、HEAD、暂存、工作树文件和未跟踪文件哈希以及状态均无变化。

标准 Release、截图入口与 app/native 的核心库和 askpass 文件 SHA-256 分别一致。[标准 Release 空窗](git-delref/699-after.json)每秒采样，共 30 次。进程树私有字节峰值 228.0 MiB，尾段中位数 212.8 MiB，较[上项](git-force/698-after.json)低 1.5 MiB，较[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 33.6 MiB。单次空窗采样不能推断远端删除过程开销。

定向 editor-git 132 项、Flutter 207 项通过。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 418 项通过、31 项忽略，Clippy 零警告，Flutter 3,989 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 43 个文件、91 个符号、4 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 固定版使用短名并在选中后直接删除。按本票要求增加显式确认和完整引用约束，服务器端对象变化会使操作失败。git.branchProtection 是本地提醒，权限与保护的最终判定来自接收端。SCM 和仓库采用直接分支操作及标签子菜单。使用现有 Git 通知、输出及状态栏反馈。
- 只处理能核实唯一推送地址和安全抓取映射的目标。分支要求已获取、获取与推送同址，省略符号跟踪引用。远端标签可以来自单独的推送地址。列表限制为 1,024 项，超出时停止。失败或中断后不会自行重试。对象号无法区分曾被删除后又以相同对象号重建的引用。
- 实仓范围为 Windows 临时本地裸仓。未验证公网 HTTPS 与 SSH 删除、托管平台真实权限、网络中断后的最终状态、完整上游桌面、Linux 和 macOS 桌面。
