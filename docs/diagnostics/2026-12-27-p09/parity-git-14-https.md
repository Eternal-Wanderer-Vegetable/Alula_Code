# #689 · 处理 HTTPS 凭据助手、拒绝与重新认证

Windows x64，Git 2.56.0.windows.3，Flutter 3.50.3。以下 `$ref` 指向 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git) 的独立检出。测试数据仅在本机回环端点有效，未使用个人凭据、外部服务或修改系统信任库。

~~~powershell
node tools/vscode-parity/fixtures/git-14/https.cjs $ref
python -I -S -B tools/vscode-parity/fixtures/git-14/https_server.py --smoke
cargo test -p editor-git
cargo test -p editor-core --lib ffi::git::tests
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_14_https_test.dart test/parity_git_14_askpass_test.dart test/parity_git_14_askpass_ui_test.dart test/parity_git_20_runner_test.dart test/parity_git_20_output_test.dart test/parity_git_01_discover_test.dart test/parity_git_01_probe_test.dart test/parity_git_01_refresh_test.dart test/parity_git_01_repos_test.dart test/parity_git_01_trust_test.dart test/parity_git_05_commit_test.dart test/parity_git_05_editor_test.dart test/parity_git_05_hooks_test.dart test/parity_git_05_signing_test.dart test/parity_git_18_limit_ui_test.dart test/parity_git_18_limit_status_test.dart test/git_integration_test.dart test/merge_ffi_test.dart test/text_diff_test.dart test/parity_git_18_gitlink_test.dart test/parity_git_18_gitlink_ui_test.dart
~~~

## 固定版入口与夹具

[固定版夹具](../../../tools/vscode-parity/fixtures/git-14/https.cjs)核对提交与清单，从固定版本提取并执行 Git 扩展的 TypeScript。使用内存中的命令、进程结果、凭据 Provider、窗口、IPC 和时钟。下面的认证失败和证书异常由替身提供，不计入真实 HTTPS 证据。

| extensions/git 入口 | 固定版行为 |
| --- | --- |
| package.json 611、1565、1957、2036，src/commands.ts 3879–3920，src/repository.ts 2412–2438 | 用户用 git.fetch 发起请求，单一远端、多个远端和已有上游走各自的选择路径。取消选择不启动 Git。无独立 HTTPS 登录或重新认证命令。 |
| src/git.ts 693–710、2458–2500 | fetch 携带对应远端或 --all 及可选 --prune，不覆盖 credential.helper 或 TLS。进程继承环境，忽略标准输入。禁用终端提示和 GCM 交互仍可能调用 Askpass。 |
| src/askpass.ts 68–115 | 系统 Git 先决定是否需要 Askpass。扩展接到用户名问题后依次查询 Provider，异常和空值继续，密码按去除用户名的 authority 分开暂存，单次取用或 60 秒到期。取消输入返回空。 |
| src/repository.ts 2987–3007，src/git.ts 337–351、648–675，src/commands.ts 5561–5597、5624–5631、5656–5679 | Authentication failed 分类为 AuthenticationFailed，unable to access 下的证书错误及 401 可归为 CantAccessRemote。扩展可记录原始 stderr，展示远端或首行错误，提供打开 Git 日志和命令输出。锁或特定 rebase 的重试不适用于这些失败。重新发起需用户再次操作。 |
| package.json 3334–3359，src/autofetch.ts 107–135，src/askpass-main.ts 28–30 | 自动获取默认关闭。静默 fetch 不交互，认证失败停止自动获取，通用证书错误仍可能在下一周期运行，默认间隔 180 秒。 |

## Alula 实现

