# #703 · 从本地路径或远端 URL 克隆仓库

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3，Node v24.22.1。固定参考为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)。`$ref` 指向该提交的独立检出。

## 固定版入口、预期与观测

[对照夹具](../../../tools/vscode-parity/fixtures/git-16/clone.cjs)提取并执行固定版 CloneManager.clone、cloneRepository 和 Git.clone。选择、配置、遥测、空缓存、进度和后续打开由夹具提供，命令交给真实 Git。Windows 对照通过。

| 固定版位置 | 预期与实测 |
| --- | --- |
| extensions/git/package.json 85、1229、3520、4380 和 package.nls.json 400、488 | 命令面板及资源管理器欢迎链接提供 git.clone，Git 可用且启用时可见，操作进行中禁用。空窗口 SCM 的克隆链接指向 git.cloneRecursive。 |
| src/commands.ts 1033–1037、src/cloneManager.ts 32–109 | 无参数时选来源，移除外侧空白及 git clone 前缀。未命中缓存时用 git.defaultCloneDirectory 或用户主目录，展开开头的 ~。取消来源或父目录均无写入。 |
| src/git.ts 444–508 | 解码名称，取末段，去掉 .git，空名称回退 repository。重名递增后缀，最后一次尝试 -19。实测文件 URL 写入 space repo-1，trunk、origin 和二进制内容一致，原目录保留。空仓成功，缺失地址失败。包含空格的原始路径经 encodeURI 后在本机失败。 |

## Alula 实现与复测

- [工作台](../../../app/lib/workbench/workbench_git_clone.dart)接收来源字符串或显示输入框，预填机器配置或主目录，校验信任、Git 启用状态、工作区身份和目录占用，禁止重复提交。完成后显示实际目录。
- [客户端](../../../app/lib/git/git_clone.dart)处理成对引号、带空格路径、文件 URL、HTTPS、SSH 与 git@ 地址。拒绝嵌入口令、选项、路径穿越与非法目标名称。按顺序检查原名及 -1 到 -19，连空目录和断链都不覆盖。
- [受监督执行](../../../crates/editor-git/src/runner.rs)只允许约定的参数形状，校验物理父目录、重定向变量、单段目标名与源地址。离线核对重写后的地址，网络沿用 GIT-14 的协议和认证限制，本地限 file。禁止继承模板与执行检出钩子。Git 在目标父目录的独立临时目录工作，[核对元数据后独占移动](../../../crates/editor-git/src/runner/clone.rs)，执行期间有 120 秒上限。丢弃原始输出，[诊断记录](../../../app/lib/git/git_output.dart)不记录来源、参数或预览。

```powershell
node tools/vscode-parity/fixtures/git-16/clone.cjs $ref
cargo test -p editor-git --lib --test clone --test init
python -I -S -B tools/vscode-parity/fixtures/git-16/clone_server.py
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_git_16_clone_test.dart test/parity_git_16_clone_ui_test.dart
Pop-Location
```

| 证据 | Windows 结果 |
| --- | --- |
| [Rust 实仓](../../../crates/editor-git/tests/clone.rs)和私有目录发布单测 | 路径、文件 URL 和空仓克隆成功，拒绝非仓库、已有目录、危险名称、地址凭据及提前取消。检出后由其他进程抢占的场景用发布前创建空目录模拟，空目录原样保留。 |
| [受控网络](../../../tools/vscode-parity/fixtures/git-16/clone_server.py) | 使用系统 Python、OpenSSL 和 Git，在 127.0.0.1 的随机端口临时提供静态 HTTPS 裸仓，保持证书校验。Rust 监督器驱动 Git 读取 refs、HEAD 和对象，回读目标根、primary、origin、提交及 00FF6E6574776F726B0D0A 全部吻合。密钥加载后立即移除，临时配置随夹具退出清理。 |
| [Flutter 客户端](../../../app/test/parity_git_16_clone_test.dart) | 3 项通过。含表情、中文和空格、引号、空仓、文件阻挡全部候选、失效所有者、无效来源和输出脱敏。 |
| [工作台](../../../app/test/parity_git_16_clone_ui_test.dart) | 3 项通过。覆盖首次执行、重复入口禁用、空窗口、预设父目录、主目录展开、取消两种选择、凭据错误与关闭 Git。 |

## Windows 桌面实测

使用隔离的临时用户和测试目录。只在此测试配置关闭工作区信任询问、自动发现、自动刷新及自动提取。通过窗口消息操作带截图入口的 Release，导出 Flutter 层图像，用独立 Git 和文件系统读回。

1. 在[源代码管理](git-clone/scm.png)输入[带空格的源仓路径](git-clone/source.png)，接受[默认父目录](git-clone/parent.png)。目录已有同名非空文件夹，首次[克隆成功](git-clone/local.png)落到 source repo-1。
2. 输入[编码文件 URL](git-clone/fileurl.png)，[再次成功](git-clone/file.png)落到 source repo-2。[独立读回](git-clone/states.json)确认两次 origin 分别匹配输入，分支均为 production，HEAD 与源仓一致，文件字节为 00EFBBBF0D0AFF，同名目录仍含原有 user 内容。
3. 仅在[临时测试父目录](git-clone/locked.png)拒绝当前账户创建子目录，确认系统调用被拒后执行克隆。[权限诊断](git-clone/denied.png)不含来源。原有文件与字节保留，[创建权限规则已恢复](git-clone/acl.json)。

标准版、截图版和 app/native 的核心库与 Askpass 程序 SHA-256 分别一致。[标准 Release 空窗采样](git-clone/703-after.json)每秒一次，共 30 次。进程树私有字节峰值 232.0 MiB，尾段中位数 216.6 MiB，比[上项](git-init/702-after.json)低 1.5 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 37.4 MiB。这组数据不反映克隆时的进程树峰值。

Flutter 定向回归 153 项通过。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 427 项通过、31 项忽略，Clippy 零警告，Flutter 4,053 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 30 个文件、57 个符号、4 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- Alula 接受带空格的本地原始路径，文件 URL 则保留编码。网络地址去掉尾斜杠。只接受已存在的本地父目录，沿用工作台路径输入框。保留同名目录，包括最后的 -19。当前命令面板与 SCM 欢迎页提供普通克隆，资源管理器链接及上游缓存复用未对齐。递归、运行中进度与取消、克隆后的打开方式分别由 #704、#705 跟进。
- 未启动完整 Code-OSS 桌面。未实测 macOS、Linux 桌面、公网服务、真实账户认证或 SSH 克隆。受控网络覆盖本地 HTTPS 静态仓库，不据此推断其他服务、代理、大型仓库或远程工作区的行为。
