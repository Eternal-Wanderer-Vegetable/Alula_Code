# #690 · 处理 SSH 主机确认和密钥口令提示

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3（OpenSSH 10.6p1，OpenSSL 3.5.9）。参考版本为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)。以下 `$ref` 指向该版本的独立检出。未使用个人身份、外部 SSH 仓库或现有代理中的密钥。

## 固定版入口与夹具

[独立夹具](../../../tools/vscode-parity/fixtures/git-14/ssh.cjs)核对提交与清单，执行提取的扩展 TypeScript。进程结果、SSH 交互、代理、IPC、窗口、脚本分词与文件均用受控输入模拟。真实 Git 和 OpenSSH 结果另列。

| extensions/git 内的入口 | 固定版实测 |
| --- | --- |
| package.json 611、1565、1957、2036、3089，src/commands.ts 3879–3920 | 通过命令面板、源码管理标题、仓库菜单等进入 git.fetch，没有单独的 SSH 登录、添加身份、启动代理或修改信任的命令。 |
| src/git.ts 693–710，src/main.ts 67–94，src/askpass.ts 33–49、161–168 | 继承已有 SSH_AUTH_SOCK、GIT_SSH_COMMAND 等，主机校验和已有身份由客户端处理。git.useIntegratedAskPass 默认开启，注入 SSH_ASKPASS 和 SSH_ASKPASS_REQUIRE=force。禁用时不注入。终端认证未注入 SSH。 |
| ssh-askpass.sh 2–5，src/askpass-main.ts 15–40，src/askpass.ts 117–158，src/util.ts 822–852 | 静默 fetch 不弹窗。其他 SSH 请求经 IPC 返回一行，应答 yes 或 no，关闭时空行。已知主机及代理可用时模拟零问，首次可先确认再询问遮罩口令。实例中包含空格的密钥路径末尾保留标点。 |
| 同上 | 识别依赖切词后的位置，未读取 SSH_ASKPASS_PROMPT。主机后有括号地址时指纹含句末点，去掉地址时误读为下一句的 Are。仅有 Continue? 且标志为 confirm 时 IPC 调用失败，不弹框。 |
| src/git.ts 648–660、2487–2499、2558、2648，src/commands.ts 5561–5597、5656–5679 | 含 Could not read from remote repository 时，拒绝、口令错误、主机变化、断线都可归为 RemoteConnectionError。默认显示 Git 首行错误并提供日志及命令输出，可能含原始错误和提示信息。 |

## Alula 入口与自动化回归

- [GitCli.readSshBranch](../../../app/lib/git/git_ssh.dart)和 [HTTPS](../../../app/lib/git/git_https.dart)共用[单一分支读取](../../../app/lib/git/git_remote_read.dart)，不接受带密码、选项、查询或片段的目标及分支模式。只接受明确的 ssh:// 地址，可有登录名和端口。通过原有 ABI 126 的 Execute、nonInteractive 和 Askpass 操作，成功返回目标分支的对象 ID，分支缺失才返回空。
- [原生读取](../../../crates/editor-git/src/runner/https.rs)用禁用协议的 --get-url 检查改写，再允许指定协议执行 ls-remote --heads。[SSH 策略](../../../crates/editor-git/src/runner/ssh.rs)保留用户选择的客户端、SSH 配置、代理和信任库。没有设置跳过确认、接受新主机或忽略已知主机的选项，未启动常驻代理。静默模式仍可使用代理，不启动集成面板，禁止终端回退。原有单次读取限时 15 秒。
- [提示解析](../../../crates/editor-git/src/askpass/description.rs)处理带端口的方括号形式，验证唯一 SHA256 或 MD5 指纹。[SSH 提示策略](../../../crates/editor-git/src/askpass/ssh.rs)绑定命令目标，拒绝错主机、错端口、缺失指纹及重复询问。密钥路径、账号和原始提示留在本地进程侧。同一密钥不重复索要口令，不同身份仍可各问一次，沿用[每命令至多 8 轮和每窗 8 项上限](parity-git-14-askpass.md)。集成入口只在命令存活时运行。
- [面板](../../../app/lib/git/git_askpass.dart)明确显示主机、端口、仓库、Git PID 与指纹。用户可拒绝、取消或核对后继续。缺失目标或指纹时禁用确认，Esc 取消。密钥口令遮罩。拒绝时返回 no 或按 SSH_ASKPASS_PROMPT=confirm 的语义返回非零退出码。[诊断](../../../app/lib/git/git_output.dart)区分主机未确认、已知主机密钥变化、认证失败、无法连接和取消，不预览原始命令输出。
- [Rust 测试](../../../crates/editor-git/tests/ssh.rs)覆盖受控子进程发问、yes/no、错误目标与拒绝后伪成功。另验证 GIT_SSH_COMMAND、SSH_AUTH_SOCK、SSH_AGENT_PID 设置不被覆盖。[Flutter 测试](../../../app/test/parity_git_14_ssh_test.dart)用[模拟传输](../../../tools/vscode-parity/fixtures/git-14/ssh_probe.rs)和真实 Askpass 辅助程序验证 UI、FFI、同一操作的两次提示、拒绝与取消、重试限制、脱敏和回收。常规自动测试不依赖 SSH 服务或个人身份。