- [GitCli.readHttpsBranch](../../../app/lib/git/git_https.dart)是读取指定远端分支的内部接口。调用方明确选择交互或静默，返回该引用的对象 ID，远端没有该分支才返回空。输入和[原生端](../../../crates/editor-git/src/runner/https.rs)均校验 HTTPS 地址和分支。不接受用户信息、查询、片段、路径跳转、通配引用或注入式参数。不允许回退到旧 ProcessRunner。
- [执行器](../../../crates/editor-git/src/runner.rs)先用禁用网络协议的 `git ls-remote --get-url -- <url>` 检查 URL 改写，解析结果不吻合立即终止。再执行 `git ls-remote --heads -- <url> refs/heads/<branch>`。只允许 HTTPS，命令级强制证书验证，关闭重定向，去掉继承的跳过校验和跟踪开关，沿用 Git 自己的凭据助手及 CA 选择。校验成功结果必须为空或与单一引用精确对应的 40 或 64 位对象 ID。
- [Rust](../../../crates/editor-core/src/ffi_git.rs) 和 [Dart](../../../app/lib/bridge/alula_git.dart) 同步 ABI 126，新增 nonInteractive，保留既有命令默认值。静默允许查询助手，禁止集成面板、终端和常规交互回退。交互时仅在 Git 请求时进入[原有窗口的 Askpass](../../../app/lib/git/git_askpass.dart)，校验 HTTPS、主机与端口。每条命令最多问一次用户名、一次密码，助手已给用户名则只问密码。取消终止当前操作，拒绝后由 Git 通知助手 erase，程序不自行清凭据、记密码或重试。
- [诊断与输出](../../../app/lib/git/git_output.dart)显示认证失败、需要交互、证书验证失败或连接失败等有限类别。即使显式配置包含 ls-remote，也不预览读取结果。原生端不转发原始 stderr 或失败输出。沿用 [#688 的资源上限](parity-git-14-askpass.md)，没有新增常驻服务、缓存或自动获取循环。
- [Rust 测试](../../../crates/editor-git/tests/https.rs)用受控进程核对参数、环境、重复问题、错误主机、失败分类和输出过滤，包含离线改写预检。它与固定版夹具都独立于以下真实网络读取。

## 本机 HTTPS 读取

[端点脚本](../../../tools/vscode-parity/fixtures/git-14/https_server.py)用系统 Git 创建两套临时裸仓与工作仓，产生不同的 main 提交，提供只读的 HEAD 和 info/refs。仅绑定 127.0.0.1 动态端口，两个站点名为 localhost 和 127.0.0.1。OpenSSL 临时证书包含这两个标识，载入后删除私钥，关闭后删除证书。凭据助手按协议、主机、端口及仓库路径给出合成答复，只记录事件类别，不保存 store 数据。Windows 使用 Git 的 OpenSSL 后端。脚本的 --smoke 单独检查这套装置。

[联动测试](../../../app/test/parity_git_14_https_test.dart)自动创建含中文、空格和 Emoji 的临时目录，编译[隔离启动器](../../../tools/vscode-parity/fixtures/git-14/https_git.rs)，屏蔽系统和用户配置、代理与真实凭据存储。启动器仅允许两个测试目标，将执行器设置的交互和 TLS 策略传给系统 Git。Git 实际发起 TLS 连接，完成 Basic 认证，经助手和原生 Askpass 读取远端引用。所有情形均检查错误及诊断不含测试答复、原始 URL、认证头、环境键和目录。单测另核对缺失分支、禁止输入提前终止、等长 insteadOf 改写未访问另一仓库，以及面板仅显示目标主机和端口。

### Windows Release 实测

用临时 Flutter 测试入口直接调用同一 GitCli、AlulaGitRunner、原生库与 Askpass 辅助程序，按上述测试顺序逐项配置端点。重复验证 12 次真实读取，包含一个使用正式 GitAskpassPanel 的重授权用例。测试程序给面板填入合成答案并触发提交，其他用例以回调提供或取消应答。下表对应[事件和结果](git-https/report.json)，两仓成功结果逐位等于各自发布的 main 对象 ID。先记录 challenge 和 get，成功时后续 accepted、store、accepted 分别对应通过认证、助手收到批准、继续读取。

| 设置与操作 | 预期与实测 |
| --- | --- |
| 仓 a 已授权，手动、静默各一次 | 均无提示，助手供给凭据，读取 1df2f8d4…。 |
| 过期，再以空助手重新发起 | 首次没有提问，rejected 后 erase 一次并报认证失败。第二次同一 PID 22360 先问用户名再问密码，读取成功。 |
| 已知用户名，强制拒绝，再恢复授权 | 首次只问一次密码，rejected、erase 后终止。新请求在[实际面板](git-https/panel.png)显示 a、PID 16800 和 localhost:54757，未显示用户名。提交后读到原 SHA。 |
| 仓 b 助手无数据，静默，再手动取消 | 静默时无提示，提示诊断为需要交互。主动发起后在用户名处取消，状态已取消。两次分别只有 challenge 和 get。 |
| 仓 b 用错误 CA，再恢复正确 CA | 前者在 TLS 阶段失败，零 HTTP 和助手事件、零提示。恢复信任后无提示，读取 614409d2…。 |
| 两仓助手各给用户名，同时请求 | PID 34564 对应 a 和 localhost:54757，39904 对应 b 和 127.0.0.1:54757。两项均挂起后先答 b，仍有一项运行，再答 a。各询问一次密码，读取结果未串仓。 |

最后活动命令、面板待答请求和运行时登记的两仓 Git 进程均为零。端点退出码 0，临时 TLS 文件已清除。检查导出诊断、测试程序标准输出与错误流和已保存的报告，未见测试答复、认证头、Askpass 环境键、凭据助手设置或原始 URL。面板和记录只留目标、仓库标识、进程号、事件类型及公开测试提交等复测信息。

### Linux 端点生命周期与复测

[首轮 Linux 分片](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52068616976/job/160998440770)中，调用 Git 的 6 个用例都在执行阶段报错，拒绝无效参数的用例通过。用该轮 CI 原生库及辅助程序、Ubuntu 26.04.1 用户空间和 Flutter 3.50.3 对应的 Linux flutter_tester 复现。在同样的回环仓库上，直接调用 FFI 可以读到目标 SHA。在 Flutter 中保留 Dart 管理的常驻 Python 子进程后，两仓均返回 unavailable。系统调用跟踪看到 Dart 线程的 `wait4(-1)` 取走正常退出的 Git 预检进程，Rust 按同一 PID 等待时得到 ECHILD。没有把退出状态丢失当作读取成功。

测试在 Unix 通过 `detachedWithStdio` 将常驻端点与 Dart 的子进程等待分开，仍以管道控制生存期。输入流断开也会关停。收到 stop 后先关闭服务、删除证书，再确认 stopped 和输出流结束，Windows 另验退出码。未更改正式执行器、重试策略或证书规则。

[两轮 Linux 日志](git-https/linux-https.txt)来自 WSL2 内的 Ubuntu 用户空间。使用同一 Linux 原生库、普通用户、相同的测试源码及着色器资源，直接以 flutter_tester 运行编译后的独立测试文件。分别用发行版 Git 2.53.0 和自行编译的 Git 2.56.1 执行，均通过 7 个用例（含面板）及初始化和收尾。未覆盖正式 Linux 桌面或其他长寿命 Dart 子进程与原生子进程并存的情形。

## 回归与资源

GitNexus 编辑前将 GitCli、_git、_runTracked、AlulaGitRunner、gitDiagnostic、GitOutput.begin 及 Rust Execution 标为极高风险，涉及状态、提交、认证及输出流程。GitOutput 及 Rust execute_inner、execute_interactive、execute_local 等为高风险，额外回归共享本地执行路径的子模块。未解析的 FFI、注册和动态调用另查源码。首轮联动测试中 Windows Git 禁止交互时返回 `unable to get password from user`，原先落入普通错误。补齐分类和等长地址改写验证后，新增 Flutter 7 项，定向回归 90 项全部通过。

测试入口、标准 Release 及 app/native 的核心库、Askpass 程序各自 SHA-256 相同。[标准空窗](git-https/689-after.json)用 mem-probe 每秒采样一次持续 30 秒，进程树私有字节峰值 228.0 MiB，尾段中位数 213.0 MiB，较[上项](git-askpass/688-after.json)低 0.9 MiB，较[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 33.8 MiB。单次空窗不能判定改动的内存影响。构建时仍有 cargokit 解析 AppData 和 media_kit 缺包提示，两次 Release 均构建成功并启动。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 366 项通过、31 项忽略，Clippy 零警告，Flutter 3,852 项通过、14 项跳过，Harness 100/100。首个提交前 GitNexus 重建后全量变更分析显示 28 个文件、92 个符号、17 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险为极高。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享的 Git 执行器与客户端仍为极高风险。

Linux 夹具修复提交前再次执行全量变更分析，本次差异 5 个文件、8 个符号，图谱识别的受影响流程为 0，风险低，未标记 partial 或 truncated。测试入口与外部脚本的编辑前影响查询为 UNKNOWN，另核对测试注册、启动和收尾调用，并运行上述真实环境验证。

## 差异和未验证项

- 本项验证 HTTPS 认证与只读引用查询。Alula 暂无独立登录、重新认证或完整 fetch 入口，未添加自动获取、终端注入、凭据 Provider、缓存或 P13 账户服务。面板截图来自 Windows Release 测试宿主，未走完整工作台菜单。只接受明确的 HTTPS 仓库路径和单分支，重定向与地址改写受到限制。相较固定版，错误仅展示筛选后的分类，静默失败不会定时再试。
- 端点使用静态 Git HTTP 引用、回环 TLS、临时测试凭据和受控助手，实际运行系统 Git。未使用系统密钥库或用户的全局配置，未验证外部托管平台、智能 HTTP、OAuth、企业代理、硬件密钥、Schannel 和所有 Git 版本、语言或第三方助手。任意外部助手可能自行启动 UI、存储数据或忽略静默配置。预检和读取是两个进程，无法排除期间外部修改 Git 配置。可信 Git 和助手自身可访问凭据，未承诺清除进程内存。
- 未进行完整上游桌面、原生键鼠与 IME、几何像素、跨平台原生交互、异常资源压力和长期内存验收。未改编辑器文本协议，定向包含文本差分、FFI 与慢 Git 时编辑保存回归。
