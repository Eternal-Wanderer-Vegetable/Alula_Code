# #691 · 衔接终端中的 Git 认证和提交编辑请求

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3。固定版为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)，下文 `$ref` 指向该提交的独立检出。场景只用临时仓库和合成回答，不连接远程服务。

## 固定版入口和协议夹具

[terminal.cjs](../../../tools/vscode-parity/fixtures/git-14/terminal.cjs)核对固定提交和清单，抽取并执行 Git 扩展和终端平台的 TypeScript。窗口、文档、终端进程、IPC 传输和用户输入由内存替身提供。以下结果只覆盖这条调用链。

| 固定版入口 | 实测与预期 |
| --- | --- |
| extensions/git/package.json 3529–3533、3942–3962，src/main.ts 67–94，src/terminal.ts 15–52 | Git 启动和环境相关设置更新时重新收集环境。git.enabled 关闭时清空。启用 Git 时即使两组都关，仍贡献 VSCODE_GIT_IPC_HANDLE。 |
| src/askpass.ts 161–169，src/gitEditor.ts 24–35、56–63 | git.terminalAuthentication 与 git.useIntegratedAskPass 默认开启，两者都开才贡献 GIT_ASKPASS 和三项启动参数，无 SSH_ASKPASS。git.terminalGitEditor 默认关，git.useEditorAsCommitInput 默认开，两者都开才贡献 GIT_EDITOR 和三项启动参数。默认共 5 项，全开共 9 项。 |
| src/vs/platform/terminal/common/environmentVariableCollection.ts 71–106、120–157，terminalEnvironment.ts 127，src/vs/workbench/contrib/terminal/browser/terminalProcessManager.ts 495–519、759–774，terminalInstance.ts 2386–2412 | strictEnv 不参与扩展环境合并。改变设置不会改写旧进程，重启后取新值，部分未交互终端可自动重启。原有句柄仍派发给原窗口。 |
| extensions/git/src/ipc/ipcServer.ts 69–125，src/gitEditor.ts 37–53，src/git-editor-main.ts 12–18，src/commands.ts 2659–2704，package.json 2850–2859 | 编辑器以非预览标签打开。保存不结束请求，关闭同 URI 文本标签才结束。两窗口同 URI 互不影响。编辑区的接受动作关闭标签，放弃动作清空、保存并关闭，保存失败仍等待。正常接受与放弃均令助手退出 0，打开失败退出 1，IPC 返回 false 仍可退出 0。模拟关闭服务后新请求失败，已有标签监听仍等关闭。 |

## Alula 的 Git 会话接口

- [工作台](../../../app/lib/workbench/workbench_page.dart)保留资源管理器「路径操作… → 在集成终端中打开」的 cwd 规则。提供终端的宿主接收 `openGitSession`，只在新进程启动时调用，按 cwd 所属的已开放、已信任仓库和当前窗口设置取快照。严格环境、两个功能均不可用或没有归属仓库时返回空。关闭 Git、撤销信任、关闭仓库或销毁工作台会撤销对应会话。
- [GitTerminalSession](../../../app/lib/git/git_terminal.dart)只返回该子进程要覆盖的变量。保留本机其他设置，不写进全局环境。认证使用随应用分发的 alula-askpass，编辑命令通过 Git shell 引用同一助手并指定 `--terminal-editor`。每个会话各有一组临时 IPv4 回环端口、随机令牌和仓库根。助手与窗口先各验证令牌的一半，随后传送带长度的单个请求，拒绝错误根、错窗口的令牌、未授权类型、重复字段及额外数据。原有 SCM 请求优先，不回退到终端。
- 限每窗 32 个会话、8 条同时连接，握手 5 秒、收包 10 秒、交互 300 秒、发送 5 秒。帧至多 8 MiB，编辑内容和结果各 1 MiB，认证应答 4096 字节且仅单行。会话只在使用时监听，断开时清空环境视图、撤销请求、关闭连接，无后台轮询。已启动进程的环境副本由终端宿主负责回收。
- [Rust 助手](../../../crates/editor-git/src/askpass/terminal.rs)校验工作目录，只把类型、脱敏主机、助手 PID 和根发给[原窗口的遮罩面板](../../../app/lib/git/git_askpass.dart)。不向终端注入 SSH 提示，回答只返回到 Git 管道。会话持有者是信任边界，终端中的子进程可继承环境并发起请求。面板提示确认刚发起了操作，助手 PID 不证明 Git 父进程的身份。
- [文件检查](../../../crates/editor-git/src/askpass/terminal/editor.rs)只支持该根普通 .git 目录的 COMMIT_EDITMSG 和 MERGE_MSG，拒绝链接、重解析点、硬链接、非法 UTF-8、越界路径和变更过的目标。写前按句柄复核身份、修改时间、长度和原文。工作台复用 [Git 提交编辑页](../../../app/lib/git/git_commit_editor.dart)，保存只更新保存点。主动接受写入最终内容并返回 0，主动放弃写空并返回 0。终端或根关闭时中止并返回 1，不应用编辑。无明文中间文件，写入报错时尝试原地恢复。强杀和断电时不能保证原子性。

