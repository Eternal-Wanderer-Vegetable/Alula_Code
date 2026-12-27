# #700 · 同步分支并按设置执行提交后动作

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3，Node v24.22.1。固定参考为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)。`$ref` 指向该提交的独立检出。仅在隔离的临时用户目录和本地仓库执行。

## 固定版入口、预期与观测

[对照夹具](../../../tools/vscode-parity/fixtures/git-13/sync.cjs)运行固定版 CommandCenter、Repository、Git、操作管理、提交后命令、按钮和状态栏的 TypeScript 方法。真实 Git 访问 11 个隔离的本地裸仓。UI 事件、输入框及提交清理、状态存储、同步子进程适配和取消信号由测试宿主提供。

| 固定版位置 | 预期及实测 |
| --- | --- |
| extensions/git/package.json 741–747、1613–1617、3050–3056、3442、3589、3633、3653、3821 | 面板、SCM 与仓库的拉取推送子菜单提供 git.sync 与 git.syncRebase。窗口级 git.confirmSync 默认 true。资源级 git.rebaseWhenSync、git.followTagsWhenSync、git.rememberPostCommitCommand 默认 false，git.postCommitCommand 支持 none（默认）、push、sync。 |
| src/statusbar.ts 241–279、src/actionButton.ts 110–112、143–202、232–272 | 分支有关联上游时状态栏支持同步，SCM 主按钮在有提交差异时可切到同步。提交菜单向 git.commit 传 null、git.push 或 git.sync。git.commitAmend 忽略按钮传入的 null，走默认选择。 |
| src/commands.ts 4278–4354，src/repository.ts 2544–2605 | 普通同步可配置变基，syncRebase 总是变基。无上游走推送。只读远端跳过确认及推送。确认可取消、同意或全局不再询问。仅领先时先 pull --tags origin deploy 后 push --follow-tags origin main:deploy。仅落后时配置 fetchOnPull，先 fetch --all 后拉取，不推送。双方分叉时先 pull --tags --autostash -r，再推送到显式上游。 |
| src/repository.ts 364–410、2487–2501、3489–3528，src/operation.ts 194 | Sync 包含获取和拉取进度，supportCancellation 允许以通知取消。合并冲突留存 MERGE_HEAD 和三组索引条目。固定版选择不拉取等价变更后仍尝试推送，被拒绝。取消替换冲突标签后甚至能成功推进远端。两处在 Alula 按本票要求停止。 |
| src/repository.ts 1437–1486、src/postCommitCommands.ts 83–170、205–234 | 仅提交成功才运行一次后续命令，继续变基不执行。按钮选择先写入记忆，显式普通提交优先于配置，非按钮入口按仓库记忆、资源设置、普通提交依次取值。关闭记忆时清理。空索引提交失败没有后续操作。模拟接收钩子拒绝，提交后同步保留本地提交及合并，仍领先两次提交。 |

## Alula 实现与复测

- [工作台](../../../app/lib/workbench/workbench_page.dart)接入命令、SCM 和仓库子菜单、[按钮及状态栏](../../../app/lib/git/git_actions.dart)。[同步确认](../../../app/lib/workbench/workbench_git_sync.dart)显示目标上游、提交差异、整合方式及随附注标签选项，不再询问仅写用户的 git.confirmSync。启用 git.supportCancellation 后，拉取阶段的进度通知可停止后续步骤。推送前撤销取消入口。进度和输出中“同步更改”是整体操作，实际子命令分列。
- [GitSync](../../../app/lib/git/git_sync.dart)复用拉取与推送的配置快照和工作区写入保护。按原始领先数决定是否推送，即使拉取后追平，也有机会发送附注标签。推送锁定整合后的本地提交，显式发送到同一上游，独立的 pushRemote 不会改变目标。无上游交给普通推送的发布引导，no_push 仅拉取。合并、变基或自动储藏恢复冲突后刷新工作台并保留恢复状态。
- [提交后动作](../../../app/lib/git/git_post_commit.dart)按当前用户配置目录和仓库根保存固定枚举。关闭记忆清理选择，普通提交可显式覆盖配置。重试沿用原请求。成功后核对分支和新提交的父提交，经刷新确认 HEAD，释放本地写入占用后才派发一次推送或同步。后续失败单独报告本地提交已完成，不向用户提供重复提交重试。

```powershell
node tools/vscode-parity/fixtures/git-13/sync.cjs $ref
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_git_13_sync_test.dart test/parity_git_13_sync_ui_test.dart test/parity_git_13_sync_commit_ui_test.dart
Pop-Location
```

