# #697 · 发布当前分支并建立正确的上游关系

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3，Node v24.22.1。固定参考为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)。`$ref` 指向该提交的独立检出。仅在隔离的临时用户目录和本地仓库执行。

## 固定版入口、预期与观测

[固定版夹具](../../../tools/vscode-parity/fixtures/git-09/publish.cjs)执行 Git 扩展发布命令及 Repository、Git、SCM、状态栏和 API 注册相关代码。UI、事件、发布提供程序和进程适配器由夹具提供。Git 操作使用临时工作区和本地裸仓。以下断言通过。

| 固定版位置 | 预期与实测 |
| --- | --- |
| extensions/git/package.json 753–757、1621、1977、2056、2686、3131 | git.publish 出现在命令面板以及 SCM 和仓库的分支子菜单。提交图在当前引用没有远端时提供发布入口，入口不要求分支位于当前过滤器内。 |
| src/actionButton.ts 101–112、205–230，src/statusbar.ts 171–181、209–280 | SCM 优先建议提交，未跟踪的命名分支可显示发布。git.showActionButton.publish 与 git.enableStatusBarSync 独立。状态栏在命名分支有提交和远端、尚无上游时显示发布，建立跟踪后切换为同步。无远端且无提供程序时隐藏，单个提供程序时显示其名称。 |
| src/commands.ts 4356–4421，src/api/api1.ts 512–524，src/model.ts 1031–1043 | 单远端直接 push -u，多远端展示名称、推送地址和新增入口。无远端时查找已注册的发布提供程序，零个警告，一个直调，多个选择，取消不写入。提供程序正常返回即发出发布事件，实测没有跟踪关系时也会发。 |
| src/commands.ts 的 push 与 publish | 普通推送报告没有上游时可确认转入发布，仍可取消。实测远端分叉、钩子拒绝时无上游。游离 HEAD 直接调用命令时仍尝试执行 push -u，Git 报错。 |

## Alula 实现与复测

- [工作台](../../../app/lib/workbench/workbench_git_publish.dart)绑定仓库、分支、提交与工作区，复用受信任工作区检查和写操作互斥。命令面板、SCM、仓库、提交图、状态栏及普通推送缺少上游时的通知均可进入发布。选择器沿用脱敏地址和添加远端流程。无远端时通过 [GitPublishProvider](../../../app/lib/git/git_publish_provider.dart) 交接，只确认受理，按 Git 读回状态更新跟踪关系。取消不发成功通知。
- [Dart 计划](../../../app/lib/git/git_push.dart)区分普通推送和发布，检查当前分支、提交、远端配置与上游，禁止将已有上游切换到其他目标。操作完成后确认本地跟踪引用指向所选对象，并核对当前分支和上游名称。刷新提交图、SCM 和状态栏。成功通知受 git.showPushSuccessNotification 控制。
- [Rust 执行器](../../../crates/editor-git/src/runner/push.rs)限定同名目标，按选定提交的对象 ID 推送，禁用强推。远端接受后重新读取配置、分支及跟踪引用，再使用 Git 的 branch --set-upstream-to 建立上游并验证结果。中途换分支或配置锁冲突时报告 publicationIncomplete，提示远端可能已发生变更，不重试。沿用现有 ABI。

```powershell
node tools/vscode-parity/fixtures/git-09/publish.cjs $ref
cargo test -p editor-git --test remote publish
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_git_09_publish_test.dart test/parity_git_09_publish_ui_test.dart
Pop-Location
```

| 证据 | 观测 |
| --- | --- |
| [Rust](../../../crates/editor-git/tests/remote/push.rs) | 6 个发布用例覆盖中文分支、同名同对象但未获取、分叉、钩子拒绝、取消、HEAD 变化、符号引用、配置锁及已有跟踪。 |
| [Dart 实仓](../../../app/test/parity_git_09_publish_test.dart) | 5 个用例读回两个裸仓、上游配置、跟踪对象及计数。未跟踪编辑、索引和工作树内容保留。取消、相同提交换分支、分叉、权限拒绝和本地配置失败不产生虚假上游。 |
| [工作台](../../../app/test/parity_git_09_publish_ui_test.dart) | 9 个用例覆盖双远端取消和选定、单远端状态栏、提交图切换、同名分叉和权限拒绝、无远端时零个、一个或多个提供程序、普通推送转入发布及游离 HEAD。 |

