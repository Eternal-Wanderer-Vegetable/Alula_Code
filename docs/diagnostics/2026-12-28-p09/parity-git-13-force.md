# #698 · 按保护设置确认强制推送

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3，Node v24.22.1。固定参考为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)。`$ref` 指向该提交的独立检出。仅在隔离的临时用户目录和本地仓库执行。

## 固定版入口、预期与观测

[固定版夹具](../../../tools/vscode-parity/fixtures/git-13/force.cjs)提取并运行 Git 扩展 CommandCenter、Repository 和 Git 的 TypeScript 方法。UI、事件、保护规则匹配、Git 版本比较和进程适配由夹具提供，实际推送仅涉及临时本地裸仓。独立的第二个克隆推进远端。八次推送中四次按预期被拒绝。

| 固定版位置 | 预期及实测 |
| --- | --- |
| extensions/git/package.json 668–701、1581–1598、3075–3086、3857–3876 | git.allowForcePush 默认为 false，另三个选项默认 true。启用后 git.pushForce、git.pushToForce 和 git.pushWithTagsForce 出现在命令面板。前两个也进入 SCM 和仓库的拉取、推送子菜单。提交图和仅标签命令没有强推变体。 |
| src/commands.ts 4030–4077、4152–4165、4210–4213，src/repository.ts 2504–2529、2838–2840、3530–3555 | 直接调用也检查开关。git.confirmForcePush 控制确认、取消及全局不再询问。固定版先确认再选目标。保护匹配器返回 true 时仍只有一次普通确认。 |
| src/git.ts 2601–2655 | git.useForcePushWithLease 关闭时使用 --force。开启时使用 --force-with-lease，且 git.useForcePushIfIncludes 开启、版本至少 2.30 时增加 --force-if-includes。真实推送覆盖 origin main:main、backup main:release、backup main 和 --follow-tags。模拟旧版本选择省略 includes。 |
| src/commands.ts 5603–5609 | 第二克隆推进远端后，单租约失效报告 ForcePushWithLeaseRejected。与 includes 组合时同一失效在固定版报告普通 PushRejected。获取新提交后尚未整合则报告 ForcePushWithLeaseIfIncludesRejected。远端钩子保护报告 PushRejected。均不自动放宽重试。 |

## Alula 实现与复测

