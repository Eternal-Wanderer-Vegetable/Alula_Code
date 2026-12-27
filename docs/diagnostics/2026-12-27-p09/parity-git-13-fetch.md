# #693 · 按远端或引用获取更新并清理失效引用

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3，Node v24.22.1。参考版本为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)。下文 `$ref` 指向该提交的独立检出。双裸仓实测只用本地临时目录。

## 固定版入口与期望

[独立夹具](../../../tools/vscode-parity/fixtures/git-13/fetch.cjs)执行固定版的命令、仓库、Git 和历史提供程序，模拟窗口、选择器和事件，实际读取 Git 引用。运行通过。

| 入口 | 固定版行为与夹具结果 |
| --- | --- |
| extensions/git/package.json 611–635、1565–1574、1761–1762、1957、2036、2671、3089–3098 | 面板提供 git.fetch、git.fetchPrune、git.fetchAll。SCM 标题和仓库上下文菜单可直接获取，或从 git.pullpush 打开三项。提交图标题只有获取全部。git.fetchRef 有注册，未作为可见菜单项。 |
| src/commands.ts 3879–3952 | 无远端时提示。单个直接获取。多个时优先显示当前上游，列出名称、获取地址和全部选项，取消不执行 Git 写入。显式清理取默认远端，全部调用一次 fetch --all。 |
| src/git.ts 3246–3334、src/repository.ts 2412–2438 | 指定引用时按本地已知分支解析，缺省取图中当前远端引用，没有就返回。传入远程分支只更新该分支，传入本地分支可能退回默认获取。按根检查 git.pruneOnFetch（默认 false），为真时单个、全部和指定引用均请求清理。 |
| src/git.ts 2458–2501、src/historyProvider.ts 79–143、208–215 | 没有默认加 --tags 或 --force。跟随可达标签，remote.<name>.tagOpt=--no-tags 可停用。--tags 时同名标签改指会报错，其他分支可能已更新。失败也计算历史增量。一个仓库不可达时另一个仍能更新，固定版只返回整体错误。 |

## Alula 实现

- [工作台](../../../app/lib/workbench/workbench_page.dart)复用命令面板、[SCM 标题](git-fetch/menu.png)、仓库行的目标选择和[二级菜单](git-fetch/sub.png)。[选择器](git-fetch/picker.png)把上游置顶，支持名称或脱敏地址筛选、键盘选择和取消。单远端及默认清理不弹选择器。没有上游且有多个远端时默认选 origin，缺失时拒绝猜测。
- [GitCli](../../../app/lib/git/git_fetch.dart)按目录配置顺序逐个执行，单个失败后继续。主动取消由进度条转交原生命令，停止后续项，已成功、失败、取消、未执行分开记录。关闭仓库、失去信任或切换工作区后不再派发。条目和原始地址分离，不显示原始命令或传输输出。
- [原生执行器](../../../crates/editor-git/src/runner/remote.rs)复查配置快照、锁、唯一地址和解析结果。构造仅指向目标远端的强制分支映射，不递归获取子模块，不强制覆盖或清理标签。普通全分支获取遵守 Git 自己的清理设置，显式清理或资源级 git.pruneOnFetch 开启时加 --prune。取消时回收子进程树。若外部同时配置了 team 和 team/one，拒绝会波及嵌套远端的父级获取，避免清理误删。
- 指定引用接受完整远程分支名、仓库与完整远程分支名组成的二元组，或省略参数取当前上游。先检查提交图已知的非符号引用，只获取目标分支。配置开启清理时也不删除其他分支。成功、部分失败和取消后主动刷新目标仓库状态和活动提交图。

## 复测

```powershell
node tools/vscode-parity/fixtures/git-13/fetch.cjs $ref
cargo test -p editor-git --test remote --test runner --test https --test ssh
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_git_13_fetch_test.dart test/parity_git_13_fetch_ui_test.dart
Pop-Location
```

[原生测试](../../../crates/editor-git/tests/remote.rs)覆盖本地路径、单分支和通配范围、标签策略、标签冲突、离线、跨远端保护及真实 Git 已写入引用后取消的情况。[接口测试](../../../app/test/parity_git_13_fetch_test.dart)使用双裸仓、file:/// 和非 ASCII 路径，核对配置变化、取消、跳过剩余项、未暴露地址及本地状态。[工作台测试](../../../app/test/parity_git_13_fetch_ui_test.dart)核对上游排序、取消后 FETCH_HEAD 不动、指定引用三种调用、默认清理、配置开启后双仓清理，以及部分失败时的通知、图和同步计数。

