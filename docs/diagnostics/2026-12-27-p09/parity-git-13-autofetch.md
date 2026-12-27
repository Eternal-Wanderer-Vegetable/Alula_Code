# #694 · 按设置调度并停止后台自动获取

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3，Node v24.22.1。固定参考为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)。`$ref` 指向该提交的独立检出。仅在隔离的临时用户目录和本地仓库执行。

## 固定版入口、预期与观测

[固定版独立夹具](../../../tools/vscode-parity/fixtures/git-13/autofetch.cjs)加载固定提交的源码，用受控时钟、窗口、配置、操作队列和传输替身运行。以下断言已通过。

| 上游位置 | 实际行为 |
| --- | --- |
| extensions/git/package.json 3334–3359，src/repository.ts 1066–1075 | 普通窗口 git.autofetch=false，代理窗口另有默认值 true。true 获取默认远端，字符串 all 获取全部。git.autofetchPeriod 默认 180 秒，数字无最小值。两项都按资源读取。受信任后才为各仓库注册。 |
| src/autofetch.ts 25–64、src/operation.ts 156、176、src/commands.ts 4246–4254 | 首次成功的 remote 操作消费该仓库一次机会，添加配置后的首次 fetch 也计入，仅移除配置不计入。关闭自动获取且尚未告知时给出是、否、稍后询问。是写全局设置，是或否及关闭记全局状态，稍后不记。同一个已打开的仓库不重复询问。 |
| src/autofetch.ts 66–142、src/repository.ts 3373–3388、src/operation.ts 245–257 | 启用时等待非只读操作完成和窗口聚焦，立即静默获取，每次完成后才读下一周期。期间修改周期不改已设的等待。计量网络禁用，恢复后再读设置。 |
| src/git.ts 2483–2484、src/askpass-main.ts 28–30、src/repository.ts 2987–3008 | 静默模式不请求交互。普通网络错误等下个周期，认证失败停用。底层对锁等可重试错误还有单次操作内的延迟重试。 |
| 快速关开、关闭、并发 | 固定版失焦期间关闭再开启，聚焦后可能顺序运行两次并留下两个等待。关闭时计时器会等到超时，在途传输没有取消。首选状态写入前两个根都成功时可能同时请求同 ID 通知。夹具未模拟宿主对通知的去重。 |

## Alula 实现与复测

- [工作台](../../../app/lib/workbench/workbench_git_autofetch.dart)按打开、信任且启用 Git 的仓库根读取设置。发现、设置重载、关闭仓库、切换工作区、失焦与退出接入同一调度器。没有独立后台服务。手动操作优先，同仓库显式获取等待先前的后台任务退出。
- [调度器](../../../app/lib/git/git_autofetch.dart)对每个根最多保留一个计时器或执行实例，整个窗口至多同时执行两个根。只对到期、聚焦、空闲且非计量的根执行。等待焦点和手动写入结束期间没有轮询。休眠跨越多个周期只运行一次，下一周期从本次结束开始计算。普通失败等待正常周期。认证失败或需要交互时暂停该根，直至重新启用或主动更改获取模式。
- [底层获取](../../../app/lib/git/git_fetch.dart)复用手动选择默认远端、配置快照、分支映射、清理与认证诊断。每次使用独立的原生执行实例，非交互读取地址、上游和获取，关闭后回收命令。无远端时不更新状态或消费首次提示。出现部分失败也刷新提交图和状态。获取本身不弹窗，刷新提交图时仍可能出现普通读取进度。
- [首次提示](../../../app/lib/git/git_autofetch_prompt.dart)按用户配置目录记忆决定，用独占创建的空文件 git-autofetch-informed 作为标记。只在首次成功、设置未开启且用户还未决定时提醒，通知中心同一时刻只保留一条。是调用已有用户设置写入流程，保留其他键。关根时旧动作失效。

```powershell
node tools/vscode-parity/fixtures/git-13/autofetch.cjs $ref
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_git_13_autofetch_scheduler_test.dart test/parity_git_13_autofetch_prompt_test.dart test/parity_git_13_autofetch_test.dart test/parity_git_13_autofetch_ui_test.dart
Pop-Location
```

