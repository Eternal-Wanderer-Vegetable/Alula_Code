# #688 · 将 Git Askpass 请求路由到对应窗口

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。固定版为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)。以下以 `$ref` 表示该版本的独立检出。只使用合成数据和本地仓库，未联系远端或读取系统凭据。

~~~powershell
node tools/vscode-parity/fixtures/git-14/askpass.cjs $ref
cargo test -p editor-git
cargo test -p editor-core --lib ffi::git::tests
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_14_askpass_test.dart test/parity_git_14_askpass_ui_test.dart test/parity_git_20_runner_test.dart test/parity_git_20_output_test.dart test/parity_git_01_discover_test.dart test/parity_git_01_probe_test.dart test/parity_git_01_refresh_test.dart test/parity_git_01_repos_test.dart test/parity_git_01_trust_test.dart test/parity_git_05_commit_test.dart test/parity_git_05_editor_test.dart test/parity_git_05_hooks_test.dart test/parity_git_05_signing_test.dart test/parity_git_18_limit_ui_test.dart test/parity_git_18_limit_status_test.dart test/git_integration_test.dart test/merge_ffi_test.dart test/text_diff_test.dart
~~~

## 固定版入口与对照

没有单独请求认证的用户命令。[固定版夹具](../../../tools/vscode-parity/fixtures/git-14/askpass.cjs)校验提交和设置，提取扩展 TypeScript，在内存替身中执行 Askpass、TerminalEnvironmentManager、IPC 客户端与服务端及 askpass-main。窗口、输入、计时器、写入和传输均为隔离替身。未启动上游桌面或连接真实管道。

| extensions/git 内的入口 | 固定版实测行为 |
| --- | --- |
| package.json 3942–3946、3958–3962，src/main.ts 67–94，src/askpass.ts 24–66、161–169 | git.useIntegratedAskPass 与 git.terminalAuthentication 默认 true，作用域 window。前者关闭时不覆盖环境。开启时提供 GIT_ASKPASS、SSH_ASKPASS、SSH_ASKPASS_REQUIRE=force，IPC 不可用时提供空脚本。git.enabled 关闭时拒绝回复。 |
| src/git.ts 697–703、2484，src/terminal.ts 19–51，src/askpass-main.ts 15–43 | 进程环境带命令和静默标志。静默 fetch、缺少管道或未知类型被拒绝。终端还要求 terminalAuthentication 开启，只注入 HTTPS 路径。 |
| src/askpass.ts 68–158 | HTTPS 按类型提示，仅密码遮罩。Provider 取得的用户名与主机关联，密码单次取出，60 秒逐出。SSH 口令遮罩、指纹确认选择 yes/no。取消返回空串，失焦保持提示。 |
| src/ipc/ipcClient.ts 12–44，src/ipc/ipcServer.ts 31–60、74–125，askpass.sh、ssh-askpass.sh | 通过窗口 IPC 的 /askpass 路由类型和参数。两个窗口的三条请求逆序回复仍归属正确。脚本经临时文件中转。夹具关闭时由模拟宿主取消输入，不能从中推断原版自动取消、按 PID 校验或等待超时。 |

## Alula 实现与验证

