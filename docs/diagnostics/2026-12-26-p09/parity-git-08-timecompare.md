# #659 · 文件 Timeline 的版本选择和比较

在 [#658 的文件时间线](parity-git-08-timeline.md)接入比较、复制和查看提交。[操作状态](../../../app/lib/workbench/git_timeline_actions.dart)与列表高亮分开保存，同一视图最多保留一个比较基准和一个提交读取器。提交详情与提交图共用 [#652 的读取器](../../../app/lib/git/git_commit_details.dart)。它只在用户操作时读取完整提交，不随每行常驻正文。

## 固定版入口和复测

[Code-OSS 命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L4787-L4942)与[菜单条件](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2906-L2944)锁定在 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。Windows x64，Flutter 3.50.3。准备仓库指定的 TypeScript 服务，将 `$ref` 指向该提交的干净检出。

~~~powershell
node tools/vscode-parity/fixtures/git-08/file-timecompare.cjs $ref
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_08_timeline_test.dart test/parity_fs_17_git_history_test.dart test/timeline_view_test.dart test/workbench_local_history_management_test.dart test/parity_git_07_multidiff_test.dart
~~~

[参考夹具](../../../tools/vscode-parity/fixtures/git-08/file-timecompare.cjs)从固定版语法树提取 Timeline 方法，用模拟宿主验证六个命令、两端引用和剪贴板参数。全部断言通过。[Alula 工作台夹具](../../../app/test/parity_git_08_timeline_test.dart)使用真实 Git 和 Rust 核心，合并测试原有本地历史、跨改名和多文件差异，共通过 21 项。

| 命令 | 固定版预期 | Windows 实测 |
|---|---|---|
| `git.timeline.selectForCompare` | 记住条目与资源，启用 `git.timeline.selectedForCompare` | [提交菜单](git-timecompare/select.png)选作比较后，比较命令出现。切换同名文件、隐藏或移除 Git 来源清空选择，取消未完成的提交读取 |
| `git.timeline.compareWithSelected` | 先选记录在左，当前记录在右。不同 URI 不执行 | [跨改名](git-timecompare/old-new.png)按各自路径读 blob。工作台夹具将未保存缓冲区分别置于左、右，均读到 `dirty 😀` |
| `git.timeline.openDiff` | 默认比较上一版和本版，无前一版时使用空树 | 首个提交左侧为空。隐藏夹具提交对象后报告错误，不打开空白预览。Esc 取消菜单与对象缺失均保持原焦点和未保存输入 |
| `git.timeline.viewCommit` | 提交行的内联与菜单入口打开多文件比较，默认使用第一父提交 | [首次提交](git-timecompare/view.png)以新增文件显示并定位到 old.txt。工作台测试确认差异行已加载 |
| `git.timeline.copyCommitId` | 复制完整提交对象名 | 平台通道收到完整 40 位 ID |
| `git.timeline.copyCommitMessage` | 保留正文及换行 | 平台通道收到 `first\n\n正文 😀`。以上两个复制操作仅出现在提交行 |

## Release 实机步骤和结果

独立配置开启 `git.timeline.showUncommitted`，关闭自动刷新。以 UTF-8 BOM、CRLF 写入 old.txt，首行含 ZWJ Emoji 和组合字符，第二、三行为 second 和 third。创建 base，改名为 `中文 😀.txt` 并提交 rename，再把 second 改成 staged 并提交 latest。将第三行改为 working，保留工作区更改。

在 Explorer 时间线中选择 rename，然后在[未提交行菜单](git-timecompare/compare-menu.png)执行比较。[工作区结果](git-timecompare/working.png)左侧 d9ded6cd，右侧为第二、三行都变化的工作区。重新选择 base，再与 latest 比较。左侧 19460495 的旧路径，右侧 b4633b59 的新路径，只有第二行变化。点击 base 行内按钮后在 Git Diff 面板看到 old.txt。关闭测试窗口后复查 HEAD 为 `b4633b596f4708f75e89d8d4e88b5f09210f1b46`，索引为 `763bb2e7f2cb80fca7537b367ef9b8a0283ae932`，磁盘 SHA-256 为 `c0c48e13c196a3ac1f07fa9bd3bce0410f788ce8c640ce9172f1bd930bcb956d`，三者与操作前一致。

Windows Release 空白配置下使用 mem-probe 对进程树每秒采样一次，持续 30 秒。[本次记录](git-timecompare/659-after.json)为单进程，Private Bytes 峰值 232.5 MiB、尾段中位数 218.4 MiB。相比[上次](git-timeline/658-after.json)降低 1.6 MiB，相比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 39.2 MiB。空窗结果不能量化比较大文件时的开销。沿用 8 MiB 版本读取、2,000,000 UTF-16 单元比较总量和提交详情预算。

Windows 的 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 全部通过。Rust 310 项通过、31 项忽略，Clippy 零警告。Flutter 3,516 项通过、13 项跳过。Harness 100/100。GitNexus 重建后执行 `detect_changes(scope=all)`，16 个文件、36 个符号，没有 partial 或 truncated 标记。未命中已建模流程，保留编辑前共享 Timeline、提交详情和多文件差异的高风险判断。

## 差异与未验证项

固定版命令用当前 URI 构造对比引用。Alula 沿用 #102 的改名前真实路径，使用只读对话框和 Git Diff 面板。选择在切走文件或移除来源时清除。固定版命令使用模拟宿主，剪贴板使用平台通道替身，未做系统剪贴板读回、固定版桌面、Linux/macOS 实机、同条件逐像素、完整 IME、多视图撤销栈和故障压力验收。
