# #673 · 识别文本冲突标记并在冲突之间导航

Windows x64、Git 2.56.0.windows.3、Flutter 3.50.3。将 `$ref` 指向已准备 TypeScript 的 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。从仓库根目录执行以下命令。

~~~powershell
node tools/vscode-parity/fixtures/git-15/markers.cjs $ref
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_15_markers_test.dart test/parity_git_15_markers_ui_test.dart test/parity_git_15_decorations_test.dart test/editor_rendering_test.dart test/parity_lng_09_lens_workbench_test.dart test/parity_lng_11_tsdecor_workbench_test.dart test/text_diff_test.dart test/editor_inline_overlay_test.dart
~~~

## 固定版入口和预期

[对照夹具](../../../tools/vscode-parity/fixtures/git-15/markers.cjs) 执行 `extensions/merge-conflict` 的 TypeScript，含文档跟踪、解析、命令、装饰和 CodeLens。文档位置使用固定版扩展宿主的 Position、Range、Selection 与文档行实现。窗口、配置和命令宿主使用替身。以下断言已通过。

| 入口 | 可观察行为 |
| --- | --- |
| `src/mergeConflictParser.ts`、`src/documentTracker.ts` | 首列起始、祖先、结束标记，首个整行 `=======` 分隔。内容含末换行，着色范围排除该换行。未闭合又遇起点时停止扫描，保留此前的完整块。无需 Git 仓库。 |
| `src/commandHandler.ts`、`package.json` | `merge-conflict.previous` 和 `merge-conflict.next` 从选区活动端跳过当前块，首尾循环，折叠到目标起点。无默认快捷键。相邻块共享端点时，两块都含光标，当前块取先出现的一块。 |
| `src/mergeDecorator.ts`、`src/services.ts` | 当前、祖先、传入各有标题和内容色，首尾行追加说明，分隔行仅边框，右侧标出非空内容。`merge-conflict.decorators.enabled` 独立控制装饰。 |
| `src/codelensProvider.ts` | `mergeConflictsCount` 对应当前文档块数。每块依次呈现采纳当前、传入、双方及比较四个 CodeLens。`merge-conflict.codeLens.enabled` 和全局 `editor.codeLens` 控制显示。 |

## Alula 复测

- [范围测试](../../../app/test/parity_git_15_markers_test.dart) 核对中文、代理对、CRLF、无末换行、空侧、多祖先、首列判定、残缺和嵌套标记、当前块、共端点和循环。使用 Rust 文档提供的 UTF-16 快照，分屏共用该版本的区间，同一文件只保留一版。切换或改写后，CodeLens 在执行前核对编辑器、版本、区块和当前动作列表。
- [工作台测试](../../../app/test/parity_git_15_markers_ui_test.dart) 加载 UTF-8 BOM、CRLF 的普通文件，在同仓库用两个分支改写同一行制造真实冲突。检查三平台默认键位表、用户 F9、标题栏、命令、活动选区、两个显示设置与全局开关。切换标签后块数 2 → 1 → 2。正文未编辑时均保持干净，文件字节、索引和三个冲突阶段不变。另在仓库外编辑未保存内容，块数变为 1，旧动作返回 false，导航后保留脏状态和新正文。
- [绘图测试](../../../app/test/parity_git_15_decorations_test.dart) 用记录画布核对整行填充、边框、CRLF 尾部、后缀次数、裁切、普通字形背景和概览范围。颜色由完整注册表按主题和用户覆盖值解析，不依赖 SCM 启用状态。

## Windows 实机

在临时仓库 main 上提交 `导航 😀.txt` 和 `真实冲突.txt`。前者使用 UTF-8 BOM、CRLF，共 18 行，标准块位于 2–6 行，含祖先的块位于 8–14 行，第 15–18 行为空当前侧且文件末无换行。后者在 main、topic 分别改写第二行并提交，从 main 合并 topic 获得真实 UU。禁用自动保存，打开两份文件。

1. 普通文件从首行连续点两次向下，光标停在 [第 8 行首](git-markers/next2.png)。继续两次向下后点向上，停在 [第 15 行首](git-markers/previous.png)。三个标题上方均有独立的 CodeLens 行，空侧不填充。切换到 [真实冲突](git-markers/git-next.png)，点向下，光标停在第 2 行首。[读取关闭后保存的选区](git-markers/selection.json)，按编辑器内部 LF 口径核对折叠偏移 146、10。
2. 默认入口重新构建 Release，在另一份新仓库重复普通文件两次向下、切换、真实冲突一次向下。[保存选区](git-markers/standard-selection.json) 的 UTF-16 偏移为 70、10。对照[导航前](git-markers/baseline.json)和[导航后](git-markers/navigated.json)，两个文件 SHA-256、HEAD、MERGE_HEAD、合并基点、4 条逻辑索引记录及三个未合并阶段不变。SCM 仅标出真实冲突。
3. 系统 PrintWindow 只返回白屏。以上图片由临时入口调用相同的应用 main 后按需导出 Flutter 渲染层，采集代码未提交。标准和采集构建的 Rust DLL 与 app/native 一致。首次实测发现有文字的行不能用空行的换行符样式留出间距，现复用编辑器行间占位，保留换行字符的 UTF-16 位置。工作台测试还核对了前一行、按钮和冲突标题的实际边界。

标准构建空白工作区每秒采样一次，共 30 秒。[进程树 Private Bytes](git-markers/673-after.json) 峰值 229.0 MiB，尾段中位数 214.2 MiB，比[上次](git-removework/672-after.json)低 4.9 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 35.0 MiB。空载数据不代表大量冲突下的峰值。

14 项新增测试与既有编辑器、浮层、CodeLens、TypeScript 装饰和文本差分回归共 77 项通过。下列全量结果来自间距修正后从头运行的门禁。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 323 项通过、31 项忽略，Clippy 零警告，Flutter 3,644 项通过、13 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 23 个文件、87 个符号、0 条流程，本次 detect_changes 返回未标记 partial 或 truncated，本次汇总风险低。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与文档状态仍为极高风险，通用范围装饰为高风险。合并颜色解析函数未出现在变更符号列表中，编辑前另查其调用者 gitColorsFor 并在工作台实测。

## 差异和未验证项

- CodeLens 在本项中提供四个入口，命令处理器未注册时显示暂不可用提示。采纳写入属 #674，比较属 #675。独立的三方合并编辑器仍沿用原命令。
- 超过 2 Mi 个 UTF-16 码元、4,096 块或累计 4,096 个祖先上限时跳过整份解析，不发布截断范围。右侧概览按全文 UTF-16 偏移映射，折行或行长差异较大时与按行布局存在偏差。
- 固定版未启动完整桌面。未实测 Linux、macOS 桌面、远程虚拟文档、系统输入法候选框及超大文件持续输入延迟。