- [菜单和命令](../../../app/lib/workbench/workbench_page.dart)按窗口配置控制可见性和执行。沿用工作区信任与仓库写入互斥。先解析目标，再在[确认框](../../../app/lib/workbench/workbench_git_force.dart)显示仓库、源分支、远端及目标分支、提交、租约和保护提示。取消不推送。“不再询问”仅写用户设置中的 git.confirmForcePush。选择与确认期间如果有效保护选项改变，需重新发起。
- [Dart](../../../app/lib/git/git_push.dart)在确认前锁定本地对象、目标、模式及远端跟踪提交。空租约仅可创建远端不存在的分支。普通推送、发布和强推不可混用计划。Git 低于 2.30 时按固定版预先选择租约模式，要求 includes 但无法判定版本时中止。
- [Rust](../../../crates/editor-git/src/runner/push.rs)在写入前复核本地分支、传输配置及跟踪引用。租约采用明确的目标名与预期提交。无租约时仅在指定分支的 refspec 上加 `+`。随标签强推要求 --atomic，只补充可达且缺失的附注标签。拒绝时分别提示检查权限、获取、整合或核对原子更新支持。
- Git 在显式指定租约预期值时不会另做 includes 检查。[Git 官方说明](https://git-scm.com/docs/git-push) 因此[本地校验](../../../crates/editor-git/src/runner/push/force.rs)按远端跟踪记录的时间查看源分支至多 1,024 条 reflog，每批最多 256 个提交，用 rev-list 检查远端提交能否从本地历史到达。查不到证据时保留拒绝结果。再次获取不能改变已经确认的预期提交。

```powershell
node tools/vscode-parity/fixtures/git-13/force.cjs $ref
cargo test -p editor-git --test remote push::force
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_git_13_force_test.dart test/parity_git_13_force_ui_test.dart
Pop-Location
```

| 证据 | 观测 |
| --- | --- |
| [Rust](../../../crates/editor-git/tests/remote/force.rs) | 9 项用例核对准入、同名和异名分支、引用日志、空预期值、强推参数、保护拒绝和原子更新。实际 Git 对照验证显式租约不会额外检查 includes。 |
| [Dart 客户端](../../../app/test/parity_git_13_force_test.dart) | 10 项用例覆盖设置与版本组合、已修改历史、两克隆、确认期间获取、保护、远端不支持原子更新、分支和标签范围。零次或仅一次 push 请求。 |
| [工作台](../../../app/test/parity_git_13_force_ui_test.dart) | 6 项用例覆盖关闭和绕过入口、同一窗口设置变更、菜单取消、选定目标和记住选择、租约拒绝、尚未整合及关闭租约后随附注标签推送。 |

## Windows 桌面实测

使用隔离的配置目录和本地临时裸仓 origin、backup。两者 main 均为 db38ebad，本地跟踪 origin/main 并修改上次提交为 790b7f6c。配置 git.branchProtection 为 main。通过 Windows 窗口消息操作 Release，导出 Flutter 层截图。独立 Git 读回三个仓库，另对测试进程直接启动的 Git 记录从 push 开始的参数。

1. 首轮桌面发现运行中开启强推时命令面板仍沿用旧值。更新 Git 设置时同步命令上下文，重建后在同一窗口复测。[默认无入口](git-force/disabled.png)，修改用户设置开启 git.allowForcePush 后，[面板](git-force/onf.png)三项和[子菜单](git-force/menu.png)两项均出现。核对[受保护目标和两端提交](git-force/confirm.png)后取消。[初始](git-force/before.json)与[取消](git-force/cancel.json)状态一致。
2. 再打开确认框，从第二克隆把 [origin/main 推进到 174e94d2](git-force/changed.json)。确认后[租约拒绝](git-force/stale.png)，[读回](git-force/stale.json)保留 174e94d2。获取后另行发起强推，[提示尚未整合](git-force/includes.png)，[远端仍不变](git-force/includes.json)。
3. 在 backup 设置 receive.denyNonFastForwards=true，选择[指定目标](git-force/dest.png)。[实际参数](git-force/protected.txt)含预期值 db38ebad 的租约和 includes，[策略拒绝](git-force/protected.png)后 [backup/main 仍为 db38ebad](git-force/protected.json)。仅在临时仓撤销该测试限制，再次手动选择同一目标并选择不再询问。[相同参数](git-force/leased.txt)成功写入，[读回](git-force/leased.json)显示只有 backup/main 变化。用户目录设置中 git.confirmForcePush 为 false。
4. 在独立测试配置显式关闭租约，另行执行随附注标签强推，并未再次询问。[实际参数](git-force/tags.txt)绑定 +790b7f6c…:refs/heads/main、--follow-tags 和 --atomic。[状态栏及提交图](git-force/tags.png)恢复同步，[读回](git-force/tags.json)显示 origin/main 为 790b7f6c，新增原始附注对象 release 71196fa4，未推轻量标签 light。最后重新[关闭总开关](git-force/offf.png)，面板立即隐藏全部三项。
5. 八次读回的 HEAD、上游名称、暂存条目、工作树文件和未跟踪文件哈希一致。实际参数由仅限该测试工作台子进程的查询取得，用临时 pre-push 钩子延迟两秒便于观察，未连接外部服务。

标准 Release、复测截图入口与 app/native 的核心库和 askpass 文件 SHA-256 分别一致。[标准 Release 空窗](git-force/698-after.json)每秒采样，共 30 次。进程树私有字节峰值 229.4 MiB，尾段中位数 214.3 MiB，较[上项](../2026-12-27-p09/git-publish/697-after.json)高 0.1 MiB，较[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 35.1 MiB。单次空窗采样不能推断强推过程开销。

定向 editor-git 124 项、Flutter 176 项通过。运行中同步设置的修订及新增的第六项工作台用例由完整验证覆盖。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 410 项通过、31 项忽略，Clippy 零警告，Flutter 3,973 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 42 个文件、75 个符号、4 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估工作台命令上下文和 Rust 命令执行入口仍为极高风险。

## 差异和未验证项

- 固定版先显示通用确认。Alula 在目标明确后显示确认，特别标出命中 git.branchProtection 的源或目标分支。该设置只提供提示，不替代服务器权限，也不改变用户关闭确认的选择。默认禁用时连命令执行和添加远端流程都不进入。无上游时请先发布或指定目标，不将强推请求转换成发布。
- 为防确认期间的获取替换租约，Alula 固定预期提交。原生 Git 的 includes 可能按目标名查找本地分支，Alula 明确使用本地源分支。沿用单一可核实地址、标准通配或同名精确抓取映射及 1,024 条引用上限。组合模式下仍区分租约失效与尚未整合。不支持原子更新的远端无法执行随标签强推。
- 仅在 Windows 本地 Git 2.56.0.windows.3 与两个临时裸仓实测。旧版通过版本分支模拟。未验证真实旧版 Git、外部托管平台权限或保护策略、公网 HTTPS 与 SSH 强推、完整上游桌面、Linux 和 macOS 桌面、超出上限的历史与网络中断后的最终状态。