- [工作台](../../../app/lib/workbench/workbench_page.dart)在受信任工作区按窗口配置、Git 启用状态和仓库生命周期决定是否接入。[Dart 桥](../../../app/lib/bridge/alula_git_askpass.dart)将所有者绑定到发起命令的窗口和根路径。每个请求固定 Git PID 和一次性 ID。切换活动仓库不会改变应答目的地。只在相应命令存活期间每 100 ms 查询一次，等待面板时停查。结束、取消、关闭、禁用时撤销，迟到答复无效。
- [版本 125](../../../app/lib/bridge/alula_core.dart)与 [Rust FFI](../../../crates/editor-core/src/ffi_git.rs)两侧同步。Execute 按需附带 askpassPath，readAskpass 只领取一次，finishAskpass 核对命令票号和请求 ID。回复只经进程内 FFI 与本机临时连接返回，未拼入 shell、参数或日志。未启用时保留原命令路径。
- [Rust 执行器](../../../crates/editor-git/src/runner.rs)按单条命令创建 [IPv4 回环端点](../../../crates/editor-git/src/askpass.rs)，动态端口与操作系统随机生成的 32 字节令牌仅随子进程环境传递。[独立辅助程序](../../../crates/editor-git/src/bin/alula-askpass.rs)与核心一起构建，使用绝对路径，成功仅向调用方管道写应答。无临时凭据文件或常驻服务。未完成的首帧最多等 1 秒，原命令超时仍生效。每个命令最多 8 轮提示，问题和回复各最多 4096 UTF-8 字节。读命令最长 30 秒、写命令最长 120 秒，本例 SCM 状态查询 15 秒。
- [提示解析](../../../crates/editor-git/src/askpass/description.rs)只传递类别、校验后的目标与可选指纹。已提示的命令禁用输出预览，丢弃命中的凭据回显。成功状态的输出若因回显被清空则返回不可用。未提示的查询仍可使用原 Git 输出预览。[非模态面板](../../../app/lib/git/git_askpass.dart)每窗上限 8，逐项应答，用户名与密码、口令都遮罩。可切回编辑器，失焦即清空输入和撤销历史。快捷键故障诊断跳过凭据焦点，关闭复制、剪切、菜单、预测和自动填充，不做会话恢复。
- [Rust 集成测试](../../../crates/editor-git/tests/askpass.rs)在隔离目录关闭系统与全局凭据配置，使用真实 Git credential fill 本地请求两次，覆盖辅助程序路径含中文、单引号、空格与 Emoji。检查并发、错误 ID、非授权连接、取消、超时、成功和失败回显。[工作台和桥测试](../../../app/test/parity_git_14_askpass_test.dart)用[受控替身](../../../tools/vscode-parity/fixtures/git-14/runner.rs)对两窗口与两个同名仓库发起三条请求，反序回复，按 PID 逐一核对。再测顺序两问、SSH、超时、迟到、关闭、禁用、诊断导出、失败记录重试和编辑保存。[面板测试](../../../app/test/parity_git_14_askpass_ui_test.dart)另核对失焦、剪贴板平台通道、快捷键、超限输入、旧回调和队列清理。

## Windows 桌面复测

临时 Release 入口调用正式 main，仅附加按触发文件导出 Flutter 帧。用 `rustc --edition 2021 tools/vscode-parity/fixtures/git-14/runner.rs -o git-runner-688.exe` 编译替身。各窗使用独立配置目录，关闭系统和全局 Git 配置，隔离测试仓库均叫 repo，分别选用 alpha、beta 和 disabled 分支。只在测试目录显式信任，设置 git.path 指向替身，git.commandsToLog 包含 status，关闭自动刷新和自动保存。除 disabled 外保留默认集成设置。在 .git/askpass-mode 写入下列模式后刷新，受控程序只截获 status，使用实际辅助程序，其他命令交给本机 Git。每条报告依次记录模式、类型、父 Git PID、辅助 PID、阶段。

| 操作 | 预期与观测 | 证据 |
| --- | --- | --- |
| alpha 请求密码并取消 | 19208 / 6924 仅启动，无成功记录。原编辑器和上次状态可用。 | [请求](git-askpass/alpha/first.png) · [取消](git-askpass/alpha/cancelled.png) |
| 两窗分别写 alpha、beta，同时刷新，先回复 beta，再回复 alpha | 目标不同。beta 的 3420 / 4504 收到正确回复，alpha 的 37836 / 43288 仍在等待。随后用 Enter 提交 alpha，两个结果均为 ok。 | [alpha](git-askpass/alpha/pending.png) · [beta 遮罩](git-askpass/beta/masked.png) · [beta 完成](git-askpass/beta/sent.png) · [alpha 仍在等待](git-askpass/alpha/waiting.png) · [alpha 完成](git-askpass/alpha/sent.png) |
| beta 输入但不提交，超时后改为 confirm 并重新检测 | 42012 / 36652 退出，提示请求超时。新请求显示测试主机与合成指纹，选择“是”后 25732 / 29232 成功，恢复仓库视图。 | [超时](git-askpass/beta/timeout.png) · [确认](git-askpass/beta/confirm.png) · [恢复](git-askpass/beta/recovered.png) |
| alpha 使用 sequence，等待用户名时切到编辑器，在第 13 行末输入 ` edit688` 并保存，再逐项应答 | 同一 Git 41596 先后使用 22960、29768，结果均为 ok。磁盘全文仅按预期修改，BOM、18 个 CRLF、组合字符和 ZWJ Emoji 均保留。 | [保存](git-askpass/alpha/saved.png) · [第二问](git-askpass/alpha/second.png) · [完成](git-askpass/alpha/answered.png) |
| 两窗分别使用 alpha、passphrase。alpha 输入后不提交就关窗 | 37688 / 28008 随 alpha 退出。beta 的 25572 / 43068 保持等待并成功取得本窗回复。 | [关前](git-askpass/alpha/closing.png) · [关后](git-askpass/beta/alone.png) · [提交后](git-askpass/beta/passed.png) |
| beta 使用 echo，测试替身只在回复正确时向标准输出和标准错误写固定测试值并退出 1 | 辅助程序回复成功，Git 操作报告失败，通知和输出面板无应答。 | [错误与输出](git-askpass/beta/failure-output.png) |
| 新窗显式设 git.useIntegratedAskPass 为 false，使用 disabled | 未注入集成辅助程序或内部端点环境，报告 helper PID 为 0，SCM 正常显示。 | [关闭集成](git-askpass/disabled/off.png) |

