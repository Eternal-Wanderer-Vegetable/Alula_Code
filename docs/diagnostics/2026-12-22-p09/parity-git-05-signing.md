# parity-git-05-signing · 按 Git 配置对提交签名并处理取消（#644）

2026-12-22，基于 main `a7cfc07e`。Windows x64、Git 2.56.0.windows.3、Git for Windows OpenSSH 10.6p1。固定版使用 Code - OSS 1.145.0 Development、临时扩展与 CDP。Alula 使用 Flutter 3.50.3 Windows Release、ABI 124，临时入口驱动 WorkbenchPage 命令、编辑器与配置。两端各生成 5 个验签通过和 2 个未签名的提交。[对照数据](signing-observations.json)含 20 对同名快照、错误提示、额外的 Alula 超时与切仓记录、Git 输出摘要、子进程和内存读数。

## 设置和入口

| 固定版 | Alula |
| --- | --- |
| [git.enableCommitSigning](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L3566-L3571)，资源设置，默认 false | [工作台](../../../app/lib/workbench/workbench_page.dart)读取当前仓库有效值，提交前确认期间复核设置。普通、仅暂存、全部和附加尾注命令共用这一判断。 |
| [选择是否请求签名](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L2463-L2467)及[参数拼装](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2152-L2162) | [GitCli](../../../app/lib/git/git_cli.dart)在 SCM 草稿和独立编辑器路径仅在开启时添加 -S。关闭时省略该选项，仓库的 commit.gpgsign 仍有效。--signoff 单独控制文本尾注。签名程序、格式、密钥和交互由 Git 与系统工具处理，参见 [git-config](https://git-scm.com/docs/git-config) 和 [git-commit](https://git-scm.com/docs/git-commit)。 |
| 签名工具返回失败，固定版弹窗显示原始 Git 错误 | [诊断](../../../crates/editor-git/src/diagnostic.rs)识别常见签名失败，传递错误类别。[输出](../../../app/lib/git/git_output.dart)提示检查工具及密钥，保留 SCM 草稿。取消发生在签名工具的提示中。工作台不收集口令，不自动改为无签名提交。 |

## 双仓复测

1. 两端分别隔离用户、系统与全局 Git 配置，不使用已有代理密钥。left、right 各建 main，身份为 `SCM Fixture <fixture@example.invalid>`，作者和提交时间均为 `2026-01-02T03:04:05Z`。core.autocrlf、commit.gpgsign 和 git.autorefresh 关闭。UTF-8、LF，有末尾换行。tracked.txt 写 seed，.gitignore 写 ignored.txt，提交 base。ignored.txt 写 keep，左、右仓分别暂存 one 和 other，右仓输入 right draft。
2. 在各自的临时左仓 .git 目录用 ssh-keygen 生成 Ed25519 测试密钥，另生成一把有口令的测试密钥。配置 gpg.format=ssh、user.signingkey 指向第一把私钥，gpg.ssh.allowedSignersFile 指向含 fixture@example.invalid 和公钥的一行文本。用例结束删除临时私钥。复测应用新密钥，提交哈希会改变。
3. 按数据中 cases 的步骤名、git.enableCommitSigning、commit.gpgsign 三列切换设置。左仓 tracked.txt 写步骤名并暂存，刷新后输入 `步骤名 😀\n\n正文`。调用 git.commit，trailer 使用 git.commitSigned，editor 清空输入，在独立页开头插入消息及换行，保存后接受。
4. 在每次操作前后核对 HEAD、HEAD^{tree}、git log -1 --format=%B、作者与提交者、暂存内容和 git status --porcelain -z。signed 检查提交头，verify 记录 `git -c gpg.ssh.program=ssh-keygen verify-commit HEAD` 退出码，0 为通过。失败步骤的验签针对原 HEAD。保留两端原始草稿，固定版 CRLF 与 Alula LF 归一后相同。

| 步骤 | 固定版 / Alula 的 HEAD | 两端的结果 |
| --- | --- | --- |
| off，设置与仓库均关闭 | `44fd1cdb / 44fd1cdb` | 未签名，verify 为 1。 |
| setting，仅设置开启 | `a8a6508d / 9ab79348` | 签名有效，无尾注。 |
| repo，仅仓库开启 | `a2e00a3a / 1da122bd` | 签名有效，工作台未覆盖仓库要求。 |
| trailer，两者均开启且添加尾注 | `608780b7 / df8ca887` | 验签通过，消息末尾有一条 Signed-off-by。 |
| editor，仅设置开启 | `20a8fb2d / a88eb705` | [独立编辑器](alula-git-signing-editor.png)接受后验签通过，注释未进入正文。 |
| missing、noKey、prompt，仅设置开启 | 维持 editor 的提交 | [程序不存在](alula-git-signing-missing.png)、[密钥文件不存在](alula-git-signing-noKey.png)、[口令提示取消](alula-git-signing-prompt.png)均未生成新提交，保留草稿和暂存内容。 |
| retry，恢复签名配置，重新提交新草稿 | `75eff557 / a8d9c5b9` | [恢复后验签通过](alula-git-signing-retry.png)。 |
| plain，再次关闭两者 | `baf64567 / 10d7a8fc` | 未签名，verify 为 1。 |

两端逐步比较目录树、消息、身份、工作区和暂存状态均一致。使用独立密钥后签名和后续父提交不同，不能按提交哈希一致判断。右仓保持 011678b6、other 暂存内容和 right draft。两仓忽略文件均保持 keep。

## 失败、取消与进程回收

- missing 将 gpg.ssh.program 指向不存在的程序，noKey 恢复程序并将 user.signingkey 指向不存在的文件。prompt 用有口令的密钥，包装脚本清除 SSH_AUTH_SOCK，强制 SSH_ASKPASS，调用真实 ssh-keygen。测试提示程序写入标记后退出 1，模拟取消。两端均观察到标记。OpenSSH 报口令错误，无法据此区分取消和输错。固定版提示中含路径，证据已替换路径。Alula 三次均记录退出码 128，通知和输出只显示签名失败或取消。
- timeout 仅在 Alula 测。替换测试签名程序，让它向 stderr 输出标记并等待 300 秒。[等待中](alula-git-signing-wait.png)从工作台 PID 28340 采集到 git、conhost、git、sh、sleep，PID 依次为 27824、18116、24444、5224、1980。Git 操作计时 120008 ms，命令返回共 120276 ms。[超时](alula-git-signing-timeout.png)后采样 PID 全部退出，未残留 index.lock，HEAD 仍为 10d7a8fc，草稿和暂存内容与操作前相同。沿用[写入保护](../2026-12-20-p09/parity-git-20-runner.md)，硬超时提示核对结果并刷新，不假定写入一定失败。
- 首轮发现状态栏保留上次成功提示。修复后重新采集以上全套数据，失败显示“提交未完成”，超时显示“请核对提交结果”。每轮搜索导出日志，未发现仓库绝对路径、测试密钥名、缺失工具名、正文或原始错误标记。[真实签名测试](../../../app/test/parity_git_05_signing_test.dart)覆盖真实 Git 对象、验签、工具和密钥缺失、日志与锁检查。[参数测试](../../../app/test/parity_git_05_commit_test.dart)区分 -S 与 --signoff。
- 复用有界命令槽与进程监督器，未增加常驻轮询。[mem-probe](../../../tools/mem-probe) 对普通 Release 空窗每秒采样一次，共 30 秒。进程树 Private Bytes 峰值 236.9 MiB，末段 40% 中位数 221.0 MiB。#643 为 219.6 MiB，历史基线 189.9 MiB。启动报告 media_kit 媒体库缺失。

## 未验证项

未验证 OpenPGP、X.509、硬件令牌、真实图形口令框的物理操作及独立常驻代理、固定版长时阻塞、Linux/macOS 原生桌面、逐像素 golden、IME、全部外部竞争时序和媒体播放。阶段审查留给 #710。
