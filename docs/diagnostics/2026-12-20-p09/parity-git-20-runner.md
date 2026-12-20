# parity-git-20-runner · 受监督的 Git 请求（#612）

2026-12-20，以 main `ac52c6e6` 为起点。沿用 #611 的工具发现和设置，覆盖 GitCli 的命令执行、状态刷新、读写策略和工作区生命周期。GIT-20 中锁文件、冲突、断网和危险动作确认等其他场景仍按各自任务验收。

## 入口与行为

- 固定版为 [Code-OSS 1.145.0 开发快照 getStatus](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2830-L2918)。`git.refresh` 调用带 `GIT_OPTIONAL_LOCKS=0` 的 NUL 状态查询，取消时终止子进程，默认按 10,000 条记录限制并标记截断。普通命令的取消见 [exec](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L218-L271)。
- [P00 贡献项](../2026-10-27-p00/atomic-contributions.json#L1357393) 和[清单](../../plans/vscode-builtin-manifests.json#L1414)中 `git.refresh` 的工具栏位置为 Git SCM，命令面板要求启用 Git、工具可用且有打开的仓库，命令要求没有正在进行的操作。无新增默认快捷键。Alula 沿用 SCM 刷新按钮和命令，命令条件是 gitRepositoryAvailable。此轮允许后发刷新取代在途查询，未声明完整菜单可用性等价。
- Alula 保留既有 `--porcelain -z`、路径、重命名及未跟踪目录语义。SCM 的状态、分支和仓库根查询共用一次刷新。保存、手动刷新等操作会取消上一轮。工作台检查所属仓库、刷新序号和窗口状态。Timeline、改动文件筛选、差异和暂存提交复用 GitCli。独立的流式搜索进程仍由搜索服务管理。
- [Rust 执行器](../../../crates/editor-git/src/runner.rs) 与 [监督器](../../../crates/editor-process/src/lib.rs) 管理启动、PID 和回收。Unix 使用进程组，Windows 使用 Job Object。关闭和切根时取消读取，未派发的任务无法再启动。写入启动后不因刷新、取消、登记失败或输出过量而主动中断。超量时继续排空写入管道，硬超时按进程树终止。写入状态不明时，当前仓库自动重新查询，保留提交框内容，禁止自动重放。
- [ABI 119](../../../crates/editor-core/src/ffi_git.rs) 与 [Dart 隔离执行](../../../app/lib/bridge/alula_git.dart) 在开工前预留票据。全进程最多 32 张探测与命令票据，其中命令至多 8 张。满额直接返回，完成或取消释放。命令和参数的 JSON 请求限 128 KiB。读取默认 15 秒，上界 30 秒。写入上界 120 秒。每个运行中命令用两个线程限量读取，stdout 上限 4 MiB，stderr 上限 256 KiB，经 Base64 传输。读取超限整次报错，避免将半条记录当作结果。这和固定版的条数限制有差异。没有额外常驻轮询，运行中每 10 ms 检查进程。计时不保证中断操作系统自身阻塞的创建进程调用。
- [工作台](../../../app/lib/workbench/workbench_page.dart) 在切根、设置变化、销毁和已确认的原生关闭前主动取消旧命令。文档交接或会话保存失败不会提前撤销服务。原生关闭失败时重新创建查询通路。

## 复测和对照

1. 在仓库根执行 `cargo test -p editor-process -p editor-git`、`cargo test -p editor-core --lib ffi::git::`，再执行 `bash scripts/build_core.sh`。在 app 下运行 `flutter test --no-pub test/git_integration_test.dart test/git_cli_test.dart test/parity_git_01_probe_test.dart test/parity_git_20_runner_test.dart test/parity_fs_17_git_history_test.dart test/parity_src_08_changed_test.dart`。工具夹具用 rustc 在临时目录现编，不使用远端。
2. [子进程夹具](../../../tools/vscode-parity/fixtures/git-20/runner.rs) 在 `.git/runner-mode` 读取模式。slow、late、crash 生成持有管道的 45 秒后代。stdout、stderr 生成超限输出。write、verbose、timeout 模拟写入，使用 .git 内标记区分是否完成。其他操作转交真实 Git。可将 FIXTURE_PID_DIR 指向独立的仓库外目录，保存父子 PID。
3. Windows 固定版在独立配置中指定夹具为 git.path，打开含空格和 Emoji 的临时仓库。通过测试扩展激活 vscode.git，先执行真实状态查询，打开修改过的跟踪文件，切换到 late 并调用 git.refresh。父子进程均存活时改回正常模式，插入含 ZWJ Emoji 和组合字符的文本并保存，再取仓库状态。实测保存返回成功，写入时 PID 16368 和 29740 均存活，最终两者均退出，工作树只列出 `路径 A😀.txt`，文件保持 UTF-8 BOM 和 CRLF。该次记录 PID 的位置在 .git 内，未据此判定固定版主动回收后代的时限。
4. [工作台测试](../../../app/test/parity_git_20_runner_test.dart) 在首仓库慢查询期间通过文本输入和 Ctrl+S 保存，核对磁盘完整字节。通过“文件 → 打开文件夹”切到第二仓库，确认旧 PID 注销。进入 SCM 后新刷新替代迟到的查询，未出现 stale.txt。模拟提交超量输出后，夹具确认工作台重新读取了状态，界面显示新条目并保留提交文本。销毁页面时第二棵树注销。另有[集成测试](../../../app/test/git_integration_test.dart)验证真实暂存、提交、二进制 NUL、非 UTF-8 字节、BOM、CRLF、组合字符和 Emoji 往返。
5. 在 app 运行 Windows Release 构建后，从仓库根运行 `pwsh -File tools/vscode-parity/fixtures/git-20/check-windows.ps1 -Executable app/build/windows/x64/runner/Release/alula_app.exe`。[脚本](../../../tools/vscode-parity/fixtures/git-20/check-windows.ps1) 创建独立配置并保留临时证据。第一次把 PID 文件放在 .git 内，额外触发刷新，移到仓库外后才计时。原生关窗在 dispose 之前会等待工作 isolate，修复前父子 PID 7348 和 37964 到 14.52 秒才消失，应用到 14.58 秒退出。

## Windows 观测

| 场景 | 期望与实际 |
|---|---|
| 正常、失败和超限 | 真实仓库读写、暂存与工作树不同版本、非仓库、超时、父进程提前退出、两个输出流分别超限均通过。八张命令票据占满时下一张返回 busy，逐一取消后可再分配。模拟登记锁失效时已启动写入进程正常退出。 |
| 原生超时 | 修复后第一轮 14,686 ms。最终源码构建的 PID 9260 和 25240 自检测到存活起 14,784 ms 后均消失。前后 HEAD `1ea86e1b27a383d94995628682fcd82b1f609444`、索引树 `9b1fd28b0bcf2684721dda0b802f384833231c28`、修改文件 blob `da52525d291154484ef60b7c5a1163abb6c25a59` 相同。 |
| 关窗 | 修改跟踪文件唤醒下一次查询。原生关闭时第一轮父子进程 67 ms 内退出、窗口 217 ms。最终复测 PID 22196 和 38712 在 73 ms 内均退出，窗口退出码 0，耗时 168 ms。前两次脚本因临时用户目录影响 rustup 和 PATH 内多个 Git 候选而未启动应用，修正脚本后两轮均通过。 |
| 空窗资源 | mem-probe watch 按 1 秒间隔取 30 个样本。Windows 进程树 Private Bytes 峰值 228.8 MiB、后 40% 中位 216.8 MiB，结束 217.3 MiB，仅余应用进程。上次 [#611](parity-git-01-probe.md) 228.4 / 215.8 MiB，[历史 W2 空窗](../../baselines/2026-10-26/alula-w2-empty.md) 稳定态 189.9 MiB。每版一轮，测试负载不同，不能归因。200 MiB 优化目标仍未达到。 |

Windows x64 Release 通过独立构建目录验证，首轮 PR 的 app.so SHA-256 为 `FF082AC419D8A3182E58F8E598FBA2C550B56764DEF1C5080B1A68C606B6C2DB`，核心库为 `EEA6880087BC969D87C902C3D80AF959DE71A025574E1880D9AE93C63CCE1EF5`。Windows 构建有临时目录增量生成、AppData 链接和可选 media_kit 库提示，产物可启动。

## 首轮本地门禁

- `cargo fmt --check`、`bash scripts/build_core.sh`、`cargo test --workspace`、`cargo clippy --workspace --all-targets -- -D warnings`、`flutter analyze --no-pub`、`bash init.sh` 和 `node scripts/validate_harness.mjs` 均通过。Rust 工作区 288 项通过、31 项忽略。模拟登记失败时另启动一次当前测试程序作为写入夹具，嵌套的 1 项通过不重复计数。修改夹具的 PID 记录位置后另行重跑 Rust runner 测试通过。
- Flutter 3.50.3 / Dart 3.14.3，Windows Git Bash 的 FLUTTER_BIN 逐组执行 flutter test --no-pub。Git 相关串行组 6 文件 55 项通过，语言服务组 16 文件 64 项通过、4 跳过，剩余 506 个文件按排序轮转分成 5 组，各通过 630、846、593、552、638 项，跳过 1、5、2、0、1 项。逐项核对全量 528 个文件，3,378 项通过、13 项跳过。关窗保护条件按分析器要求补花括号后重新运行静态检查、Windows Release 构建及原生复测。
- GitNexus detect_changes(all) 覆盖 19 个文件、33 个符号，无 partial 或 truncated。评级 CRITICAL，复跑中受影响流程数有波动（曾报告 196 和 203），触及的步骤均指向 ALULA_ABI_VERSION，不用该数量推算覆盖率。工作台、GitCli 和 FFI 的事前影响评估也保留高风险，动态调度与跨语言路径由源代码核对、真实进程和集成测试补充验证。

## 首轮 CI 回归

[首轮提交 3ed5a493 的检查](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/50568698107) 在 Flutter 分片 1、10 失败。parity_src_02_test 的多根筛选和 parity_src_02_ignore_test 的切根场景均从隔离执行回传 GitRunFailure。旧的可选查询按 ProcessException 处理进程失败，新的异常只实现 Exception，导致未等待的查询把异常传到测试框架。原始日志未区分 unavailable 和 invalid，不能据此断定托管机上的具体系统错误。

以已失效的工作目录调用 changedSearchPaths，修复前确认抛出的错误无法匹配 ProcessException。修复后保留原状态码，使 GitRunFailure 继承 ProcessException，参数列表留空。未改两个失败的测试。Windows 定向复跑 git_integration_test、上述两个搜索文件及 parity_git_20_runner_test 共 17 项通过。

修复后首次全量复测时，Windows 监督器在同一根下返回了三个 PID。原断言误把整棵树的进程数固定为二。改为用夹具进程名、根 PID 和实际父 PID 精确匹配根及其直接后代，取消后仍检查整个工作区没有登记残留。四个文件的 17 项定向用例再次通过。

重新构建的 Windows Release app.so SHA-256 为 `C61F3F7B200DBE83BA76B678AB9B420277D16D990534415D41BE1C61E0E3000F`。查询 PID 10020 和 428 在 14,849 ms 内退出，HEAD、索引与文件哈希保持一致。关窗 PID 30640 和 27636 在 68 ms 内退出，应用正常退出耗时 215 ms。

修复后最终本地门禁再次执行 cargo fmt --check、flutter analyze --no-pub 和 bash init.sh。Rust 工作区及 Clippy 通过，核心库重新构建。仍为 528 个 Flutter 文件，七组分别通过 55、64、630、847、593、552、638 项，合计 3,379 通过、13 跳过。前一轮失败不计入通过结果。

## 未验证项

Linux 和 macOS 桌面实机、Windows Job Object 附加失败的真实系统环境、进程强制退出期间的真实写入、真实联网故障、N.2 多视图及逐像素对照均未覆盖。Rust 锁故障和写入超限由夹具模拟。托管检查单独按 PR 提交记录，P06 和 #710 保留。
