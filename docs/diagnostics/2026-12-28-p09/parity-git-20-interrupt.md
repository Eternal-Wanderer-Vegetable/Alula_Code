# #701 · 断网或强杀 Git 后恢复仓库的真实状态

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3，Node v24.22.1。固定参考为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)。`$ref` 指向该提交的独立检出。仅在隔离的临时用户目录和本地仓库执行。

## 固定版入口、预期与观测

[对照夹具](../../../tools/vscode-parity/fixtures/git-20/interrupt.cjs)运行固定版 git.fetch、git.push、git.stageAll 的 CommandCenter、Repository、OperationManager 和 Git TypeScript 方法。宿主提供工作台事件、配置、取消令牌及通知接口。使用临时工作树和裸仓，进程终止仅针对本次夹具创建的 Git 子进程。

| 固定版位置 | 预期及实测 |
| --- | --- |
| src/git.ts 218–277、626–679、2458–2501，src/operation.ts 140、156 | 获取显示进度，不阻塞其他操作。中断本地 upload-pack 传输返回 128 和 RemoteConnectionError。另一次通过令牌取消 fetch origin，捕获 SIGTERM 和 Cancelled。两次均未修改远端或留下锁，显式重新获取成功。 |
| src/git.ts 2601–2655，src/repository.ts 2412–2439、2503–2514，src/operation.ts 175 | 推送显示进度并阻塞。分别在客户端 pre-push 和服务端 post-receive 暂停后强杀本次 git push。前者远端保持原值，后者远端已推进，两者本地跟踪引用都没变。进程退出事件的 code 为 null、signal 为 SIGKILL。固定版只检查 code，两个场景都没有抛错，打开 git.showPushSuccessNotification 时都提示成功。 |
| src/git.ts 2011–2027，src/repository.ts 1278–1317 | 默认乐观暂存不显示进度。在 clean 过滤器持有 index.lock 时终止 add，固定版没有报告失败。原索引、带 BOM、中文、代理对及 CRLF 的未暂存内容保留，锁仍在。 |
| src/repository.ts 2863–2901、2987–3008、3029–3093，src/model.ts 698 | 操作结束释放进度，锁错误有单独重试策略。重建仓库对象并执行 status，核对 HEAD、引用、暂存及工作区，未见自动重放写入。宿主以文件操作追加文本并保存。夹具主动用 ls-remote 核对后，仅在远端仍旧时重推一次，已推进时仅获取。确认过滤器退出并隔离本次锁后再暂存一次。 |

## Alula 实现与复测

- [执行器](../../../crates/editor-git/src/runner.rs)超时回收进程树，读写分开报告。取消获取允许引用已经部分更新。写入进程异常退出或[推送](../../../crates/editor-git/src/runner/push.rs)没有明确回执时返回 writeUnknown。明确的非快进、钩子拒绝、认证错误和不支持原子推送保留诊断。失败后重新读取仓库。不会删除未知锁。
- [客户端](../../../app/lib/git/git_push.dart)对有单一目标分支的未知推送发起一次非交互查询。[限定查询范围](../../../crates/editor-git/src/runner/delete_ref.rs)要求匹配原仓库配置、唯一推送地址、完整分支和完整对象 ID，兼容单独 pushURL。查询前后检查配置，禁止切换为其他目标，不写本地跟踪引用。只比较此时可读的远端引用和原本要发送的提交。没有返回、输出非法、权限不足或超时都保留未知。
- [工作台](../../../app/lib/workbench/workbench_git_interrupt.dart)提示提交短 ID 及结果。通知可再次核对目标分支一次，或刷新本地仓库。仅保留核对所需的仓库、名称、提交及配置摘要，不保留地址和写入计划。切换工作区、关闭仓库或撤销信任后停止。同步和提交后操作保留已完成步骤的提示。纯标签没有分支核对入口，随附标签和发布的上游配置还需单独确认。

```powershell
node tools/vscode-parity/fixtures/git-20/interrupt.cjs $ref
cargo test -p editor-git --test remote push::interrupt
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_git_20_interrupt_test.dart test/parity_git_20_interrupt_ui_test.dart
Pop-Location
```

