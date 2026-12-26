# #664 · 在指定提交创建和删除本地标签

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。固定版 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。将 `$ref` 指向对应的干净检出，准备项目固定版 TypeScript 服务。

~~~powershell
node tools/vscode-parity/fixtures/git-09/tags.cjs $ref
cargo test -p editor-git
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_09_tags_test.dart test/parity_git_09_tags_ui_test.dart test/parity_git_09_manage_test.dart test/parity_git_09_manage_ui_test.dart test/parity_git_09_checkout_test.dart test/parity_git_09_branch_test.dart test/parity_git_09_refs_test.dart test/parity_git_07_compare_test.dart test/parity_git_07_filter_test.dart test/parity_git_01_refresh_test.dart test/parity_git_01_repos_test.dart test/parity_git_02_actions_test.dart test/git_cli_test.dart
~~~

## 入口与复测

[固定版夹具](../../../tools/vscode-parity/fixtures/git-09/tags.cjs)读取实际菜单声明，提取并执行[创建及删除命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L3450-L3474)、[标签输入](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L5282-L5301)、[Git 参数构造](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2290-L2309)、[引用解析](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L1320-L1384)和[仓库列表刷新](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/artifactProvider.ts#L92-L163)。命令断言通过。Git 响应、交互、事件和剪贴板由模拟宿主提供。

Alula [本地标签测试](../../../app/test/parity_git_09_tags_test.dart)在真实临时仓库建立两次提交、同名分支与远端跟踪引用，保留暂存、未暂存和未跟踪文件。[工作台测试](../../../app/test/parity_git_09_tags_ui_test.dart)关闭自动刷新，用命令服务、仓库列表和提交图执行操作。用 `git cat-file -t refs/tags/<name>` 判定对象类型，`git rev-parse 'refs/tags/<name>^{commit}'` 检查所指提交，`git for-each-ref '--format=%(contents)' refs/tags/<name>` 核对说明。比较操作前后 HEAD、分支、远端引用、索引和磁盘文件。

| 固定版入口与预期 | Alula 实测 |
| --- | --- |
| `git.createTag` 默认当前提交，历史行指定所选提交。[仓库创建](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L5179-L5186)使用当前提交 | 名称 `new label` 显示为 `new-label`。说明为空时对象类型为 commit，ID 为 HEAD。历史行 archive 标签类型为 tag，剥离后是首个提交，原提交消息和标签说明分开。多行中文和 Emoji 的说明可回读 |
| 已有名称、路径冲突、无效名与取消 | 已有 release 不会被覆盖，同名本地分支与远端引用不受影响。不接受无效路径、前导选项、缺失提交、切换仓库或过期 HEAD，取消不写引用 |
| [复制标签名](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L5494-L5501)与[复制提交哈希](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L5475-L5483) | [仓库列表测试](../../../app/test/parity_git_09_refs_test.dart)通过模拟剪贴板核对显示名和剥离后的提交 ID。标签按完整引用处理，与同名分支分开 |
| `git.deleteTag` 只列标签，[提交图删除](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L3815-L3823)直接操作行内标签，[仓库删除](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L5319-L5333)先确认 | 选择器和确认框取消后保留标签。确认删除后标签消失，提交图刷新。另一进程用不同说明在同一提交替换标签后，从旧快照发起删除被拒，替换后的对象仍在 |

[引用目录](../../../app/lib/git/git_reference_catalog.dart)保留标签对象 ID 和所指提交 ID。提交图只在涉及标签的菜单打开时核对原始对象，已有引用总数上限为 1,024。[写入逻辑](../../../app/lib/git/git_tags.dart)限定提交 ID 和仓库快照，创建时不允许强制覆盖。[Rust](../../../crates/editor-git/src/runner.rs)仅接受限定的标签选项，删除使用 `git update-ref --no-deref -d refs/tags/<name> <old-object-id>`，由 Git 持锁核对旧值。单独在临时仓库将附注标签所指的提交 ID 作为旧值，Git 拒绝，改用标签对象 ID 后成功。

## Windows Release 实机

在独立仓库按 [#660 的三次提交及未暂存更改](parity-git-09-refs.md)准备文件。main 跟踪 origin/demo，existing 是第二次提交上的轻量标签，version/preview 是最新提交上的附注标签。[初始引用](git-tags/refs.png)以完整标签名和所指提交摘要显示。

1. 仓库入口输入 [release candidate](git-tags/light.png)，不填说明。实测 `release-candidate` 的对象类型为 commit，ID 为 b4633b596f。
2. 在[提交图历史行](git-tags/menu.png)打开[创建标签](git-tags/annotated.png)，输入 `archive/v1` 和 `历史版本 👩‍💻`。[刷新后的列表](git-tags/added.png)显示 d9ded6cd91 和 rename，Git 回读对象为 tag 141ef64，剥离后的提交是 d9ded6cd91，附注与输入一致。
3. 在[删除确认](git-tags/confirm.png)取消，原标签仍为 141ef64。再次打开确认框，另一个 Git 进程在临时仓库运行 `git tag -fa archive/v1 -m "Replaced annotation" HEAD~1`，只换说明和标签对象。确认时[提示引用已变化](git-tags/rejected.png)，Git 回读仍为 8229ac4，指向同一提交。重新选择后确认删除，[最终列表](git-tags/result.png)和 Git 回读均只少了 archive/v1。
4. 分支 main 及上游 origin/demo、当前提交 b4633b596f、索引对象 763bb2e7f2、未暂存文件 SHA-256 `c0c48e13c196a3ac1f07fa9bd3bce0410f788ce8c640ce9172f1bd930bcb956d` 与初始值一致。

Windows Release 空白工作区每秒采样一次，共 30 秒。[本次记录](git-tags/664-after.json)进程树 Private Bytes 峰值 230.3 MiB，尾段中位数 216.1 MiB，比[上次](git-manage/663-after.json)高 3.5 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 36.9 MiB。未测大量附注标签下的峰值。

回归测试先发现异步加载标签导致提交图菜单延迟打开，创建分支和游离检出用例未能点中目标。调整为展示菜单时读取对象，仅选择删除标签才等待结果。保留原测试，复跑 60 项专项和回归测试全部通过。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 316 项通过、31 项忽略，Clippy 零警告，Flutter 3,552 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 27 个文件、61 个符号、5 条流程，未出现 partial 或 truncated，整体风险中等。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

固定版分两步输入，取消第二次输入仍创建轻量标签。Alula 合并名称与说明，留空说明时创建轻量标签，取消整个对话框不写入。说明上限 8,192 个 UTF-8 字节，使用 `--no-sign`，不自动签名。名称拒绝 HEAD、@ 和前导连字符。范围限于指向提交的本地标签，不处理远端删除。未实测固定版桌面、Linux/macOS 桌面、同条件像素对照、完整 IME、硬件签名和进程崩溃恢复。