## 复测和本地门禁

~~~powershell
bash scripts/build_core.sh
node tools/vscode-parity/fixtures/git-14/terminal.cjs $ref
cargo test -p editor-git
Set-Location app
flutter test --no-pub test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_ssh_test.dart test/parity_git_14_https_test.dart test/parity_git_14_askpass_test.dart test/parity_git_14_askpass_ui_test.dart test/parity_git_20_runner_test.dart test/parity_git_20_output_test.dart test/parity_git_01_discover_test.dart test/parity_git_01_probe_test.dart test/parity_git_01_refresh_test.dart test/parity_git_01_repos_test.dart test/parity_git_01_trust_test.dart test/parity_git_05_commit_test.dart test/parity_git_05_editor_test.dart test/parity_git_05_hooks_test.dart test/parity_git_05_signing_test.dart test/parity_git_18_limit_ui_test.dart test/parity_git_18_limit_status_test.dart test/git_integration_test.dart test/merge_ffi_test.dart test/text_diff_test.dart test/parity_git_18_gitlink_test.dart test/parity_git_18_gitlink_ui_test.dart
~~~

[Rust 用例](../../../crates/editor-git/tests/terminal.rs)验证真实 Git credential fill、助手退出码、BOM、CRLF、Emoji、错误对端、跨根与文件替换。[回环协议](../../../app/test/parity_git_14_terminal_test.dart)独立覆盖两窗相同根、会话界限、错误请求、迟到响应和关闭。[工作台用例](../../../app/test/parity_git_14_terminal_git_test.dart)从真实菜单取得回调，使用重定向管道直接启动 Git。实测默认仅认证，更新为仅编辑，再禁用两个父开关后新会话无贡献。前两个会话仍分别完成凭据和提交操作。保存后进程等待，接受产生含 Emoji 的新提交。放弃和关终端都不改变 HEAD，消息分别为空和原文。关仓库时未提交的密码被撤销，会话 JSON 无回答或环境字段。

## 实际终端 · Windows 外部 ConPTY

[独立 Release 入口](../../../app/tool/parity_git_14_terminal_probe.dart)使用 WorkbenchPage 和实际分发的助手。[驱动](../../../tools/vscode-parity/fixtures/git-14/terminal_pty.py)在独立 ConPTY 中启动 cmd.exe，检查控制台标准流，运行本机 Git，核对退出状态。Git credential fill 的输入和输出另外用匿名管道传递，脚本只校验合成回答是否匹配。每次启动单独的子进程组，超时 120 秒关闭。常规应用不加载 QA 入口或 Python。

从仓库根运行以下 PowerShell 命令。请在新建的隔离目录中复测。首次出现资源管理器时等待 fixture.txt 有暂存标记，右键进入[路径操作，选择在集成终端中打开](git-terminal/path.png)。探针自动填写控件并触发按钮，检查提交、消息文件、UI 和环境回收，结果写入输出目录。本次用定向窗口消息触发菜单，临时入口仅额外提供按需获取 Flutter 图层截图的能力。

