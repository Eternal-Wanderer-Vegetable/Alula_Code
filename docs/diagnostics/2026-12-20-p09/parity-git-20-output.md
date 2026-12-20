# parity-git-20-output · Git 输出与诊断（#613）

2026-12-20，基于 main `9f081c28`。本票覆盖 Git 输出、命令日志设置、进度和仓库关联。GIT-20 的其他故障处理与阶段复核仍保留。

## 入口对照

固定版为 Code - OSS 1.145.0 开发快照 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。沿用 [P00 清单](../../plans/vscode-builtin-manifests.json#L2033)。下表的 P00 记录指向原子贡献项。

| P00 记录 | 固定版入口和预期 | Alula 实测与差异 |
| --- | --- | --- |
| [命令](../2026-10-27-p00/atomic-contributions.json#L1380782)、[命令面板](../2026-10-27-p00/atomic-contributions.json#L1422580) | [git.showOutput](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L803-L806) 调用 logger.show()。命令面板要求 config.git.enabled，无默认键位。 | Git 启用时可用，执行后打开“输出”，Git 面板获得焦点。没有增加默认键位。 |
| [SCM 标题](../2026-10-27-p00/atomic-contributions.json#L1443663)、[仓库菜单](../2026-10-27-p00/atomic-contributions.json#L1447196) | [清单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2002) 中两处为 scmProvider == git 的 3_footer 组。 | SCM 标题按钮和未就绪页提供入口。单独的多仓库菜单布局没有复刻。当前仅提供 Git 通道。 |
| [git.commandsToLog](../2026-10-27-p00/atomic-contributions.json#L1524998) | [字符串数组，默认空](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L4040)。[执行器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L639-L660) 记录命令、时长、取消、stderr，匹配参数时可记录 stdout。 | 仅匹配已知子命令。默认无 stdout，启用时仅显示结构化摘要。额外提供序号、仓库标识、结果和实际退出码。 |
| 运行与恢复 | 对照固定版 Git 命令执行与取消，沿用 [#612 监督器](parity-git-20-runner.md)。 | SCM 显示当前操作，输出页逐项列出进度。读查询可按票据取消，取消没有虚构退出码。失败行与通知都可刷新对应仓库状态，写入不重放。 |

## 夹具和复测

[实测记录](output-observations.json)保存尺寸、哈希和观察值。两张 PNG 按仓库约定只留在本地本目录。

1. Windows 使用独立配置和临时 Git 仓库。固定版打开修改过的 `路径 A😀.txt`，关闭自动抓取，设置 `"git.commandsToLog": ["status"]`。测试扩展激活 vscode.git，调用 getAPI(1) 的首仓库 status()，再执行 git.showOutput。实际收到 1 项工作树更改，配置回读为 ["status"]，面板内有 1 个聚焦元素，本地截图 `code-oss-git-output.png` 中已选 Git，日志两次 status 耗时 52、56 ms。本次 Git.log 未见原始路径行，不能据此判定固定版所有 stdout 分支。
2. Alula 先运行 `bash scripts/build_core.sh`，再进入 app 执行 `flutter test --no-pub test/parity_git_20_output_test.dart`。需要 git、rustc。[测试](../../../app/test/parity_git_20_output_test.dart)编译[代理程序](../../../tools/vscode-parity/fixtures/git-20/output.rs)并创建 a/repo 和 b/repo 两个真实仓库，文件含 BOM、CRLF 和 Emoji。代理以 .git/output-mode 控制慢查询和错误，其余调用真实 Git。只有本地 config 读取合成远端，未发网络请求。
3. 先让 A 成功，再挂起 A 的状态查询，在 B 成功查询后触发提交失败，最后取消 A 的请求。实测按完成顺序记录 R1、R2、R2、R1，结果分别为成功 0、成功 0、认证失败 128、已取消无退出码。A 的晚到回调没有追加第二条，B 的错误能反查 B。解除关联后旧标识失效。写入中途切换显示结果不明。
4. 合成的 URL 含用户信息和查询参数，提交参数带换行，stderr 回显参数和认证头，stdout 模拟钩子。逐项检查错误、行文本、JSON 与工作台通知，禁止合成标记、认证头、域名及临时根目录泄漏。保留子命令、仓库、耗时、失败分类与退出码。工作台从“暂存”触发失败，验证焦点、导出文件与当前行逐字段一致，关闭遮挡按钮的通知后点击失败行重试。重试后仍为未暂存，add 只有一次。随后取消刷新、清除历史。原有 index.lock 通知及去重测试也通过。
5. Windows Release 使用独立测试入口挂载同一 WorkbenchPage，按次序执行 workbench.view.scm、git.showOutput 和 git.refresh，从 Flutter 渲染层抓取本地截图 `alula-git-output.png`。图中 6 项记录，status 显示 M 和路径占位符。命令前后 HEAD `225ed56e2e1273d5434ba4c8ff1e286c8c07d188`、索引树 `9b1fd28b0bcf2684721dda0b802f384833231c28`、跟踪文件 Git 对象哈希 `da52525d291154484ef60b7c5a1163abb6c25a59` 一致。入口只负责调用命令和取图，产品构建与内存采样使用正常入口。

## 数据边界和资源

- ABI 120。Rust [诊断投影](../../../crates/editor-git/src/diagnostic.rs)仅把 stderr 映射为类别。二进制 stdout 仍经 base64 交给实际业务解析。状态预览最多 12 项 XY，不保留路径。rev-parse 仅允许布尔、HEAD 或缩写对象 ID。其他非空内容只显示字节数。Git 搜索回退仅记录进程结果，不导出匹配行。通知可显示通过筛选的普通文件名，仓库以短名和窗口内唯一序号区分。
- [窗口日志](../../../app/lib/git/git_output.dart)不保留原始参数、命令正文和完整进程输出。最多 256 条历史和 256 个根目录映射，先进先出。第 257 条淘汰最早记录。进度最多跟踪 16 项，超限不再登记额外操作。窗口销毁时清空，切根清除重试关联。导出仅使用相同的历史投影，独占创建新 JSON 文件。
- Windows x64 空窗正常入口 Release，mem-probe watch 30 秒，每秒 1 次，统计进程树 Private Bytes。启动峰值 236.2 MiB，尾部 40% 中位数 220.6 MiB，比 #612 的 216.8 MiB 高 3.8 MiB，比[历史基线](../../baselines/2026-10-26/alula-w2-empty.md) 189.9 MiB 高 30.7 MiB。单次采样不能确定变化来源，后续 200 MiB 目标仍有缺口。产品核心库 SHA-256 `F28293E02CA3456419A68258341D531AE363701D4C32669ABF2B8561AB070F4D`。

## 本地门禁

cargo fmt --check、cargo test --workspace（290 通过、31 忽略，嵌套子进程的重复记录只计一次）、cargo clippy --workspace --all-targets -- -D warnings、构建核心和 flutter analyze --no-pub 均通过。专用测试 3 项通过，原有 Git、搜索、通知和布局定向回归 92 项通过。

首轮全量测试中，workbench_typography_test 检出输出组件硬编码 monospace。改用 WorkbenchFonts.monospaceText 后，字体专项 15 项通过。重新构建 Windows 产品与取图入口，以上截图、哈希及采样取自修正后版本。

修正后 `bash init.sh` 全量通过。Flutter 逐文件清点 529 个文件，七组分别通过 58、64、630、847、593、552、638 项，合计 3,382 通过、13 跳过。使用同一 SDK 分组执行，Git 组串行，语言服务组并发 3，其他组并发 6。

## PR #713 的 Ubuntu 检查

[首轮](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/50579795812/job/156070176232)与[同提交复跑](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/50579795812/job/156072653734)都在 ecb47529 的 unicode_path_symlink_and_slow_child 返回 Unusable。第一次在慢脚本期待 Timeout 时失败，第二次在首次执行期待 Legacy 时失败。两次均远早于 500 ms 截止时间。原日志没有底层 errno，无法确认唯一原因。

Unix 测试进程内其他探测可以在脚本写入时 fork，短暂继承可写文件描述符。给三个能启动探测进程的单元测试共用一把仅 Unix 测试编译的锁，覆盖初次创建和后续改写，保留原脚本、超时和全部断言。产品路径和不同窗口之间的并发不变。Windows 不编译该测试，验证以修复后 Ubuntu 作业为准。

## 未验证项

Linux/macOS 桌面实机、原生键鼠与 IME、同字体 DPI 和尺寸下的逐像素差异、其他通道、多视图编辑恢复、真实远端凭据与断网、磁盘满和强杀恢复仍未验证。两张图的主题、尺寸和布局不同，仅用于核查入口和内容。托管 CI 按 PR 当前提交单独核对。P06 前置与 #710 审查保持原状态。
