# #669 · 从新分支或已有引用创建 Git 工作树

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。`$ref` 使用 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 检出目录，准备项目固定版 TypeScript 服务。

~~~powershell
node tools/vscode-parity/fixtures/git-12/worktree.cjs $ref
cargo test -p editor-git
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_12_worktree_test.dart test/parity_git_12_worktree_ui_test.dart test/parity_git_01_repos_test.dart test/parity_git_02_actions_test.dart test/parity_git_09_branch_test.dart test/parity_git_09_checkout_test.dart test/parity_git_09_refs_test.dart test/parity_git_20_output_test.dart test/parity_git_11_apply_test.dart
~~~

## 固定版入口和预期

[固定版夹具](../../../tools/vscode-parity/fixtures/git-12/worktree.cjs) 执行 `extensions/git` 的 TypeScript 命令、引用选择、分支输入、路径处理、仓库刷新和底层参数生成。Git、宿主以及文件系统步骤使用替身。两个入口、取消、路径冲突、分支占用、失败处理和刷新断言通过。

| 场景 | 固定版来源 | 实测 |
| --- | --- | --- |
| 入口 | `package.json` 581、1127、1541、2130、3234，`src/commands.ts` 3525–3566、5188–5195 | `git.createWorktree` 与 `git.repositories.createWorktree` 共享流程。命令面板、仓库的工作树菜单与工作树组可进入。 |
| 起点 | `src/commands.ts` 3568–3631 | 先列创建新分支，再列本地分支、远端引用和标签。新分支起点为 HEAD，当前分支可改为新建分支，其他工作树占用时不再创建。 |
| 路径 | 同文件 3545、3633–3713 和 `src/repository.ts` 1952–1999 | 去除配置的分支前缀，把斜杠换成短横线，默认在同级的仓库名加 `.worktrees` 下，已有工作树可直接使用同级位置。可编辑全路径、选父目录。登记路径冲突会追加数字后缀。 |
| Git 和关联 | `src/git.ts` 2311–2325、`src/repository.ts` 2863–2901、3042–3085、`src/artifactProvider.ts` 110–117 | 运行 `worktree add [-b 新分支] 路径 起点`，未使用 force。失败和成功均刷新工作树与仓库，不主动切换源窗口。 |

## 真实 Git 与工作台复测

[集成用例](../../../app/test/parity_git_12_worktree_test.dart) 通过真实 Git、FFI 和 Rust 监督器运行。5 项通过。

- 在含空格和中文的已有空目录创建新分支，目标为源 HEAD，未携带源暂存、未暂存及未跟踪文件。单独暂存目标文件后，源索引仍保持原值。
- 从本地旧分支创建，关联保持在该分支的独立提交。远端引用和附注标签使用已核对的提交并保持游离 HEAD。逐个比对 `git worktree list --porcelain -z`、目标 HEAD、符号引用、文件与索引。
- 当前分支、其他工作树占用、非空目录、重复分支、取消、起点或 HEAD 变化均拒绝写入。原有隐藏文件、源索引和文件保持不变。日志不包含夹具路径、私有分支名或 Git 原始输出。

[工作台用例](../../../app/test/parity_git_12_worktree_ui_test.dart) 通过命令面板对应命令和指定仓库命令分别进入。核对默认目录、取消、工作树专用分支提示、中文空格路径、源编辑器未保存内容、源分支和暂存区。

## Windows 桌面验证

Release 使用与测试相同的核心库，SHA-256 为 `1f66c900e74150a655e2d5d9c863ddbf5c0bcba551a3464d18221d09358fb687`。隔离仓库 `main` 位于 `e769d08e`，留有已暂存、未暂存、未跟踪文件各一。创建分支 `feature/desktop`，单独提交一条含中文文件修改和 `desktop-only.txt` 的提交后切回 main。另一个分支 `occupied` 已在同级工作树中检出。[初始记录](git-worktree/before.json)包括源文件 SHA-256 和暂存对象。

1. 在源代码管理[视图菜单](git-worktree/menu.png)选择创建工作树。[引用选择器](git-worktree/picker.png)选择 occupied 时显示[占用提示](git-worktree/occupied.png)，没有新增登记。
2. 选 `feature/desktop`，将预选的目录末段改为[中文 工作树](git-worktree/custom.png)，实际登记在 `repo.worktrees/中文 工作树`。分支与独有文件内容匹配，目标 HEAD 为 `8302a603`，使用 `.git/worktrees/中文-工作树/index`。[已有分支结果](git-worktree/existing.json)。
3. [新建分支](git-worktree/branch.png)输入 `feature/new`，起点为 main，目标指向含有哨兵文件的目录。[非空提示](git-worktree/nonempty.png)阻止提交。点取消后，分支引用与源仓库初始值相同，登记仍为三处。哨兵文件 SHA-256 仍为 `fba34d89732f644b8d632360f16c8576f47bc087d8ef9fa9d015137a628b58ad`。[取消后的记录](git-worktree/cancel.json)。
4. 再次输入同一分支名，[采用建议路径](git-worktree/confirm.png)。新分支关联 `repo.worktrees/feature-new`，HEAD 为 `e769d08e`，使用 `.git/worktrees/feature-new/index`。[源窗口](git-worktree/created.png)保留 main 和原有更改。[最终 Git 记录](git-worktree/created.json)包括四个工作树、分支关联、目标索引位置和内容。两个新目标均干净，源工作区 HEAD、状态、全部暂存项及 4 个文件的 SHA-256 均未变化。

专项与回归测试 35 项通过。Windows Release 空白工作区以 1 秒间隔采样 30 秒，[进程树 Private Bytes](git-worktree/669-after.json) 峰值 230.7 MiB，尾段中位数 215.6 MiB，比[上次](git-drop/668-after.json)高 3.8 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 36.4 MiB。未测大仓库检出期间峰值。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 320 项通过、31 项忽略，Clippy 零警告，Flutter 3,592 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 31 个文件、66 个符号、4 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- Alula 在仓库菜单、源代码管理的视图菜单和命令面板提供创建入口。沿用分支命名设置、引用分组与详情设置。父目录使用现有工作区路径输入框，没有调用系统文件夹选择器或持久化最近目录。建议路径已登记时追加数字后缀，用户明确输入的已注册路径直接拒绝。
- 仅开放受限的 `worktree add`。本地分支保留符号关联，新分支从已校验的 HEAD 提交建立。远端引用和标签明确按完整提交游离检出，避免短名歧义。创建后要求 Git 登记的路径、分支、提交与目标的 `.git` 文件全部匹配才报告成功。列表解析上限为 4,096 个工作树和 4,194,304 个 UTF-16 代码单元。
- 非空目录不会被清理，不用 `--force` 或 `-B`。检查与执行之间仍可能有外部文件、引用变化，Git 钩子失败也可能留下部分创建结果。出错时提示核对目录和仓库，不主动清除用户文件或分支。
- 其他工作树已占用时给出占用位置，未接入打开窗口、自动发现、复制或链接文件及创建后任务。未实测固定版桌面、Linux/macOS 桌面、特殊文件系统重解析点、网络盘和中断恢复。未进行阶段复核。
