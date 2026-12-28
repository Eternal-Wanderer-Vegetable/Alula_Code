# #704 · 显示克隆进度并可取消递归克隆

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3，Node v24.22.1。固定参考为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)。`$ref` 指向该提交的独立检出。

## 固定版入口、预期与观测

[对照夹具](../../../tools/vscode-parity/fixtures/git-16/cloneprogress.cjs)执行固定版 CloneManager.clone、cloneRepository 和 Git.clone。两层本地子模块使用真实 Git。通知、取消令牌、逐行输入、取消错误和完成后的打开服务由夹具提供。

| 固定版位置 | 预期与实测 |
| --- | --- |
| extensions/git/package.json 85–96、1229–1234，package.nls.json 400，src/commands.ts 1033–1042 | 命令面板普通与递归克隆并列。空窗口 SCM 提供递归入口。git.cloneRecursive 将 recursive 置为 true。 |
| src/cloneManager.ts 94–132 | 通知允许取消，令牌交给 Git。注入 Cancelled 后返回 undefined，不进入完成后的打开逻辑。其他错误抛出。 |
| src/git.ts 444–508 | 两种克隆均传 --progress，递归额外传 --recursive。四阶段计数、压缩、接收和解析增量分别占 10%、10%、40%、40%。给定 50%、70%、50%、25%、100% 五个样本，实测累计 5%、17%、40%、70%、100%。 |
| Windows 真实仓库 | 普通克隆的直接子模块未初始化。递归时主仓和两层子模块都在预期提交。移走最内层仓库后，固定版命令失败并留下已检出的主仓。 |

## Alula 实现与复测

- [命令面板与 SCM](../../../app/lib/workbench/workbench_page.dart)分别提供普通和递归入口。两种操作互斥，[工作台](../../../app/lib/workbench/workbench_git_clone.dart)显示可取消的主仓通知。无数字时显示不定进度，有数字时按上游权重显示。递归进入子模块阶段后明确显示主仓已检出。
- [Rust 执行器](../../../crates/editor-git/src/runner.rs)先在 #703 的临时目录完成普通克隆，递归才在该私有检出中执行 [submodule update](../../../crates/editor-git/src/runner/clone_progress.rs)。强制检出记录的提交，串行更新，两个阶段共享超时和取消标志。子模块使用与来源一致的协议，不交互，禁用模板、钩子、全局凭据助手和 HTTPS 重定向。主仓或子模块失败时不发布临时目录，分别提示检查后重试。始终按现有目录避让规则保护用户目录。
- [原生票据](../../../crates/editor-core/src/ffi_git.rs)与 [Dart 调用](../../../app/lib/bridge/alula_git.dart)升级 ABI 至 127。每个克隆票据只保存一个原子进度值，按 CR 或 LF 解析进度，错误流仍限 256 KiB。仅在活动克隆期间每 100 ms 读取阶段和可选百分比，结束后停止。取消后等候工作进程返回，避免把已完成的发布误报为取消。

```powershell
node tools/vscode-parity/fixtures/git-16/cloneprogress.cjs $ref
cargo test -p editor-git --lib --test clone
cargo test -p editor-core --lib command_slots_are_bounded_and_retired_before_dispatch
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_git_16_cloneprogress_ui_test.dart test/parity_git_16_clone_test.dart test/parity_git_16_clone_ui_test.dart test/core_sync_test.dart
Pop-Location
```

