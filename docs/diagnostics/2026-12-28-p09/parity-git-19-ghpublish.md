# #709 · 通过 GitHub 发布仓库并核实部分失败

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3，Node v24.22.1。固定参考为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/github)。`$ref` 指向该提交的独立检出。

## 固定版入口、预期与观测

[对照夹具](../../../tools/vscode-parity/fixtures/git-19/ghpublish.cjs)运行固定版 publish.ts 的名称清理、选择和发布函数。模拟 Octokit、编辑器、文件系统与 Git API。注册位置按固定版源码核对，无新增键位。

| 固定版入口 | 预期与实测 |
| --- | --- |
| github/package.json 43、96、225–232，src/commands.ts 182，src/extension.ts 107，src/remoteSourcePublisher.ts | github.publish 由命令面板或 SCM 欢迎页调用。git.publish 无远端时也可交给 GitHub 提供程序。多目录选择发布根。 |
| src/publish.ts 14–114、src/auth.ts | 用户身份作为所有者，名称去两端空白，非字母数字、点、下划线字符转连字符。默认私有，公开需要明确选择。同名提示后重新选择。隐藏名称框后固定版循环仍在等选择，夹具在第二次订阅处中断并确认无写入。 |
| src/publish.ts 119–168 | 已有仓库保留当前提交。新目录无 .gitignore 时多选顶层条目，默认全选，未选项写进 .gitignore。有该文件时沿用原规则。 |
| src/publish.ts 170–232 | 为当前账户创建仓库，按返回的默认分支初始化，产生 first commit，配置 origin，推送并跟踪当前分支。默认 HTTPS，github.gitProtocol 为 ssh 时用 SSH。显示发布成功及打开链接。拒绝创建时固定版已写忽略文件，推送失败时没有自动删除或回退。 |

## Alula 入口和写入边界

