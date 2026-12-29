# P09 Git 与 SCM 阶段复核

2026-12-29 · [#610 交付总览](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/610) · [#710 复核](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/710) · 基线 [ff164c89](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/commit/ff164c89b72e20236989bd3913948a2fac3af466)

**交付记录齐全，阶段留在 in-progress。** #610 下有 100 项，除本次复核外的 99 项都已完成。P04 已完成，P06 仍在进行。按 [docs/03 N.2](../../03-里程碑计划与验收标准.md)，尚无一行同时具备全量入口、三平台原生对照和异常恢复证据。[#818](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/818) 继续跟踪下表的差异、依赖和未验证项。

| 要回答的问题 | 本次核验 |
| --- | --- |
| 每项是否独立合入 | [99/99 张票，99 个不同 PR](p09-delivery.md)，各自最终提交的检查均为 19/19，合计 1,881/1,881。100 份记录中 #647 有两份 |
| 用户动作是否符合所选预期 | 20 行各取两个观察点，37/40 符合、1/40 有差异、2/40 未验证。下文列出抽样口径。完整的可达动作总数未知 |
| 当前基线能否重跑 | [Windows 147 个 Git 测试文件](p09-rerun.md)，725 项通过，1 项按平台跳过。独立执行 52 个固定版脚本。当前提交的 [Ubuntu 分片 8](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52491444477/job/162397598082) 实际通过了 Windows 跳过的文件链接与断链用例 |
| 能否转为 done | N.2 证据齐全 0/20 行。保留 [P06 多根与文件操作缺口](../2026-12-07-p06/p06-stage-exit.md)，P10 内置终端与 P13 账户阶段均未启动 |

## 当前基线复测

Windows x64、Git 2.56.0.windows.3、Node 24.22.1、Rust 1.97.1、Flutter 3.50.3。使用独立工作树、真实临时目录及隔离用户配置，按各测试创建临时仓库与本地裸远端。各行用独立初态，未将不同仓库的 SHA 串作一次会话。按[每票步骤](p09-delivery.md)选取对应测试，表中是本轮重新执行的断言。桌面截图及固定版读数沿用原票注明的日期。

| 复测路径 | 操作和核对结果 |
| --- | --- |
| [探测](../../../app/test/parity_git_01_probe_test.dart)、[多仓](../../../app/test/parity_git_01_repos_test.dart)和[关闭](../../../app/test/parity_git_20_runner_test.dart) | 禁用或缺少 Git 时编辑、保存和重试，恢复设置后重查。同名仓切换保留各自输入。慢状态期间可保存，切根后旧回调失效，后代进程退出 |
| [行暂存](../../../app/test/parity_git_03_lines_test.dart)、[块](../../../app/test/parity_git_03_hunk_test.dart)、[提交](../../../app/test/parity_git_05_commit_test.dart)和[移动](../../../app/test/parity_git_17_move_test.dart) | 选区、块与未保存内容分开检查，取真实索引拒绝陈旧输入。核对提交树、剩余修改与编辑器。中文、空格、Emoji、组合字符及 BOM/CRLF 样本分别检查选择、移动、撤销和保存后的原字节 |
| [分支](../../../app/test/parity_git_09_checkout_test.dart)、[同步](../../../app/test/parity_git_13_sync_test.dart)、[图](../../../app/test/parity_git_07_graph_test.dart)和[历史](../../../app/test/parity_git_08_timeline_test.dart) | 检出和取消保留脏缓冲边界，对分叉的本地与裸仓分支做拉取、重放与推送，核对上下游引用。图刷新与文件历史分别复核分页、选择及版本内容 |
| [储藏](../../../app/test/parity_git_11_apply_test.dart)、[工作树](../../../app/test/parity_git_12_worktree_test.dart)、[子模块](../../../app/test/parity_git_18_submodule_ui_test.dart) | 同行冲突保留储藏与索引冲突阶段。创建工作树核对目标分支。父仓打开子仓后各自写入、刷新，关闭根后子仓退出 |
| [合并](../../../app/test/parity_git_10_merge_ui_test.dart)、[完成冲突](../../../app/test/parity_git_15_complete_test.dart)和[锁](../../../app/test/parity_git_20_lock_test.dart) | 中止失败保留各阶段并允许重试，区分结果已保存与已暂存。索引锁和引用锁失败后重读状态，重试前核对外部写入、操作和字节。保留草稿，不清理未知锁 |
| [进程与传输](../../../crates/editor-git/tests/remote/interrupt.rs)、[远端核对](../../../app/test/parity_git_20_interrupt_test.dart)和[重开工作台](../../../app/test/parity_git_20_interrupt_ui_test.dart) | 超时终止受监督的 Git 树，分别在接收前后核对裸仓。回执丢失时本地跟踪不能证明成功。确认实际目标只读一次，失败仍报未知，恢复后能再查、继续编辑保存，未自动重推 |

[固定版中断夹具](../../../tools/vscode-parity/fixtures/git-20/interrupt.cjs)重跑的五种结果如下。断开本地 upload-pack 返回 128，取消获取返回 SIGTERM，两者无锁且远端不变。推送前后分别强杀，均为 SIGKILL，前者远端未动，后者已更新，固定版两次均报成功。强杀 add 留下一把索引锁。Alula 对未知写入保留核对入口，见[两端差异和原始步骤](../2026-12-28-p09/parity-git-20-interrupt.md)。这些是局部进程与传输故障，未切断主机网络。

## 环境和剩余验证

- Windows 本轮运行真实 Git、Rust、Flutter 组件与回环服务。历史 Release 窗口、外部 ConPTY 和局部资源读数见逐票记录。测试观察请求上限、超时、关根回收和编辑保存，没有为本次文档改动新增常驻结构。未做整机强杀重开、真实满盘或压力下的全矩阵。
- [基线 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52491444477) 包括 Windows 与 Ubuntu Rust、Ubuntu Flutter。Linux 原生桌面和 macOS 实机的视觉、焦点、IME 与键鼠均保留未验证。托管构建不能填充同条件桌面结果。P14/P15 的数值目标继续按 N.2 排期。
- 本轮只读请求 GitHub 的仓库元数据与 main 提交，HTTPS `git ls-remote --symref <clone_url> HEAD refs/heads/main` 两项均为 `ff164c89b72e20236989bd3913948a2fac3af466`。这只确认外部服务读取。P10 的内置 PTY、P13 / NET-07 的首次授权、撤权、私仓、真实创建与中断后恢复待验。#709 的发布复测用模拟 HTTP 和本地裸仓。

## 复跑和门禁

在已准备 CI 对应的 TypeScript 运行时、测试 SDK 和 HTML 服务依赖的工作树中执行。Git Bash 下将 `FLUTTER_BIN` 指到调用 Flutter 3.50.3 并追加 `--concurrency=6 --file-reporter json:<报告路径>` 的启动脚本，设置 `RUST_TEST_THREADS=1`。以下 `$ref` 是上文所用固定 Code-OSS 提交的检出目录。

```powershell
cargo fmt --check
bash scripts/build_core.sh
cargo test -p editor-git --test remote push::interrupt
Push-Location app
flutter analyze --no-pub
Pop-Location
bash init.sh
node scripts/validate_harness.mjs
Get-ChildItem tools/vscode-parity/fixtures -Recurse -Filter *.cjs |
  Where-Object DirectoryName -Match 'git-\d\d$' |
  ForEach-Object { node $_.FullName $ref; if ($LASTEXITCODE) { throw $_.Name } }
```

Harness 100/100。GitNexus 在 ff164c89 上对全部改动识别 7 个文件、4 个章节、0 条执行流程，风险低，无 partial/truncated 提示。建图存在文件大小及流程采样限制，另以逐项链接检查和测试核对。格式、核心和助手构建、Clippy（所有目标拒绝警告）、Flutter 分析、完整 `bash init.sh` 通过。Rust 工作区 430 通过、31 忽略，排除嵌套子进程输出的 1 条重复结果。中断专项 2/2。Flutter 全部 677 个文件 4,135 通过、14 跳过。固定版脚本 52/52 退出成功，覆盖 GIT-08 至 20 中的部分入口，包括使用宿主替身的测试。脚本通过不等同于桌面运行。

首轮 `--fast` 在 LNG-14 第 192 行只看到一个缓存文件，期望两个。原断言单跑三次及最终全量均通过。中间一次与基线重叠的复制因 DLL 被占用失败，未计入结果。保留并发、文件和平台边界，不放宽测试。

## 固定版入口与行为抽查

以下是对 2026-12-20 至 28 日 Windows 交付记录的回读。固定参考为 [Code-OSS 1.145.0 开发快照](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e)。各链接保留原始版本、夹具与命令，证据来自桌面、组件、真实 Git 或固定版方法夹具，不能互换。表中行号指向该提交的 [git/package.json](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json)，其他来源另加前缀。

**40 个观察点中，37 个有符合所列预期的结果，1 个有明确差异，2 个缺少端到端验证。** 从 [GIT 矩阵](../../11-VSCode功能对照矩阵.md)每行选两个用户可以触发的动作或状态变化，逐格计一次。普通格给出触发条件和预期结果，历史记录支持该结果。差异和未验证单独标明。对失败恢复按是否保留工作和正确反馈计，不要求复制上游误报。末列列出同一行尚未解决的其他差异或限制，不计入抽样。样本按场景选取，不能外推整体覆盖率。按 N.2 同时要求原子映射、三平台等条件视觉和完整故障恢复时，20 行中没有一行证据齐全。

| 行与 case 前缀 | 观察点 A | 观察点 B | 其余差异或限制 |
| --- | --- | --- | --- |
| GIT-01 / parity-git-01 | [`git.enabled` 3286](../2026-12-20-p09/parity-git-01-probe.md) 关闭后包装器调用为零，SCM 刷新不可用 | [`git.repositoryScanMaxDepth` 4034](../2026-12-20-p09/parity-git-01-discover.md) 双根加别名，深度 1 得三仓，深度 2 并忽略 modules 后增加 src/nested | 仅跟随活动文件发现，缺其他可见编辑器的联动 |
| GIT-02 / parity-git-02 | [`git.untrackedChanges` 3914](../2026-12-20-p09/parity-git-02-groups.md) separate 将未跟踪拆出，合并、暂存、工作区、未跟踪依次 1、3、2、1 行 | [`scm.defaultViewMode` SCM-268](../2026-12-21-p09/parity-git-02-tree.md) 默认列表按路径将 file2 排在 file10 前，树视图禁用列表排序 | 折叠入口位置不同，七种冲突中仅 UU 使用真实冲突仓 |
| GIT-03 / parity-git-03 | [`git.stageSelectedRanges` 216](../2026-12-21-p09/parity-git-03-lines.md) 只圈第 3 行的 Emoji，整行进索引，组合字符完整 | [`git.unstageSelectedRanges` 275](../2026-12-22-p09/parity-git-03-unlines.md) 从比较右侧取消暂存，第 3 行恢复旧乙，其余四行仍暂存 | 索引右侧使用独立对话框，菜单位置未全部复刻 |
| GIT-04 / parity-git-04 | [`git.clean` 295](../2026-12-22-p09/parity-git-04-discard.md) 单项取消不写，确认后从索引还原，MM 只剩暂存改动 | [`git.undoCommit` 478](../2026-12-23-p09/parity-git-04-undo.md) 撤销合并回到第一父提交，side.txt 仍暂存，说明回填 | 未更新 ORIG_HEAD，首提交撤销分两步 |
| GIT-05 / parity-git-05 | [`git.commit` 337](../2026-12-22-p09/parity-git-05-commit.md) 有暂存且编辑器脏，选择仅提交，未保存行仍在缓冲区且未进提交 | [`git.enableCommitSigning` 3566](../2026-12-22-p09/parity-git-05-signing.md) 仅打开设置，SSH 验签成功，不加签署尾注 | [纯空白说明](../2026-12-23-p09/parity-git-05-empty.md)被拒，固定版可生成空说明。OpenPGP 与硬件密钥未验 |
| GIT-06 / parity-git-06 | [`git.openChange` 153](../2026-12-21-p09/parity-git-06-dirty.md) 右侧输入、撤销、重做，两组同步，左侧索引不变 | [`git.revertChange` 254](../2026-12-22-p09/parity-git-06-gutter.md) **差异** 还原第 12、13 行，正文与撤销结果相同，固定版光标在第 13 行 UTF-16 列 3，Alula 在列 0 | 单块还原多一次确认 |
| GIT-07 / parity-git-07 | [`workbench.scm.action.graph.refresh` SCM-233](../2026-12-23-p09/parity-git-07-filter.md) 选 base-1 剩 2 条，删除该引用再刷新恢复自动的 13 条 | [`git.viewStagedChanges` 977](../2026-12-23-p09/parity-git-07-multidiff.md) MM 路径只读展示 HEAD 到索引，另保留删除和改名 | 自动基准分支推断有差异，含 NUL 文件显示二进制提示 |
| GIT-08 / parity-git-08 | [`git.blame.statusBarItem.enabled` 4102](../2026-12-26-p09/parity-git-08-hover.md) 光标移到暂存行和普通未提交行，状态栏分别标识，不残留作者 | [`git.timeline.showUncommitted` 3986](../2026-12-26-p09/parity-git-08-timeline.md) 开启后首页出现工作区与暂存项，翻页不重复 | [行尾日期](../2026-12-23-p09/parity-git-08-inline.md)格式不同，Timeline 参考侧只验提供程序 |
| GIT-09 / parity-git-09 | [`git.checkout` 484](../2026-12-26-p09/parity-git-09-checkout.md) 初选远端 topic/part 创建跟踪分支，本地改名后再选复用已跟踪分支 | [`git.createTag` 562](../2026-12-26-p09/parity-git-09-tags.md) 无说明创建轻量标签，有说明从历史提交创建附注标签，剥离后指向所选提交 | 标签名称与说明合并输入，取消语义不同 |
| GIT-10 / parity-git-10 | [`git.mergeAbort` 550](../2026-12-27-p09/parity-git-10-merge.md) 遇索引锁保留现场，移除夹具锁后重试恢复原 main、索引和文件 | [`git.rebase` 556](../2026-12-27-p09/parity-git-10-rebase.md) 两次冲突分别解决并继续，消息次序保留，工作树干净 | 默认合并后端有证据，apply 后端全程未验。继续走提交，未另列 CLI 命令 |
| GIT-11 / parity-git-11 | [`git.stashPop` 809](../2026-12-26-p09/parity-git-11-apply.md) 同行冲突保留储藏与 UU，三个索引阶段分别匹配基线、当前和储藏 | [`git.stashDrop` 847](../2026-12-26-p09/parity-git-11-drop.md) 双仓先取消清空，再删除 A 的第二项，B 内容不变 | 按完整对象复核，重复对象及检查后并发改写仍有边界 |
| GIT-12 / parity-git-12 | [`git.openWorktreeInNewWindow` 135](../2026-12-26-p09/parity-git-12-openwork.md) 另开中文路径工作树，主窗保留脏文档，各窗仅响应本根改动 | [`git.deleteWorktree` 587](../2026-12-26-p09/parity-git-12-removework.md) 取消不发送写入，确认移除干净工作树后刷新登记 | 主树及锁定项预禁用，[迁移](../2026-12-26-p09/parity-git-12-migrate.md)未接创建后任务 |
| GIT-13 / parity-git-13 | [`git.syncRebase` 747](../2026-12-28-p09/parity-git-13-sync.md) 本地裸仓分叉后重放并推送，两端均为 2e3d7465 | [`git.autofetch` 3334](../2026-12-27-p09/parity-git-13-autofetch.md) 普通窗口默认关，开启后失焦等待，回焦更新 origin，mirror 未随默认获取推进 | 自动模式未读取系统网络计费状态，公网上游策略未验 |
| GIT-14 / parity-git-14 | [`git.fetch` 611](../2026-12-27-p09/parity-git-14-ssh.md) 回环 SSH 更换主机密钥，拒绝读取且不改已知主机，恢复后重连成功 | [`git.terminalGitEditor` 3947](../2026-12-27-p09/parity-git-14-terminal.md) **未验证** 打开后期待从内置终端启动、编辑、接受并回收。已有重定向管道与真实 Git，缺 P10 内置 PTY | [HTTPS](../2026-12-27-p09/parity-git-14-https.md)使用回环 TLS，系统凭据库与托管登录待验 |
| GIT-15 / parity-git-15 | [`merge-conflict.accept.both` Merge-85](../2026-12-26-p09/parity-git-15-accept.md) 保留当前再接传入，不夹入祖先或额外换行 | [`git.acceptMerge` 937](../2026-12-27-p09/parity-git-15-complete.md) 带锁完成，报告已保存但未确认暂存，磁盘已写，两个文件仍为 UU | 编辑器接受命令和 Git 完成按钮的暂存责任分开，复杂过滤器未验 |
| GIT-16 / parity-git-16 | [`git.cloneRecursive` 91](../2026-12-28-p09/parity-git-16-cloneprogress.md) 子模块阶段取消，三个夹具进程退出，用户同名目录内容保留 | [`git.openAfterClone` 3663](../2026-12-28-p09/parity-git-16-afterclone.md) 多根选择添加，再次加入仍只在末尾出现一次，活动仓切到新根 | 递归分两阶段，子模块不跨协议，添加不回写原工作区文件 |
| GIT-17 / parity-git-17 | [`git.ignore` 765](../2026-12-27-p09/parity-git-17-ignore.md) 追加规则后搜索结果从两个文件缩为一个，资源树仅显示对照文件 | [`git.rename` 323](../2026-12-27-p09/parity-git-17-move.md) 带草稿移动，索引 R、工作树 M，保存仅改新路径，保留 BOM 与 13 个 CRLF | 主动保留编辑器，跨仓 Git 移动被拒 |
| GIT-18 / parity-git-18 | [`git.openChange` 153](../2026-12-27-p09/parity-git-18-gitlink.md) 父仓打开子模块比较，外部切换显示 B→C，更新回 B 后无差异 | [`git.statusLimit` 4017](../2026-12-27-p09/parity-git-18-limit.md) 双仓主根 3,200 条，设 256 后可加载全部并到达末项 | 工作台仅允许干净、已初始化子仓的本地目标，完整读取仍受 4 MiB 限制 |
| GIT-19 / parity-git-19 | [`github.gitProtocol` GitHub-204](../2026-12-28-p09/parity-git-19-picker.md) 公开仓库返回 HTTPS 和 SSH 地址，分步运行 HTTPS 克隆得到与 origin/HEAD 一致的提交 | [`github.publish` GitHub-43](../2026-12-28-p09/parity-git-19-ghpublish.md) **未验证** 期待实际创建、推送和读回分支。模拟 HTTP 与本地裸仓通过，未向 GitHub 写入测试仓 | [已有会话](../2026-12-28-p09/parity-git-19-github.md)仅只读，首次授权、撤销、私仓与 P13 NET-07 待验 |
| GIT-20 / parity-git-20 | [`git.unstage` 261](../2026-12-20-p09/parity-git-20-lock.md) 持索引锁取消暂存，释放后显式重试恢复原索引条目 | [`git.push` 662](../2026-12-28-p09/parity-git-20-interrupt.md) 发送成功后丢回执并阻断首读，保留草稿并报未知，恢复后只读核对一次，无重复推送 | 固定版夹具强杀后会误报成功。故障注入与真实公网中断分开 |

SCM-268 和 SCM-233 分别见工作台 [scm.contribution.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scm.contribution.ts#L268) 和 [scmHistoryViewPane.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmHistoryViewPane.ts#L233)。Merge 和 GitHub 分别见 [merge-conflict/package.json](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/merge-conflict/package.json#L85) 和 [github/package.json](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/github/package.json)。

## 原子贡献与范围核对

在 [P00 原子索引](../2026-10-27-p00/atomic-contributions.md) 的 `items` 中按 `source.path` 精确选择 `extensions/{git,git-base,merge-conflict,github,github-authentication}/package.json`，按 `kind` 计记录。用[内置清单](../../plans/vscode-builtin-manifests.json)核对各扩展的 `commands` 和 `configurationKeys` 数量。命令在 P00 快照均为 `not-observed`，设置均为 `observed`。前者只说明该次探针没有捕获命令，后者只说明配置可查询。激活 Git 并使用对应夹具后，才有表中的行为证据。

| 来源 | command | configuration | menu | keybinding |
| --- | ---: | ---: | ---: | ---: |
| git | 183 | 105 | 437 | 3 |
| git-base | 1 | 0 | 1 | 0 |
| merge-conflict | 10 | 4 | 4 | 0 |
| github | 9 | 4 | 17 | 0 |
| github-authentication | 0 | 4 | 0 | 0 |
| 合计 | 203 | 117 | 459 | 3 |

- 另按路径前缀 `src/vs/workbench/contrib/scm/` 取到 139 条记录。38 条 command 中 22 条没有静态 ID。运行时独有项、动态注册和 UI 状态需继续逐项关联，不能将清单和工作台记录相加充当行为分母。
- 三个扩展键位均找到对应观察。文件文本聚焦时 Ctrl+K 后按 Ctrl+Alt+S [暂存](../2026-12-21-p09/parity-git-03-lines.md)，Ctrl+R [还原](../2026-12-22-p09/parity-git-04-revert.md)。Git 差异右侧聚焦时 Ctrl+K 后按 Ctrl+N [取消暂存](../2026-12-22-p09/parity-git-03-unlines.md)。macOS 声明将 Ctrl 换为 Cmd，设备输入仍待验证。
- 菜单要按条件逐条检查。例子包括 `git.stageFile`、`git.unstageFile` 在命令面板隐藏，却分别在 Multi Diff 的工作树或未跟踪行、索引行出现。整文件暂存与多文件比较各自有证据，尚不能确认上述每个标题栏入口。另需在 `isMergeEditor` 下核对 `git.runGitMerge` 与 `git.runGitMergeDiff3`，解析 diff3 文本无法证明两条命令可用。
- 按 docs/11 EX-01、07、08，排除外接 AI、用户扩展 PR/Issues 与 Remote Repositories 业务、第三方通用扩展 API。仅有底层 Git 子命令而无默认可达入口的动作不计，例如任意远端改名。内置入口仍逐项核对。按 EX-11 至 13 保留默认关闭开关、外部服务和系统工具条件。未取得每项真实可达性的证据，整体行为分母及通过率仍未知。