| 证据 | Windows 实测 |
| --- | --- |
| [进度解析](../../../crates/editor-git/src/runner/clone_progress.rs)与 [Git 实仓](../../../crates/editor-git/tests/clone.rs) | 52 项库测试与 3 项克隆测试通过。进度跨块、逆序、异常数字和超限均有断言。普通克隆显示未初始化的 gitlink，递归后三层提交一致，状态均为空，最内层字节一致。叶仓移走后返回 cloneModulesFailed，目标目录没有多余条目。测试仓库用 .gitattributes 固定 LF，避免系统 autocrlf 与隔离读回配置产生换行差异。 |
| [命令票据](../../../crates/editor-core/src/ffi_git.rs) | 验证未调度与已取消的命令均不提供进度，过期回复无效，槽位可回收。 |
| [工作台与 FFI](../../../app/test/parity_git_16_cloneprogress_ui_test.dart) | 对主仓和子模块分别点击取消，分别模拟断线。每次等候工作台命令返回，检查通知关闭、命令可用、父子孙进程退出、运行时登记清空、无临时目录、原文件 BOM、表情和 CRLF 字节不变。再主动执行普通和递归克隆，核对三层提交及二进制检出。 |

## Windows 桌面实测

临时用户设置仅在测试进程关闭信任询问与自动刷新，git.path 指向 [受控启动器](../../../tools/vscode-parity/fixtures/git-16/clone_lifecycle.rs)。用 rustc 编译到测试配置目录，在旁边的 mode 文件中写 main 或 modules，使相应阶段启动持有继承句柄的两层后代并暂停。删除模式内容即可恢复正常 Git。通过窗口消息操作带截图入口的 Release，记录 Flutter 层和独立系统进程读回。

1. 在[源代码管理](git-cloneprogress/scm.png)选择普通克隆，接受父目录。夹具暂存部分文件并报告接收 50%，[通知显示累计 40%](git-cloneprogress/transfer.png)。[取消前](git-cloneprogress/transfer.json)三个进程和一个临时目录可见，[取消后](git-cloneprogress/cancelmain.json)三个进程全部退出，临时目录消失，[工作台恢复](git-cloneprogress/cancelmain.png)。
2. 使用[递归入口](git-cloneprogress/modulessource.png)，主仓完成后[通知切换到子模块阶段](git-cloneprogress/modules.png)。[取消前](git-cloneprogress/modules.json)与[取消后](git-cloneprogress/stopped.json)同组三个 PID 从存活变为全部退出。两次操作后目标父目录均仅剩原同名文件夹，保留内容 user。窗口最小化后未再获取有效终态画面，子模块取消后的提示以自动化测试为准。

首次全量运行出现两处失败。模拟子模块断线后，Windows 临时检出未完全移除。现对克隆专用临时目录核对前缀、物理路径与创建时间，遇到暂时占用时最多等待约 1.27 秒分次重试。新增真实文件句柄占用测试通过，原有中断工作台测试连续三次通过。另一次 LNG-14 配置测试重命名 profiles.json.tmp 时遇到 Windows 错误 5，未改动配置模块，单文件 6 项重跑通过。

截图与桌面读回在增加 Windows 清理重试前采集。最终标准版和 app/native 的核心库与 Askpass 程序 SHA-256 分别一致。[最终标准 Release 空窗采样](git-cloneprogress/704-after.json)每秒一次，共 30 次。进程树私有字节峰值 230.2 MiB，尾段中位数 217.1 MiB，比[上项](git-clone/703-after.json)高 0.5 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 37.9 MiB。样本未覆盖递归克隆期间的内存开销。

清理重试变更前 Flutter 定向回归 190 项通过，覆盖命令、认证、进度通知、核心同步和取消处理。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 430 项通过、31 项忽略，Clippy 零警告，Flutter 4,054 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 35 个文件、83 个符号、24 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险极高，涉及执行器、诊断及版本校验等共享调用。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 工作台并列普通和递归入口。相比固定版单次 --recursive，Alula 分两阶段运行，子模块阶段使用不定进度。只有所有必需阶段成功才移动到最终目录。中断后允许显式重试，未提供断点续传。外部程序持续占用超过重试上限或替换临时目录时，可能留有未发布的临时目录。只接受相同协议的子模块，不交互请求额外凭据。
- 未启动完整 Code-OSS 桌面。断线在 Git 进程边界注入，未断开真实网络。未实测公网、私有子模块认证、跨协议仓库、Linux 或 macOS 桌面。完成后打开方式见后续 #705。
