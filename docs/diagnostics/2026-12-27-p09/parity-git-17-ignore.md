# #682 · 从资源操作追加并刷新忽略规则

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。将 `$ref` 指向 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，在 app/native 下准备 TypeScript。在仓库根执行下列复测。

~~~powershell
node tools/vscode-parity/fixtures/git-17/ignore.cjs $ref
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_17_ignore_test.dart test/parity_git_17_ignore_menu_test.dart test/parity_git_17_ignore_ui_test.dart test/parity_git_01_refresh_test.dart test/parity_git_01_repos_test.dart test/parity_git_02_actions_test.dart test/parity_git_02_groups_test.dart test/parity_git_02_reveal_test.dart test/parity_git_02_tree_test.dart test/parity_git_03_batch_test.dart test/parity_git_03_file_test.dart test/parity_git_04_clean_test.dart test/parity_git_04_discard_test.dart test/parity_git_04_undo_test.dart test/parity_fs_06_filter_sort_test.dart test/parity_src_02_ignore_test.dart test/parity_src_08_changed_test.dart test/parity_lng_09_save_workbench_test.dart test/parity_git_15_complete_ui_test.dart test/text_diff_test.dart test/parity_git_20_runner_test.dart test/parity_git_20_lock_test.dart
~~~

## 固定版入口和预期

[夹具](../../../tools/vscode-parity/fixtures/git-17/ignore.cjs)执行固定版 TypeScript，使用编辑器和资源宿主替身、Windows 路径及临时 Git 仓库，断言通过。下表扩展路径相对 `extensions/git`。

| 操作 | 固定版行为 |
| --- | --- |
| git.ignore | `package.json:765–768,1629–1630,2407–2409,2432–2434,2594–2596,2664–2666`。打开仓库文件后可从命令面板调用。SCM 的工作树和未跟踪组提供文件与目录右键入口。操作中禁用。资源管理器没有此菜单。 |
| 选择 | 工作台 `scmViewPane.ts:467–486`、`resourceTree.ts:67–77,91–96`。右击选内项使用所选资源，右击选外项只使用该项。目录展开为叶子，父子重叠可能重复。 |
| 仓库和路径 | `src/commands.ts:4423–4446,5712–5784`。未传资源时从编辑器查工作树、索引、合并组，不查单列的未跟踪组。按仓库分别处理，子模块根归父仓库。路径保留大小写，见 `src/util.ts:352–369`。 |
| 追加 | `src/repository.ts:2728–2749`、`src/operation.ts:166`。打开仓库根 .gitignore，缺失时新建。按顺序插入相对路径，反斜线变为 /，只转义左方括号，不去重。末行含非空白字符时先补换行，每条规则末尾换行。保留编辑器的换行类型与未保存文本并一起保存。 |
| 失败 | 宿主返回 false 时扩展未检查返回值，模拟只读时磁盘保持原样，编辑器可能留下修改。抛出异常时显示带 Git 日志入口的错误。 |

真实 Git 的 `check-ignore -z --stdin` 和 `ls-files --others --exclude-standard -z` 结果一致。含斜线的 `src/空 格/中文 😀.txt` 只命中指定位置，`plain.txt` 也命中 deep/plain.txt。`!neg.txt` 取消对 neg.txt 的忽略，`#hash.txt` 是注释。`out*.tmp` 和 `pick?.log` 命中 outABC.tmp、pick7.log，未命中 pick77.log。Windows 通过规则输入验证星号和问号，不创建含这两个字符的文件。

## Alula 验证

[菜单](../../../app/lib/git/git_changes_list.dart)传递资源快照，[工作台](../../../app/lib/workbench/workbench_page.dart)按仓库检查工作区信任、写入状态和最新资源分组。[规则实现](../../../app/lib/git/git_ignore.dart)检查目标文件和相对路径。通过编辑器一次追加，在保存参与者结束后、原子写入前再次比对保存点、编码和磁盘状态。操作后刷新 SCM，成功后刷新资源树，对启用忽略规则且查询未变的已有搜索重新执行。

[规则](../../../app/test/parity_git_17_ignore_test.dart)、[菜单](../../../app/test/parity_git_17_ignore_menu_test.dart)和[工作台](../../../app/test/parity_git_17_ignore_ui_test.dart)覆盖文件夹、多选、命令面板、新建、末行、BOM、草稿、撤销、只读、目录联接和保存前外部改写。外部改写时磁盘上的新内容保留，编辑器中可恢复本地草稿。Windows 定向回归共 104 项通过，1 项非 Windows 文件软链接测试跳过。

