# #665 · 储藏本地修改并区分未跟踪和仅暂存模式

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。将 `$ref` 指向固定版 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的干净检出。先准备项目固定版 TypeScript 服务。

~~~powershell
node tools/vscode-parity/fixtures/git-11/stash.cjs $ref
cargo test -p editor-git
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_11_stash_test.dart test/parity_git_11_stash_ui_test.dart test/git_cli_test.dart test/parity_git_01_repos_test.dart test/parity_git_02_actions_test.dart test/parity_git_05_commit_test.dart test/parity_git_05_template_test.dart test/parity_git_09_checkout_test.dart test/operation_notifications_test.dart test/parity_git_02_tree_test.dart test/widget_test.dart
~~~

## 入口与复测

[固定版夹具](../../../tools/vscode-parity/fixtures/git-11/stash.cjs)从 `extensions/git` 读取 `package.json` 的命令、菜单与资源设置，执行 `src/main.ts` 的版本判断、`commands.ts` 的 `CommandCenter._stash` 和三条命令、`repository.ts` 与 `git.ts` 的 `createStash`。模拟资源组、文档、输入、差异标签和 Git 返回值。实测 PASS。默认配置要求询问保存、不预填提交输入、不关闭差异编辑器。

[真实 Git 测试](../../../app/test/parity_git_11_stash_test.dart)在临时 main 创建带 BOM、CRLF 的 32 行文件。在第 4 行写入 Emoji 并暂存，在第 28 行写入另一个 Emoji 而不暂存。添加未跟踪文件和被忽略文件。通过命令面板、源代码管理的储藏菜单或仓库行菜单选择下表中的命令，消息可留空。

| 命令与 Git 参数 | 预期储藏内容和剩余文件 | 实测 |
| --- | --- | --- |
| `git.stash` · `stash push` | 文件包含两处更改，第二父提交只含第 4 行更改。索引和已跟踪文件恢复到 HEAD，未跟踪文件留下 | 两个父提交，内容、索引和磁盘逐项吻合 |
| `git.stashIncludeUntracked` · `stash push -u` | 同上，第三父提交包含未跟踪文件，磁盘上移除该文件 | 第三棵树只有预期路径，blob 与原文件一致 |
| `git.stashStaged` · `stash push -S` | 只储藏第 4 行，索引恢复到 HEAD，工作树保留第 28 行和未跟踪文件 | 储藏树和第二父提交的文件一致，剩余文件字节吻合 |

三组均检查了 HEAD、分支和忽略文件不变。测试中用 Git 的 `stash apply --index` 核对恢复结果，仅暂存组先另存残留的未暂存更改再合回。没有增加应用储藏的产品入口。

## 保存与失败路径

- [工作台测试](../../../app/test/parity_git_11_stash_ui_test.dart)打开已在磁盘修改的文件，再写入未保存的中文和 Emoji。取消保存询问时磁盘、缓冲区和未跟踪文件都保留。选择直接储藏时只纳入磁盘版本，保留编辑。选择全部保存并储藏后普通储藏包含新文本，干净编辑器重载 HEAD。
- `git.promptToSaveFilesBeforeStash` 是 never 时跳过。设置为 staged 或索引已有改动时，询问范围收窄到已暂存路径。保存不会重新暂存。开启 `git.useCommitInputAsStashMessage` 时取当前提交输入，未编辑的模板不预填。取消消息输入不会写入储藏。
- Git 2.34.9 和 2.35.0-rc1 不启用仅暂存，2.35 和 2.35.0.windows.1 启用。注入旧版标识调用仅暂存会失败，原修改保持不变。无符合条件的更改时提示并保留原储藏。分支、HEAD 或索引变化时停止。首次提交前提示先提交。
- 创建 `index.lock` 再确认，操作失败。提交草稿和索引保留，清除测试锁后重开同一命令可见失败时的消息，重试成功。另将同一行改两次并只暂存第一版。Git 的 `-S` 已创建记录但反向应用补丁失败，实测提示已写入储藏，磁盘保留第二版，从储藏第二父提交可恢复索引。输出及诊断导出未包含消息、路径或原始 Git 文本。

## Windows Release 实机

在独立 main 仓库 40f9aa0b24 上打开 `中文 😀.txt`，UTF-8 BOM、CRLF。关闭自动刷新并启用提交消息预填。步骤与回读如下。

1. 暂存第 1 行改动，再改磁盘第 20 行。创建 untracked.txt 和已忽略的 ignored.txt。在编辑器修改第 8 行但不保存。输入提交草稿「临时修改 👩‍💻」，打开[储藏菜单](git-stash/menu.png)。
2. 选仅储藏暂存的更改，在[保存提示](git-stash/save.png)选全部保存并储藏。[消息框](git-stash/confirm.png)预填了草稿。此时 Git 回读显示第 8、20 行均未暂存，索引仍为 efb3cf1d53。
3. 确认后记录 6ab708d1e4 的文件对象和第二父提交均为 efb3cf1d53，索引恢复到 HEAD 的 04fd0d9647。[工作树和编辑器](git-stash/result.png)的第 1 行恢复，第 8、20 行保留，提交输入不变。再次执行收到[没有可储藏的暂存更改](git-stash/empty.png)，未重复写入。
4. 普通储藏生成 352bf8091c，包含两行剩余修改（文件 5fa74e3ad4）。未跟踪和忽略文件仍在。再选包含未跟踪的文件，记录 f097bcd124 的第三父提交仅含 untracked.txt（9c9be26841）。[工作台归零](git-stash/done.png)，`git status --porcelain --ignored` 仅剩 ignored.txt，HEAD 未移动。

初次全量测试暴露源代码管理工具栏在窄侧栏中溢出 13 像素，涉及通知、暂存和键盘打开文件三个用例。将宽度不足 240 的储藏入口合入视图菜单，分支空间不足时仅显示图标。增加 800 × 600 拖动侧栏的回归测试。修复后保留原用例，扩大的 100 个专项和回归测试全部通过。最终 Windows Release 将侧栏 preferredWidth 设为 176，实测[同一菜单内的三项命令](git-stash/narrow.png)可用。进入[仅暂存消息框](git-stash/narrowConfirm.png)并取消，Git 回读无储藏，索引和工作树哈希与初始状态一致。

Windows Release 空白工作区每秒采样一次，共 30 秒。进程树 Private Bytes 的[初测](git-stash/665-after.json)峰值为 226.9 MiB，尾段中位数 211.9 MiB。[最终构建](git-stash/665-final.json)峰值为 231.9 MiB，尾段中位数 216.9 MiB，比[上次](git-tags/664-after.json)高 0.8 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 37.7 MiB。未测大仓库储藏时的峰值。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 317 项通过、31 项忽略，Clippy 零警告，Flutter 3,565 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 26 个文件、56 个符号、4 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

固定版夹具中，保存返回 false 后仍继续询问消息。Alula 在保存失败时终止。普通储藏遇到只有未跟踪文件时会提前提示。储藏消息限制为 8,192 个 UTF-8 字节，失败草稿只在内存中保留最近一条，切换工作区后清除。仅支持显式选择的可信本地工作树，拒绝冲突或进行中的合并和变基。未实测旧版 Git 二进制、固定版桌面、Linux/macOS 桌面、完整 IME、进程崩溃恢复和跨进程同时写入。
