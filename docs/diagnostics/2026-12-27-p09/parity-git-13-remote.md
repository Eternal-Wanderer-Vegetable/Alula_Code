# #692 · 列出、添加和删除 Git 远端

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3，Node v24.22.1。参考版本为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)。下文 `$ref` 指向该提交的独立检出。实仓操作只使用临时目录和本地裸仓库。

## 固定版入口、配置和行为

[独立夹具](../../../tools/vscode-parity/fixtures/git-13/remote.cjs)加载固定版的扩展与 Git Base 代码。窗口、快速选择输入和日志由内存模拟，添加、获取、配置锁、删除、跟踪和状态读取使用系统 Git。配置、引用与上游断言均通过。敏感地址和空白地址在传到 Git 前拦截，未访问网络。

| 入口 | 固定版行为 |
| --- | --- |
| extensions/git/package.json 729–738、1605–1610、1982、2061、3135–3144 | 已启用 Git、可发现 Git、有打开仓库时，命令面板提供 git.addRemote、git.removeRemote。SCM 标题与仓库菜单中的 git.remotes 只有这两项。git.ts 2443–2455 的底层重命名方法没有对应菜单。 |
| extensions/git/src/commands.ts 5527–5548、src/model.ts 898–922 | 指定仓库时直接使用。没有指定且仅一仓库时直接进入，多仓库先选仓库。 |
| src/commands.ts 655–658、4220–4255，extensions/git-base/src/remoteSource.ts 142–199 | 先提供地址、选择从 URL 添加，再输入名称。无来源提供方时没有最近源列表，名称留空，不预填 origin。地址去首尾空格，名称按上游规则将空白、连续点等替成短横线。上游查重用原始输入，规整后重名最终由 Git 拒绝。 |
| extensions/git/src/git.ts 926–941、3185–3244，src/commands.ts 326–335、4257–4276 | 先读公共配置，按配置顺序列出名称和获取地址，显式推送地址优先。无远端时提示错误。即使只有一项也要求选择，选中即执行移除。取消不改配置，无第二次确认。 |
| src/repository.ts 2388–2406、2863–2901、3042–3084，src/git.ts 648–660 | 添加后按名称执行首次获取。固定版允许不存在的本地路径，获取失败仍保留添加结果。成功和失败后重新读取状态。上游原始命令日志可接收完整地址。 |

## Alula 实现与复测

- [工作台](../../../app/lib/workbench/workbench_page.dart)从命令面板、[SCM 标题](git-remote/header.png)和[仓库行](../../../app/lib/git/git_repositories_view.dart)打开[远端菜单](git-remote/submenu.png)。多仓库无参数时先选目标。右键非活动仓库不切换活动根，操作绑定到明确目标。关闭根、切换工作区或丧失信任时拒绝新写入，成功或失败后刷新目标的 SCM 状态。
- [输入和移除选择器](../../../app/lib/git/git_remote_dialogs.dart)沿用先地址再名称的步骤，预览规整结果，提前拦截重名和非法输入。选择器可按名称或脱敏地址过滤，支持键盘上下选择、回车、Esc 和鼠标，选中即确认。没有添加独立的列出或重命名命令。
- [GitCli](../../../app/lib/git/git_remotes.dart)通过受监督的 Git 读取本地 url、pushurl 的 NUL 分隔记录。配置与规范根一起生成[写入前校验值](../../../crates/editor-git/src/write_guard/remote.rs)，新增、移除和首次获取分别校验。普通仓库和关联工作树各有明确的配置来源。配置锁、目标替换、配置过期或跨仓库提交都在写入前拒绝。没有主动删锁、重试或回滚其他进程的配置。
- [原生执行](../../../crates/editor-git/src/runner/remote.rs)限制参数形状和协议。添加成功后重新读取目标，离线核对 Git 对名称解析出的地址，拒绝改写、外部传输助手和越界映射。实际首次获取采用明确的默认分支映射，禁止递归子模块和清理引用。已有的 HTTPS 和 SSH 请求继续使用原生认证路径。若获取失败，保留已添加项并明确报告结果。远端增删是写操作，不能按可重试的列表读取处理。
- [输出](../../../app/lib/git/git_output.dart)和[FFI](../../../crates/editor-core/src/ffi_git.rs)阻止这些请求的 stdout 预览，错误只展示固定诊断，命令行参数、校验值和原始 stderr 不进入日志。列表省略 SSH 登录名，不展示不支持或疑似含凭据的地址。未修改 ABI 126、编辑协议和文本偏移。
- [Rust 用例](../../../crates/editor-git/tests/remote.rs)覆盖配置与地址边界、真实双裸仓、关联工作树、上游、跟踪引用和改写。[接口测试](../../../app/test/parity_git_13_remote_test.dart)验证读取、锁、过期或跨仓选择、首次获取失败和诊断脱敏。[工作台测试](../../../app/test/parity_git_13_remote_ui_test.dart)验证地址与名称步骤、两处取消、重名和规整后冲突、无效输入、既有敏感地址、锁与输出、非活动仓库、无远端错误、检出列表及上游计数刷新。