| 证据 | 观测 |
| --- | --- |
| [Git 客户端](../../../app/test/parity_git_13_sync_test.dart) | 14 项实仓测试。核对仅领先、仅落后、双方分叉、跟踪地址与推送偏好不同、只读、两类中途取消、冲突、钩子拒绝和拉推之间新增本地提交。 |
| [同步工作台](../../../app/test/parity_git_13_sync_ui_test.dart) | 8 项覆盖命令与菜单、主按钮、状态栏、确认和不再询问、两种变基入口、标签冲突取消、进度取消、冲突后的操作状态和实际传输顺序。 |
| [提交后操作](../../../app/test/parity_git_13_sync_commit_ui_test.dart) | 5 项核对独立仓库与用户配置、禁用记忆、显式普通提交、命令复用、取消、提交失败不推送、拒绝不重提、成功时 commit → pull → push 各一次。 |

## Windows 桌面实测

在临时配置目录启动 Release。main 跟踪 origin/deploy，远端还保留独立的 main。另有一个克隆负责推进 deploy。通过 Windows 窗口消息操作工作台，导出 Flutter 层截图。每步用独立 Git 命令读回。客户端 pre-push 钩子记录[更新目标](git-sync/pushes.txt)并等待 3 秒，便于观察进度。

1. [初始](git-sync/before.json)仅领先一个提交。SCM 主按钮打开[确认](git-sync/confirm.png)，取消后[快照](git-sync/cancel.json)逐字节相同。状态栏再次发起，选择不再询问。[同步完成](git-sync/ahead.png)后[读回](git-sync/ahead.json)只有 deploy 变为 b3f36df7，新增附注标签 v1，轻量标签 light 留在本地。
2. 第二克隆推进 deploy 后在客户端获取并刷新。[仅落后](git-sync/behind.png)和[起点](git-sync/behind.json)均显示落后一次提交。点击状态栏，无二次询问。[快进](git-sync/caught.png)到 [41934b71](git-sync/caught.json)，客户端钩子记录没有增加。
3. 另一端提交 server work，本地提交 replay local work。[分叉](git-sync/diverged.json)后在[命令面板](git-sync/sf.png)执行同步（变基）。[结果](git-sync/rebased.png)和[历史](git-sync/rebased.json)显示本地 f169b3da 重放为 2e3d7465，父提交 397fcbb0，两端一致。
4. 在临时接收端安装拒绝钩子，客户端[暂存 local.txt](git-sync/staged.json)。本轮桌面检查后将汇总进度文案改成“同步更改”并重建，再从[下拉菜单](git-sync/postmenu.png)执行提交并同步。[进度](git-sync/postprogress.png)显示本地已提交和同步阶段，随后[报告推送失败](git-sync/failed.png)。[读回](git-sync/refusal.json)本地为 42e3a22a，远端仍为 2e3d7465。
5. 再次暂存变更，允许接收端接受更新。重启同一配置，主按钮仍为[提交并同步](git-sync/remember.png)，[偏好记录](git-sync/preferences.json)有 sync 和 git.confirmSync=false。单击主按钮后[工作区干净](git-sync/final.png)，[两端均为 554032ee](git-sync/synced.json)，直接父提交是先前保留的 42e3a22a。[接收钩子记录](git-sync/received.txt)恰有两次请求，先拒绝、后成功，每次对应一次用户提交。十次读回均未改变 origin/main。

标准 Release、最终截图入口与 app/native 的核心库及 askpass 文件 SHA-256 分别一致。[标准 Release 空窗](git-sync/700-after.json)每秒一次，共 30 次。进程树私有字节峰值 227.9 MiB，尾段中位数 212.9 MiB，较[上项](git-delref/699-after.json)高 0.1 MiB，较[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 33.7 MiB。单次空窗采样不能推断同步过程开销。

Flutter 定向回归 251 项通过。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 418 项通过、31 项忽略，Clippy 零警告，Flutter 4,016 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 48 个文件、87 个符号、0 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险标为低。两次分析均未匹配执行流程。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 固定版在两类取消后仍可能推送。Alula 取消确认、拒绝替换标签或选择不拉取时不进入推送。进度取消阻止后续步骤，允许已经开始的 Git 写入结束，并刷新实际结果。提示会说明拉取可能已经更新文件。没有在远端结果不确定时自动重试。
- 固定版使用扩展宿主存储。Alula 在每个用户配置目录按仓库记录 none、push 或 sync，打开的仓库关闭记忆时清理。只在可验证的普通分支提交后继续，进行中的合并、变基、拣选及游离状态沿用专用入口。无法核对新提交或工作区已切换时停止。未接第三方提交后命令提供者。
- 实仓范围为 Windows 本地 Git 及临时裸仓。未验证外部托管服务、公网 HTTPS 或 SSH、传输断网后的最终状态、完整上游桌面、Linux 和 macOS 桌面。