## Windows 桌面实测

隔离配置目录，开启 git.showPushSuccessNotification 和仓库视图，关闭自动刷新。用 Windows 窗口消息点击和输入，Release 截图入口导出 Flutter 层。独立 Git 查询两个临时裸仓、分支配置、跟踪引用和文件内容。

1. 从同一 main 克隆 origin 和 backup 两个裸仓，在新建分支 topic/发布 上产生一个空提交。[SCM 初始状态](git-publish/scm.png)和[引用](git-publish/before.json)显示 8040b0ef 无上游。点击状态栏云图标出现[两个候选和新增入口](git-publish/picker.png)，[取消后](git-publish/cancel.json)无远端更新或本地跟踪。
2. 在 origin 创建同名兄弟提交 fc2d51f5，在 backup 安装拒绝写入的 pre-receive 钩子。[准备后](git-publish/prepared.json)从图标题选 origin，[非快进提示](git-publish/diverged.png)与[读回](git-publish/diverged.json)确认未覆盖。再用 SCM 发布按钮选 backup，[钩子拒绝](git-publish/denied.png)与[读回](git-publish/denied.json)确认没有误设上游。
3. 临时禁用拒绝钩子，改由 post-receive 在该客户端写入测试用 config.lock。[诊断](git-publish/incomplete.png)提示远端接受、本地未确认。[读回](git-publish/incomplete.json)显示 backup 已有 8040b0ef，本地未写上游。
4. 停用测试钩子并移走测试锁，显式再次选 backup。[配置](git-publish/published.json)显示 branch.topic/发布.remote 为 backup，merge 为 refs/heads/topic/发布。@{upstream} 指向 refs/remotes/backup/topic/发布，与 HEAD 和远端同为 8040b0ef，领先与落后均为 0。origin 仍为 fc2d51f5。[状态栏已切到同步](git-publish/tracked.png)，发布按钮消失，图标题恢复推送。
5. 在同一对象游离 HEAD，通过[命令面板](git-publish/f.png)选择发布。[提示检出本地分支](git-publish/detached.png)，[读回](git-publish/detached.json)确认无额外更新。全程八次读回的提交、暂存条目和工作树哈希均一致。

标准 Release、截图入口与 app/native 中的核心库和 askpass 文件 SHA-256 分别一致。[标准 Release 空窗](git-publish/697-after.json)每秒采样，共 30 次。进程树私有字节峰值 229.3 MiB，尾段中位数 214.2 MiB，较[上项](git-push/696-after.json)低 2.8 MiB，较[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 35.0 MiB。一次空窗采样无法推断远端传输时的内存变化。

定向 editor-git 115 项与 Flutter 161 项通过，包括上述 6 项 Rust、5 项 Dart 客户端和 9 项工作台发布用例。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 401 项通过、31 项忽略，Clippy 零警告，Flutter 3,957 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 41 个文件、90 个符号、4 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台和 Rust 命令执行入口仍为极高风险。

## 差异和未验证项

- SCM 和仓库菜单直接提供发布项。多远端仅列可核对单一推送地址的候选，沿用 1,024 条引用上限及单条标准通配或同名精确分支映射。无提交、游离 HEAD、已有上游（含跟踪分支消失）和进行中的合并等状态不执行发布。普通推送缺上游时在通知中提供显式发布操作，未加入固定版的永久不再询问设置。
- 远端写入和本地配置分两步完成。配置锁或并发变更可能导致远端已更新、本地未确认，不自动回滚远端。网络中断和服务端最终状态需另行核对。
- 本项使用宿主传入的发布提供程序和受控替身，未实现扩展动态注册、发布事件总线和 GitHub 建仓（GIT-19）。未验证真实第三方服务、托管平台权限、HTTPS 或 SSH 公网写入、完整上游桌面、Linux 和 macOS 桌面。
