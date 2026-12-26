# #671 · 向指定工作树迁移本地修改

固定版命令从已打开的关联工作树取出本地修改，迁入当前主仓库。目录共享与忽略文件复制在新工作树创建后执行。本次按这两个实际入口对照。

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。将 `$ref` 指向已准备 TypeScript 服务的 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。

~~~powershell
node tools/vscode-parity/fixtures/git-12/migrate.cjs $ref
cargo test -p editor-git
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_12_migrate_test.dart test/parity_git_12_migrate_ui_test.dart test/parity_git_12_setup_test.dart test/parity_git_12_openwork_test.dart test/parity_git_12_openwork_ui_test.dart test/parity_git_12_worktree_test.dart test/parity_git_12_worktree_ui_test.dart test/parity_git_11_stash_test.dart test/parity_git_11_apply_test.dart test/parity_git_11_drop_test.dart test/parity_git_20_output_test.dart
~~~

## 固定版入口、预期和实测

[固定版夹具](../../../tools/vscode-parity/fixtures/git-12/migrate.cjs) 执行 Git 扩展的 TypeScript 命令、仓库迁移、Git 参数生成、创建后处理及路径筛选。使用替身提供宿主、对话框、Git 输出和文件系统。以下分支断言通过。

| 场景 | `extensions/git` 下的来源 | 固定版行为 |
| --- | --- | --- |
| 来源 | `package.json` 575、1537，`src/commands.ts` 3476–3507 | 命令面板 `git.migrateWorktreeChanges` 在 Git 可用、有仓库且没有操作时可用。目标为普通仓库或子模块，从工作树列表选择来源，模型必须已打开该关联工作树。 |
| 预检 | `src/repository.ts` 2904–2954 | 源包含已暂存、工作区和未跟踪项，空源提示。源路径与目标工作区及未跟踪项重叠时列前五项并阻止迁移。目标仅暂存的路径未纳入此预检。不可逆提示可取消。 |
| 暂存和恢复 | 同文件 2956–2984、`src/git.ts` 的储藏命令 | 源创建含未跟踪项的迁移储藏，目标默认弹出且不指定 `--index`。失败时尝试在来源带 `--index` 弹出。合并冲突另提示显示更改。 |
| 创建后设置 | `package.json` 3735–3758、`src/repository.ts` 1992–2125、2154–2265 | 两项资源设置均为实验性空数组。创建成功后异步执行 `git.worktreeSymlinkFolders`、`git.worktreeIncludeFiles`、创建任务。迁移时均不读取。 |
| 匹配 | `src/worktreeInclude.ts`、`src/worktreeSymlink.ts` | 过滤换行规则，取实际忽略路径与配置匹配项的交集。优先共享整目录并排除已链接后代。跳过目标已存在或有跟踪路径冲突的项，失败警告后继续处理其他项。 |

## Alula 的真实 Git 实验

- [迁移](../../../app/test/parity_git_12_migrate_test.dart) 使用原生监督器和两个真实工作树。部分暂存文件含 BOM、CRLF 和 Emoji。核对源、目标 HEAD、索引、磁盘字节、未跟踪项、忽略项以及已有储藏。仅更新索引对象也会使确认失效。未暂存、纯暂存、未跟踪和忽略项的同路径冲突均在写入前拒绝。
- 故意让目标分支提交同一行的另一版本。验证目标保留 UU 和三阶段对象，来源的原始索引、未暂存内容及未跟踪字节均恢复。迁移储藏仍在，第一父提交、第二父索引、工作区树和第三父未跟踪快照逐项核对。
- [工作台](../../../app/test/parity_git_12_migrate_ui_test.dart) 覆盖来源选择、取消、重试成功、干净编辑器重新载入，以及源和目标分别存在未保存编辑时禁止写入。
- [创建后处理](../../../app/test/parity_git_12_setup_test.dart) 覆盖目录链接、普通文件复制、否定规则、目标同名及目录形状冲突、链接父级、越界路径、无链接支持、取消和读取失败。源文件始终保留。

## Windows 桌面

在隔离 HOME 中用两个本地 Git 工作树启动 Windows Release。普通窗口的 PrintWindow 多次抓取均为白图。下列图像由临时测试入口启动相同的 `main`，在操作真实窗口后从 Flutter 渲染层导出。只验证应用渲染内容，未确认显示器上的最终合成画面。正常构建和带采集入口的构建使用同一份 Rust 动态库。

