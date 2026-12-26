# #672 · 移除指定工作树并保护未提交修改

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。将 `$ref` 指向已准备 TypeScript 服务的 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。以下用例均在各自的临时仓库内操作。

~~~powershell
node tools/vscode-parity/fixtures/git-12/removework.cjs $ref
cargo test -p editor-git
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_12_removework_test.dart test/parity_git_12_removework_ui_test.dart test/parity_git_12_migrate_test.dart test/parity_git_12_migrate_ui_test.dart test/parity_git_12_setup_test.dart test/parity_git_12_openwork_test.dart test/parity_git_12_openwork_ui_test.dart test/parity_git_12_worktree_test.dart test/parity_git_12_worktree_ui_test.dart test/parity_git_20_output_test.dart test/parity_git_01_repos_test.dart
~~~

## 固定版入口和预期

[固定版夹具](../../../tools/vscode-parity/fixtures/git-12/removework.cjs) 运行 Git 扩展的 TypeScript 方法，宿主、文件系统及底层 Git 使用替身。下列场景的断言通过。

| 入口 | `extensions/git` 中的源码 | 实测行为 |
| --- | --- | --- |
| 命令面板 | `package.json` 587、1553，`src/commands.ts` 246–273、3760–3778 | `git.deleteWorktree` 以普通仓库或子模块为起点。从带分支或分离标记、短提交号、标题与路径的列表选择。取消时不执行 Git。 |
| SCM | `package.json` 593、1557、2108、3239，`src/commands.ts` 3780–3793 | `git.deleteWorktree2` 仅在工作树上下文显示。找不到已打开的主仓库时要求先切回主仓库。 |
| 仓库条目 | `package.json` 1148、1889、2248，`src/commands.ts` 5427–5434 | `git.repositories.deleteWorktree` 使用条目 ID 指定目录。两个上下文命令不进命令面板。 |
| 登记与移除 | `src/git.ts` 337–365、2327–2336、3114–3183，`src/repository.ts` 1894–1922、2268–2295 | 固定版未预先排除主工作树和锁定项，交给 Git 拒绝。干净项直接执行 `worktree remove`。仅判为含修改或未跟踪文件时提示强制移除，取消不再写入，确认后仅重试一次 `--force`。 |
| 释放与刷新 | `src/repository.ts` 2268–2295、2863–2901，`src/artifactProvider.ts` 110–119、177–193 | 成功才释放已打开的工作树仓库。写操作结束后更新工作树列表，包括取消强制移除和失败。没有删除分支或切换窗口的命令。 |

## Alula 实现与真实 Git 验证

- [Rust 监督器](../../../crates/editor-git/src/write_guard/worktree_remove.rs) 对一次明确的状态查询给出与路径、工作树登记、HEAD、索引、状态及脏文件内容绑定的凭据。只允许同一主仓库使用匹配的普通或强制模式，写入前重新核对。仅让 Git 移除指定树，应用不自行递归删除目录、删除分支或解锁。
- [真实 Git 测试](../../../app/test/parity_git_12_removework_test.dart) 比较主树索引、工作树列表、分支和兄弟工作树文件。覆盖取消、主树、其他仓库、原路径换仓库、确认后加锁、忽略项、未跟踪文件换内容及部分暂存。显式确认强制移除仅在测试独占的临时目录执行。
- [工作台测试](../../../app/test/parity_git_12_removework_ui_test.dart) 关闭自动刷新后取消再重试，核对窗口、活动分支与 SCM 数量。含暂存、未暂存和未跟踪项时取消。当前工作区根或当前窗口已打开目标文件时阻止移除。

## Windows 桌面

1. 新建临时 `repo` 主仓库，在 `main` 提交 `中文 😀.txt` 和 `changes.txt`。用 `git worktree add -b` 分别建 `clean`、`dirty`、`locked` 和 `untracked` 工作树，在每棵树另提交一次，确保各分支有独立提交。让 `dirty` 的同一文件保留两种版本，在 `untracked` 写入 `loose.txt`，用 `git worktree lock --reason fixture-locked` 锁住 `locked`。[基线](git-removework/baseline.json)记录五个分支、登记、索引和逐文件 SHA-256。
2. 以隔离 HOME 启动主仓库，关闭 `git.autorefresh`，开启工作树探测，限额 8，提交缩写 10 位。[SCM 显示 5 项](git-removework/scm.png)。从菜单选择“移除工作树”，[主树和锁定项禁用](git-removework/picker.png)。尝试点击这两行后选择 `dirty`，核对[强制操作警告](git-removework/dirty.png)和 `MM changes.txt`。[取消后](git-removework/cancelDirty.json)索引、工作区和各分支未变。
3. 从 `untracked` 的[仓库菜单](git-removework/repoMenu.png)选择“移除此工作树”，[提示未跟踪文件](git-removework/untracked.png)，取消。用同一入口访问 `locked`，[收到锁定提示](git-removework/lockedRefused.png)，[状态核对](git-removework/refused.json)通过。
4. 在[工作树列表](git-removework/listFinal.png)选择 `clean` 的移除按钮。[先取消](git-removework/cancelClean.json)，再打开[确认框](git-removework/confirmFinal.png)并同意。[SCM 更新为 4 项](git-removework/removed.png)，同一窗口仍打开主仓库原文。[核对结果](git-removework/removed.json)显示只有 `clean` 目录和登记消失。其分支仍指向 `1d3d7c843a`，其余 4 个工作树的 9 个文件、索引和锁定状态均未变化。

常规 Release 的 PrintWindow 返回白图。以上截图来自在临时入口调用应用 `main` 后导出的 Flutter 渲染层，未确认屏幕最终合成画面。常规入口独立重跑 `clean` 移除，两次运行的初始、结束 JSON 分别逐字节相同，且两次加载相同的 Rust 动态库。

新增 10 项真实 Git 与工作台测试，连同工作树创建、打开、迁移、仓库列表与输出回归共 50 项通过。正常 Release 空白工作区每秒采样一次，共 30 秒。[进程树 Private Bytes](git-removework/672-after.json) 峰值 231.2 MiB，尾段中位数 219.1 MiB，比[上次](git-migrate/671-final.json)高 7.1 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 39.9 MiB。未测大型工作树移除期间的峰值。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 323 项通过、31 项忽略，Clippy 零警告，Flutter 3,630 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 34 个文件、65 个符号、4 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 额外要求可信工作区，主树和锁定项预先禁用，干净工作树也要确认。脏工作树在执行前明确提示丢弃内容，只有选择强制移除才带一次 `--force`。取消后未发写入请求。移除请求结束后重新发现仓库。选择器最多读取 12 个不同提交的首行，缺少标题仍可用路径和提交号辨认。
- 保护含忽略项、链接、嵌套仓库、子模块、冲突和隐式跳过检查的工作树。单次最多 4096 条变更、64 MiB 脏文件内容及 65,536 个文件系统项，超限或不能证明可移除时拒绝。外部进程仍可能在最终核对和 Git 写入间并发修改。
- 仅检查当前窗口持有的工作区和文件，无法保证其他独立进程没有打开的文件。未验证固定版桌面、Linux/macOS 桌面、网络盘、外部进程占用、机器断电、强杀和超限目录的实机表现。
