# parity-git-05-commit · 按索引提交并核对作者与提交结果（#640）

2026-12-22，基于 main `5e85ca87`，Windows x64，Git 2.56.0.windows.3。固定版 Code - OSS 1.145.0 Development 使用测试扩展和 CDP，Alula Windows Release（Flutter 3.50.3，ABI 123）使用临时入口调用 WorkbenchPage 命令、编辑控件和对话框。两端各用隔离配置和真实仓库。[证据](commit-observations.json)含 16 对快照、固定版提示、Alula 错误、提交对象、文件 SHA-256 和普通入口内存读数。

## 入口和策略

| 固定版 | Alula |
| --- | --- |
| [普通提交与提交暂存更改](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2614-L2632) | [工作台](../../../app/lib/workbench/workbench_page.dart)注册 `git.commit` 和 `git.commitStaged`。普通提交沿用 SCM 主按钮和 `scm.acceptInput`，另在[下拉菜单](../../../app/lib/git/git_actions.dart)提供提交暂存更改。有暂存内容时两者只提交索引。无暂存时分别提示先暂存或没有暂存更改，保留输入。全部或智能提交策略留给 #641。 |
| [提交前保存](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2374-L2422) | `git.promptToSaveFilesBeforeCommit` 默认 `always`。有暂存内容时与 `staged` 一样只筛选对应路径的已命名脏文档，分屏按路径去重。`never` 跳过。仅提交保留缓冲区。保存并提交走工作台保存流程，按字面路径重新暂存这些文件的全部内容。取消、保存未完成、仓库或草稿过期时停止。弹窗前后及保存后核对分支、HEAD 和索引条目。 |
| [身份配置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L1437-L1495)及 [Git 参数](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2118-L2181) | 工作台按仓库读取 `git.requireGitUserConfig`，默认启用。固定版通过 stdin 传消息，[GitCli](../../../app/lib/git/git_cli.dart)使用 `git -c user.useConfigOnly=true commit -m <消息>`，关闭设置则不传该覆盖项。[执行器](../../../crates/editor-git/src/runner.rs)仅新增这组参数，[重试校验](../../../crates/editor-git/src/write_guard.rs)仍绑定完整参数。Git 输出沿用 commit 操作名和脱敏诊断。 |

## 复测与结果

1. 关闭系统配置，指定空的全局配置，设置 `GIT_AUTHOR_DATE` 和 `GIT_COMMITTER_DATE` 为 `2026-01-02T03:04:05Z`。以 main 初始化，关闭 core.autocrlf 和 commit.gpgsign。暂存 UTF-8 无 BOM 的 `sample 文件.txt`，初值为 `one\nbase\ntail\n`。
2. 按下表顺序操作，外部改动后刷新。用 `rev-parse`、`log -1`、`show`、`status --porcelain -z`、输入框和编辑器记录前后状态。快照的 Git 输出剥去一个尾 LF，磁盘内容不裁剪。两个仓库均通过 `git fsck --strict --no-dangling`，再按 SHA 读出原始提交对象和文件内容比对。
3. 五次提交的作者和提交者均为 `SCM Fixture <fixture@example.invalid>`，消息、父提交、树、文件字节和提交 SHA 两端完全一致。成功后清空原输入，失败和取消保留输入。两个仓库最终都干净，各有五次提交。

| 操作与预期 | 两端 HEAD / 树 | 实测状态 |
| --- | --- | --- |
| 身份空缺，普通提交 `初始提交😀\n\n正文` 应拒绝 | 均无 | 暂存新增文件和草稿保留。[身份提示](alula-git-commit-identity.png)显示 user.name 和 user.email。 |
| 配置上述姓名和邮箱，重交原消息 | `626c1bd5` / `448dc931` | 无父提交，索引等于 HEAD。 |
| 把 base 换成 staged 并暂存，磁盘追加一行 working only。占用 index.lock，提交暂存更改 | 同上 | 未创建提交，索引、磁盘、草稿“仅提交暂存”均保留。 |
| 释放测试锁，提交暂存更改 | `0832b366` / `a48cd388` | 父为 626c1bd5，[剩余工作树差异](alula-git-commit-partial.png)仅含 working only 一行。 |
| 暂存 working only，打开文件并追加未保存行 unsaved，普通提交“取消”后取消 | 同上 | 索引含 working only，磁盘不含 unsaved，缓冲区仍脏。 |
| 普通提交“保留编辑”，选择仅提交 | `bc67ff8d` / `5f3e48d7` | 父为 0832b366，缓冲区仍含未保存行，未写入磁盘或提交。 |
| 用 hash-object 和 update-index 将磁盘内容加一行 partial 仅放进索引。提交暂存更改“保存提交”，选择[保存并提交](alula-git-commit-save.png) | `a431fb66` / `247a7482` | 父为 bc67ff8d，整文件重新暂存，含 unsaved，不含 partial，缓冲区干净。 |
| 追加并暂存 duplicate 一行，同时两次提交暂存更改“重复触发” | `4ea0e880` / `a4f4e7a7` | 父为 a431fb66，提交数从 4 到 5。 |

## 差异、边界和未验证项

- 固定版 Windows 多行草稿读回 CRLF，Alula 为 LF，提交消息均为 LF。固定版对锁有内部重试，Alula 保留明确错误和手动重试。固定版第二次触发提示无内容，Alula 在同仓写入期间忽略重复操作。截图中的历史失败通知保留在通知中心。
- [工作台测试](../../../app/test/parity_git_05_commit_test.dart)另测空用户名、身份策略开关、无暂存时明确提交、提示期间外部重写索引。[锁和重试](../../../app/test/parity_git_20_lock_test.dart)使用 never 保留脏编辑，验证改消息后旧重试失效。[进程测试](../../../app/test/parity_git_20_runner_test.dart)的代理识别身份参数，仍模拟提交故障。
- 同仓写入互斥至最终刷新结束。索引快照只在有相关脏文件时临时读取，受执行器输出上限约束。外部进程仍可能在最后一次核对后写入。保存、重新暂存和提交分步完成，后一步失败不会撤回先前成功的保存和暂存。
- 普通入口空窗每秒采样一次，共 30 秒。进程树 Private Bytes 峰值 236.2 MiB，末段 40% 中位数 220.5 MiB，#639 为 215.5 MiB，历史基线为 189.9 MiB。未测提交期间峰值。启动报告 media_kit 媒体库缺失。
- 未验证 Linux/macOS 原生桌面、物理键鼠与输入法、逐像素 golden、全部外部竞争时序、超大索引和媒体播放。后续提交能力另票交付，阶段审查留给 #710。
