# #696 · 向上游或指定目标推送分支和标签

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3，Node v24.22.1。固定参考为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)。`$ref` 指向该提交的独立检出。仅在隔离的临时用户目录和本地仓库执行。

## 固定版入口、预期与观测

[固定版夹具](../../../tools/vscode-parity/fixtures/git-13/push.cjs)提取 Git 扩展的命令、仓库和底层推送方法。界面、模型状态、发布交接和进程适配器由夹具提供。用两个临时本地裸仓读回对象和父提交，使用真实 Git 验证拒绝，未连接外部仓库。以下断言通过。

| 固定版位置 | 预期及实测 |
| --- | --- |
| extensions/git/package.json 662–708、1577–1603、1769、1942、2021、2681、3071–3080、3217 | git.push、git.pushTo、git.pushTags 和 git.pushWithTags 进入命令面板。SCM 和仓库标题可直接推送，拉取推送子菜单可推送或选择目标，标签子菜单可推送标签。git.pushRef 仅提交图标题显示，要求当前分支有远端、在过滤器内且无操作执行中。 |
| src/commands.ts 4030–4149、4167–4174，src/repository.ts 2504–2530，src/git.ts 2601–2656 | 普通推送将本地分支映射到上游。本地 main 跟踪 origin/deploy/stable 时，传给图命令的其他引用不改变目标。git.pushTo 提供有推送地址的远端及新增入口，可以指定分支映射。普通目标选择不写入上游。 |
| src/commands.ts 4075–4084、4157–4160、4215–4217 | git.pushWithTags 用 --follow-tags，只包含分支历史可达且远端缺少的附注标签。git.pushTags 先用 --tags，轻量和分支外的附注标签也会推送。两条命令都使用 Git 的默认推送远端，branch.main.pushRemote=backup 时实测写入 backup。 |
| 同一命令的后续行为 | 固定版标签推送后还会进入分支推送选择。取消时只有标签更新，选中时还会推一次分支并再次通知。按本项仅标签验收，Alula 在推完标签后即结束。 |
| package.json 3685–3689，src/repository.ts 1077–1085、2838–2860，src/operation.ts 175 | git.showPushSuccessNotification 默认关，开启后每次成功显示通知。无远端时提供新增。无上游时固定版在 Git 拒绝后可确认转入发布。非快进及 pre-receive 拒绝均映射 PushRejected，推送不重试。 |

## Alula 实现与复测

- [工作台](../../../app/lib/workbench/workbench_git_push.dart)从 SCM、仓库、命令面板及提交图接收操作。绑定选中的仓库和受信任工作区，手动操作优先于后台获取。选择远端时按脱敏的推送地址筛选。首次添加后复核配置。分支推送完成后核对跟踪引用，刷新活动图和计数，非活动仓库不抢焦点。设置控制成功通知，无法核实跟踪引用时提示刷新。
- [推送计划](../../../app/lib/git/git_push.dart)记录远端配置快照、当前分支与 HEAD。普通推送和图推送按上游名称映射。指定目标可以用当前分支、HEAD 或当前分支完整名称作为来源。仅标签和随分支推送额外核对本地原始标签对象，保持附注对象身份。
- [Rust 执行器](../../../crates/editor-git/src/runner/push.rs)核对本地对象、有效地址与推送规则。实际写入使用已验证的远端名与限定目标，不将显示地址当成参数。显式禁用强制更新、删除多余引用及子模块递归，普通推送不隐式携带标签。核对 Git porcelain 结果，诊断区分非快进、远端钩子、标签冲突和其他拒绝，原始输出不显示。ABI 不变。

```powershell
node tools/vscode-parity/fixtures/git-13/push.cjs $ref
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_git_13_push_test.dart test/parity_git_13_push_ui_test.dart
Pop-Location
```

| 复测范围 | 结果 |
| --- | --- |
| [Rust 实仓](../../../crates/editor-git/tests/remote/push.rs) | 6 项通过。普通推送不附带标签。核对已有和新建分支、仅标签和随分支标签的范围、默认推送地址优先级、独立 pushurl、多地址歧义、地址改写、镜像、旧标签对象、非快进和钩子拒绝。 |
| [Dart 实仓](../../../app/test/parity_git_13_push_test.dart) | 比较上游目标、指定远端、跟踪状态、完整标签对象，包括轻量、附注、分支外和指向 blob 的标签。无上游时保留分支配置。取消和配置变化时不写错分支。拒绝时核对提交、索引与本地编辑，诊断隐藏地址和钩子输出。 |
| [工作台](../../../app/test/parity_git_13_push_ui_test.dart) | 从图推送后待推计数归零，成功通知遵循设置。取消选择不写远端，显式指定目标可新建分支。双根仅推非活动仓库。仅标签不多推分支，附注标签保留原对象。非快进与钩子拒绝各只发出一次推送。 |

