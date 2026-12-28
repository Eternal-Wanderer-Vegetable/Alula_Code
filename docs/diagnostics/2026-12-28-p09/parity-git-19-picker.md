# #707 · 从 GitHub 仓库选择器发起克隆

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3，Node v24.22.1。固定参考为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/github)。`$ref` 指向该提交的独立检出。

## 固定版入口、预期与观测

[对照夹具](../../../tools/vscode-parity/fixtures/git-19/picker.cjs)执行固定版 GithubRemoteSourceProvider 和地址解析函数。模拟 Octokit、配置与账户，Git Base 注册和交接按源码核对。

| extensions 下的入口 | 预期与实测 |
| --- | --- |
| github/src/extension.ts 53、git/src/cloneManager.ts 34、git-base/src/remoteSource.ts 42–98、129–219 | Git Base 远程来源中可输入地址或选择提供方。支持搜索、空结果、失败状态，关闭后不再采用返回列表。普通克隆选择后返回 URL。 |
| github/src/remoteSourceProvider.ts 21–98、github/src/util.ts 74–83 | 无关键词时取账户最近更新的前 100 项，搜索按星数排序并含派生仓库。owner/repo 转为限定所有者的查询，HTTPS 和 git@ URL 直接查询单仓。按全名合并缓存，刚打开时的空搜索结果为空，已有缓存时仍附带账户项。 |
| github.gitProtocol、getRemoteSources | 默认取 clone_url，SSH 取 ssh_url。同名不同所有者分列，显示描述和星数。夹具中限流及会话异常向上传递。 |

## Alula 实现与复测

- [普通和递归克隆](../../../app/lib/workbench/workbench_git_clone.dart)的来源框均有“从 GitHub 克隆”。选择账户后进入[仓库选择器](../../../app/lib/git/github_picker.dart)，显示协议、所有者和仓库全名、可见性、星数及说明。显式来源选择与 Git 的自动凭据设置分开。选定后回到 GIT-16 的路径、重名避让、进度和打开流程。
- [来源模型](../../../app/lib/git/github_repositories.dart)按全名去重。选择时再次读取仓库，核对 ID、全名及私有标记，按窗口配置构造固定主机的规范 URL。搜索输入等待 300 毫秒，最多两项查询同时执行，另保留最后一次待查输入。新输入立即清空旧项，序号不匹配的结果不能更新列表。会话仅供单次选择使用，关闭时中断未完成的 [API 请求](../../../app/lib/git/github_auth.dart)，不会把查询或仓库清单写入历史。
- 每次选择最多保留账户 100 项和搜索 30 项。发生限流时显示稍后重试，不自动重发。403 带剩余次数为零或 Retry-After，以及 429 归入限流，其他 403 为拒绝。参见 [GitHub 仓库 API](https://docs.github.com/en/rest/repos/repos#list-repositories-for-the-authenticated-user)和[限流说明](https://docs.github.com/en/rest/using-the-rest-api/troubleshooting-the-rest-api)。

```powershell
node tools/vscode-parity/fixtures/git-19/picker.cjs $ref
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_git_19_picker_test.dart test/parity_git_19_picker_live_test.dart
Pop-Location
```

[工作台、来源与选择器测试](../../../app/test/parity_git_19_picker_test.dart)及[协议与目标名](../../../app/test/parity_git_19_picker_live_test.dart)常规运行合计 12 项通过。隔离数据含 alpha/sample 私有仓和 beta/sample 公开仓。分别通过完整 URL、关键词和已授权列表选择，核对 HTTPS、SSH 地址及同一目标名 sample。普通和递归命令传入预设父目录，取消后目录仍为空。旧请求晚到、确认期间取消、仓库 ID 或所有者变化、可见性变化、空结果、限流、拒绝及过期未返回错误来源。

## 真实服务与公开仓库

使用已授权的当前 GitHub CLI 账户，只读执行[公开来源验证](../../../tools/vscode-parity/fixtures/git-19/picker_live.dart)。以 URL 与所有者查询 octocat/Hello-World，实测返回相同仓库 ID。重新核对详情后得到 https://github.com/octocat/Hello-World.git 和 git@github.com:octocat/Hello-World.git。未输出账户清单。

```powershell
dart --packages=app/.dart_tool/package_config.json tools/vscode-parity/fixtures/git-19/picker_live.dart --read-only Eternal-Wanderer-Vegetable
Push-Location app
flutter test --no-pub --dart-define=ALULA_VERIFY_PUBLIC_CLONE=true test/parity_git_19_picker_live_test.dart
Pop-Location
```

独立启用公网测试，直接以相同全名生成 HTTPS 来源，经 Rust 监督器和真实 Git 克隆到临时目录 Hello-World。Git 配置隔离的单独运行未传入账户凭据。读回 origin、仓库根和 README 符合预期，HEAD 与 origin/HEAD 一致，工作区干净，临时检出已清理。URL 查询和实际克隆分步验证，默认测试不联网。

## Windows 桌面夹具

在独立桌面使用临时配置和截图版 Release，注入两个合成同名仓库。以 SSH 偏好显示[列表、所有者、私有标记和搜索框](git-picker/picker.png)。点击 beta/sample，[回读选择](git-picker/selected.txt)为 git@github.com:beta/sample.git。未向该夹具地址发出网络请求。

标准版、截图版和 app/native 的核心库和 Askpass 程序 SHA-256 分别一致。独立桌面[标准 Release 空窗采样](git-picker/707-after.json)每秒一次，共 30 次。进程树私有字节峰值 233.8 MiB，尾段中位数 218.6 MiB，比[上项](git-github/706-after.json)高 0.1 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 39.4 MiB。未测联网搜索和克隆期间峰值。

Flutter 定向回归 247 项通过，含单独启用的公开仓库克隆。首轮完整门禁的 LNG-09 格式化测试清理临时目录时遇到 Windows 错误 32，单独重跑该文件 2 项通过，未改代码，重跑完整门禁通过。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 430 项通过、31 项忽略，Clippy 零警告，Flutter 4,085 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 17 个文件、80 个符号、2 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台仍为极高风险。

PR #814 在 838f77a1 的[首次检查](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52258620821/job/161607305172)与[分片重跑](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52258620821/job/161612810060)均出现同一失败。资源管理器改名后切回 SCM 时，git.refresh 的命令状态仍为 hidden。[该测试](../../../app/test/parity_git_17_move_ui_test.dart)在现有超时内等待原仓库列表与刷新命令同时就绪，仍强制执行刷新并核对索引、暂存对比、草稿和保存路径。未改变产品行为。修正后定向 33 项通过，完整门禁重跑通过，计数同上。该次提交的 GitNexus 全量分析覆盖 2 个文件、2 个符号，未识别额外流程，无 partial 或 truncated 标记。

## 差异和未验证项

- Alula 用克隆来源框和仓库对话框衔接，未提供 Git Base 第三方扩展注册 API 或最近来源分区。所有者限定词与名称以空格连接，交给 URI 统一编码。按账户和单次选择隔离缓存，不跨对话框保留。选择后到 Git 真正访问期间，远端仍可能变化。
- 无隔离私有测试仓或授权 SSH 身份。私有仓和 SSH 选择由协议与交互夹具覆盖，真实服务仅验证公开来源、SSH 地址生成和 HTTPS 克隆。真实限流、撤销和过期未触发。范围不含 Remote Repositories。未启动完整 Code-OSS，Linux 和 macOS 桌面、逐像素、完整 IME、断电与磁盘满均未实测。
