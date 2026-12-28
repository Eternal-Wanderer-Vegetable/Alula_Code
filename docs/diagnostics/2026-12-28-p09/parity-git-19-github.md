# #706 · 按账户授权启用 GitHub 的 Git 集成

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3，Node v24.22.1。固定参考为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/github)。`$ref` 指向该提交的独立检出。

## 固定版入口、预期与观测

[对照夹具](../../../tools/vscode-parity/fixtures/git-19/github.cjs)执行固定版凭据提供程序、管理器、getSession 和 asRemoteSource。模拟工作区、Git API、认证服务与仓库记录。以下分支均通过，未连接真实 Code-OSS 账户服务。

| 固定版入口 | 预期与观测 |
| --- | --- |
| extensions/github/package.json 198–212、src/credentialProvider.ts 25–64 | github.gitAuthentication 标为 resource，管理器读取 null 资源，默认 true。配置变化注册或移除，重复开启不重复注册，销毁释放。 |
| extensions/git/package.json 3963–3965 | git.githubAuthentication 只有弃用说明，无默认值。夹具将旧键设为 false，新键缺省仍启用。 |
| extensions/github/src/credentialProvider.ts 13–22、src/auth.ts 31–35 | 仅匹配 github.com，转小写并去数字端口，忽略企业主机与子域。按需请求 github 会话，createIfNone 为真，申请 repo、workflow、user:email、read:user。返回账户 ID 和会话凭据，拒绝时异常向上传递。 |
| extensions/github/src/remoteSourceProvider.ts 21–28、src/publish.ts 210–212 | github.gitProtocol 默认 https，选 ssh 时使用 SSH 地址。夹具对照来源选择，发布位置为源码核对。 |

## Alula 实现与复测