| 用例 | 结果 |
| --- | --- |
| [可控时钟](../../../app/test/parity_git_13_autofetch_scheduler_test.dart) | 7 项通过。覆盖 180 秒和小数周期、忙碌与失焦、计量、认证失败和普通失败、手动抢占、关闭重开、并发及销毁。 |
| [首次提示](../../../app/test/parity_git_13_autofetch_prompt_test.dart) | 6 项通过。覆盖稍后、是、否、关闭、过期动作和并发去重。 |
| [真实 Git](../../../app/test/parity_git_13_autofetch_test.dart) | 6 项通过。双本地裸仓，上游从领先 1 落后 0 变为领先 1 落后 1，HEAD 不变。受限 [SSH 测试程序](../../../tools/vscode-parity/fixtures/git-14/ssh_probe.rs)模拟拒绝、离线与等待，交互检查和提示均为 0 次。关闭在途命令后活动请求归零，未继续获取后续远端。 |
| [工作台](../../../app/test/parity_git_13_autofetch_ui_test.dart) | 4 项通过。真实通知按钮写入用户设置，验证默认关闭、首次成功、更新后计数、稍后和否不再询问、两根 true 和 all 的不同远端范围、关闭第二根后仅第一根继续运行。 |

## Windows 桌面实测

周期设为 4 秒，关闭 git.autorefresh。main 跟踪 origin/main，第二个远端为 mirror。两个裸仓分别推进，工作区有同一文件的暂存和未暂存内容以及一个未跟踪文件。Release 使用临时入口调用原工作台并导出 Flutter 图层。后两次启动通过已有的窗口测试接口派发 focus 与 blur，Git 进程、设置文件和系统计时器均为真实对象。

1. [初始读回](git-autofetch/before.json)未配置自动获取。[手动获取](git-autofetch/manual.json)后出现[首次提示](git-autofetch/offer.png)。从通知中心选“是”，[失焦状态](git-autofetch/inactive.json)已写入 true 和标记，尚未更新跟踪引用。
2. 同一用户目录再次启动，派发[聚焦事件](git-autofetch/focused.json)，origin/main 更新到 e96a9617，落后计数 3。mirror/main 仍指向 b7916ef0。[失焦后再次推进 origin](git-autofetch/blur.json)，[等待超过 11 秒](git-autofetch/waiting.json)，FETCH_HEAD 写入时间和本地引用均未变化。[恢复焦点](git-autofetch/resumed.json)后变为 458a33ba，落后计数 4。
3. 把用户设置改为 [all](git-autofetch/all.json) 并推进 mirror，mirror/main 更新到 dcbb44b5。[关闭设置再推进 origin](git-autofetch/stopped.json)，[15 秒后](git-autofetch/disabled.json)本地保持落后 4，[提交图](git-autofetch/disabled.png)没有跟进新提交，FETCH_HEAD 未再写入。
4. 初次实测发现引用不变也会触发提交图重新加载。现在复用图目录的 1,024 条上限，比较同次获取前后的引用，变化或无法完整比对才刷新。不会保留跨周期快照。[修正后重新启用](git-autofetch/finalFirst.json)获取到 454fbb73，落后 6。[后续周期](git-autofetch/noChange.json)的 FETCH_HEAD 时间前进，跟踪引用没有变化。选中提交后再跨过一个周期，提交图仍保留选择和详情。独立接口用例核对空操作没有发出刷新回调。
5. 12 份读回的当前分支、HEAD、索引条目、工作树与未跟踪文件对象一致。计数和引用由 git status -sb、git for-each-ref、git rev-parse、git ls-files -s 和 git hash-object 核对。

普通 Release、最终截图入口与 app/native 的核心库和 askpass 可执行文件 SHA-256 分别一致。[普通 Release 空窗](git-autofetch/694-after.json)每秒采样一次，共 30 次。进程树私有字节峰值 230.6 MiB，尾段中位数 215.7 MiB，比[上一项](git-fetch/693-after.json)高 1.6 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 36.5 MiB。空窗单次采样不代表多仓库定时传输负载。

定向 Flutter 回归 100 项通过。一次完整门禁在 editor-core 的 p08_lsp_process_lifecycle.rs 第 175 行观察到 3 个进程，预期 2 个。保留原始断言，单独运行 `cargo test -p editor-core --test p08_lsp_process_lifecycle` 三次，每次 2 项均通过。没有修改 LSP 代码，具体触发条件未确认。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 383 项通过、31 项忽略，Clippy 零警告，Flutter 3,906 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 36 个文件、96 个符号、3 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 关闭与计量限制会主动取消在途任务和等待，避免沿用固定版的重复循环。认证失败后普通重载和周期调整不会解除暂停。未照搬固定版底层锁重试，后台失败等下一周期，不自动重放结果不明的写入。非正数、非有限值或超长周期回退 180 秒，正小数最低 1 毫秒。
- 计量设置覆盖 network.meteredConnection=on，auto 未接入原生网络成本检测。未验证真实计量网络切换、系统睡眠和唤醒、跨窗口同时询问、外部认证服务、Linux 与 macOS 桌面、完整上游桌面、像素级对比、真实输入法及长时间运行。实际传输只覆盖本地双裸仓，认证和离线错误由测试程序模拟。