- [工作台](../../../app/lib/workbench/workbench_git_github_publish.dart)在受信任且启用 Git 的工作区提供“发布到 GitHub”，接入命令面板、SCM 欢迎区和[无远端时的分支发布](../../../app/lib/workbench/workbench_git_publish.dart)。多个目录可选择目标。保留显式提供程序列表的覆盖行为。沿用 [#706 的账户和 NET-07 证据](parity-git-19-github.md)及[仓库读取](parity-git-19-picker.md)。账户选择不更改 CLI 当前身份。Git 传输由现有 Git 认证和协议设置处理。
- [发布对话框](../../../app/lib/git/github_publish_dialog.dart)显示所有者、规范名称、可见性、协议和文件范围。明确确认后才创建。已存在 origin、分支已有上游、游离 HEAD、未完成操作、没有可发布文件或本地清单失效时停止。已有仓库只发布已提交历史，保留未提交内容。
- [会话](../../../app/lib/git/github_auth.dart)只增加固定的 [GitHub 创建个人仓库接口](https://docs.github.com/en/rest/repos/repos#create-a-repository-for-the-authenticated-user)。仅查询返回 404 时继续，POST /user/repos 需 201，禁止重定向，不信任返回的外部 URL。会话关闭后清除引用和在途请求。每次最多 3 个请求，单次响应最多 4 MiB，超时 20 秒。没有自动申请权限或重复创建。
- [发布流程](../../../app/lib/git/github_publish.dart)核对 ID、完整名称、可见性后才初始化并排他创建所需忽略文件。最多 512 个顶层条目、10,000 条状态，按 64 条分批暂存。核对首个提交的父链和文件集合，[核对 origin 的原始获取与推送目标](../../../app/lib/git/git_publish_origin.dart)，按普通分支发布流程推送，读回上游、领先落后计数及 [GitHub 分支引用](https://docs.github.com/en/rest/git/refs#get-a-reference)的 SHA。成功链接按已验证的所有者及名称构造。
- 失败时显示已完成的步骤，保留用户文件、暂存区、提交和两端仓库。生成忽略规则时转义模式字符。未获确认的创建结果只能手工核实。已确认的仓库在当前对话框内可核对并重试，不会自动删除、强制推送或再次创建。若本地已有上游，只核实结果。关闭对话框后可依据实际状态手动恢复。

## 夹具与复测

```powershell
node tools/vscode-parity/fixtures/git-19/ghpublish.cjs $ref
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_git_19_ghpublish_test.dart test/parity_git_19_github_test.dart test/parity_git_19_link_test.dart test/parity_git_19_picker_test.dart test/parity_git_09_publish_test.dart test/parity_git_09_publish_ui_test.dart test/parity_git_16_init_test.dart test/parity_git_16_init_ui_test.dart test/parity_git_02_actions_test.dart test/parity_git_13_remote_ui_test.dart
Pop-Location
```

[专项测试](../../../app/test/parity_git_19_ghpublish_test.dart)使用合成账户 fixture、内存 HTTP 请求与响应替身，以及临时本地裸仓库。GitHub 侧不会收到任何测试请求。Git 侧执行真实初始化、暂存、提交、远端配置、推送和读回。模拟仓库 ID 为 42，链接为 `https://github.com/fixture/demo`，仅作为断言。

| 场景 | 两端核对 |
| --- | --- |
| 私有仓库、默认分支 trunk、只选 keep.txt | 首个提交及裸仓库树只含 .gitignore、keep.txt。未选的 `omit [1].txt` 内容不变，状态干净。远端与本地 SHA 一致，上游 origin/trunk。 |
| 拒收后重试 | pre-receive 首次拒收。远端无分支，本地提交和 origin 保留，上游为空。仓库 ID、可见性或推送地址变化均停止，不覆盖其他地址。复原并解除拒收后沿用原提交，模拟创建总计一次。 |
| 公开仓库与现有分支 | 只推送 feat/topic 的已提交历史，工作树脏文件不变。读回 origin/feat/topic，返回字段 private 为 false。 |
| 原忽略文件、提交读回不符 | 原有规则和文件内容不变。服务替身返回不同 SHA 时不报成功，纠正后复核既有上游，无重复创建。 |
| 取消、重名、目录变化、已有 origin | 无创建请求。工作台选择合成账户、切换私有和公开、修改名称、取消勾选全部条目后确认按钮禁用，取消后原目录不变。 |
| 模拟 403、422、503 | 分别识别为拒绝访问、创建不被接受或服务不可用。未初始化、未写忽略文件，同一操作拒绝第二次创建。 |

首次全量运行遇到[远端界面用例](../../../app/test/parity_git_13_remote_ui_test.dart)仍预期无远端时隐藏状态栏入口。内置提供程序注册后，已改为核对“发布到 GitHub”和读取账户前取消，显式空提供程序列表仍验证隐藏。扩展后的定向测试共 71 项通过。在隔离 Windows 桌面以临时 Release 取证入口加载实际对话框和禁止创建的模拟服务，检查[私有默认值](git-ghpublish/private.png)、[切换公开并取消选择一项](git-ghpublish/select.png)、[取消返回](git-ghpublish/cancel.png)。关闭后目录仅有两个原始文件，各 16 字节，无 .git 或 .gitignore。未点击创建。标准 Release、取证版与 app/native 的核心库和 Askpass 程序 SHA-256 分别一致。[标准空窗采样](git-ghpublish/709-after.json)共 30 秒，每秒一次。进程树私有字节峰值 233.0 MiB，尾段中位数 217.7 MiB，比[上项](git-link/708-after.json)低 0.6 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 38.5 MiB。未测联网发布时的峰值。

第二轮完整门禁中，LNG-09 格式化用例清理临时目录时出现 Windows 错误 32，widget_test 的 Git 暂存用例等待分组显示超时。两个用例串行复跑通过。第三轮将 Flutter 并发设为 6，4,097 项通过、14 项跳过，同轮 Rust Askpass 并行提示测试等待超时。单独执行 `cargo test -p editor-git --test askpass` 三项通过。第四轮再次出现相同的 LNG-09 清理错误。仅调整[该测试的收尾](../../../app/test/parity_lng_09_format_workbench_test.dart)，先等待本地历史写入结束，再使用带测试时钟推进的目录清理方法。不能据此断定占用句柄的来源。该文件两项测试连续三轮通过。第四轮和最终复跑使用 `RUST_TEST_THREADS=1` 调度 Rust 测试，保留用例内部并行，Flutter 并发为 6。没有放宽断言或跳过失败用例。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 430 项通过、31 项忽略，Clippy 零警告，Flutter 4,097 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 21 个文件、122 个符号、0 条流程，本次 detect_changes 返回未标记 partial 或 truncated，汇总评级低，0 条流程仅表示未识别到相关流程。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- **未进行真实 GitHub 发布。** 当前账户仅获准只读验证身份和仓库。没有更改授权、创建或删除线上测试仓库、向 GitHub 试推、切换真实可见性或外部跳转。真实写入权限、远端策略、网络中断后的服务端状态及端到端恢复仍未验证。夹具不替代真实服务验收。
- 按固定版仅支持当前账户为所有者，不含组织、Codespaces 或 PR 业务。取消时直接退出，延迟创建忽略文件。拒绝覆盖已有 origin 和不明确的上游，仓库创建响应不明确时要求先核对。无跨重启的自动恢复或补偿删除。顶层目录选择包含其未忽略的内容，不保证外部进程并发改写时的文件内容快照。
- 未启动完整 Code-OSS，未验证 Linux 和 macOS 原生界面、逐像素误差、完整 IME、磁盘满和断电矩阵。