~~~powershell
node tools/vscode-parity/fixtures/git-14/ssh.cjs $ref
cargo test -p editor-git
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_14_ssh_test.dart test/parity_git_14_https_test.dart test/parity_git_14_askpass_test.dart test/parity_git_14_askpass_ui_test.dart test/parity_git_20_runner_test.dart test/parity_git_20_output_test.dart test/parity_git_01_discover_test.dart test/parity_git_01_probe_test.dart test/parity_git_01_refresh_test.dart test/parity_git_01_repos_test.dart test/parity_git_01_trust_test.dart test/parity_git_05_commit_test.dart test/parity_git_05_editor_test.dart test/parity_git_05_hooks_test.dart test/parity_git_05_signing_test.dart test/parity_git_18_limit_ui_test.dart test/parity_git_18_limit_status_test.dart test/git_integration_test.dart test/merge_ffi_test.dart test/text_diff_test.dart test/parity_git_18_gitlink_test.dart test/parity_git_18_gitlink_ui_test.dart
~~~

## Windows Release 真实复测

以下从仓库根目录运行。需要 Windows 桌面构建工具、Rust、Git for Windows 自带的 ssh、ssh-agent 和 ssh-add，另备 Python 3.12 以上独立虚拟环境，本次为 3.14.6 与 Paramiko 5.1.0。用新的临时目录，无须启用系统 sshd、Windows 代理服务或使用现有密钥。

~~~powershell
$tmp = New-Item -ItemType Directory (Join-Path $env:TEMP ("alula-ssh-" + [guid]::NewGuid()))
python -m venv "$tmp/venv"
$env:ALULA_SSH_PYTHON = "$tmp/venv/Scripts/python.exe"
& $env:ALULA_SSH_PYTHON -m pip install paramiko==5.1.0
$env:ALULA_SSH_GIT = (Get-Command git.exe).Source
$env:ALULA_SSH_FIXTURES = (Resolve-Path tools/vscode-parity/fixtures/git-14).Path
& $env:ALULA_SSH_PYTHON -I -B "$env:ALULA_SSH_FIXTURES/ssh_server.py" --smoke
$env:ALULA_PROBE_OUTPUT = (New-Item -ItemType Directory "$tmp/run").FullName
bash scripts/build_core.sh
Push-Location app
flutter build windows --release --no-pub --target tool/parity_git_14_ssh_probe.dart
$bin = (Resolve-Path build/windows/x64/runner/Release).Path
$env:ALULA_CORE_PATH = "$bin/alula_core.dll"
$proc = Start-Process "$bin/alula_app.exe" -WorkingDirectory $bin -WindowStyle Hidden -Wait -PassThru
$proc.ExitCode
Get-Content "$env:ALULA_PROBE_OUTPUT/report.json"
flutter build windows --release --no-pub
Pop-Location
~~~

[端点脚本](../../../tools/vscode-parity/fixtures/git-14/ssh_server.py)仅绑定 127.0.0.1 随机端口。临时仓库由真实 Git 生成，端点仅允许指定公钥和固定的只读 git-upload-pack 命令，返回该仓库真实的 v0 引用通告，不提供通用 shell、写入或转发。测试专用 OpenSSH 配置使用 StrictHostKeyChecking ask，已知主机文件起初为空。独立 ssh-agent 只装载或移除本次生成的身份。--smoke 用单独测试脚本应答，用于区分装置故障和应用行为。

[Release 测试入口](../../../app/tool/parity_git_14_ssh_probe.dart)用管道发送随机口令，构建[临时启动器](../../../tools/vscode-parity/fixtures/git-14/ssh_client.rs)隔离全局配置，限定测试仓、命令和允许的协议，向 Git 传递测试 SSH 配置和代理。它调用正式 GitCli、原生库、辅助程序和 GitAskpassPanel，按请求匹配目标及指纹，在面板控件中触发应答或撤销。测试单独构建的窗口未加入工作台菜单。截图为输入前的 Flutter 图层，显示回环地址和一次性主机公钥指纹。