[首次 Linux 分片 9](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52015894892/job/160829216910)在点击菜单后等待 SCM 更新超时，[同一提交重跑](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52015894892/job/160834567457)再次超时。日志未区分派发、保存和刷新，无法仅凭日志确定触发原因。另一个失败分片的本地历史清理等待在原提交重跑通过。独立组件测试复现了等值刷新造成的静默取消，原实现对文件和折叠目录均未调用回调。修正后逐项核对仓库、批次、选中状态、路径、原路径、分组和状态码。等值刷新后可正常调用，选中项状态变化或目录增加文件均会取消。工作台用例先等搜索完成和 SCM 就绪，再分别等待命令派发、落盘和列表刷新，保留原有内容、Git、资源树和搜索断言。

[第二个提交的 Linux 结果](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52020117403/job/160842779104)确认命令派发和文件写入均通过，仍在等待列表刷新时超时。Windows 单跑此场景，Git 输出依次有三次 status，最后状态版本 3，列表为修改的 .gitignore 和未跟踪的对照文件。现于菜单打开前等待已有 Git 读取结束，保存后同时核对状态版本递增、列表条目和三个行键。保留每次 450 轮的等待上限，关闭 Git 自动刷新，不手动调用刷新。超时输出状态版本、列表、临时仓库的 git status、错误文字及有界的 Git 操作记录。

[第三个提交的诊断](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52024403538/job/160856429128)显示保存后真实 git status 只有规则文件和对照文件，SCM 仍为版本 1。两轮读取都成功，第三轮的第一条 rev-parse 运行 219 ms 后报“无法执行 Git 命令”，没有退出码。日志未记录底层系统错误。[状态读取](../../../app/lib/git/git_status_store.dart)现仅在本次追加已保存、读请求报告 unavailable 时等待 150 ms，核对请求、仓库和工作区仍有效后，在同一版本内再读一次。持续失败仍报告错误。注入读取失败验证默认关闭、只重试一次、取消、超时、无效输入、输出超限、繁忙、关闭和新请求抢占。没有重复执行编辑或保存。

## Windows 桌面复测

每组新建独立的 main 仓库，关闭 autocrlf、签名和自动保存，启用 git.autorefresh、explorer.excludeGitIgnore 和 search.useIgnoreFiles。跟踪「工作台.txt」和带 UTF-8 BOM 的 .gitignore，后者三行依次为「# 已有规则 🌱」「cache/」「*.log」，用 CRLF 分隔，末行无换行。创建 existing.log，以及「子 目录/中文[1] 😀.txt」和对照「子 目录/中文1 😀.txt」，两个文本文件均含 IGNORE682。每步核对 HEAD、索引、git status、git check-ignore、文件哈希及换行。下列操作均未改变 HEAD、索引或所选文件的字节。

| 场景和步骤 | 实测 |
| --- | --- |
| 从[初始仓库](git-ignore/baseline.json)打开 [SCM](git-ignore/scm.png)，右击带方括号的文件，选[添加到 .gitignore](git-ignore/menu.png) | [保存后](git-ignore/after.png)只剩对照文件和修改的 .gitignore。[磁盘](git-ignore/after.json)从 37 变为 71 字节，保留 BOM 和原三行，新增 `子 目录/中文\[1] 😀.txt`，共四个 CRLF。existing.log 仍被忽略。 |
| 先[搜索 IGNORE682](git-ignore/searched.png)，重复上述操作，再看资源树 | 搜索从两文件两处自动变成[一文件一处](git-ignore/filtered.png)。初测发现 Dart glob 拒绝字符组以外的右方括号。[资源树](../../../app/lib/workbench/explorer_view_rules.dart)在读入规则时转义此字符，保留合法字符组和已有转义。重测[资源管理器](git-ignore/explorer.png)只显示对照文件，磁盘规则保持固定版写法。 |
| 另加「!感叹 文件.txt」「#注释 文件.txt」「带 空格.txt」，在[初始仓库](git-ignore/special-before.json)用 Ctrl [多选](git-ignore/multi.png)，从[右键菜单](git-ignore/multi-menu.png)追加 | [首次](git-ignore/multi-result.png)按顺序写入三行，[Git](git-ignore/multi-result.json)只忽略普通名称。对仍选中的另外两行[重复执行](git-ignore/repeated.png)，[末尾](git-ignore/repeated.json)重复两条，SCM 与 Git 仍一致。 |
| 在[原文件](git-ignore/dirty-before.json)首行末尾输入「 手动修改」，[暂不保存](git-ignore/dirty.png)，再从 SCM 追加 | [磁盘](git-ignore/dirty.json)起初未改。[追加](git-ignore/saved.png)后[两项一起保存](git-ignore/saved.json)。从[编辑菜单](git-ignore/edit.png)[撤销一次](git-ignore/undone.png)再[保存](git-ignore/restored.png)，[结果](git-ignore/restored.json)保留手动修改、BOM 和原有两处 CRLF，末尾无换行，目标再次可见。 |
| 给原文件设置[只读属性](git-ignore/readonly-before.json)，再次追加 | 显示[只读提示](git-ignore/readonly.png)，[状态](git-ignore/readonly.json)全部不变。 |
| 标准 Release，在[无规则文件的仓库](git-ignore/stock-before.json)从 SCM 追加 | 初测发现 Windows 下缺失文件的属性错误码不可靠，改用文件类型和长度查询确认缺失。[实测](git-ignore/stock.json)新建 31 字节 UTF-8 文件，无 BOM，末尾一个 LF。仅有新规则文件和对照文件未跟踪。 |

