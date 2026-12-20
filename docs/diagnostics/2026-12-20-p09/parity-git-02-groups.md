# parity-git-02-groups · SCM 资源分组（#619）

2026-12-20，基于 main `bcbb60fe`。本票接续 [#14 同路径两组](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/14)、[#617 状态刷新](parity-git-01-refresh.md)和 [#618 写入恢复](parity-git-20-lock.md)。两端运行于 Windows x64，Git 2.56.0.windows.3。参考为 Code - OSS 1.145.0 开发快照，Alula 使用 Flutter 3.50.3、ABI 123。

## 入口和规则

[固定版创建分组](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L1020-L1059)规定顺序和空组策略。[XY 分类](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L3207-L3256)先区分未跟踪和未合并，再按两列拆分。[标记及提示](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L60-L153)与[删除线](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L248-L281)按各组状态决定。对应 [Git 状态读取](../../../app/lib/git/git_cli.dart)、[分组及标记](../../../app/lib/git/git_resource.dart)、[列表交互](../../../app/lib/git/git_changes_list.dart)与[工作台](../../../app/lib/workbench/workbench_page.dart)。

| 资源组及 P00 行操作 | 规则与实际结果 |
| --- | --- |
| 合并更改 merge · [暂存](../2026-10-27-p00/atomic-contributions.json#L1463998) | DD、AU、UD、UA、DU、AA、UU 各出现一次，显示 ! 及冲突原因。DD、UD、DU 带删除线。空时隐藏。存在冲突时禁用提交，暂存前提示确认。 |
| 暂存的更改 index · [取消暂存](../2026-10-27-p00/atomic-contributions.json#L1466583) | 显示 X 列，使用 −。重命名以目标路径作为资源，副标题保留旧路径和新路径。[git.alwaysShowStagedChangesResourceGroup](../2026-10-27-p00/atomic-contributions.json#L1515980) 默认 false，设为 true 时保留计数为零的标题。 |
| 更改 workingTree · [暂存](../2026-10-27-p00/atomic-contributions.json#L1469873) | 保留空标题，显示 Y 列，使用 +。MM 的两行独立，MD 的索引行显示 M，磁盘行显示带删除线的 D。 |
| 未跟踪的更改 untracked · [暂存](../2026-10-27-p00/atomic-contributions.json#L1473398) | [git.untrackedChanges](../2026-10-27-p00/atomic-contributions.json#L1521425) 默认 mixed，将 U 放入更改组。separate 在末尾独立列出，空时隐藏。hidden 从查询到 UI 隐藏未跟踪资源，空态说明有过滤。 |

两项配置均按资源解析。与[固定版查询](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2830-L2845)对应，SCM 使用 `--untracked-files=all` 或 `--untracked-files=no`。mixed 和 separate 之间切换只重新分组，进入或退出 hidden 会核对状态。搜索的变更文件查询继续单独请求全部未跟踪路径。

## 夹具和复测

1. 在两座独立临时仓库中分别创建 initial 分支，提交 mm.txt、md.txt、uu.txt 和带前导短横线、中文、空格、ZWJ 与组合字符的文件。最后一份文件内容含 UTF-8 BOM、组合字符及 CRLF。分出 other，在两个分支各改 uu.txt 同一行并提交，合并得到 UU。暂存 mm.txt 和 md.txt 的修改，继续改前者、删除后者。用 git mv 重命名 Unicode 文件，新增 dir/new.txt。用 `git status --porcelain -uall`、`git ls-files -s` 和原始文件字节复核。
2. 固定版进入 SCM，使用内置 Git API v1 读取 mergeChanges、indexChanges、workingTreeChanges 和 untrackedChanges，切换设置后执行 git.refresh。Alula 在单独的 Release 验证入口加载 WorkbenchPage，关闭 git.autorefresh，记录分组标题、行键、路径、标记、提示及按钮。显式切换设置不需要用户再按刷新。
3. 依次切换 mixed、separate、hidden。在该临时夹具中将已跟踪文件及索引恢复到 HEAD，并退出合并状态，保留未跟踪文件，手动刷新。打开始终显示暂存组，恢复 separate，再删除夹具创建的 dir/new.txt，刷新后关闭始终显示。对比见[观测记录与哈希](groups-observations.json)。

| 状态 | 合并 / 暂存 / 工作区 / 未跟踪 | Alula 状态版本 |
| --- | --- | --- |
| [mixed](alula-git-groups-mixed.png) | 1 / 3 / 3 / 隐藏 | 1 |
| [separate](alula-git-groups-separate.png) | 1 / 3 / 2 / 1 | 1 |
| hidden | 1 / 3 / 2 / 隐藏 | 2 |
| 仅余隐藏文件 | 隐藏 / 隐藏 / 0 / 隐藏 | 3 |
| [始终显示暂存组](alula-git-groups-always.png) | 隐藏 / 0 / 0 / 隐藏 | 3 |
| [恢复 separate](alula-git-groups-restored.png) | 隐藏 / 0 / 0 / 1 | 4 |
| 干净，始终显示开启 | 隐藏 / 0 / 0 / 隐藏 | 5 |
| [干净，恢复默认空组](alula-git-groups-final.png) | 隐藏 / 隐藏 / 0 / 隐藏 | 5 |

八组观测共 21 次资源行出现。核对两端实际仓库、组、路径、重命名来源及 Git API 状态，按固定版源码映射预期标记和暂存方向，与 Alula 的实际控件逐行比对通过。空组标题依据固定版源码和 Alula 实测核对。两个夹具最终均为干净状态，重命名前后还原的文件字节完全一致。

构建核心后在 app 下运行 `flutter test --no-pub -j 1 test/parity_git_02_groups_test.dart test/git_changes_list_test.dart test/git_cli_test.dart`。共 49 项通过。[新增用例](../../../app/test/parity_git_02_groups_test.dart)验证七种冲突分类、同名文件在两个仓库的独立设置、过期菜单、焦点和多选锚点，另用真实 Git 验证取消冲突提示不写入。取消暂存 MM 后索引恢复 base，磁盘仍为 working。从工作区行暂存后索引变为 working，HEAD 与未合并路径不变。

## 本地门禁

初次编译时分组常量与 Dart 枚举内置 index 同名。GitNexus 未单独索引该常量，使用 Dart 分析器按语法节点核对及修正声明和四处引用。GitNexus 对列表、GitCli、GitStatusEntry、状态读取及设置更新给出高风险提示，复核了调用点、初始化、命令、搜索、状态更新和键盘路径。

最终 cargo fmt --check、核心构建、cargo test --workspace、cargo clippy --workspace --all-targets -- -D warnings、flutter analyze、flutter test、bash init.sh 均通过。Rust 296 通过、31 忽略。Flutter 测试清单覆盖全部 535 个文件，串行组 131 通过，语言服务组并发 3 通过 64 项，其他五组并发 6 通过 587、746、715、499、657 项，共 3,399 通过、13 跳过。

## 资源和差异

- 列表仅保留当前仓库的可见布局，行定位按组和路径索引。输入受 Git 读取 4 MiB 上限约束，每条记录最多产生两行、总计最多四个标题。列表切换或销毁后释放旧布局，不新增轮询。普通 Release 空窗用 mem-probe 按秒采样 30 秒，进程树 Private Bytes 峰值 229.1 MiB、尾部 40% 中位 214.1 MiB。#618 为 218.7 MiB，历史空窗 189.9 MiB。单次空窗不能说明大仓库资源峰值。
- 固定版[按冲突类型处理暂存](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L1538-L1569)。本票统一确认按磁盘状态暂存，保留原差异入口。不会自动选择删除冲突的保留方。没有验证全部上下文菜单、合并编辑器、精确重命名差异、主题图标回退、批量和块级操作。
- Linux、macOS 实机，双端相同字体、DPI 和主题下的像素差分，固定版真实键鼠焦点轨迹，跨文档多视图、IME、撤销及压力故障场景仍未验证。实际冲突仓库采用 UU，其他六类使用合成 XY 单测。本票不结清 GIT-02 或阶段审查。
