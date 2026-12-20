# parity-git-20-lock · Git 写入失败与恢复（#618）

2026-12-20，基于 main `945a9a77`。Windows x64，Git 2.56.0.windows.3，Flutter 3.50.3。固定版为 Code - OSS 1.145.0 开发快照 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。延续 [受监督命令](parity-git-20-runner.md)、[脱敏输出](parity-git-20-output.md)和[仓库状态](parity-git-01-refresh.md)。

## 固定版入口与预期

| P00 原子项及固定版处理 | Alula 入口和验收 |
| --- | --- |
| [git.stage](../2026-10-27-p00/atomic-contributions.json#L1359046) · [资源菜单](../2026-10-27-p00/atomic-contributions.json#L1460238) · [命令实现](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1523) | SCM 更改行的 +。索引被占、无写权限、磁盘空间不足应分别提示，失败不能悄悄暂存，恢复后只暂存指定文件的磁盘内容。 |
| [git.unstage](../2026-10-27-p00/atomic-contributions.json#L1361886) · [资源菜单](../2026-10-27-p00/atomic-contributions.json#L1460708) · [命令实现](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2034) | SCM 暂存行的 −。锁定时保留暂存条目，成功取消后工作树仍有更改。 |
| [git.commit](../2026-10-27-p00/atomic-contributions.json#L1364492) · [SCM 标题](../2026-10-27-p00/atomic-contributions.json#L1440245) · [命令实现](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2615) | 输入提交说明并提交暂存内容。引用被占时保留草稿，释放后可重试。提交成功只清理仍与本次提交一致的输入。 |
| [锁分类](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L337-L341) · [重试逻辑](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L2987-L3009) · [git.refresh](../2026-10-27-p00/atomic-contributions.json#L1357396) | 失败通知标明仓库、操作和错误，首个动作与输出面板都只刷新状态。通过校验时另有一次对应写入的重试。无新增设置或快捷键。 |

## 复测与结果

[原始观测与校验值](lock-observations.json)包含固定版请求耗时、Alula 各次 HEAD、索引条目、工作树 blob、状态版本、通知和构建摘要。测试仅使用独立临时用户配置及本地仓库，无远端。

1. 两端分别初始化 initial 分支和测试身份，提交 `-中文 👩‍💻 é.txt`（组合字符为 U+0065 U+0301，UTF-8 BOM 和 CRLF），追加一行 more。记录 `git rev-parse HEAD`、`git ls-files -s` 和工作树字节。用独立夹具以排他创建方式在 .git 下写入带标记的锁。操作失败后核对标记，只由该夹具释放自己创建的锁。目录只读通过对新建 .git 暂时拒绝测试用户创建文件和子目录（Windows ACL WD、AD）模拟，finally 撤销该拒绝项。
2. 固定版打开 SCM，调用内置 Git API v1 的 Repository.add 和 Repository.commit，随后执行 git.refresh。index.lock 和 refs/heads/initial.lock 分别约 19.97、23.17 秒后报 RepositoryIsLocked，标记原样保留。解除后再次调用成功，暂存只改变索引，提交只推进 HEAD。再追加一行后拒绝目录写入，暂存约 150 ms 后返回 128。恢复权限再暂存成功。三次失败均未改变前述三项。
3. Alula 在独立 Windows Release 验证入口中加载实际 WorkbenchPage，关闭 git.autorefresh，通过资源行回调、提交按钮和通知主动作执行下表。每次失败都发布了新版本且三项不变，外部锁的 held 标记保留。通知重试前先解除故障。工作树 SHA-256 在四组操作前后相同。

| 操作和截图 | 状态版本（操作前 → 失败 → 用户重试） | 重试实测 |
| --- | --- | --- |
| [目录不可写时暂存](alula-git-lock-readonly.png) | 2 → 3 → 4 | 提示权限和只读，恢复权限后暂存。 |
| [持索引锁取消暂存](alula-git-lock-unstage.png) | 4 → 5 → 6 | 取消暂存，恢复原索引条目。 |
| [持索引锁暂存](alula-git-lock-stage.png) | 6 → 7 → 8 | 仅暂存目标文件，HEAD 未动。 |
| [持引用锁提交](alula-git-lock-ref.png) | 8 → 9 → 10 | [成功后](alula-git-lock-success.png)清空原草稿，变更列表为空。验证新 HEAD 的父提交等于原 HEAD。 |

4. 构建核心后在 app 下运行 `flutter test --no-pub -j 1 test/parity_git_20_lock_test.dart test/parity_git_20_output_test.dart test/operation_notifications_test.dart test/parity_git_20_runner_test.dart`。[工作台与真实 Git 测试](../../../app/test/parity_git_20_lock_test.dart)在编辑器中保留未保存的 ZWJ 和组合字符，另在 SCM 填入草稿。[临时 Git 代理](../../../tools/vscode-parity/fixtures/git-20/lock.rs)仅在指定模式拦截 add，分别产生只读和 ENOSPC 消息。核对通知分类和隐藏标记、状态版本、编辑器全文、草稿、索引与磁盘原始字节。重试再次失败只留刷新。改变同长度文件、外部暂存另一文件、切换分支、改操作或改草稿再点旧重试，均在派发写入前停止。真实引用锁失败、释放和重试后只新增一次提交。

## 恢复约束

- [Rust 监督器](../../../crates/editor-git/src/runner.rs)固定写命令诊断语言，按字面量处理路径。Rust 与 Dart 的 ABI 版本同步到 123。跨 FFI 仅增加可选的校验值与已分类的错误码。重试值不进日志和持久化。
- [校验实现](../../../crates/editor-git/src/write_guard.rs)按物理根、Git 目录、命令和参数、HEAD 及引用、操作状态文件生成 SHA-256。暂存和取消暂存还读取目标文件与完整索引，单文件上限 64 MiB，分块 32 KiB。提交可能在引用锁失败时重建 TREE 缓存，故按受监督的 ls-files --stage -v -z 结果比对，限 4 MiB、5 秒。读取失败、超限、无法解析布局或环境重定向时不提供直接写重试。
- [工作台](../../../app/lib/workbench/workbench_page.dart)同时只派发一次 SCM 写入。失败后重读原物理根，读取失效、结果不明、引用已被更新或前后校验不一致时仅保留只读恢复。重试动作归原仓库实例所有，随工作区通知清理，通知中心默认上限 100。重试时重新校验，最终加锁与写入仍由 Git 负责。检查和 Git 加锁间存在竞态，无法排除这一小段时间内的并发变更。
- 普通入口的 Windows Release 空窗使用 mem-probe 每秒采样进程树 Private Bytes，共 30 秒。峰值 232.7 MiB，尾部 40% 中位 218.7 MiB，#617 为 216.7 MiB，历史空窗 189.9 MiB。此数据未覆盖大仓写入时峰值。

## 本地验证

初次测试暴露了索引 TREE 缓存变化和 Dart 字符串解码跳过 BOM 的问题。提交改用暂存条目判断，文件与索引 blob 断言直接核对原始字节。失败后的新增读取使原输出行离开可视区，回归测试先滚动至目标行再点击，保留只读和写命令次数断言。

cargo fmt --check、构建核心、cargo test --workspace、cargo clippy --workspace --all-targets -- -D warnings、flutter analyze、flutter test 和 bash init.sh 均通过。Rust 296 通过、31 忽略。核对全部 534 个 Flutter 测试文件，串行组 126 通过，语言服务组并发 3 通过 64 项，其余五组并发 6 通过 587、746、715、499、657 项，共 3,394 通过、13 跳过。GitNexus 预分析提示 GitCli、GitError、刷新和命令桥接涉及高风险公共路径，复核了状态、取消、输出脱敏、通知及 ABI 版本检查。

## 差异和未验证项

- 固定版对锁错误有自动退避。Alula 依本票要求只做显式单次重试。没有模拟自动退避时序。这里只覆盖现有单文件操作及普通暂存提交，不计入整项 GIT-20 或阶段完成。
- ENOSPC 是命令级故障注入。真实满盘、强杀、网络盘、内存压力下恢复、复杂 hook 副作用和跨进程并发写入窗口未实测。没有在固定版复测磁盘满和取消暂存。
- Linux、macOS 实机，跨文档多视图、选区和撤销栈、IME 全链路、同字体 DPI 的双端像素差异、手动鼠标键盘及辅助功能均未验收。截图来自验证入口的工作台渲染边界。P06 及 #710 保留原范围。