截图来自临时 Windows Release 入口，调用应用 main 并导出窗口的 Flutter 图层。搜索和草稿截图采自资源树修正前，随后重新构建并实测资源树、SCM、多选、重复、只读及标准 Release 新建路径。菜单修正和只读重试两次更新后分别重建标准 Release，在菜单展开时仅更新对照文件的修改时间，等 3.4 秒再选择追加，前后采集结果与表中标准 Release 的两份 JSON 分别相同。组件测试主动重建列表，桌面试验未记录文件监视器的具体触发时刻。核心 DLL 与 app/native 的 SHA-256 一致。Windows 构建成功，仍有 AppData 和 media_kit 警告。

## 资源和门禁

标准 Release 的[空窗进程树](git-ignore/682-read.json)每秒采样一次共 30 秒，Private Bytes 启动峰值 234.3 MiB，尾段中位数 218.0 MiB。[菜单修正后](git-ignore/682-final.json)和[修正前](git-ignore/682-after.json)分别为 218.0 和 218.1 MiB。最终中位数较[上一项](git-pick/681-final.json)高 5.0 MiB，较[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 38.8 MiB。空窗采样无法衡量追加和重新搜索时的瞬时开销。资源树仍按 1 MiB 上限读取规则，保留原有状态缓存上限，无新增常驻轮询。

首轮全量运行时，parity_lng_09_format_workbench_test.dart 在清理临时目录时遇到 Windows 文件占用错误 32。未改动测试和断言，单独重跑该文件 2 项通过，随后重新执行全套检查。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 332 项通过、31 项忽略，Clippy 零警告，Flutter 3,781 项通过、14 项跳过，Harness 100/100。首个提交在 GitNexus 重建后全量变更分析显示 43 个文件、43 个符号、0 条流程，本次 detect_changes 返回未标记 partial 或 truncated，报告整体风险低。建图时流程采样有上限，两次全量分析均未列出流程。单独追踪 _saveDocToPath 仍有 106 个上游节点和 3 条流程，涵盖自动保存与接受合并结果，该入口仍为高风险，共享工作台为极高风险。菜单修正单独分析显示 6 个文件、9 个符号、0 条流程，未标记 partial 或 truncated。单独追踪 _runIgnore 涉及两个菜单调用入口及一条流程。增加读取恢复后本次变更显示 6 个文件和 10 个符号，未列出流程或标记 partial、truncated。单独追踪 GitStatusStore.refresh 仍涉及 74 个上游节点和 2 条流程，风险中等。

## 差异和未验证项

- Alula 按仓库串行处理，使用可信工作区和资源状态检查，拒绝换行路径、链接、目录、只读文件和磁盘冲突。已有文件遵循当前文档的编码与换行，新文件实测使用 LF。固定版的宿主错误对话框、笔记本选择和跨仓库并发顺序尚未对齐。
- 最后一次校验和落盘之间仍可能发生外部写入。未实测固定版完整桌面、Linux 和 macOS 桌面、等尺寸像素对拍、IME、子模块及链接工作树的多根联合操作、所有并发写入时序和断电恢复。
