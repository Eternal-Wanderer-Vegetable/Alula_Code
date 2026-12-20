# parity-git-01-repos · 仓库选择、关闭与重新打开（#616）

2026-12-20，基于 main `1dba7f88`。Windows x64，Git 2.56.0.windows.3，Flutter 3.50.3。参照 Code - OSS 1.145.0 开发快照 `4bda7217`。沿用 [#614 发现](parity-git-01-discover.md) 和 [#615 授权](parity-git-01-trust.md)。外部变化监听留给 #617。

## 入口与预期

| P00 原子映射 | 固定版依据 | Alula 复测入口 |
| --- | --- | --- |
| [workbench.scm.repositories.focus](../2026-10-27-p00/atomic-contributions.json#L1926258) · [open](../2026-10-27-p00/atomic-contributions.json#L1926311) · [scm.setActiveProvider](../2026-10-27-p00/atomic-contributions.json#L989567) | [树选择与焦点](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmRepositoriesViewPane.ts#L719-L747)、[活动编辑器、焦点与固定](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmViewService.ts#L250-L327) | SCM 选择仓库，检查可见集合、焦点框、分支和逐仓提交输入。行菜单可固定或恢复自动跟随。 |
| [scm.alwaysShowRepositories](../2026-10-27-p00/atomic-contributions.json#L986970) · [scm.repositories.visible](../2026-10-27-p00/atomic-contributions.json#L987278) · [selectionMode](../2026-10-27-p00/atomic-contributions.json#L987431) · [sortOrder](../2026-10-27-p00/atomic-contributions.json#L987120) | [工作区记录可见仓库](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmViewService.ts#L575-L578) | 多根、已有关闭记录、常显或显式聚焦时展示列表。读取窗口设置，行数 0 使用可用高度。 |
| workbench.scm.action.repositories.setSelectionMode 的 [multiple](../2026-10-27-p00/atomic-contributions.json#L1925357) · [single](../2026-10-27-p00/atomic-contributions.json#L1925410)，setSortKey 的 [discoveryTime](../2026-10-27-p00/atomic-contributions.json#L1925463) · [name](../2026-10-27-p00/atomic-contributions.json#L1925516) · [path](../2026-10-27-p00/atomic-contributions.json#L1925569) | [单选恢复和可见集合](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmViewService.ts#L255-L268) | 通过命令面板切换选择模式与排序，写入用户设置。多选用 Ctrl/Cmd、Shift 扩展。上下键或 Home、End 移动光标，Enter、空格确认，Shift+F10、菜单键或右键打开行菜单。 |
| [git.openRepository](../2026-10-27-p00/atomic-contributions.json#L1355976) · [面板](../2026-10-27-p00/atomic-contributions.json#L1400116) · [git.reopenClosedRepositories](../2026-10-27-p00/atomic-contributions.json#L1356212) · [仓库标题](../2026-10-27-p00/atomic-contributions.json#L1443898) | [文件夹选择与重开单项或全部](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1216-L1270) | 标题栏打开、重开，空态重开。打开先解析 Git 工作树物理根，再走现有扫描。关闭记录非空时才允许重开。 |
| [git.close](../2026-10-27-p00/atomic-contributions.json#L1356449) · [面板](../2026-10-27-p00/atomic-contributions.json#L1400350) · [仓库菜单](../2026-10-27-p00/atomic-contributions.json#L1447431) · [git.closeOtherRepositories](../2026-10-27-p00/atomic-contributions.json#L1356685) · [面板](../2026-10-27-p00/atomic-contributions.json#L1400584) · [仓库菜单](../2026-10-27-p00/atomic-contributions.json#L1447666) | [关闭目标或保留目标](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1271-L1298)、[工作区关闭记录](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/model.ts#L72-L95) | 关闭行或当前仓库。至少两仓才启用关闭其他仓库。命令可传路径或路径列表。旧引用和无效目标不回退到新活动仓库。 |

## 夹具与固定版实测

在隔离的用户目录与 Git 配置中，分别在 `left/same`、`right/same` 和 `extra/same` 执行 `git init -b <父目录名>`。把前两项写入同一个 .code-workspace，保留第三项供手动打开。各根放置未跟踪 shared.txt，UTF-8 BOM、e 加组合重音、👩‍💻、分支名、CRLF。仅在测试配置关闭工作区信任提示，固定版关闭自动获取。以独立用户目录启动开发窗口，用本地开发扩展调用内置 Git API v1，等待初始化再记录相对根、`ui.selected` 和 `inputBox.value`。数组按路径排序，不代表渲染顺序。详见 [原始读数与 SHA-256](repos-observations.json)。

1. 分别以 multiple 和 single 模式聚焦列表，执行 list.focusFirst、list.select，再执行 list.focusDown、list.select。两次独立焦点实验均由左切右。分别打开左、右文件，Git API 的选中项保持右侧。重回首行选择后切回左侧。单独一次窗口标题实验中，向下命令未改变选中项，仍为左侧。此时打开右文件，窗口标题模板中 `activeRepositoryBranchName` 从 left 变为 right。[标题来源](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/activity.ts#L52-L72) 和 API 选中标志需分开核验。
2. 给两仓输入 draft 加相对路径。关闭左仓，右仓保留自己的草稿。显式打开左仓恢复原输入，手动打开 extra 后共有三仓，选中标志均留在 right。对 right 关闭其他，剩一仓。两种模式结果一致。
3. multiple 下以相同用户目录与工作区重新启动，只恢复 right 和它的输入。执行重开，接受首个 Quick Pick 项后恢复 extra，显式打开 left 取回原草稿。关闭 left、right 后只剩 extra。

## Alula 复测

- 在 app 下运行 [flutter test test/parity_git_01_repos_test.dart](../../../app/test/parity_git_01_repos_test.dart)。组件测试使用相同根结构和相同文件名，样本文本省略分支名。左侧输入带 Emoji 的草稿，点右侧输入另一草稿，向上回车回左。从资源管理器打开右文件，核对活动分支和输入切回右侧。列表重新聚焦后回车仍选左侧。Ctrl 点击扩展为双选，在可见标签间切换，核对固定与自动跟随、单选与多选。
- 保留第一次左仓的暂存回调，在目标切换到右仓后调用，检查两仓均未生成索引。关闭已关闭的右仓不影响左仓。跨组件重建后全部关闭，从空态重开，移除右工作区根，再以旧路径关闭右仓。左仓仍可用。三份文件原始字节不变，三个索引均不存在。
- Windows Release 另用测试入口直接挂载 WorkbenchPage，调用列表选择和输入回调、命令服务，读取活动分支、视图和命令状态。关闭窗口后用同一会话重启第二个进程。以下为实际读数，截图仅留本地，文件名和哈希见 JSON。

| 步骤 | 活动分支 | 打开 / 已关闭 | 观察 |
| --- | --- | --- | --- |
| 初始、选择右仓 | left → right | 2 / 0 | 两仓可见变为一仓可见，未串入左仓输入 |
| 关闭左仓，再打开 | right → left | 1 / 1 → 2 / 0 | 恢复左侧草稿，列表焦点保持 right |
| 手动打开、保留 right | extra → right | 3 / 0 → 1 / 2 | extra 输入空，right 草稿仍在 |
| 重启、重开 left | right → left | 1 / 2 → 2 / 1 | 两份草稿按路径恢复，初始禁用关闭其他 |
| 全关、重开 extra | 空 → extra | 0 / 3 → 1 / 2 | 空态无输入框，关闭禁用，重开可用 |

两进程前后，工作区清单、设置和三份样本 SHA-256 全部相同，均未创建 Git 索引。普通入口单独构建，用 mem-probe 采样空窗进程树 Private Bytes 30 秒，每秒一次。峰值 229.1 MiB，尾部 40% 中位 217.1 MiB。对照 #615 的 218.5 MiB 和历史空窗 189.9 MiB，仅记录单次基线。未做多仓压力和性能归因。

## 状态边界与差异

[窗口状态](../../../app/lib/git/git_repository_selection.dart) 以用户配置路径和工作区身份隔离，按物理根记录。关闭路径和手动集合各限 64 项，关闭记录满时淘汰最早项。草稿按根保存，重扫清除不在打开或关闭集合的项，超过 64 项优先淘汰关闭仓库的输入。会话写入草稿合计最多 1,048,576 个 UTF-16 单元，超出预算的完整条目跳过。重启重做发现，手动打开集合、固定状态和键盘光标仅留当前窗口。移除根清理其下的关闭记录和草稿。切换目标撤销旧视图回调，异步扫描按代次发布，未新增常驻轮询。ABI 122 未变。

[仓库列表](../../../app/lib/git/git_repositories_view.dart) 用父路径区分同名项。多仓可见时使用横向标签，只展开一个输入和更改列表。显式打开会展开对应仓库，列表保留有效焦点。打开和重开使用现有路径选择器及对话框，重开按路径排序。固定版用系统文件夹选择器、Quick Pick 与多仓分组。列表焦点与活动目标的时序、上下文菜单对多选的批量传参、排序和布局未逐项证明一致。

## 本地验证

首次集成时切换模式会暂时清空仓库上下文。将仅影响显示的设置改为就地更新，保留命令实例。随后分开维护列表焦点和编辑器目标，增加回车、Ctrl 点击和焦点回退断言。最终 cargo fmt --check、构建核心、cargo test --workspace、Clippy 全目标零警告、flutter analyze 和 bash init.sh 通过。Rust 294 通过、31 忽略。Flutter 测试按清单核对 532 个文件，串行组 64 通过，语言服务组并发 3 通过 64 项，其他五组并发 6 分别通过 630、847、593、552、638 项。合计 3,388 通过、13 跳过。GitNexus 预分析提示 Git 刷新、活动文件与仓库选择为高风险。全范围变更分析覆盖 11 个文件，风险中等，涉及列表定位、按钮与菜单。

## 未验证项

Linux/macOS 实机、固定版物理键鼠、两端 IME、同字体与 DPI 下逐像素 golden、全部快捷键和辅助功能、并发文件删除及强杀、磁盘满、内存压力恢复均未验证。测试覆盖会话和文件字节，未扩展到编辑器撤销栈、全部选区和跨视图编辑。Windows 构建报告临时目录增量构建警告。托管检查随 PR 的实际提交核对。
