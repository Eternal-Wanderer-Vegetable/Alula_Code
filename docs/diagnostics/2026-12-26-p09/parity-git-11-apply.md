# #667 · 应用或弹出指定储藏并保留冲突现场

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。将 `$ref` 指向 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的检出，准备项目固定版本的 TypeScript 服务。

~~~powershell
node tools/vscode-parity/fixtures/git-11/apply.cjs $ref
cargo test -p editor-git
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_11_apply_test.dart test/parity_git_11_apply_ui_test.dart test/parity_git_11_stash_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_test.dart test/parity_git_11_stashview_ui_test.dart test/parity_git_07_multidiff_test.dart
~~~

## 固定版本与预期

[对照夹具](../../../tools/vscode-parity/fixtures/git-11/apply.cjs) 加载固定版 `extensions/git` 的命令、仓库实现、错误处理与储藏刷新监听。Git 返回值和宿主由夹具提供。运行通过，覆盖以下入口。

| 场景 | 固定版入口 | 操作与可观察结果 |
| --- | --- | --- |
| 命令面板与储藏菜单 | `src/commands.ts` 4568–4636、4712–4722 | `git.stashApply`、`git.stashPop` 选择条目。`git.stashApplyLatest`、`git.stashPopLatest` 先查空，再用默认位置。 |
| 差异编辑器 | 同文件 4724–4752 | `git.stashApplyEditor`、`git.stashPopEditor` 按 URI 查找条目，无匹配时退出，有匹配时先关闭当前编辑器。 |
| 仓库行 | 同文件 5357–5389，`package.json` 1645–1667、2142–2161 | `git.repositories.stashApply`、`git.repositories.stashPop` 按条目序号执行。标题和行操作支持 Alt 切换为弹出。 |
| 执行与刷新 | `src/git.ts` 2754–2788、`src/repository.ts` 2708–2717、2863–2901、`src/artifactProvider.ts` 109–117 | 直接调用 Git 的 `stash apply` 或 `stash pop`，均不加 `--index`。成功和失败都更新仓库模型和储藏列表。没有独立的删除命令。 |
| 错误 | `src/commands.ts` 5617–5623、5656–5680 | 内容冲突时警告并提供显示更改操作。覆盖本地文件、无储藏与其他错误分别走相应错误处理。 |

## 真实仓库复测

[集成用例](../../../app/test/parity_git_11_apply_test.dart) 通过实际 Git、FFI 和 Rust 写入。使用临时目录，设置 `core.autocrlf=false` 和 `stash.index=false`，不接触开发仓库储藏。8 项通过。

- 分别使用 Apply 与 Pop。创建已暂存、部分暂存和未跟踪内容，再让另一条同名储藏插队。选择项随完整对象 ID 移动，恢复的 BOM、CRLF、Emoji 及文件字节一致，HEAD、索引与操作前相同。Apply 保留全部条目，Pop 仅移除选中项。
- 让 HEAD 与储藏改动同一行。两个命令均失败，文件保留两侧冲突标记，索引 1、2、3 阶段分别匹配基线、当前提交和储藏中的文件，储藏仍可读。
- 让本地未跟踪文件占用第三父提交中的同一路径。两种操作均保留本地内容、原索引和储藏。失败消息和 Git 输出没有回显夹具中的私有内容。
- 外部移除后在同一序号创建同名条目，旧对象即使仍存在也拒绝执行。直接调用原生运行器验证位置与对象不符、无效序号、缺少对象 ID 均拒绝写入，期间每次检查工作树、索引和全部条目的顺序。

[工作台用例](../../../app/test/parity_git_11_apply_ui_test.dart) 在禁用 Git 自动刷新时从差异页弹出，然后从仓库列表弹出剩余项，核对干净文档重新加载、工作树分组、空列表和再次执行最近项的行为。

## Windows 桌面验证

Release 构建所用 `alula_core.dll` 与测试核心库的 SHA-256 同为 `bba82299dac75ca4a12a23024c06c623542eaf97763abde3985f914b7597749c`。独立配置关闭 Git 自动刷新，使用本地临时仓库，初始 HEAD 为 `192bff43`。按以下顺序创建三个条目，再从最新项开始操作。各步骤用 `git status --porcelain`、`git stash list --format=%H`、`git ls-files -s` 和 `git hash-object` 比对。

1. 在 `中文 😀.txt` 的第二行写入“储藏版本 🧪”并储藏，在同一行提交“当前分支版本 😀”。随后储藏 `pop.txt` 的第二行改动。最后将 `apply.txt` 的第 2 行修改后暂存，再改第 11 行并新建 `新建 🧪.txt`，用 `stash push -u` 储藏。
2. 从[储藏菜单](git-apply/menu.png)应用最近的 `e9b9c177`。工作树出现 ` M apply.txt` 和未跟踪文件，两个 blob 分别为 `95cc0d72`、`6f86cd42`，与储藏的工作树和第三父提交分别一致。[弹出选择器](git-apply/pick.png)仍显示三个条目。
3. 选中间的 `43927b07` 弹出。`pop.txt` 工作树为 `6f036676`，索引仍为 `54411c95`，已应用的文件未被覆盖。暂存区无差异，[列表](git-apply/rows.png)仅剩 `e9b9c177` 和 `028f1094`。
4. 从仓库行打开 `028f1094` 的[只读比较](git-apply/editor.png)，点标题栏的弹出。[冲突提示](git-apply/conflict.png)提供“显示更改”，编辑器重载两侧标记，源代码管理列出 1 个合并更改与 3 个其他更改。磁盘状态为 `UU`，索引三个阶段依次为 `e05eeff3`、`6c7867db`、`760a4f4d`，与基线、当前提交及储藏逐一相符。[再次浏览](git-apply/retained.png)仍有两个条目，HEAD 全程不变。

专项与回归 30 项通过。首次工作台测试发现同一仓库的状态刷新使旧列表会话过期，已改用工作区和仓库实例识别会话，弹出最后一项后能就地显示空态。Windows Release 空白工作区以 1 秒间隔采样 30 秒，[进程树 Private Bytes](git-apply/667-after.json) 峰值 232.4 MiB，尾段中位数 219.4 MiB，比[上次](git-stashview/666-after.json)高 6.9 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 40.2 MiB。单次空白启动样本不能定位波动原因，未测大储藏恢复的峰值。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 318 项通过、31 项忽略，Clippy 零警告，Flutter 3,579 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 20 个文件、33 个符号、4 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 固定版夹具能复现选中后有新条目插入，原序号转而操作另一对象。Alula 最多查最近 512 项，复用列表的仓库、完整对象 ID、分支和说明匹配。Rust 在原生命令前验证所选位置仍对应预期 ID。Apply 直接使用对象 ID，Pop 交给 Git 按序号执行并决定是否删除。外部进程仍可能在最后一次核对与 Git 读取之间并发改动储藏，未验证该极短窗口下的行为。内容和说明完全相同的重复对象无法仅靠 ID 区分。
- Alula 在操作成功后关闭相应比较页，失败时可继续对照。仓库行和标题将 Apply、Pop 分开显示，Alt 点击 Apply 也可弹出。未处于可信工作区、正进行其他写入或已有未解决冲突时会阻止恢复。失败后读取状态与储藏列表，依据未合并索引识别冲突，其他 Git 错误使用不含文件内容的提示。
- 未实测固定版桌面、Linux/macOS 桌面、开启 `stash.index` 的用户配置、进程中断或对象回收与恢复并发。未做阶段复核。
