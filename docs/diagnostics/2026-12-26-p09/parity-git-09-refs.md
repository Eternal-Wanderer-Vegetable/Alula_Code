# #660 · 仓库分支与标签选择

在仓库行的“分支和标签…”和源代码管理当前分支接入[引用列表](../../../app/lib/git/git_reference_browser.dart)。[选择结果](../../../app/lib/git/git_reference_catalog.dart)保留仓库根、引用完整名称和提交对象。此项只选择检出目标，实际切换分支由 #662 负责。

## 固定版入口与复测

Windows x64、Flutter 3.50.3。准备项目指定的 TypeScript 服务，将 `$ref` 指向 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的干净检出。

~~~powershell
node tools/vscode-parity/fixtures/git-09/refs.cjs $ref
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_09_refs_test.dart
flutter test --no-pub test/parity_git_07_compare_test.dart test/parity_git_07_filter_test.dart test/parity_git_01_refresh_test.dart test/parity_git_01_repos_test.dart
~~~

[命令夹具](../../../tools/vscode-parity/fixtures/git-09/refs.cjs)提取并执行固定版函数，用内存宿主记录处理器、比较参数和剪贴板。12 组配置、分层排序、取消、比较和复制断言通过。[Alula 夹具](../../../app/test/parity_git_09_refs_test.dart)使用临时 Git 仓库和 Flutter 工作台，3 项通过。既有 Graph 和仓库回归 15 项通过。

| 固定版入口和预期 | Alula 实测 |
| --- | --- |
| [仓库引用排序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/artifactProvider.ts#L19-L58)按名称中的目录分段，目录在普通项之前 | `topic/part` 先于 `main`。按完整引用匹配当前分支。同一提交上的其他名字不获勾选。游离 HEAD 显示对象名，无当前分支 |
| [检出选择器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L413-L441)按 `git.checkoutType` 顺序分组，游离检出排除标签 | `git.checkout` 与 `git.checkoutDetached` 支持数组和旧字符串，默认三组。选择器按 `git.branchSortOrder` 使用提交时间或名称，`git.showReferenceDetails` 控制作者和标题，`git.commitShortHashLength` 控制显示长度 |
| [复制动作](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L5475-L5502)复制名称或完整提交哈希 | `git.repositories.copyBranchName` 和 `copyTagName` 复制 topic/part 和 release，`copyCommitHash` 复制附注标签指向的 40 位提交 ID |
| [git.repositories.compareRef](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L5242-L5283)使用全部类别，选择器为左侧，菜单目标为右侧 | 复用 [Graph 比较](../../../app/lib/git/git_ref_compare.dart)，保留目标标签名。取消不打开对比，移动远端分支后拒绝旧复制，移动标签后拒绝旧比较。刷新清空列表，跨仓传入同名引用被拒绝 |

## Windows Release 实机

沿用 [#659 的三次提交及未提交更改](parity-git-08-timecompare.md)。在 main 创建 topic/part、本地轻量标签 alias 和附注标签 release，令 refs/remotes/origin/topic/part 指向前一提交。在隔离配置中将 `git.checkoutType` 设为 `["remote"]`，短哈希长度设为 10。点击源代码管理中的 main 打开[分组列表](git-refs/refs.png)，[检出选择器](git-refs/picker.png)只列出远端分支。选中后查看[详情和 release 菜单](git-refs/ref-menu.png)。执行“与引用比较…”并选择远端分支，[结果](git-refs/compare.png)左侧 d9ded6cd91、右侧 b4633b596f，文件 `中文 😀.txt` 增删各一行。关闭窗口后 HEAD 仍为 b4633b596f，索引对象仍为 763bb2e7f2，磁盘 SHA-256 仍为 `c0c48e13c196a3ac1f07fa9bd3bce0410f788ce8c640ce9172f1bd930bcb956d`。

列表随对话框关闭释放，沿用 1,024 条引用上限，每批至多查询 128 个不同提交，单次保留一个比较对话框。Windows Release 空白配置每秒采一次进程树 Private Bytes，持续 30 秒。[本次记录](git-refs/660-after.json)峰值 226.9 MiB，尾段中位数 211.8 MiB，比[上次](git-timecompare/659-after.json)低 6.6 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 32.6 MiB。未测满载列表峰值。

Windows 的 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 均通过。Rust 310 项通过、31 项忽略，Clippy 零警告。Flutter 3,519 项通过、13 项跳过。Harness 100/100。GitNexus 重建后按全部变更分析，19 个文件、92 个符号、7 条流程，无 partial 或 truncated 标记。共享工作台和选择流程为高风险。

## 差异和未验证项

仓库列表使用分组对话框，额外显示远端。目录以完整名称展平，同层按提交时间和名称排序，附注标签时间取目标提交时间，未对齐标签创建时间或区域化字符串排序。未独立跑固定版桌面和系统剪贴板读回。切仓隔离在读取器层验证，未实机切换多个仓库。Linux/macOS 桌面、同条件逐像素、完整 IME、撤销栈和故障压力场景仍未验证。