- [Rust 请求](../../../crates/editor-git/src/askpass.rs)只在受监督 HTTPS 操作匹配目标和提示后置位 https。[Dart 桥](../../../app/lib/bridge/alula_git_askpass.dart)为同一命令分配不透明身份。ABI 两侧升至 128，旧版握手拒绝。终端、SSH、被动读取以及任意子进程的提示文本都不能触发 GitHub 凭据提供程序。
- [工作台](../../../app/lib/workbench/workbench_page.dart)保留系统 Git 凭据助手优先级，尊重工作区信任、Git 启用状态、git.useIntegratedAskPass 和窗口级 github.gitAuthentication。已配置的助手可以保存 Git 接受的凭据。关闭 GitHub 集成仍能手动输入。沿用[配置默认值](../../../app/lib/configuration/configuration_defaults.g.dart)，旧键无运行时作用。协议偏好只用于生成地址，不重写已有远端或显式输入。
- [账户选择](../../../app/lib/git/github_account_dialog.dart)由用户点选后读取 GitHub CLI 已登录账户，可取消、切换到手动输入或登录后重试。[提供程序](../../../app/lib/git/github_auth.dart)仅在选定账户且 Git 请求密码时按账户取得会话，向固定 API 主机核实身份，不切换 CLI 活动账户，不自动授权或提权。CLI 仅从预设安装目录启动，请求最多 30 秒，输出至多 16 KiB，候选最多 32 个，API 请求最多 20 秒和 4 MiB，拒绝重定向。窗口只按命令弱关联登录名，关闭时忽略迟到的答复。无新增常驻进程或轮询。
- P13 NET-01 可通过 GitHubAccountProvider 接入统一会话与权限面板，当前登录、登出和撤销由 GitHub CLI 管理。NET-07 可复用操作级会话、协议偏好和失败分类。账户有效并不保证具体仓库的访问权。按 [GitHub 身份 API](https://docs.github.com/en/rest/users/users#get-the-authenticated-user)和 [OAuth 权限说明](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/scopes-for-oauth-apps)，本次验证只读取登录名和 ID 进行身份匹配，不主动请求新增权限，不以固定版四项权限作为读身份的前置条件。Git 操作由服务端按仓库和动作裁决。

```powershell
node tools/vscode-parity/fixtures/git-19/github.cjs $ref
cargo test -p editor-git --lib --test askpass --test https --test ssh
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_git_19_github_test.dart test/parity_git_14_https_test.dart
Pop-Location
```

## 隔离夹具

| 入口 | Windows 实测 |
| --- | --- |
| [账户与交互](../../../app/test/parity_git_19_github_test.dart) | 8 项通过。含新旧键、协议、伪装域名与端口、SSH、终端、同 PID 两命令、手动输入、取消、撤销、迟到答复、拒绝、身份变化、缺失提供程序及重试。CLI 和身份响应为合成数据。 |
| [Rust 提示](../../../crates/editor-git/tests/https.rs)与 [Flutter HTTPS](../../../app/test/parity_git_14_https_test.dart) | Rust 定向 59 项及 Flutter HTTPS 8 项通过。真实 Git 和本机 HTTPS 端点核实 FFI 标记、同命令身份配对、错误凭据被拒和取消。新增用例仅将合成提供程序看到的主机映射为 github.com，网络仍连接环回地址。正确凭据读到预期分支，过期和取消未发送密码，本地 git status 正常。输出检查不含测试口令。 |

## 真实服务只读验证

用户授权范围为当前 GitHub CLI 账户、身份和仓库只读。执行[显式只读工具](../../../tools/vscode-parity/fixtures/git-19/github_live.dart)，匹配指定登录名后验证 GET /user、GET /repos/{owner}/{repo} 的仓库全名及非空默认分支。只输出是否通过。使用现有 CLI 登录状态，未执行授权变更或发布。

```powershell
dart --packages=app/.dart_tool/package_config.json tools/vscode-parity/fixtures/git-19/github_live.dart --read-only Eternal-Wanderer-Vegetable Eternal-Wanderer-Vegetable/Alula_Code
# GitHub CLI selected login, GET /user, GET /repos/{owner}/{repo} and default branch verified.
```

## Windows 桌面夹具

在独立桌面和临时配置运行带截图入口的 Release。通过测试入口注入合成 HTTPS 提示与两个合成 CLI 账户，不连接外部服务。[先显示权限说明和取消选项](git-github/prompt.png)，点击读取后才显示[两账户列表](git-github/accounts.png)。选择第二个，提示关闭，探针确认用户名及对应合成答复均匹配 fixture-bob。该测试不代表真实多账户授权。

标准版、截图版和 app/native 的核心库及 Askpass 程序 SHA-256 分别一致。在独立桌面进行[标准 Release 空窗采样](git-github/706-after.json)，每秒一次，共 30 次。进程树私有字节峰值 233.8 MiB，尾段中位数 218.5 MiB，比[上项](git-afterclone/705-after.json)高 3.7 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 39.3 MiB。桌面环境不同，未测 CLI 调用中的峰值。

Flutter 定向回归 234 项通过。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 430 项通过、31 项忽略，Clippy 零警告，Flutter 4,073 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 21 个文件、73 个符号、0 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险低。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台仍有极高风险。零条收录流程不代表没有影响，已用 HTTPS 测试和桌面夹具补充验证。

## 差异和未验证项

- 与固定版相比，使用已有 CLI 会话和显式单次授权，用户名采用登录名。只匹配 github.com 默认 HTTPS 端口，不向其他数字端口发送账户凭据。只检测 Windows 标准安装路径和 Linux、macOS 常用系统安装路径。未安装或未登录时给出提示并保留手动输入。
- 真实服务只验证现有会话的身份和指定公开仓库。未对真实账户执行首次登录、多账户切换、撤销、过期、权限增减、私有仓库鉴权、推送、发布或实际 Git 密码挑战。未验证每项操作的最小权限边界。上述缺口留给隔离账户及 P13 NET-01、NET-07，模拟结果不计作真实服务签收。
- 未启动完整 Code-OSS 或企业服务，Linux、macOS 桌面未实测。未做逐像素、完整 IME、断电、磁盘满与内存压力对照。
