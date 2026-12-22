# parity-git-05-signoff · 正确添加 Signed-off-by 提交尾注（#643）

2026-12-22，基于 main `4c58fec2`。Windows x64，Git 2.56.0.windows.3。固定版使用 Code - OSS 1.145.0 Development、临时扩展与 CDP。Alula 使用 Flutter 3.50.3 Windows Release、ABI 124，临时入口驱动 WorkbenchPage 的输入框、配置、命令和弹窗。两端在 10 个场景生成相同的 8 个提交对象。[对照数据](signoff-observations.json)包含按序的步骤名、命令与原始消息，22 对同名快照、初始草稿、Git 编辑器原文、固定版提示框、Alula 切回右仓的读数及普通入口内存。

## 命令和设置

| 固定版 | Alula |
| --- | --- |
| [git.commitSigned、git.commitStagedSigned、git.commitAllSigned](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2624-L2652) 和[提交菜单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L3007-L3017) | [命令面板](../../../app/lib/workbench/workbench_page.dart)与[下拉菜单](alula-git-signoff-menu.png)分别提供普通、仅暂存、全部三种范围。沿用 #641 的候选、确认和暂存规则。菜单回调重新检查仓库与启用条件。 |
| [git.alwaysSignOff](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L3765-L3770)，[合并到提交选项](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2465-L2467) | 资源设置，默认 false。执行时读取当前仓库有效值。显式命令和默认选项有一项为真就传一次 --signoff，确认期间有效选项变化会停止。切换设置不改草稿。 |
| [提交尾注与签名分别传参](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2152-L2162) | [GitCli](../../../app/lib/git/git_cli.dart)在消息和编辑器路径均交给 Git 准备尾注，沿用身份校验。此动作不附加 -S 或 --no-gpg-sign。[重试校验](../../../crates/editor-git/src/write_guard.rs)绑定原命令、参数及仓库状态。 |

## 双仓复测

1. 每端隔离系统与全局配置，禁用 git.autorefresh，新建 left 和 right 两仓并加入同一工作区。两仓用 main、core.autocrlf=false、commit.gpgsign=false，身份为 `SCM Fixture <fixture@example.invalid>`，作者和提交时间均固定为 `2026-01-02T03:04:05Z`。文件 UTF-8、LF，含末尾换行。tracked.txt 写 seed，.gitignore 写 ignored.txt，提交 base。ignored.txt 写 keep。两仓分别暂存 one 和 other，左仓移除 user.name 与 user.email，右仓保留 right draft。
2. 按数据中 cases 顺序写左仓 tracked.txt，内容为步骤名。除 other、cancel 外均暂存。same 暂存后再追加 working 一行。multi 开始配置张三和 zhang@example.invalid，other 起改为李四和 li@example.invalid。刷新左仓，设置本轮草稿，default 和 off 在输入后切换用户设置，然后执行对应命令。cancel 取消智能提交。editor 在独立页首行插入 `编辑器 😀\n`，保存并接受。
3. 比对 git log -1 的 %B、%an、%ae、%cn、%ce、HEAD 和 HEAD^{tree}，检查 git show HEAD:tracked.txt、git show :tracked.txt 及 git status --porcelain -z。signed 只检查 git cat-file commit HEAD 的头部是否有 gpgsig 或 gpgsig-sha256 字段。全部为 false。

| 步骤 | 两端 HEAD / 树 | 结果 |
| --- | --- | --- |
| identity | `011678b6 / 288698d5` | [缺少身份](alula-git-signoff-identity.png)时提示配置 user.name、user.email。草稿及暂存内容未变。 |
| multi | `ca731a2f / ce723b8e` | 身份配置后可提交。多段正文间的空行保留，正文和张三尾注之间空一行。 |
| same | `f2cbf54e / 9c80d3c5` | [末条已是同一身份](alula-git-signoff-same.png)，只保留一个尾注。工作区的 working 未提交。 |
| other | `feeabb90 / 85da96dc` | 全部提交收入工作区内容。保留张三尾注，下一行追加李四尾注。 |
| middle | `bca1f749 / 0625ae01` | 已有李四尾注，末行是张三的 Reviewed-by。Git 在末尾再加李四尾注，没有全局去重。 |
| cancel | `bca1f749 / 0625ae01` | [取消确认](alula-git-signoff-cancel.png)后保留草稿、索引和未暂存修改。 |
| default、both | `737f8e4e / 6c7605cf` → `e5fc26a2 / 8df065e8` | [开启默认值](alula-git-signoff-default.png)后普通提交附加李四尾注。显式命令和默认值同时生效也只有一条。 |
| off | `cd163acb / f19963d8` | 关闭默认值，草稿未变，普通提交无尾注。 |
| editor | `50fa84d6 / 20cafe1f` | 两端[提交页](alula-git-signoff-editor.png)初始文本一致，含李四尾注及 Git 注释。最终消息为 `编辑器 😀\n\nSigned-off-by: 李四 <li@example.invalid>\n`。 |

## 差异与未验证项

- 固定版 SCM 多行草稿使用 CRLF，Alula 使用 LF。保留原始快照，草稿换行归一后逐字符一致，最终提交对象无需归一。固定版以对话框提示缺身份，Alula 使用仓库错误提示和通知。右仓 HEAD 维持 011678b6、other 保持暂存，切回时仍是 right draft，两个忽略文件未变。
- [工作台与参数测试](../../../app/test/parity_git_05_commit_test.dart)覆盖索引锁解除后的显式重试、末条去重和非末条重复。[按钮测试](../../../app/test/parity_git_02_actions_test.dart)检查切换仓库后旧菜单失效。无新常驻缓存或子进程。[mem-probe](../../../tools/mem-probe) 普通 Release 空窗每秒采样一次，共 30 秒，进程树 Private Bytes 峰值 235.3 MiB，末段 40% 中位数 219.6 MiB。#642 为 220.3 MiB，历史基线 189.9 MiB。启动报告 media_kit 媒体库缺失。
- 未验证 Linux/macOS 原生桌面、物理输入与 IME、逐像素 golden、全部配置继承组合、自定义 trailer 规则、全部外部竞争时序和媒体播放。提交对象签名由 #644 跟踪，NoVerify 组合与跳过钩子确认由 #645 跟踪，阶段审查留给 #710。
