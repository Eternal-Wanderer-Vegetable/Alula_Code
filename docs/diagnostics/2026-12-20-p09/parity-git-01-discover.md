# parity-git-01-discover · 多根仓库发现（#614）

2026-12-20，起点 main `0e84f89a`。本票覆盖候选发现、去重、活动文件归属与取消。父目录和不安全仓库授权留给 #615，选择、关闭及重新打开留给 #616，外部 Git 变化监听留给 #617。

## 固定版入口与映射

Code - OSS 1.145.0 开发快照 [4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)，[清单](../../plans/vscode-builtin-manifests.json#L2470)。沿用 Git 工具探测、SCM 入口和 [git.refresh](parity-git-20-runner.md)。本票没有新增命令、菜单或默认快捷键。下表链接到 P00 贡献索引。

| 设置 | 固定版语义 | Alula 对照用例 |
| --- | --- | --- |
| [git.autoRepositoryDetection](../2026-10-27-p00/atomic-contributions.json#L1504254) | 默认 true。工作区根始终单独处理，false 关闭附加发现，subFolders 扫目录，openEditors 处理已打开文件。 | false、subFolders、openEditors、true 四种模式。窗口信任影响活动文件发现，未受信任时使用用户级扫描选项。 |
| [git.scanRepositories](../2026-10-27-p00/atomic-contributions.json#L1517170) | 默认空。相对工作区根的补充位置，绝对路径和 .git 不支持。 | 深度为 0 时仍能指定 modules/extra。重复项只保留一次，不接受越过根的 .. 或链接目标。 |
| [git.repositoryScanMaxDepth](../2026-10-27-p00/atomic-contributions.json#L1524762) | 按工作区文件夹取值，默认 1，-1 不设层级上限。 | 0、1、2、-1。即使不限制深度也保留资源上限。 |
| [git.repositoryScanIgnoredFolders](../2026-10-27-p00/atomic-contributions.json#L1524521) | 普通扫描跳过目录名，默认 node_modules。 | 加入 modules 或 a 后不再从这些目录递归发现子仓库。 |
| [git.ignoredRepositories](../2026-10-27-p00/atomic-contributions.json#L1516931) | 忽略绝对仓库根或相对某工作区根的仓库。 | 验证绝对路径、别名和相对 one，已忽略的候选不进入结果。 |

参考实现涉及[目录遍历与指定路径](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/model.ts#L360-L441)、[根变更和可见编辑器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/model.ts#L470-L564)与[忽略仓库](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/model.ts#L742-L756)。

## 复测与实测

[Windows 观测数据](discover-observations.json)记录固定版的仓库列表、文件归属、Alula 原生窗口可见根、样本与构建哈希和内存序列。PNG 按仓库约定仅在本地同目录保存。

1. 创建独立工作区。对 `parent 👨‍💻`、`right` 以及 `parent 👨‍💻/opened` 下的 `one`、`src/nested`、`modules/extra`、`node_modules/hidden` 各执行 `git init -b main`，各写入相同的 UTF-8 BOM、组合字符、ZWJ Emoji 与 CRLF 文件 sample.txt。打开的两个目录为 opened 和 right，另加指向 right 的 junction alias。使用独立用户配置，固定版关闭自动抓取并设置 git.openRepositoryInParentFolders 为 always，以便比较子目录打开行为。
2. 固定版测试扩展激活 vscode.git，等待 getAPI(1) 初始化。记录 repositories，并对嵌套文件、右根文件、别名文件调用 getRepository。打开嵌套文件后再记录一次。各组使用新配置目录。Alula Windows Release 取证入口挂载真实 WorkbenchPage，执行 workbench.view.scm，读取仓库数提示及选中标记，在同一个窗口修改配置并移除根。清单和 6 个 sample.txt 的 SHA-256 在执行前后一致。截图 `alula-git-discovery.png` 显示移除后一个尚无提交的 main 仓库。
3. 运行 `cargo test -p editor-git`、`cargo test -p editor-core --lib ffi::git::` 和 `bash scripts/build_core.sh`，在 app 运行 `flutter test --no-pub test/parity_git_01_discover_test.dart test/parity_git_20_runner_test.dart`。需要 git 和 rustc。[真实仓库与工作台测试](../../../app/test/parity_git_01_discover_test.dart)使用 [慢查询夹具](../../../tools/vscode-parity/fixtures/git-20/output.rs)，Windows 使用 junction，Unix 使用符号链接。另直接对比 BOM 与 CRLF 字节，避免文本解码剥离 BOM。

| 情形 | 预期与结果 |
| --- | --- |
| 深度 1 | 两端均得到 parent、right、one，别名不重复。没有扫描 node_modules。 |
| 深度 2，忽略 node_modules 和 modules | 两端均得到以上三项和 src/nested，嵌套文件归属最深仓库。 |
| 深度 0，显式 modules/extra | 两端均得到 parent、right 和 modules/extra。 |
| openEditors，文件已有归属 | 固定版打开嵌套文件前后均归 parent，仓库数均为 2。初版 Alula 多发现嵌套仓库，现只对尚无归属的活动文件补充候选，测试复核为 2。 |
| openEditors，文件尚无归属 | 单独用普通目录 plain 和 right，plain/src/deep 是独立仓库。打开它的文件后固定版和 Alula 测试均从只有 right 变为 right 和 deep。 |
| 切换和移除 | 原生窗口移除左根后只保留 right。工作台测试从左根输入草稿，打开右根文件后显示右侧变更且草稿为空。等慢 status 进程启动后移除右根，旧刷新结束，左根与草稿恢复。另测扫描票据取消、空目录及移除全部根。 |
| 别名差异 | 固定版此样本中真实文件归 right，对别名文件直接调用 getRepository 返回空。Alula 按物理文件路径匹配，别名文件也归 right，不复制仓库。 |

## 边界与资源

- [Rust 扫描器](../../../crates/editor-git/src/scan.rs)在后台按广度优先检查目录标记，常规遍历不跟随链接，不进入 .git。候选交给[工作台发现逻辑](../../../app/lib/git/git_repositories.dart)，由受监督的 git rev-parse --show-toplevel 验证。命令在实际仓库根执行。分支名用只读 symbolic-ref，空仓库也可用，分离时仍显示 HEAD。ABI 121，两端同步。
- 每次最多 64 个工作区根、64 个候选、4,096 个遍历目录、65,536 个目录项，各路径设置最多 128 项。超过预算返回截断标记，SCM 用加号或空态文字提示。根和活动文件优先。窗口保留当前根集合和仍在集合内的仓库草稿，工作区重置时释放。扫描借用刷新票据，在遍历及回传处检查取消。新请求、设置改变和切根令旧代失效。打开当前仓库根下的文件不会打断正在进行的状态读取，已复跑 #612 慢查询测试。
- Windows x64 正常产品入口 Release，mem-probe watch 每秒采样一次，共 30 秒。空窗进程树 Private Bytes 启动峰值 234.5 MiB，尾部 40% 中位数 221.5 MiB。与 #613 的 220.6 MiB 相差 0.9 MiB，比[历史样本](../../baselines/2026-10-26/alula-w2-empty.md) 189.9 MiB 高 31.6 MiB。不能从一次观测推断扫描开销。200 MiB 目标留在性能阶段。

## 本地验证

Rust 工作区 293 通过、31 忽略，格式、Clippy、核心构建和 Flutter 静态检查通过。固定版对照发现已归属文件的差异后，提前终止了旧版本的验证并重新构建。

重建后 `bash init.sh` 完整通过，Flutter 核对全部 530 个文件，七组分别通过 60、64、630、847、593、552、638 项，合计 3,384 通过、13 跳过。Git 组串行、语言服务组并发 3、其他组并发 6。GitNexus 重建索引后，预分析显示 GitCli、命令上下文同步及刷新为高风险。全范围变更分析覆盖 18 个文件，复查未报告受影响流程，不能据此排除动态回调或跨语言影响。

## 未验证项

Linux/macOS 桌面实机、等尺寸同字体逐像素对照、所有可见分组同时变化、真实网络盘挂起与强杀恢复、父目录拒绝及不安全仓库授权未在本票验证。当前处理活动文件，固定版还监听其他可见编辑器。工作区尚有根时，移除根外的文件不会主动重新登记仓库。托管检查另按 PR 的实际提交核对。