## Windows 桌面实测

在隔离目录建 origin 和 backup 两个裸仓，main 跟踪 origin/stable，branch.main.pushRemote=backup，开启 git.showPushSuccessNotification。使用截图入口导出 Flutter 层，用 Windows 鼠标和键盘消息操作桌面，用独立 Git 核对本地和两个远端。现场保留同一路径的暂存与未暂存编辑及一个未跟踪文件。

1. [初始状态](git-push/scm.png)和[读回](git-push/before.json)显示 main 领先 1。按[图标题推送](git-push/graph.png)，[读回](git-push/graph.json)显示只将 origin/stable 从 2f38c40a 更新至 e1430bfa。未携带标签，待推计数归零。
2. 在[命令面板](git-push/f.png)运行包含附注标签的推送。[backup/main](git-push/follow.json)更新至 e1430bfa，仅增加 v1 的原始附注对象 eaf9c04b。轻量标签 light 和旁支标签 side 未被推送。
3. 新增提交 f9341900 和附注标签 v2。[再次领先 1](git-push/ahead.json)后点[标签菜单](git-push/tagmenu.png)中的推送标签。[读回](git-push/tags.json)显示 backup 有全部四枚标签，分支仍在 e1430bfa。再经[拉取、推送菜单](git-push/sub.png)选择[指定远端](git-push/picker.png) backup，[其 main](git-push/target.json)才更新至 f9341900，原上游未变。
4. 另一工作副本在 [origin/stable 新增提交 c8f5eb7f](git-push/diverged.json)，[推送被拒](git-push/rejected.json)。首次发现失败后状态栏仍保留上次成功目标，已改为“推送未完成”。重建后复测[非快进](git-push/rechecked.png)与 [pre-receive 拒绝同名分支推送](git-push/hook.png)，[前者](git-push/rechecked.json)与[后者](git-push/hook.json)的两仓引用均未变化，钩子仅记录一次请求。两次均保留待推 1，通知分别给出整合或检查策略提示。
5. 十次独立读回的分支名、暂存条目、工作树和未跟踪文件哈希均一致。每阶段比较的标签使用完整原始对象 ID。首次桌面操作和修订后拒绝场景分两次运行。

普通 Release、两次截图入口和 app/native 的核心库及 askpass 文件 SHA-256 分别一致。[普通 Release 空窗](git-push/696-after.json)每秒采样一次，共 30 次。进程树私有字节峰值 230.0 MiB，尾段中位数 217.0 MiB，较[上项](git-pull/695-after.json)高 4.4 MiB，较[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 37.8 MiB。单次空窗不能说明传输大仓库时的占用。

Rust 定向 remote、HTTPS、SSH、runner 25 项及 editor-core Git FFI 3 项通过。新增 11 个客户端与 6 个工作台用例。Flutter 定向 147 项通过，状态栏修订和新增断言由后续完整门禁覆盖。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 395 项通过、31 项忽略，Clippy 零警告，Flutter 3,943 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 43 个文件、104 个符号、4 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 无上游的普通推送明确提示选择目标，不自动发布、绑定上游或转为强制推送。指定分支只接受当前分支作为来源，不支持删除、通配、任意提交和强制映射。仅推标签不会像固定版继续询问分支推送。本次不改同步和提交后动作。
- 仅在能够核对单个有效推送地址、配置及引用范围时执行。拒绝多地址分发、镜像或无法安全复现的默认映射。引用检查上限为 1,024 条。仅标签推送按对象逐项构造参数，Windows 上限 24,000 字节，其他平台 512 KiB。远端拒绝部分引用时其他引用可能已经更新，刷新跟踪引用后再核对，不自动重试。成功通知用于确认命令结果，不替代远端读回。
- 真实推送仅用两个本地临时裸仓，未向外部服务推送样例。未验证真实 HTTPS 或 SSH 写权限、网络中断时服务端最终状态、远端托管平台保护规则、完整上游桌面、Linux 与 macOS 桌面、输入法及大规模标签。