## Windows 桌面实测

使用 Release 应用，临时入口调用正常工作台并导出 Flutter 图层。隔离用户配置，关闭 git.autorefresh，绑定 main 到 origin/main。先向两个裸仓写入 obsolete 并获取，再从两个裸仓删掉该分支，分别推进 main、新建不同分支。工作区保留暂存与未暂存的 sample.txt 及未跟踪的 other.txt。

| 操作和读回证据 | 实测 |
| --- | --- |
| [初始](git-fetch/before.json) → [选 origin](git-fetch/single.png) · [单远端](git-fetch/single.json) | 图中新增一条传入提交，origin/main 和新增的 origin/feature 指向 76d1fe12，自动跟随标签 v1。mirror/main 尚在 741139d6，两个 obsolete 都保留。 |
| [从图获取全部](git-fetch/allinfo.png) · [全部引用](git-fetch/all.json) | 两项成功。mirror/main 和 mirror/mirror-new 变为 d9a58284。上游仍为 origin/main，图按默认筛选显示。 |
| [获取并清理失效引用](git-fetch/prune.json) | 删除 origin/obsolete，保留 mirror/obsolete。 |
| [将 mirror 指向缺失目录后再次获取全部](git-fetch/detail.png) · [部分成功](git-fetch/partial.json) | 首个远端无法连接，第二个成功。图中显示 origin/main 的新提交 2fb515c9，落后计数变为 3。 |
| [恢复 mirror 并让 origin 的 v1 改指新提交](git-fetch/conflictinfo.png) · [冲突读回](git-fetch/conflict.json) | 设 remote.origin.tagOpt=--tags。mirror 成功，origin 报标签冲突。图中 origin/main 已更新为 d727dae3，落后计数为 4。本地 v1 仍是 76d1fe12。 |

六次分别读取 `git symbolic-ref HEAD`、`git rev-parse HEAD`、`git ls-files -s`、两次 `git hash-object`、`git status -sb` 和 `git for-each-ref`。对比结果中 main、HEAD 741139d6、索引对象 a8ace4b4、工作树对象 7c517fa3 和未跟踪对象 100e702d 均未改变。截图为当前平台功能证据，未做与固定版的像素对比、焦点和真实输入法验收。

普通 Release、截图入口和 app/native 的 alula_core.dll 及 alula-askpass.exe 的 SHA-256 分别一致。[普通 Release 空窗](git-fetch/693-after.json)使用 mem-probe 每秒采样一次，持续 30 秒。进程树私有字节峰值 229.1 MiB，尾段中位数 214.1 MiB，比[上一项](git-remote/692-after.json)低 1.2 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 34.9 MiB。此单次空窗测量不代表传输时的占用。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 383 项通过、31 项忽略，Clippy 零警告，Flutter 3,883 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 35 个文件、80 个符号、11 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险高。7 条流程涉及引用选择、FFI、用户提示或日志，4 条经过共享执行器的重命名阈值、提交和未跟踪路径。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 为逐项报告，全部获取依次执行各远端，最后一次写入决定 FETCH_HEAD。没有模拟一次 --all 的聚合文件、并发与跳过策略。引用映射限定在对应远端的跟踪命名空间，不完整支持自定义 refspec、全局或 include 配置、多个获取 URL、镜像或旧式远端定义。
- 指定引用限定在本地目录中能唯一解析的远程分支，使用已有的 1,024 条图引用上限。本地分支、符号引用与未知名称不会扩大为全量获取。显式单分支禁用清理，避免误删同一远端的其他引用。标签冲突使用 Git 的英文错误特征识别，未知措辞可能只报告一般失败。
- 远端更新并非原子操作。未验证断电、外部进程在最后一次检查后改写配置、实际公网大仓库与账号、Linux 或 macOS 桌面、完整 VS Code 桌面。HTTPS 和 SSH 走已有约束和离线回归。本项不涉及定时获取、拉取和推送。
