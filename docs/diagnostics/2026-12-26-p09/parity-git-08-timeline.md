# #658 · 文件 Timeline 的暂存与工作区版本

本次覆盖 GIT-08 的文件时间线。回归 [#102 的提交分页和跨改名历史](../2026-12-06-p06/issue-102-git-timeline.md)，沿用 #628 的工作区比较原则。测试平台为 Windows x64、Flutter 3.50.3、Git 和 Alula Rust 动态库。

## 固定版入口与复测

固定版为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。[Git 扩展配置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L3966-L3990)给出三个窗口级默认值。[文件提供程序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/timelineProvider.ts#L151-L300)生成条目和比较引用。[时间和作者](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/timelineProvider.ts#L375-L411)随配置切换。

在仓库根准备 `app/native/tsserver`，将 `$ref` 指向上述提交的干净检出。运行[参考夹具](../../../tools/vscode-parity/fixtures/git-08/file-timeline.cjs)和 [Alula 专项](../../../app/test/parity_git_08_timeline_test.dart)。

~~~powershell
node tools/vscode-parity/fixtures/git-08/file-timeline.cjs $ref
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_08_timeline_test.dart test/parity_fs_17_git_history_test.dart test/timeline_view_test.dart test/workbench_local_history_management_test.dart test/parity_git_07_history_test.dart test/git_cli_test.dart test/parity_git_01_refresh_test.dart
~~~

参考夹具直接转译固定版提供程序，模拟 VS Code 宿主、仓库、日志和命令解析器。四组返回值断言通过。Alula 用真实 Git、Flutter 工作台和 Rust 文档运行，专项共 30 项通过。

| 场景 | 固定版预期 | Alula 实测 |
|---|---|---|
| 默认配置，部分暂存 | `showUncommitted=false` 时仍显示 index。提交默认显示作者及提交时间 | 暂存后接 rename，Alice，2025-02-03 UTC |
| 打开 `git.timeline.showUncommitted` | working 以索引为基准，index 以 HEAD 为基准。只有首页有这两项 | 工作区用空心圆，暂存及提交用提交图标。工作区、暂存、本地 saved、rename、first 顺序正确。分页无重复 |
| `git.timeline.date=authored` 和 `git.timeline.showAuthor=false` | 改用作者时间并隐藏作者 | 提交时间切至 2025-01-02 UTC，隐藏 Alice。条目保留 Git 来源，时间按本地时区显示 |
| 暂存时间 | 以当前仓库的最近操作时间为准，普通查询不推进 | 仅记录当前仓库。状态查询、失败操作和其他根的写入不会改动时间，当前根成功 add 后推进 |
| 翻页再修改索引、撤销、切根 | 工作区在无暂存时回退至 HEAD，迟到行不能迁移到同名文件 | 重暂存后旧行核验失败，reset 后仅保留工作区，restore 后仅留历史。移除 Git 来源仍保留本地历史。分页中清空资源并切换到另一仓库的 new.txt 后只显示新根提交 |

## Windows Release 验证

用独立配置打开 `中文 😀.txt`，UTF-8 BOM、CRLF，首行含 👩‍💻 和组合字符。提交 base 后再创建一次无文件变更的提交，记录本地历史。把第二行从 second 改成 staged 并暂存，第三行从 third 改成 working。开启未提交条目并关闭自动刷新。向该窗口发送鼠标消息。

1. 在 Explorer 展开[时间线](git-timeline/timeline.png)，两种来源同时开启，工作区与暂存在本地历史前。
2. 点击[暂存的更改](git-timeline/index.png)，HEAD 与索引仅第二行不同。点击[未提交的更改](git-timeline/working.png)，索引与工作区仅第三行不同。工作台自动化另将编辑器改成未保存的 `dirty 😀`，读到缓冲区内容，关闭后保持原输入。
3. 比较前后 HEAD 均为 `6eccb15a7cd230868556c139df2dd8bd69df66a1`。索引 stage 0 为 `763bb2e7f2cb80fca7537b367ef9b8a0283ae932`。工作区 SHA-256 为 `c0c48e13c196a3ac1f07fa9bd3bce0410f788ce8c640ce9172f1bd930bcb956d`，状态 MM。
4. 在夹具中执行 `git restore --staged` 并手动刷新。[暂存行消失](git-timeline/unstaged.png)，工作区、本地历史与 Alice 的 base 提交各一条。关闭窗口并还原夹具索引，复查哈希和状态一致。

## 资源和门禁

[提供程序](../../../app/lib/workbench/git_timeline.dart)按需读取。Timeline 每页 50 个提交，每来源最多保留 500 项。索引对象和 HEAD 在打开前后校验，翻页固定提交和改名前路径。工作台只保留当前仓库的一份时间戳，复用已有状态刷新，无新增轮询。沿用单版本 8 MiB 和比较总量 2,000,000 UTF-16 单元上限。

Windows Release 空窗用 mem-probe 观察进程树 30 秒，间隔 1 秒。[当前结果](git-timeline/658-after.json)为单进程，Private Bytes 峰值 234.4 MiB、尾段中位数 220.0 MiB。相比[上次同机](git-hover/657-after.json)增加 4.1 MiB，相比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)增加 40.8 MiB。空窗采样无法归因到时间线展开开销。

Windows 的 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 工作区测试通过 310 项、忽略 31 项，Clippy 无警告，Flutter 全量通过 3,514 项、跳过 13 项。`node scripts/validate_harness.mjs` 为 100/100。GitNexus 全量重建后以 `scope=all` 检查 17 个文件，45 个变更符号和 7 条影响流程，HIGH，未报告 partial 或 truncated。涉及 Git 运行器、输出和诊断流程，未改动 ABI。

## 差异与未验证项

Alula 使用本地化标题、Material 图标、按分钟显示的本地时间和只读比较窗口。跨页沿用 #102 的前一版查找和改名前真实路径。参考夹具只验证提供程序，未启动固定版桌面。未做 Linux/macOS 实机、同条件像素与抗锯齿差分、完整 IME、多视图撤销栈、强杀、磁盘满和内存压力测试。