| 操作 | 预期及[实测](git-ssh/report.json) |
| --- | --- |
| 未知主机，分别拒绝、取消 | 各一次主机提示，分别为 hostKeyRejected 和 cancelled。未写已知主机，未提供引用。 |
| 首次确认后输入密钥口令 | [核对指纹](git-ssh/confirm.png)与[密钥口令](git-ssh/passphrase.png)同属 client 仓、端口 64405、受管进程 23084。只有此例新增主机记录。读到 main 的 9377f4df…。 |
| 已知主机、空代理 | 只问一次口令，成功。取消口令或关闭命令所有者时均撤销，静默调用返回 interactionRequired，没有新提示。 |
| 临时代理已装载 | 交互、静默各一次均直接成功，不询问口令。 |
| 同地址替换主机密钥，随后恢复主机并拒绝身份，再断线 | 分别为 hostKeyMismatch、authentication、cannotConnect。三次均不弹确认、不替换已知主机、不返回引用。 |
| 重连，随后移除代理中的身份 | 重连直接成功，移除后询问一次口令并成功。 |

共 14 次，6 次成功的 SHA 均与裸仓发布值逐位相等，其他请求均未取得引用。完成每次读取后无待答、未结束命令或该仓运行时 Git。每 110 ms 间隔查询[进程树](git-ssh/processes.json)，记录到 8 个辅助进程、15 个 SSH 和 1 个独立代理等，退出后检查记录的 PID，残留 0。进程数为离散采样，短进程可能未捕获。端点报告关闭并退出 0，私钥、公钥文件和代理套接字已删除。诊断导出无口令、密钥路径、原始地址、指纹或认证环境键。另测端点单独连接后 stop、EOF 和 Ctrl+Break 均能释放资源。

## 问题与回归

1. OpenSSH 10.6p1 实际问题使用 `key fingerprint is:` 加空格，指纹后没有句点。首次因未识别格式而拒绝。现兼容此格式和旧格式，仍要求唯一有效的指纹，重复、缺失和主机不一致均被拒绝。
2. 连续读取时，端点过早关闭底层连接。36 次均取得正确对象 ID，但 4 次在最后发送断开通知时报告 Broken pipe。改为给客户端最多两秒完成关闭，再测 36 次均无错误输出。只有 Git 成功、返回非空且精确匹配的引用时，才允许末行的 `client_loop: send disconnect: Broken pipe` 提示。测试另验证非零退出和主机拒绝不能转换为成功。
3. GitNexus 编辑前将 GitCli、AlulaGitRunner 和 gitDiagnostic 评为极高风险，GitOutput 和 execute_inner 为高风险，涉及提交、状态、预览和错误输出。未能解析的扩展、外部脚本与 FFI 调用另查注册和实际入口。新增 Rust 3 项、Flutter 5 项，含 HTTPS、子模块、提交和编辑保存的定向回归 95 项通过。Windows Release 测试宿主、标准构建和 app/native 的核心库、辅助程序各自 SHA-256 一致。构建仍有 cargokit 的 AppData 路径和 media_kit 缺包提示，实际构建和启动均成功。

[标准 Release 空窗](git-ssh/690-after.json)用 mem-probe 观测 30 秒，采样间隔 1 秒。进程树私有字节峰值 233.0 MiB，尾段中位数 218.0 MiB，比[上项](git-https/689-after.json)高 5.0 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 38.8 MiB。未据单次空窗对比推断内存变化原因。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 369 项通过、31 项忽略，Clippy 零警告，Flutter 3,857 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 31 个文件、77 个符号、6 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险为高。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享的 Git 执行器与客户端仍为极高风险。

## 差异和未验证项

- 本项聚焦系统 SSH 认证和读取分支。没有完整 fetch、登录或管理代理的用户命令，未接入终端、账户服务、推送或对象传输。测试端点仅验证 Git 引用读取。暂不接受 scp 简写、单标签别名、需要转义的 URL、交互式多因素问答或自定义跳板提示。
- 相比固定版，Alula 只显示校验过的目标及指纹，不展示密钥路径或原始错误。用户现有 SSH 配置和代理行为仍由外部工具决定。调用者必须信任所选 Git、SSH 与助手，不能保证任意替代客户端遵守非交互配置。未测同一主机多把真实身份的逐次选择、用户系统代理、硬件密钥、代理跳转、本地化变体、外部托管服务和预检期间外部配置变化。
- 未测完整上游桌面、系统级键鼠和 IME、逐像素差异、Linux 与 macOS 原生交互、异常资源压力和长期内存走势。本次未改文本偏移或文件写入协议。
