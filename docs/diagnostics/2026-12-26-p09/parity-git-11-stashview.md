# #666 · 浏览储藏列表并查看只读差异

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。将 `$ref` 指向 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的干净检出，准备项目固定版本的 TypeScript 服务。

~~~powershell
node tools/vscode-parity/fixtures/git-11/stashview.cjs $ref
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_11_stashview_test.dart test/parity_git_11_stashview_ui_test.dart test/parity_git_07_multidiff_test.dart test/parity_git_07_details_test.dart test/parity_git_01_repos_test.dart test/parity_git_09_refs_test.dart test/parity_git_11_stash_test.dart test/parity_git_11_stash_ui_test.dart test/git_cli_test.dart
~~~

## 固定版入口和对照结果

[夹具](../../../tools/vscode-parity/fixtures/git-11/stashview.cjs)执行固定版 `extensions/git/src` 的 TypeScript 选择器、仓库行、复制动作、Git 包装及 URI 生成。资源组、剪贴板、Git 返回和打开编辑器命令使用内存替身。实测 PASS。

| 入口 | 固定版行为 | Alula 复测 |
| --- | --- | --- |
| `git.stashView` · commands.ts 4700–4722、git.ts 1077–1103 | 新记录在前，显示编号、说明、相对时间和分支。默认说明包装成 WIP，空仓库显示提示 | 在命令面板或储藏菜单选择“查看储藏…”。同名记录可通过编号及短哈希区分，未填消息的 WIP 保留原说明 |
| `git.repositories.stashView` · artifactProvider.ts 163–176、commands.ts 5335–5355 | 仓库储藏行使用 `stash@{n}`，名称为说明，副标题为分支 | 打开仓库行菜单的“浏览仓库储藏…”，或从储藏菜单进入同一列表。支持刷新和空态恢复 |
| `git.repositories.copyStashName`、`git.repositories.stashCopyBranchName` · commands.ts 5503–5525 | 单独复制说明、分支 | 仓库列表两枚按钮写入剪贴板通道，工作台测试捕获到 abc 和 main，未附加编号或哈希，列表保持打开 |
| 多文件差异 · commands.ts 4754–4785、git.ts 2811–2829、uri.ts 65–87 | 左侧第一父提交，右侧储藏提交，未跟踪文件取第三父提交。新增只看右侧，删除只看左侧，改名按新旧路径显示 | 两侧均由不可变对象读取，暂存改动合并在最终快照。展开单文件可打开只读预览，不提供暂存操作 |

## 身份和恢复

[真实仓库测试](../../../app/test/parity_git_11_stashview_test.dart)构造改名、部分暂存、删除和嵌套未跟踪文件，再改变当前 HEAD、索引和工作树。核对各行的前后路径、完整对象、文本和只读属性。对同名储藏，外部插入后仍读取原对象，删除后即使对象还在 Git 对象库也拒绝误开。共享同一储藏引用的另一工作树不能复用原选择。

[工作台测试](../../../app/test/parity_git_11_stashview_ui_test.dart)在未保存的文件上查看同名储藏，打开和关闭只读预览，核对文档、索引、磁盘及引用。对话框显示后从外部新增同名记录，再点击旧行，差异标题使用重新定位后的编号。移除所有记录后刷新可见空态，再补回原对象并刷新可重新选择。

## Windows Release 实机

1. 在临时仓库的 main 建立基线 1c04cdde30，提交 `old-name.txt` 和 UTF-8 BOM、CRLF 的 `中文 😀.txt`。切到 archive/notes 修改文件，储藏为「旧分支说明」，回到 main 创建第一条「相同说明 😀」。再次改动，先暂存第 1 行，再改第 20 行，改名 old-name.txt 为 renamed.txt 并修改部分正文，新建未跟踪的 `新建 🧪.txt`。用包含未跟踪的模式创建第二条同名储藏。
2. [仓库列表](git-stashview/list.png)依次为 ff28d8d0da67、04fb29d3b70c、7243bc2932c7。另一个 Git 进程在该临时仓库对临时改动运行 `git stash create`，还原临时改动后用 `git stash store` 插入对象 857745cc4200。在仍显示旧编号的列表点第一行。
3. [页面标题](git-stashview/shifted.png)已使用新编号 1，右侧仍为 ff28d8d。Git 回读改名相似度 90%，[折叠的文件清单](git-stashview/manifest.png)分别是改名、修改、新增。[展开未跟踪文件](git-stashview/untracked.png)时左侧为空，右侧为第三父提交 bf0dc12。[独立预览](git-stashview/readonly.png)显示完整对象 ID 和只读标识。
4. 关闭预览及多文件比较。打开[快速选择器](git-stashview/picker.png)，从另一进程仅移除刚插入的临时记录 857745cc4200，再点仍显示在第一行的记录。[实测提示重新选择](git-stashview/removed.png)，原三条顺序恢复。关闭应用后 HEAD、两个索引对象及工作树文本不变，中文文件 SHA-256 为 `dcf3f7d6a1f44bf5ec7722213ed26665714d093d583e60cf694113f7e190819d`。

36 项专项与回归测试通过。Windows Release 空白工作区每秒采样一次，共 30 秒。[进程树 Private Bytes](git-stashview/666-after.json) 峰值 227.5 MiB，尾段中位数 212.5 MiB，比[上次](git-stash/665-final.json)低 4.4 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 33.3 MiB。未测展开大批储藏文件时的峰值。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 317 项通过、31 项忽略，Clippy 零警告，Flutter 3,570 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 23 个文件、56 个符号、2 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

固定版按序号定位，夹具重现外部新增后旧行打开另一对象，以及旧哈希和新文件清单混用。Alula 对照仓库、完整哈希、说明和分支，文件清单及两侧内容均使用对象 ID。固定版第三父提交的非递归列表可能遗漏嵌套未跟踪文件，Alula 递归读取该提交的新增路径。仓库行入口使用按需列表。读取使用只读 `log -g refs/stash`，取最近 512 条，列表上限 4,194,304 个 UTF-16 代码单元，最多 4,096 个文件，单侧文本预览上限 1,000,000 字节。最多保留 8 个多文件比较页。未实测固定版桌面、Linux/macOS 桌面、系统剪贴板跨应用粘贴、超大储藏和对象回收期间的并发读取。
