# #670 · 发现工作树并在当前窗口或新窗口打开

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。`$ref` 使用 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 检出目录和该版本的 TypeScript 服务。

~~~powershell
node tools/vscode-parity/fixtures/git-12/openwork.cjs $ref
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_12_openwork_test.dart test/parity_git_12_openwork_ui_test.dart test/parity_git_12_worktree_test.dart test/parity_git_12_worktree_ui_test.dart test/parity_git_01_discover_test.dart test/parity_git_01_refresh_test.dart test/parity_git_01_repos_test.dart test/parity_git_01_trust_test.dart test/parity_fs_09_test.dart test/parity_fs_12_test.dart
~~~

## 固定版入口和预期

[对照夹具](../../../tools/vscode-parity/fixtures/git-12/openwork.cjs) 执行固定版 Git 扩展的元数据读取、条目生成、7 个命令、工作台打开参数转交、仓库发现和关闭逻辑，断言通过。Git 数据、宿主服务、剪贴板、定时器与窗口启动结果使用替身。

| 场景 | 固定版来源 | 预期及夹具结果 |
| --- | --- | --- |
| 自动发现 | `extensions/git/package.json` 3720–3734、`src/model.ts` 778–849、`src/git.ts` 3114–3182 | `git.detectWorktrees` 默认关闭，`git.detectWorktreesLimit` 默认 50。普通仓库的主根排第一并占一个名额。超过上限时提示，保留本轮前 N 条，移除后续状态订阅。关联工作树不会继续展开。 |
| 工作树列表 | `src/artifactProvider.ts` 177–193、`src/repository.ts` 1894–1922 | 完整列表独立于自动发现。主根后按名称排序，分支或游离状态配短哈希和提交主题。 |
| 打开 | `package.json` 2098–2105、2233–2265、3223–3230，`src/commands.ts` 3795–3813、5407–5425，工作台 `src/vs/workbench/browser/actions/workspaceCommands.ts` 167–204 | 仓库命令 `git.openWorktree`、`git.openWorktreeInNewWindow` 使用仓库根。同名的 `git.repositories.*` 两个命令使用工作树行的路径。分别指定复用窗口和新窗口，委托给工作台。 |
| 复制 | `src/commands.ts` 5436–5473 | `git.repositories.worktreeCopyPath` 直接取行路径。重查后，`worktreeCopyBranchName` 去掉本地分支前缀，`worktreeCopyCommitHash` 使用完整提交号。游离或条目失效时不复制缺失字段。 |
| 移除 | `src/model.ts` 470–492、866–896、1217–1224 | 目录或可见编辑器仍使用的仓库可保留。关闭并释放仓库时撤销状态、文件、操作及父级订阅。销毁模型时清空待扫集合。 |

## Alula 上的复测

[真实 Git 和原生桥测试](../../../app/test/parity_git_12_openwork_test.dart) 在同一仓库建立两个关联工作树。验证自动探测关闭、开启、限额 1/2/3、非信任窗口、从关联工作树打开、忽略绝对或相对路径。删除目录并在原位置放入另一仓库的同名分支，确认旧记录不会引入新仓库。相同文件名在两个工作树分别为已暂存和未跟踪，关闭其一保留另一个状态，停用或清理后释放监听。外部增删工作树分别用独立的根目录订阅触发重新发现。

[工作台测试](../../../app/test/parity_git_12_openwork_ui_test.dart) 用真实 Git 和编辑器，替换系统剪贴板及窗口启动器。检查三种复制、新窗口请求、脏文件取消与焦点、丢弃后切换、旧行和确认期间失效的路径。目标丢失时保留源文档实例、未保存内容、原始磁盘文件和索引。

## Windows 桌面

在隔离用户目录启动 Release，启用自动刷新和工作树探测，上限为 2。建主分支 `main`、含独有提交的 `feature/desktop` 和同起点的 `feature/other`，依次保留未暂存、已暂存和未跟踪的文件。主根打开带 BOM、CRLF、中文和 Emoji 的文本，关闭自动保存。

1. [仓库视图](git-openwork/scm.png)显示主根和 `desktop 中文` 两个提供程序。编辑第三行后，点视图菜单中的“浏览工作树”，[列表](git-openwork/list.png)显示三个工作树，含超出自动发现范围的 `other`。
2. 点 `other` 行，出现[保存确认](git-openwork/prompt.png)。取消后不点击编辑器，直接输入“继续输入”。[输入结果](git-openwork/resume.png)显示文字追加在原脏文档末尾。首次测试发现鼠标按下会清空输入焦点，修复菜单点击区域后重新构建并复测通过。
3. 通过 `desktop 中文` 行的新窗口图标启动[独立窗口](git-openwork/child.png)，分支为 `feature/desktop`，显示已暂存的 `desktop-only.txt`。[两个窗口的会话](git-openwork/dual.json)显示进程 40796 保留主根和脏文档，38372 使用单独的会话文件。
4. 从原窗口再次点 `other` 后选择“不保存”。[当前窗口](git-openwork/switched.png)切到 `feature/other`，仅显示未跟踪的 `other-untracked.txt`。[会话记录](git-openwork/switched.json)显示进程号不变，新窗口仍位于 `desktop 中文`。
5. 分别在旧主根、`other` 和 `desktop 中文` 写入 `closed-root.txt`、`current-window.txt` 和 `independent-window.txt`，不手动刷新。[原窗口](git-openwork/current-watch.png)和[新窗口](git-openwork/child-watch.png)各自只新增本根的条目。删除三个临时文件后[核对结果](git-openwork/restored.json)显示三个工作树分支、HEAD、索引项、状态、关联及所有 8 个文件的 SHA-256 与测试前一致。

Windows Release 空白工作区以 1 秒间隔采样 30 秒，[进程树 Private Bytes](git-openwork/670-after.json) 启动峰值 228.6 MiB，尾段中位数 213.5 MiB，比[上次](git-worktree/669-after.json)低 2.1 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 34.3 MiB。没有测量同时打开多个窗口的总内存。

定向及回归测试 33 项通过。修复鼠标焦点问题前启动的全量测试还遇到 JSON Schema 缓存文件计数差异（期望 2，实际 1）。未改动其代码和断言，最终全量重跑两项均通过，缓存计数差异的原因未确定。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 320 项通过、31 项忽略，Clippy 零警告，Flutter 3,601 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 26 个文件、47 个符号、0 条流程，本次 detect_changes 返回未标记 partial 或 truncated，汇总风险为低，未解析到受影响流程。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 仓库右键和源代码管理菜单提供“浏览工作树”，使用虚拟列表弹窗。展示目录名、分支或游离状态、短哈希及锁定或失效标记，未展示提交主题。当前窗口通过点击行打开，另开窗口和三种复制在右侧。
- Alula 采用 Git 的 NUL 分隔工作树记录和原生目录扫描，保留 64 个仓库总上限、4,194,304 个 UTF-16 代码单元和 4096 条记录的读入上限。仅在可信工作区自动展开。设置更改后重建发现计划，注册信息变化时可再次扫描，固定版按打开时的配置监听且超限后取消该订阅。
- 打开和复制分支、哈希前额外核对目录、仓库顶层路径与 Git 公共目录。注册已移除时不再复制旧路径。当前窗口沿用文件夹切换的脏文件决策和监听器生命周期。已移除目录后仍由可见编辑器保留的全部多根组合、网络文件系统、裸仓库、启动器失效和进程崩溃恢复未实测。
- 未实测固定版桌面、Linux 和 macOS 桌面、系统剪贴板回读、输入法组合中切换。
