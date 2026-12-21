# parity-git-02-badge · SCM 数量和 Git 文件装饰（#621）

2026-12-21，基于 main `42123426`。固定版为 Code - OSS 1.145.0 Development，Windows x64、英文、Default Dark Modern。Alula 为 Windows x64，Flutter 3.50.3，ABI 123。两端 Git 2.56.0.windows.3。分组沿用 [#619](../2026-12-20-p09/parity-git-02-groups.md)，视图沿用 [#620](parity-git-02-tree.md)。[对照数据](badge-observations.json)保留各组数量、控件键、颜色、抓图哈希及普通入口采样。

## 映射和预期

| P00 入口 | 固定版行为与本票实现 |
| --- | --- |
| [git.countBadge](../2026-10-27-p00/atomic-contributions.json#L1507627) | [Git 仓库计数](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L3260-L3285)按资源组相加，默认 all。MM 在索引、工作区各计一次，冲突只计合并组。tracked 移除未跟踪项，off 将该仓的贡献清零。separate 中的 U 仍计入 all，hidden 不计。忽略项不进入普通状态分组。 |
| [scm.countBadge](../2026-10-27-p00/atomic-contributions.json#L985592) | [活动栏](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/activity.ts#L73-L106)默认相加可见仓库，focused 取活动仓，off 不显示，零也隐藏。复用现有 ActivityBarBadge、描述和用户隐藏开关。 |
| [git.decorations.enabled](../2026-10-27-p00/atomic-contributions.json#L1511199) | [普通装饰](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/decorationProvider.ts#L133-L166)默认开启。索引和工作区同路径时工作区覆盖，冲突优先。关闭后去掉普通 Git 装饰，保留 [忽略项灰色](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/decorationProvider.ts#L24-L50)和 SCM 行的操作标记。 |
| Explorer [颜色](../2026-10-27-p00/atomic-contributions.json#L779866)和[徽标](../2026-10-27-p00/atomic-contributions.json#L780083)，编辑器标签[颜色](../2026-10-27-p00/atomic-contributions.json#L368944)和[徽标](../2026-10-27-p00/atomic-contributions.json#L368890) | [状态色](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L122-L153)按当前主题和覆盖项解析。标签、资源名和标记分别应用显示设置。目录聚合显示圆点，[删除项不向上冒泡](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L309-L315)。忽略项只改颜色。dirty、只读、固定和磁盘冲突标记保留各自来源。 |

[状态快照](../../../app/lib/git/git_status_store.dart)持有[装饰索引](../../../app/lib/git/git_decorations.dart)，[工作台](../../../app/lib/workbench/workbench_page.dart)按最深物理根查询。只从已打开仓库取值，关闭仓库或替换快照后旧值不再参与计数。关闭自动刷新时仍为首次显示的非活动仓加载一次，手动刷新会更新非活动仓。

## 夹具与实测

1. 在两端分别创建 left、right 两座独立仓库和包含它们的工作区。均使用 initial 分支，提交左仓 both.txt、conflict.txt、src/mod.txt、gone/drop.txt，右仓 right.txt。各自的 .git/info/exclude 添加 ignored.txt、cache/，再写入 ignored.txt 和 cache/data.txt。
2. 左仓分支 other 和 initial 分别提交 conflict.txt 同一行的不同修改，合并保留 UU。修改 both.txt，暂存后继续改，删除 gone/drop.txt，修改 src/mod.txt。右仓只修改 right.txt。各加一个未跟踪 new.txt。两端对应仓库的 `git status --porcelain -uall` 和 `git ls-files -s` 输出逐字节一致。
3. 固定版启动独立开发窗口，打开资源管理器，预览 both.txt，通过内置 Git API 读取组长度，通过渲染的活动栏和文件行读出计数和标签颜色。Alula 独立 Release 验证入口加载 WorkbenchPage，打开相同工作区，通过 Explorer 行打开 both.txt，关闭 git.autorefresh。热切用户配置，记录活动栏数值、Explorer 标记、标签及忽略色。

| 步骤 | 左仓 + 右仓 | 两端活动栏 |
| --- | --- | --- |
| [all，mixed](alula-git-badge-all.png) | 6 + 2 | 8 |
| [tracked](alula-git-badge-tracked.png) | 5 + 1 | 6 |
| [off](alula-git-badge-off.png) | 0 + 0 | 隐藏 |
| 恢复 all | 6 + 2 | 8 |
| [关闭普通 Git 装饰](alula-git-badge-noColors.png) | 6 + 2 | 8 |
| 恢复装饰 | 6 + 2 | 8 |
| separate | 6 + 2 | 8 |
| [hidden](alula-git-badge-hidden.png) | 5 + 1 | 6 |

八步计数一致。将固定版状态标签色与 Alula Explorer 标记和编辑器标签标记逐项比较，共 61 次颜色匹配。both.txt、src 及其父级为 #e2c08d，冲突为 #e4676b，未跟踪为 #73c991，gone 不聚合已删除文件。右根在 new.txt 隐藏后由绿色变为修改色。两端忽略文件和目录均为 #8c8c8c，无字母。Alula 选中行优先保证文字对比度，独立徽标保留 Git 颜色。关闭装饰后比较标记消失及灰色保留，未要求两端普通前景色相同。

Alula 继续在 hidden 下单选左仓，计数 5，重新勾选右仓恢复 6，[关闭右仓](alula-git-badge-closed.png)后返回 5，右侧标记清空。both.txt 工作区文件前后 SHA-256 相同。[双仓测试](../../../app/test/parity_git_02_badge_test.dart)另测 focused、覆盖颜色、忽略目录、dirty 与只读标记。开启自动刷新，从外部恢复左仓文件和索引、退出合并并移除未跟踪文件。徽章、Explorer 和标签 Git 标记清空，未保存编辑仍为 dirty。[FS-07](../../../app/test/parity_fs_07_test.dart)分别核对同一文件在两处显示 M，外部恢复后两处清理。

## 生命周期与差异

- 固定版对请求路径批量检查忽略情况。Alula 在[状态读取](../../../app/lib/git/git_cli.dart)时额外执行固定参数的 `git ls-files --others --ignored --exclude-standard --directory -z`，仅保留每根前 4,096 条、至多 256 Ki 个 UTF-16 单元。超过预算的忽略项可能缺灰色。查询复用原有工作进程并支持取消，[Rust 分发](../../../crates/editor-git/src/runner.rs)只新增这个精确参数组合，拒绝附加参数，[输出](../../../app/lib/git/git_output.dart)不保留其标准输出。查询超时或输出超限不丢弃已读变更。
- 每个窗口最多 64 个仓库，每个状态快照按路径分段持有前缀索引，节点数受原有 4 MiB 状态输出与忽略项预算限制。目录取路径在前的可传播记录，不按冲突严重度排序。固定版基于已解析的子节点汇总，复杂混合目录可能因加载顺序而异。调色板每份配置只缓存最近一个主题，无新轮询。
- 普通 Windows Release 空窗 mem-probe 每秒一次，共 30 次。进程树 Private Bytes 峰值 230.7 MiB，尾部 40% 中位 218.7 MiB。#620 为 221.7 MiB，历史空窗 189.9 MiB。未测大仓库索引峰值。

## 本地门禁

GitNexus 对状态快照、工作台、Git 输出及主题路径提示高风险。首轮 FS-07 在三个组件变体中因全局 M 断言同时命中树和标签而失败，修正为逐处核对和恢复后检查。复核活动栏按可见仓库汇总后更新过滤条件。新增忽略项查询使输出面板中的旧失败行移出可见区域，[输出测试](../../../app/test/parity_git_20_output_test.dart)改为按序号滚动至该行，再核对原文、脱敏导出和重试。该文件单跑三项通过。最终 cargo fmt --check、核心构建、cargo test --workspace、cargo clippy --workspace --all-targets -- -D warnings、flutter analyze、flutter test、bash init.sh 均通过。Rust 297 通过、31 忽略。Flutter 清单核对全部 537 个文件，串行组 137 通过，语言服务组并发 3 通过 64 项，其余五组并发 6 通过 587、746、715、499、657 项，共 3,405 通过、13 跳过。

## 未验证

Linux 与 macOS 实机、对齐字体和 DPI 的像素差分、独立只读磁盘或权限故障、超大忽略集合和异常退出、跨窗口恢复、IME、多视图撤销、完整图标回退及子模块专用装饰未验证。Windows 上的 TargetPlatform 变体仅为组件验证。没有据此结清 P06、GIT-02 或 #710。
