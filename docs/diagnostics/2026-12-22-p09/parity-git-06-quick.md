# parity-git-06-quick · 编辑器行号栏的 Git 增删改（#632）

2026-12-22，main `2da792ec`，Windows x64。Code - OSS 1.145.0 Development、Alula Windows Release（Flutter 3.50.3，ABI 123）和 Git 2.56.0.windows.3。两端使用独立配置、相同字节的仓库夹具。[完整数据](quick-observations.json)保留固定版的编辑器、行号和 DOM 类名，Alula 的滚动位置、可见行、标记与颜色，以及结束时两端一致的 HEAD、索引、工作树内容哈希。

## 固定版入口和实现范围

| 原子项 | 条件与行为 |
| --- | --- |
| [Git 两个 Quick Diff 提供者](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/quickDiffProvider.ts) | 以索引和当前编辑器文本为主比较，有已暂存修改时再比较 HEAD 和当前文本。次级差异与主差异相交或相邻时[跳过次级标记](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/quickDiffDecorator.ts#L129-L194)。 |
| [scm.diffDecorations](../2026-10-27-p00/atomic-contributions.json#L979956) | 默认 all，gutter 也显示。none、minimap、overview 不在行号栏绘制并撤销本视图的任务。其他绘制位置不在本票范围。 |
| [GutterWidth](../2026-10-27-p00/atomic-contributions.json#L980116)、[GutterVisibility](../2026-10-27-p00/atomic-contributions.json#L980276)、[GutterPattern](../2026-10-27-p00/atomic-contributions.json#L980590) | [设置定义](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scm.contribution.ts#L172-L240)规定宽 1 至 5，默认 3。默认常显，hover 仅悬停时显示。新增默认实线，修改默认斜纹，删除在前一行底边画三角，首行删除锚定第 1 行。使用主题中的 editorGutter 各主次颜色。 |
| [IgnoreTrimWhitespace](../2026-10-27-p00/atomic-contributions.json#L980746) | 默认 false，true 忽略首尾空白，inherit 使用文档语言对应的 diffEditor.ignoreTrimWhitespace。 |
| [GutterAction](../2026-10-27-p00/atomic-contributions.json#L980433) | 本票只接入装饰。未实现点击打开 Quick Diff 控件，既有折叠交互保留。 |

[异步计算](../../../app/lib/git/git_quick_diff.dart)每个挂载的编辑器视图仅保留一组索引和可选 HEAD 基准、一张当前行表、一个在途比较及一个待处理版本。220 ms 合并连续输入。文档版本变化复用基准，仅对变化文档重算有界行差异，未逐条编辑复用 Myers 路径。滚动不发 Git 请求。仓库、快照、路径或启用状态变化时清空旧表，取消旧 Git 读取，忽略迟到结果。视图卸载时释放定时器和读取器，没有常驻轮询。单个 Git 版本 512 KiB，文档 524,288 UTF-16 单元，每侧最多 8,192 行。超预算、不可读、二进制、冲突、未跟踪文件不显示整页猜测。

[行号绘制器](../../../app/lib/editor/editor_rendering.dart)沿用每个输入窗口的起始行、当前文本布局、折叠行与滚动偏移，按文档行号查表并在行号栏裁切。[绘制规则](../../../app/lib/editor/editor_quick_diff.dart)由编辑器使用，Git 读取和状态不进入 Rust 编辑核心。

## 可复测夹具

1. main 分支，core.autocrlf=false。main.txt 为 UTF-8 BOM、CRLF，不带末尾换行。依次写入 line 1 至 line 100。first.txt 为 head、body、tail 三行，empty.txt 只有 gone，blank.txt 零字节。全部提交。
2. 仅替换主文件第 2 行为 index 并暂存。随后把原第 9 行改为「中😀e\u0301」，原第 15 行前加两个空格、末尾加三个空格，原第 85 行改为 far。删除原第 12 行，在第 5 行后插入 insert。另删除 first.txt 首行，清空 empty.txt，向 blank.txt 写入 new。
3. 固定版测试扩展打开主文件并执行下表操作，在各步骤等待刷新后读取工作台行号节点、dirty-diff 图元和活动视口。Alula 的隔离 Release 入口挂载 WorkbenchPage，经 SCM 打开工作文件，改变输入框内容、执行撤销、写入用户配置和分屏。用同一个画布布局的逻辑行和偏移计算可见行，保存实际截图。
4. 右侧滚至第 85 行可见。关闭分屏，暂存 main.txt 并刷新 Git，固定版另做关闭重开。随后关闭装饰，再恢复 all 并打开三个边界文件。比较可见行号、标记类型和是否次级。数据中 visibleMarkers 三列依次为行号、类型、是否次级。
5. 运行 `bash scripts/build_core.sh`，在 app 下执行 `flutter test --no-pub test/parity_git_06_quick_test.dart`。[自动化](../../../app/test/parity_git_06_quick_test.dart)另用可控慢读取快速切换两个仓库的同名文件，确认取消回调、忽略过期结果、合并编辑、缓存基准和禁用后清空，并以真实 Git 核对共享分屏输入、撤销、暂存与宽度 5。

## 预期与实测

| 步骤 | 两端可见标记和差异 |
| --- | --- |
| [初始](alula-git-quick-initial.png) | 次级修改第 2 行。主标记为第 6 行新增、第 10 行修改、第 12 行删除、第 15 行空白修改。第 85 行在当前视口外。 |
| [未保存](alula-git-quick-dirty.png) 与撤销 | 第 4 行替换为 unsaved 后增加第 4 行主修改标记。撤销后逐项恢复初始读数。 |
| 忽略空白 | 设 true 后第 15 行标记消失，其他不变。复原 false 后重新显示。 |
| [分屏](alula-git-quick-split.png) | 两端顶部窗格的标记与初始相同，底部窗格仅显示第 85 行主修改标记。Alula 的可见行为 1–30 和 71–100，固定版 DOM 含部分可见行，为 1–42 和 64–100。 |
| [整文件暂存后](alula-git-quick-staged.png) | Alula 刷新后全部变为次级。固定版执行 git.stage、git.refresh 并等待后，已打开窗口仍显示初始主次分类。关闭并重新打开后可见标记全部变为次级，与 Alula 相同。未将重开结果算作即时一致。 |
| [关闭装饰](alula-git-quick-off.png) | 两端均无标记。 |
| [首行删除](alula-git-quick-first.png)、[清空文件](alula-git-quick-empty.png)、向空文件添加一行 | 首行删除标记在第 1 行。其余两组均显示第 1 行主修改标记。 |

## 采样与未验证项

- 普通 Release 空窗 mem-probe 30 秒、每秒一次。进程树 Private Bytes 峰值 233.9 MiB，末段 40% 中位数 220.4 MiB。#631 为 221.0 MiB，历史空窗参考 189.9 MiB。启动日志提示 media_kit 媒体库缺失。未测媒体功能和长时间多文档压力。
- Windows 实测对齐行号与类型，未统一窗口高度、主题与字体做逐像素 golden。未验证 Linux/macOS 原生桌面、所有缩放比例、物理悬停、IME、极长折行和复杂折叠组合。仓库竞态为受控异步组件测试，未覆盖多仓实机切换的全部时序。暂存侧 HEAD 比较限常规修改文件，复杂改名、符号链接、过滤器与其他提供者未做完整对照。历史 P06 缺口与阶段审查 #710 保留。