~~~powershell
bash scripts/build_core.sh
node tools/vscode-parity/fixtures/git-13/remote.cjs $ref
cargo test -p editor-git --test remote --test https --test ssh
Set-Location app
flutter test --no-pub test/parity_git_13_remote_test.dart test/parity_git_13_remote_ui_test.dart test/parity_git_01_repos_test.dart test/parity_git_01_trust_test.dart test/parity_git_01_refresh_test.dart test/parity_git_02_actions_test.dart test/parity_git_12_worktree_ui_test.dart test/parity_git_20_output_test.dart test/parity_git_20_runner_test.dart test/parity_git_14_https_test.dart test/parity_git_14_ssh_test.dart test/parity_git_14_askpass_test.dart test/git_integration_test.dart test/text_diff_test.dart
~~~

## Windows Release 双裸仓

以隔离 HOME 和空全局配置创建 main 的单提交仓库，并用 `git clone --bare` 建立 origin.git 与「mirror 仓库.git」。工作区设为受信任，git.autorefresh 关闭，scm.alwaysShowRepositories 开启。Release 测试入口仅增加按需导出 Flutter 图层，鼠标与文本消息定向送到该窗口。未使用系统剪贴板或用户仓库。

1. 在 SCM 菜单依次添加两个本地绝对地址。第一次命名 origin，第二次输入 [mirror two](git-remote/name2.png)，预览和落盘均为 mirror-two。两次获取后各有一条 main 跟踪引用。
2. 在临时仓库执行 `git branch -u origin/main main`、`git commit --allow-empty -m ahead` 和 `git config remote.mirror-two.prune false`，刷新。移除选择器[按配置顺序显示两个名称及地址](git-remote/picker.png)，图中 origin/main 落后 main 一个提交，状态栏为 0↓ 1↑。
3. 创建自有测试锁 .git/config.lock，选择 origin。[提示配置变化或被锁定](git-remote/locked.png)。对照[原状态](git-remote/before.json)和[锁定状态](git-remote/locked.json)，配置 SHA-256、HEAD、上游和两组跟踪引用完全一致，锁内容保留。另在无上游仓库直接执行原生 `git remote remove`，Git 2.56.0 可先删跟踪引用再报锁失败，故额外覆盖无上游时的主动拦截。
4. 仅撤掉本次创建的测试锁，再选 origin。[移除后](git-remote/removed.png)计数消失，主按钮回到发布分支，图中不再有 origin/main。[磁盘读回](git-remote/removed.json)确认上游为空，HEAD 未改变，mirror-two 的地址、prune=false 及 main 跟踪引用指向的对象均保留。

普通 Release、窗口探针和 app/native 的 alula_core.dll 以及 alula-askpass.exe 各自的 SHA-256 一致。[普通 Release 空窗](git-remote/692-after.json)由 mem-probe 每秒观测一次，共 30 秒。进程树私有字节峰值 234.8 MiB，尾段中位数 215.3 MiB，比[上一项](git-terminal/691-after.json)低 0.6 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 36.1 MiB。单次空窗采样不能量化实际传输的开销。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 378 项通过、31 项忽略，Clippy 零警告，Flutter 3,875 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 31 个文件、124 个符号、8 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险高。4 条流程经过共享执行器的重命名阈值、提交和未跟踪路径分支，另 4 条覆盖新增名称和地址校验。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## Windows CI 临时目录复测

[首次 Windows Rust 检查](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52087297193/job/161057605437)中，四个实仓测试在首次读取列表时均报 WriteChanged。夹具把系统分配的临时目录直接作为仓库根，生产调用由仓库发现提供规范物理路径。Windows 本地仅将 TEMP、TMP 的目录大小写改为与磁盘不一致，即可在相同行复现 4/4 失败。CI 未输出该目录字面值，不能判断所用别名形式。

夹具现先对临时目录做 canonicalize，再在 Windows 移除扩展路径前缀。仓库、裸远端和关联检出使用同一物理路径。保持原有生产校验和全部断言。本地对普通路径、大小写别名以及 GetShortPathNameW 取得的 8.3 短路径分别运行 `cargo test -p editor-git --test remote`，每次均 4/4 通过。补丁的 GitNexus 全量变更分析覆盖 2 个文件、4 个符号，风险低，没有标记 partial 或 truncated。图谱未解析到测试构造方法的调用流程，另外按字面核对了 4 个 Repo::new 调用。

## 差异和未验证项

- Alula 使用两步对话框和可搜索的移除列表，未实现扩展来源提供方。多仓库沿用工作台选择器，未复刻活动编辑器仓库置顶。只读本地显式地址，不解析所有 include、全局或历史配置文件。对不支持的既有地址隐藏细节，不复刻原始日志。
- 本地输入限现有的绝对目录或 file:///，网络地址限安全子集的 HTTPS、SSH、git@host:path。空白、相对路径、嵌入式 HTTPS 凭据、查询和片段在写前拒绝。空目录可添加，随后获取失败时保留配置。实际获取仅测本地裸仓，网络协议只验证地址约束及原有认证回归，未验证外部服务和账号。
- 写前检查无法把 Git 内部多步操作变成事务，未验证外部进程恰好在最终检查后加锁或改写、异常断电或强制结束。未测 Linux 与 macOS 桌面、完整上游桌面、真实系统输入法、长期负载和大型远端。