~~~powershell
$run = Join-Path $env:TEMP ([guid]::NewGuid().ToString())
$env:ALULA_PROBE_OUTPUT = (New-Item -ItemType Directory -Path "$run/output" -Force).FullName
$env:ALULA_PTY_SITE = "$run/pty"
$env:ALULA_PTY_PYTHON = (Get-Command python.exe).Source
$env:ALULA_PTY_SCRIPT = (Resolve-Path tools/vscode-parity/fixtures/git-14/terminal_pty.py).Path
python -m pip install --only-binary=:all: --target $env:ALULA_PTY_SITE pywinpty==3.1.2
Set-Location app
flutter build windows --release --no-pub --target tool/parity_git_14_terminal_probe.dart
$exe = (Resolve-Path build/windows/x64/runner/Release/alula_app.exe).Path
$env:ALULA_CORE_PATH = Join-Path (Split-Path $exe) alula_core.dll
$env:HOME = $env:APPDATA = $env:LOCALAPPDATA = $env:USERPROFILE = (New-Item -ItemType Directory -Path "$run/profile").FullName
& $exe
~~~

[四项运行记录](git-terminal/report.json)均通过。各次终端结束后环境视图已清空，面板和编辑栏均已收回。关测试窗口前另查其监听端口和直属子进程，均为零。输出目录的 JSON 和日志中未检出测试回答或会话令牌。

| 真实命令与场景 | Git 退出码 | 核对结果 |
| --- | --- | --- |
| [credential fill](git-terminal/credential.png) | 0 | 面板显示仓库、终端助手 PID 和脱敏目标，遮罩输入返回预期合成回答。 |
| [commit 接受](git-terminal/accept.png) | 0 | 提交标题含 Emoji，正文中文，读取实际提交核对文本相等。 |
| commit 放弃 | 1 | 消息为零字节，HEAD 不变。 |
| commit 等待中调用会话 close | 1 | 原始消息完整保留，HEAD 不变。此场景主动调用 Git 会话的关闭接口，让 Git 先退出，未模拟强杀整个前台进程组。 |

标准 Release、探针和 app/native 的 alula_core.dll 与 alula-askpass.exe 各自 SHA-256 一致。[普通 Release 空窗](git-terminal/691-after.json)用 mem-probe 每秒采样 1 次，共 30 秒。进程树私有字节峰值 231.0 MiB，尾段中位数 215.9 MiB，较[上项](git-ssh/690-after.json)低 2.1 MiB，较[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 36.7 MiB。空窗没有启动终端，不能据此估算活动会话的开销。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 374 项通过、31 项忽略，Clippy 零警告，Flutter 3,865 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 27 个文件、162 个符号、4 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台仍为极高风险。

## 差异和未验证项

- [P10 / feat-032](../../03-里程碑计划与验收标准.md)尚未提供内置 PTY。普通发行版没有终端宿主时，资源管理器仍会说明不可用。接入时，每次启动、重启或拆分都须在对应窗口按 cwd 重新取会话，严格环境不取值。仅将增量合并到目标子进程，不可写进配置、日志或恢复数据。启动失败、终端退出或销毁时调用 close 并回收进程树。还须在 P10 验证终端复用、设置过期和自动重启、shell integration、提交后刷新、恢复、跨窗、终止和资源释放。
- 固定版可单独保留 IPC 变量。Alula 两组都关时不建立监听，使用同一原生助手和私有回环协议，不复用上游 Node、IPC 标识或终端状态提示。工作台复用保存点和关闭编辑页的逻辑，主动接受先保存，不等待上游的保存确认。仅按已打开的可信根提供会话，不能覆盖切换到其他仓库后的动态归属。同一根有待决编辑时拒绝新的终端编辑。暂不支持 gitfile、任意编辑目标、非英文认证提示、终端 SSH 或更大消息。终端进程可自行修改或泄露继承的环境，已有系统凭据助手及 Git 自身的终端回退仍由外部工具控制。
- 此处只核对 Git 回调，未改变 FFI 或文本偏移口径。未测 Linux 和 macOS 原生终端、完整上游桌面、真实托管登录、真实用户键盘或 IME、外部并发改写的所有竞争时序、长时会话或强制断电。
