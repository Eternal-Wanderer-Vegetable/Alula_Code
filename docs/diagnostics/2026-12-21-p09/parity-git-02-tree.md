# parity-git-02-tree · SCM 视图与资源排序（#620）

2026-12-21，基于 main `426e5276`，承接 [#619 四组与资源身份](../2026-12-20-p09/parity-git-02-groups.md)。两端为 Windows x64，Git 2.56.0.windows.3。参考为 Code - OSS 1.145.0 开发快照，英文界面。Alula 使用 Flutter 3.50.3、ABI 123。原始行标签、按键选中集、Release 控件键、文件哈希、采样和截图校验值见[对照记录](tree-observations.json)。

## 入口与规则

固定版 [SCM 视图](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmViewPane.ts#L705-L797)、[工作区视图状态](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmViewPane.ts#L1370-L1416)、[路径比较](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/base/common/comparers.ts#L265-L304)和 [Git 状态提示](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L97-L120)对应 Alula [视图模型](../../../app/lib/git/git_change_view.dart)、[列表](../../../app/lib/git/git_changes_list.dart)、[会话](../../../app/lib/git/git_repository_selection.dart)及[工作台](../../../app/lib/workbench/workbench_page.dart)。

命令前缀为 `workbench.scm.action.`。下表链接指向 P00 原子登记。

| 入口 | 预期和实测 |
| --- | --- |
| [scm.defaultViewMode](../2026-10-27-p00/atomic-contributions.json#L985905)、[scm.defaultViewSortKey](../2026-10-27-p00/atomic-contributions.json#L986062)、[scm.compactFolders](../2026-10-27-p00/atomic-contributions.json#L988351) | 默认 list、path、true。工作区内显式选择优先于前两项，紧凑目录可热切换。保留仓库排序和用户设置。 |
| [setListViewMode](../2026-10-27-p00/atomic-contributions.json#L1925625) 和 [Navigation](../2026-10-27-p00/atomic-contributions.json#L1925678)、[setTreeViewMode](../2026-10-27-p00/atomic-contributions.json#L1925890) 和 [Navigation](../2026-10-27-p00/atomic-contributions.json#L1925943) | 标题栏「视图和排序」或命令调用。更新 scmViewMode 和 scmViewSortKey。树中禁用列表排序，返回列表恢复原键。 |
| [setSortKey.name](../2026-10-27-p00/atomic-contributions.json#L1925731)、[path](../2026-10-27-p00/atomic-contributions.json#L1925784)、[status](../2026-10-27-p00/atomic-contributions.json#L1925837) | 按名称时同名沿用输入顺序。路径按目录段忽略大小写比较，每层文件优先，文件名按数值排序。状态按该侧英文提示比较，同状态按路径排序。 |
| [collapseAll](../2026-10-27-p00/atomic-contributions.json#L1924883) | Alula 树中用资源组标题的按钮折叠该组目录。组内根文件和其他组仍显示。固定版入口在资源组上下文菜单。 |

## 夹具与复测

1. 分别建立空白配置和独立 Git 仓库，提交 `aa/deep/dup.txt`、`bb/dup.txt`、`file10.txt`、`file2.txt` 及 `z/deleted.txt`。修改前四个，暂存两份 dup.txt 后再改两份，删除最后一个文件，新增 `aa/deep/new.txt`。运行 `git status --porcelain -uall` 确认两条 MM、两条工作区 M、一条 D 和一条 ??。
2. 固定版启动独立开发窗口，内置 Git 就绪后执行 `workbench.view.scm`，减小缩放两档以显示全部行。按表中命令切换并读取 SCM 渲染行的索引、aria-level 和 aria-label。Alula 在单独的 Windows Release 入口加载 WorkbenchPage，读取分组、目录及文件的控件键，关闭自动刷新。两边将物理根省略，分隔符统一为 /，以组、路径和节点类型逐行核对。列表截图仅展示视口内部分，记录也包含已构建的缓存行。
3. 两端暂存组都保留两份 dup.txt。以下为工作区组结果，D 表示 z/deleted.txt，A 和 B 表示 aa/deep 和 bb 下的 dup.txt，N 表示 aa/deep/new.txt。共七次对照，含目录在内的 68 次行出现顺序相同。

| 操作 | 工作区结果 |
| --- | --- |
| [默认路径](alula-git-tree-path.png) | file2、file10、A、N、B、D |
| 选择名称 | D、A、B、file2、file10、N |
| [选择状态](alula-git-tree-status.png) | D、file2、file10、A、B、N |
| [进入树](alula-git-tree-compact.png) | aa/deep 展开 A 与 N，bb 展开 B，z 展开 D，然后是 file2、file10 |
| [关闭紧凑目录](alula-git-tree-expanded.png) | 两组各将 aa 和 deep 分为两层，文件顺序不变 |
| 返回列表 | 恢复状态顺序 |
| 改回路径 | 恢复默认顺序 |

Alula 另外执行[折叠工作区组目录](alula-git-tree-folded.png)，只保留该组 aa、bb、z 与两个根文件，暂存组仍展开。八个视图快照的 git.statusVersion 都为 1，前后 `git ls-files -s` 与 porcelain 输出相等，A 的工作区 SHA-256 一致。

## 键盘、焦点与写入隔离

- 固定版在紧凑树中点击工作区 aa/deep 收起，按两次 → 键先展开再定位 A，按两次 ← 键先返回父目录再收起。重新展开后 Ctrl 点击 A，Shift 点击 B，范围为 A、N、bb 目录、B，Shift+↑ 收缩到 bb 并聚焦该目录。记录中的数字 9 与 12 是此次夹具的行号。Alula 通过 [Flutter 测试](../../../app/test/parity_git_02_tree_test.dart) 重放相应路径，另测 Enter 展开和键盘菜单。目录可选择，不能发出文件写操作。
- 保留工作区 A 和 N，切回状态排序列表，针对 N 打开菜单后改为名称排序。旧暂存动作无效。仅将 N 移入暂存组，焦点和选择跟随，A 仍为工作区侧。Enter 打开 N 的暂存侧。颠倒输入顺序后，取消暂存仍指向 N。跨组模型测试使用合成记录，真实 Git 测试独立核对设置热更新、手动刷新、菜单、命令、索引与文件。
- 切换两个仓库时按根隔离同名路径，序列化再恢复工作区能恢复视图、排序和各组折叠。去掉根或更换工作区清除其状态。按路径、组及目录类型定位，菜单额外核对仓库、原路径、状态和打开时的视图。

## 资源与差异

- 每个窗口由仓库选择状态持有最多 64 份折叠记录。每根最多 512 个键及 16,384 个 UTF-16 单元，超过预算的键不保留，超量根淘汰最早保存项。状态只存折叠路径，超大树可能无法同时保持全部折叠。分组按现有 4 MiB 状态读取上限构建，迭代展开，不引入常驻轮询。当前仓库可见布局随列表释放。普通 Release 空窗用 mem-probe 每秒采集一次、共 30 秒，进程树 Private Bytes 峰值 234.7 MiB、尾部 40% 中位 221.7 MiB。#619 为 214.1 MiB，历史空窗 189.9 MiB。单次空窗采样无法归因到树形功能。
- Alula 保留原有 48 像素资源行和 24 像素组标题，缩进最多六级，命令入口集中在标题菜单和组按钮。状态排序遵循固定英文提示，其他语言的本地化排序可能不同。intl4x 在 Flutter 测试环境使用序数比较，首轮五项失败，补入数字段比较回退后 47 项专项测试通过，Release 另行验证真实排序。

## 本地门禁

GitNexus 对变更列表、布局、仓库选择、Git 配置和折叠状态预算提示高风险，核对了工作台、刷新、键盘与会话保存路径。静态检查首轮提示五处控制流需花括号，补齐后通过。最终 cargo fmt --check、核心构建、cargo test --workspace、cargo clippy --workspace --all-targets -- -D warnings、flutter analyze、flutter test、bash init.sh 均通过。Rust 296 通过、31 忽略。Flutter 清单核对全部 536 个文件，串行组 135 通过，语言服务组并发 3 通过 64 项，其余五组并发 6 通过 587、746、715、499、657 项，共 3,403 通过、13 跳过。

## 未验证

Linux 与 macOS 实机、同字体同 DPI 同尺寸的像素差分、其他系统区域和非 ASCII 数字段、跨窗口同步及完整进程重启恢复、超大树性能、读屏与 IME、跨文档多视图编辑撤销、异常退出与磁盘压力恢复均未验收。键盘对照采用固定版开发窗口输入和 Alula 组件事件，未做双端物理键盘验收。本票不结清 GIT-02 或 #710。
