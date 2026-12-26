# #661 · 从当前提交或指定引用创建分支

Windows x64、Flutter 3.50.3、Git 2.56.0.windows.3。固定版 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。将 `$ref` 指向此版本的干净检出，准备项目固定的 TypeScript 服务。

~~~powershell
node tools/vscode-parity/fixtures/git-09/branch.cjs $ref
cargo test -p editor-git branch_creation_only
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_09_branch_test.dart test/parity_git_09_refs_test.dart test/parity_git_07_compare_test.dart test/parity_git_07_filter_test.dart test/parity_git_01_refresh_test.dart test/parity_git_01_repos_test.dart
~~~

## 对照与结果

[固定版命令夹具](../../../tools/vscode-parity/fixtures/git-09/branch.cjs)执行 [CommandCenter](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2992-L3124)、[随机名生成器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L3592-L3640)和[底层 Git 参数构造](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2225-L2233)，模拟输入、词库和 Git 执行。通过 7 条入口路径及输入、取消、重名、正则、随机重试断言。[Alula 夹具](../../../app/test/parity_git_09_branch_test.dart)使用真实 Git 仓库、Rust 监督器和工作台。专项与回归共 22 项通过。

| 入口或设置 | 固定版预期 | Alula 结果 |
| --- | --- | --- |
| `git.branch`、提交图菜单 | 默认 HEAD，提交行传历史 ID | 从当前与历史创建后，HEAD 各自指向指定提交。历史菜单显示完整 ID，取消不写入 |
| `git.branchFrom` | 先选 HEAD、本地、远端或标签，随后输入名称 | 不受 `git.checkoutType` 限制。设置为仅标签时仍能选 origin/topic/part。取消不创建分支 |
| `git.repositories.createBranch`、`git.repositories.createFrom` | 分支组使用当前提交，引用菜单使用所选起点 | 分组窗口提供当前起点按钮。选择附注标签时保留限定名，写入前重新解析提交 |
| 创建并切换 | `checkout -q -b <name> --no-track <start>` | 即使打开 `branch.autoSetupMerge=always`，五种起点均切换到新分支，未配置上游，原 main 保持原值 |
| `git.branchPrefix`、`git.branchWhitespaceChar`、`git.branchValidationRegex` | 保留可编辑前缀，预览清理后的名称，校验重复和表达式 | dev/ 为初始值，空白替换为下划线，重复或 Git 不接受的名称可留在原框修改。自定义表达式独立执行，超时或语法无效时不提交 |
| `git.branchRandomName.enable`、`git.branchRandomName.dictionary` | 默认关闭。开启时按序组成建议，可重新生成，最多尝试 5 次 | 支持 adjectives、animals、colors 和三位 numbers，最多使用五个片段。无可用词典时回退到前缀 |

## 写入边界与复现

[创建逻辑](../../../app/lib/git/git_branch_create.dart)使用仓库根、HEAD 状态、限定引用名和完整对象 ID，在可信工作区内复用每仓库写锁。[Rust 执行器](../../../crates/editor-git/src/runner.rs)只为新建分支放行指定参数组合，测试拒绝强制切换、重置、路径、选项和任意修订表达式。用固定提交代替短名，附加 `--no-overwrite-ignore` 和路径分隔符。FFI 不变。

独立仓库在 main 上准备两个内容不同的提交，先创建 topic/part，然后直接用 Git 尝试从前一提交创建 topic。Git 报引用锁冲突，main 名称未变，但索引和文件已切到前一版本。Alula 在名称框和最终写入前检查同名及父子路径冲突。夹具逐次核对已有分支、索引条目和文件字节。另验证远端移动、取消、游离 HEAD 和会覆盖未提交文件的切换，保留用户内容。

## Windows Release 实机

复用 [#660 夹具](parity-git-09-refs.md)，保留未提交的 `中文 😀.txt`。开启随机名称，配置顺序 colors、animals、numbers，前缀 `dev/`、分隔符 `_`、校验 `^dev/`。从[附注标签菜单](git-branch/menu.png)创建，[初始名称](git-branch/name.png)为 dev/gold_fox_354，选区只覆盖前缀后文字。点击[重新生成](git-branch/regen.png)后确认创建。[工作台和提交图](git-branch/result.png)切换到新分支。用 `git for-each-ref` 确认 dev/plum_dolphin_415、main、topic/part 均在 b4633b596f，未设置上游。关闭窗口后未提交内容仍在，索引对象仍为 763bb2e7f2，磁盘 SHA-256 仍为 `c0c48e13c196a3ac1f07fa9bd3bce0410f788ce8c640ce9172f1bd930bcb956d`。

Windows Release 空白配置进程树 Private Bytes 每秒采样一次，共 30 秒。[记录](git-branch/661-after.json)峰值 231.8 MiB、尾段中位数 216.8 MiB，比[上次](git-refs/660-after.json)高 5.0 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 37.6 MiB。未测写入期间峰值。单窗口同时保留一个创建流程，沿用 1,024 个引用上限，校验工作线程在完成或超时后退出。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 311 项通过、31 项忽略，Clippy 零警告，Flutter 3,523 项通过、13 项跳过。Harness 100/100。GitNexus 重建后执行全部变更分析，20 个文件、68 个符号、7 条流程，未出现 partial 或 truncated。风险为高，含共享工作台、引用选择和 Rust 命令调度。

## 差异与未验证项

随机词库使用本地精简词表，默认关闭。正则在确认时校验。Windows 和 macOS 保守地忽略分支名大小写检查冲突。引用操作扩展到远端和标签。版本选择使用完整对象 ID。外部进程在最后一次校验后并发改写引用、钩子部分成功、磁盘满、完整 IME 和撤销栈、固定版桌面及同条件像素、Linux/macOS 实机仍未验证。