## 资源与门禁

[alpha](git-askpass/alpha/result.json)、[beta](git-askpass/beta/result.json)、[disabled](git-askpass/disabled/result.json) 分别保存报告、进程和磁盘状态。每次按应用与记录的进程 ID、路径、父子关系和启动时间核对，仅读取目标进程命令行并保存检测结果，查询本地 TCP 表统计回环连接两端。双窗首次同时等待时，每窗采到应用、Git 替身、辅助进程各 1 个，各 1 个监听和同一连接的 2 个已连接端点，私有字节合计分别 349.0、354.8 MiB。应答后两窗各剩应用，均无监听和已建立连接。第二轮关闭 alpha 后计数分别为 0 和 3。全部关闭后相关进程、监听和已建立连接均为 0。

各次命令行检测无漏检或命中。关窗后扫描各隔离配置目录的 9、6、6 个文件，无跳过或不可读项。应用 stdout、stderr、替身记录和 session.json 另做匹配，均无合成回复或令牌环境键名。阶段为离散样本，未测瞬时峰值。标准 Release、截图构建、app/native 的核心与辅助程序各自 SHA-256 一致。[标准空窗](git-askpass/688-after.json)用 mem-probe 每秒采样，共 30 秒，私有字节峰值 229.0 MiB，尾段中位数 213.9 MiB，较[上项](git-limit/687-after.json)低 1.1 MiB，较[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 34.7 MiB。单次空窗波动不能归因于本次改动。

GitNexus 编辑前标记 AlulaGitRunner、_WorkbenchPageState、_refreshGit 和 execute_with_editor 为极高风险，命令回收、时间线与 execute_inner 为高风险，涉及读取、刷新、提交与关窗。对未能解析的 FFI 版本、按键回调、新文件和构建入口已另查绑定和实际调用。两套 build_core 脚本均实测。Flutter 新增 12 项，定向回归共 75 项通过。首轮工作台测试在 Git 报错后误用已禁用的普通刷新命令，改用失败记录的状态重试并先收起遮挡的通知，确认可再次请求并在关窗时撤销。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 364 项通过、31 项忽略，Clippy 零警告，Flutter 3,845 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 52 个文件、182 个符号、6 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险为高。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 执行器仍为极高风险。

## 差异和未验证项

- 仅接入受信任工作台由命令执行器托管的 Git 请求。源码管理命令、刷新及相应读取支持，独立的安装探测、扫描、被动图表和行责任等未接入的读取不主动弹窗。未添加远程操作、凭据 Provider、终端注入或凭据缓存。禁用时不覆盖外部认证环境。固定版的普通用户名可见、失焦保留输入，Alula 遮罩全部凭据并在失焦时清空。只提供筛选过的目标和指纹，未知信息明示，未展示完整密钥路径。
- 凭据由 Git 或 SSH 请求，外部调用方按其协议提供问题参数，原问题可能含用户名或路径。实测只核对受控进程命令行未含测试应答和令牌键名。回环令牌限制本次 Git 子进程树的请求，不能防御已控制宿主、能读进程环境或内存的程序、恶意 Git 本身或其受信任子进程。不保证运行库内存清零或识别任意变换的回显。应用无主动复制和持久化。剪贴板在 Flutter 平台通道验证，未读取用户系统剪贴板。
- 未验证真实网络、外部凭据管理器、硬件密钥、隧道与代理、所有本地化提示、完整上游桌面、像素差异、长期内存走势、Linux 或 macOS 原生交互及发布签名。