1. 在 `main` 提交带 BOM、CRLF 和 Emoji 的 18 行文本，忽略 `/local/` 和 `/shared/`。挂载 `feature/source`，仅在该分支提交 `committed-only.txt`，暂存第 2 行，再更改第 16 行并写入 `loose.txt`。两边放同名不同内容的忽略项。开启工作树探测，限额 3。具体设置、索引和初始字节指纹见[基线](git-migrate/baseline.json)。
2. 在主仓库的 [SCM 菜单](git-migrate/menu.png)选择[来源](git-migrate/source.png)，核对[提示中的两项修改](git-migrate/confirm.png)。[取消后](git-migrate/cancel.json)两端索引、文件、分支和储藏均未改变。
3. 重试并确认。[目标编辑器重载了两行变化](git-migrate/result.png)，[目标磁盘字节](git-migrate/moved.json)与源工作区原文相同，状态为一项未暂存修改和一个未跟踪文件。目标索引保持原值，来源的索引与磁盘回到原 HEAD，原有提交和两端忽略文件均留在原处，没有残留迁移储藏。
4. 在主仓库选择创建工作树，使用已有 `feature/setup` 和默认路径。[第三棵工作树](git-migrate/created.png)只复制 `local/match.copy`，排除 `local/skip.bin`，`shared` 联接到 `repo/shared`。普通符号链接在同一忽略规则下会被 Git 列为 `?? shared`，改用固定版 Windows 分支的目录联接后，[检查结果](git-migrate/created.json)显示新树状态干净，两个忽略项的 SHA-256 均匹配。
5. 在另一个[冲突夹具](git-migrate/conflict.json)中预先写入不同的目标 `loose.txt`。选择来源后[提示冲突路径](git-migrate/refused.png)，[再次核对](git-migrate/refused.json)没有覆盖目标，源仍为部分暂存和未跟踪状态。

另用常规 Release 重建独立仓库，重复第 1、3、4 步。比较[初始记录](git-migrate/release-baseline.json)、[迁移后](git-migrate/release-moved.json)和[新建工作树后](git-migrate/release-created.json)的数据，除采集时间外，三份记录与上述带采集入口的对应结果逐项一致。

正常 Release 入口的空白工作区以 1 秒间隔采样 30 秒。[进程树 Private Bytes](git-migrate/671-final.json) 启动峰值 228.3 MiB，尾段中位数 212.0 MiB，比[上次](git-openwork/670-after.json)低 1.5 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 32.8 MiB。未测大型忽略目录迁移时的峰值。

定向及回归测试 58 项通过，包含新加的 19 项迁移、交互和创建测试。Windows 采用目录联接，限本地盘符绝对路径。目录联接创建失败后仅尝试移除刚创建的空目录，并提示未完成项。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 321 项通过、31 项忽略，Clippy 零警告，Flutter 3,620 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 32 个文件、58 个符号、6 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险高。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 命令面板和 SCM 视图菜单使用当前主仓库作为目标。来源列表排除主根，未打开项显示为不可用。须在可信工作区操作，额外保护目标已暂存文件、忽略文件和两端未保存编辑。每端最多 4096 个更改项，确认后再次检查分支、HEAD、索引、状态与文件元数据。
- 先按提交号应用共享储藏，再核对储藏列表并清除本条。冲突时尝试在干净且仍匹配的源工作树带索引恢复并保留恢复点，目标上的冲突和已应用部分保留供处理。工作区关闭、并发外部写入或恢复失败时可能需要从储藏手动恢复。多个 Git 进程之间没有跨仓库事务。
- 创建后顺序执行目录链接与普通文件复制。每组至多 128 条规则、每条 4096 字节，按 Git 内联排除规则和目录折叠结果求交，未复用上游临时匹配仓库。不跟随源文件链接或已链接的父目录，不会递归复制整个目录。创建后任务未接入。
- 未验证固定版桌面、Linux/macOS 桌面、子模块组合、所有目录通配符边界、网络共享、权限切换、进程强杀、磁盘耗尽及输入法组合中迁移。