| 证据 | Windows 实测 |
| --- | --- |
| [Rust 实仓中断与只读范围](../../../crates/editor-git/tests/remote/interrupt.rs) | 真实 Git 进程树。获取在 reference-transaction 的 prepared 阶段取消，本地跟踪引用未落盘，目标跟踪锁保留。推送分别在 pre-receive 与 post-receive 超时，只有后者推进了远端，本地跟踪都未动，两者没有分支锁。暂存在 clean 过滤器中超时，index.lock 保留，索引和带 BOM、代理对、CRLF 的编辑字节不变。用独立系统文件锁释放及监管器快照确认挂起进程退出。仅夹具移除已知归属的索引锁，再暂存一次成功。另一用例在实际推送完成后丢弃回执并以非零退出，得到 writeUnknown。 |
| [Flutter 客户端](../../../app/test/parity_git_20_interrupt_test.dart) | 10 项。客户端边界一次性注入故障，其他请求均运行真实 Git。覆盖错误的本地跟踪、不同 pushURL、非 ASCII 目标名、隐藏分支、重开后核对、配置变化、同步、带租约推送、发布、纯标签、获取超时后显式重试。确认查询禁交互、隐藏原文和进度结束。 |
| [工作台](../../../app/test/parity_git_20_interrupt_ui_test.dart) | 以 git.path 加载[临时包装器](../../../tools/vscode-parity/fixtures/git-20/interrupt.rs)，第一次推送在发送前返回断连，确认远端未匹配。第二次显式推送完成后丢弃回执，并使首次读回失败。恢复后手动核对，两次点击同一动作只产生一次额外读取。重建工作台后旧通知失效，继续编辑保存，索引保持原内容。计数排除只在本地展开配置的 ls-remote --get-url。 |

## Windows 桌面实测

先以 rustc 将包装器编译在临时配置目录，git.path 指向生成的可执行文件。临时工作树 main 跟踪本地裸仓 origin/main，领先一次提交。开启推送成功通知，关闭自动获取、自动刷新和自动保存。启用截图入口的 Release 由 Windows 窗口消息驱动，导出 Flutter 层画面。每一步独立执行 Git 读取命令，比较工作树、索引、HEAD、跟踪引用及裸仓，记录两端锁和包装器收到的传输命令。

1. [起点](git-interrupt/initial.json)本地 4e4433d4，远端 3c2fb57c，工作树含未提交的 UTF-8 BOM、表情与 CRLF。写入临时工作树的 .git/interrupt-mode 为 before，从 SCM 菜单推送。[警告](git-interrupt/before.png)指明未匹配，[读回](git-interrupt/before.json)远端不变。
2. 在编辑器追加 local，保持未保存。模式改为 after，手动再次推送一次。包装器在实际发送成功后丢弃结果，并阻断本次读回。[工作台](git-interrupt/after.png)保留未保存内容，提示结果不明，未报告成功。[独立读取](git-interrupt/after.json)显示远端已推进，磁盘内容未变。
3. 模式改为 online，点击再次核对远端分支。[通知及状态栏](git-interrupt/matched.png)都显示目标已匹配。[命令记录](git-interrupt/checked.json)比上一步只多一次 ls-remote。首轮试验发现状态栏仍显示结果不明，修复后使用新构建和全新仓库重跑了这组步骤。
4. 选择文件菜单保存并关闭进程。[保存后](git-interrupt/saved.json)与[重开后](git-interrupt/reopen.json)文件字节相同。[重新打开的工作台](git-interrupt/reopen.png)继续追加 again 并[保存](git-interrupt/continued.png)。[末次读取](git-interrupt/continued.json)保留 EFBBBF、F09F918B、0D0A，索引仍指向 3ac3a8e5。七次快照未检测到残留锁。两次推送请求、三次分支核对，重开未增加请求。

标准版、截图版及 app/native 的核心库和 Askpass 程序 SHA-256 分别一致。[标准 Release 空窗](git-interrupt/701-after.json)每秒一次，共 30 次。进程树私有字节峰值 228.1 MiB，尾段中位数 213.1 MiB，比[上项](git-sync/700-after.json)高 0.2 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 33.9 MiB。空窗采样不能推断中断时的内存开销。

Windows Rust 定向回归 53 项、Flutter 定向回归 264 项通过。状态栏更新及其新增断言随全量套件验证。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 420 项通过、31 项忽略，Clippy 零警告，Flutter 4,027 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 32 个文件、79 个符号、4 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 执行器仍为极高风险。

## 差异和未验证项

- 固定版在本夹具的强杀场景中把两次推送都当成成功。Alula 不以进程消失或本地跟踪引用判断远端写入结果。匹配只证明核对时目标分支指向预期提交，不能证明是哪一次操作写入，也不保证此后没有其他客户端更新。不会重放推送、提交或强推。状态栏在再次核对完成后与通知保持一致。
- 单一分支无法查询、仓库配置变化、仅推标签等情况仍可能需要人工核对。手动刷新本地状态不会写入远端或清锁。进度取消、请求超时和整台机器掉电的语义不同，本票只覆盖前两者及测试进程强制终止。
- 固定版宿主是 TypeScript 方法夹具，追加文本由 Node 写入。Alula 编辑保存使用真实工作台。未运行完整上游桌面，未更改系统网络，未验证公网 HTTPS、SSH、外部服务端实现、断电、Linux 或 macOS 桌面。
