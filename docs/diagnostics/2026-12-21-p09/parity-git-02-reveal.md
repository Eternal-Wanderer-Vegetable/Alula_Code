# parity-git-02-reveal · SCM 打开文件和定位（#623）

2026-12-21，基于 main `ef14a8b5`。Code - OSS 1.145.0 Development，Windows x64，英文、Default Dark Modern。Alula 为 Windows x64 Release，Flutter 3.50.3，ABI 123。两端 Git 2.56.0.windows.3。[对照记录](reveal-observations.json)包含固定版的实际菜单、选择和标签，Alula 控件、截图哈希、系统选中项和普通入口采样。

## 入口和预期

| 入口 | 固定版依据和范围 |
| --- | --- |
| [git.openFile](../2026-10-27-p00/atomic-contributions.json#L1358339) | [资源命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1300-L1377) 按当前组非预览打开工作区文件，跳过工作区和索引各自已删除的行。从资源发起时保留列表焦点。同路径保留选区和可见范围。无参应用于当前更改文件。 |
| [git.openFile2](../2026-10-27-p00/atomic-contributions.json#L1358575) | [行内](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L2583-L2592) 启用 [git.showInlineOpenFileAction](../2026-10-27-p00/atomic-contributions.json#L1513371) 时显示与默认点击互补的动作。[git.openDiffOnClick](../2026-10-27-p00/atomic-contributions.json#L1520714) 默认 true，行内打开文件，关闭后行内打开差异。 |
| [git.revealInExplorer](../2026-10-27-p00/atomic-contributions.json#L1381256) | [定位委托](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L4448-L4474) 取首个资源。合并、暂存、工作区可用，独立未跟踪组只有打开入口。 |
| 系统 [Linux](../2026-10-27-p00/atomic-contributions.json#L1381491)、[macOS](../2026-10-27-p00/atomic-contributions.json#L1381726)、[Windows](../2026-10-27-p00/atomic-contributions.json#L1381961) | 本地资源按平台路由 git.revealFileInOS.linux、.mac、.windows。Alula 复用[文件管理器](../../../app/lib/workbench/path_actions.dart)。Windows 使用 SHOpenFolderAndSelectItems，macOS 使用 open -R，Linux 使用 FileManager1.ShowItems，回退 xdg-open 父目录。 |
| 选择集 | [RepositoryPaneActionRunner](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmViewPane.ts#L467-L486) 在选中行上使用选择集，在集合外只操作目标。文件夹展开为资源。 |

## 双仓复测

1. 在独立用户目录下创建 left/same 和 right/same 两个 Git 仓库，分支分别为 left 和 right。将两根加入同一个多根工作区，禁用自动抓取。各自提交 app 😀.txt、second.txt 和 gone.txt，初值均为 base 加换行。将 app 😀.txt 改成 staged 加换行并暂存，再写为 UTF-8 BOM、分支名、空格、👩‍💻、空格、e 加组合重音和 CRLF。左仓删除 gone.txt 并修改 second.txt。
2. 固定版在左侧文件缓冲开头插入 draft 和空格，选中第 2 至第 5 个 UTF-16 单元。打开 Source Control，Ctrl 多选左仓四行及右仓同名文件的工作区行，从选中集打开右键菜单并点 Open File。实际选择 5 行，覆盖左仓同一路径两组和删除项。得到左仓 app 😀.txt、左仓 second.txt、右仓 app 😀.txt 三个非预览标签，右仓为活动文档，左仓脏标记保留，焦点仍在 SCM 列表。关闭 openDiffOnClick 后 Open File 行内操作变成 Open Changes。
3. Alula 的[初始列表](alula-git-reveal-initial.png)按可见仓库标签切换。用[行内按钮](alula-git-reveal-inline.png)从暂存行打开左仓工作区版本。在左仓显式多选，切换至右仓标签，继续 Ctrl 选择同名文件工作区行，执行 git.openFile。[打开结果](alula-git-reveal-both.png)在原未命名文档外新增相同三个普通标签，并用父目录区分同名项。已删除的行未打开，双组同一路径只保留一个标签。
4. 在右仓工作区行依次执行系统定位和[工作台定位](alula-git-reveal-explorer.png)。Windows 文件资源管理器通过 Shell.Application 读回 SelectedItems，只有 `right\same\app 😀.txt`。工作台树也高亮右根同一行。右侧文件前后 SHA-256 一致。Windows Release 的测试入口在临时副本挂载 WorkbenchPage，通过真实行内按钮和资源动作回调复测，系统定位未注入替身。截图入口与内存采样的普通入口独立。
5. 构建核心后在 app 运行 `flutter test test/parity_git_02_reveal_test.dart`。[组件和工作台测试](../../../app/test/parity_git_02_reveal_test.dart) 实际操作 Ctrl / Cmd 多选、右键、键盘菜单、Enter 和命令入口。核对选区、脏缓冲区、原始字节、拆分组、普通标签、失效定位回焦和失败通知。另测暂存删除后同路径出现新文件、外部移动、系统定位返回 false、隐藏行内入口和独立未跟踪组。桌面三个 TargetPlatform 变体以回调记录目标。

## 实现和差异

- [列表](../../../app/lib/git/git_changes_list.dart)按仓库、组和原始条目生成操作对象。[工作台](../../../app/lib/workbench/workbench_page.dart)只接受仍属当前快照的条目，按工作区绝对路径去重。打开走原有文档和视图复用路径，无另读覆盖、临时文本文件或索引写入。旧菜单在仓库、组、状态或来源改变时失效。工作区更换、窗口退出和关闭仓库清理选择。显式多选仅在当前窗口保留，每个可见仓库一份，最多 64 根，按各自状态条目及分组数量限制，无持久化和轮询。
- 固定版同一棵树展示多仓。Alula 用仓库标签分开呈现，显式多选可跨标签继续。工作台外、文件已移走或无法在树中定位时显示通知。系统定位失败不替换编辑器，SCM 保持可用。原有差异面板及默认差异点击保留。
- 普通入口 Windows Release 空窗 mem-probe 每秒一次，共 30 次。进程树 Private Bytes 峰值 233.7 MiB，尾部 40% 中位 220.7 MiB。#622 为 219.5 MiB，历史空窗 189.9 MiB。未测极大选中集的峰值。

## 未验证

Linux 与 macOS 没有实机窗口选中项证据，组件变体和命令参数不等同于文件管理器实测。未覆盖远端工作区、虚拟 Git 文档、Notebook 差异标题栏、原生 IME、全部滚动范围和多选区、跨窗口撤销链、物理键鼠和逐像素 golden。Windows Release 入口未采到焦点调试标签，焦点断言来自工作台测试。保留 P06、其他 Git 票和 #710 阶段审查。
