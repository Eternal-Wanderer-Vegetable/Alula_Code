# parity-lng-20-refmap · references-view 命令核销（#467）

## 固定版清单和运行时

[Code-OSS 4bda7217 的 references-view](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/references-view)。在有编译产物的参考检出上运行 `node tools/vscode-parity/parity-lng-20-refmap.cjs <检出目录> --check`。探针核对 HEAD、执行桌面入口、模拟设置变更，记录注册和注销。API 由测试提供，树数据来自后述工作台测试。精确的 ID、when、enablement、分组、排序、键位和运行时集合在[逐项清单](../../../tools/vscode-parity/fixtures/lng-20-refmap.json)。输出见 E:/temp/alula467/activate.log。

- 21/21 个清单命令在 Alula 注册并有执行用例，清单 ID 遗漏 0、重复 0。40/40 个菜单声明核对条件，编辑器 4、视图标题 7、树项 15、面板 14。面板内 9 项为 never，另 5 项取决于状态。没有声明面板条件的条目不推断为 never。4/4 个快捷键有解析测试。计数只覆盖命令及条件，不作像素、原生键盘和扩展宿主全量验收。
- 默认 peek 下激活 23 项，除 21 项还有旧别名 references-view.find 和内部 _references-view.showHistoryItem。前者走查引用，后者接受历史项或当前历史序号，回到记录位置，不发起重查。references.preferredLocation 为 view 时再注册 editor.action.showReferences，实测为 24 项，切回时上游注销回到 23。Alula 两种配置独立启动比对。按位置传当前文档文件 URI、零起点 UTF-16 位置、Location 数组，实测在 Emoji 后选择 Task 并存历史。保留现有 CodeLens 路由。references-view.tree.focus 属工作台视图入口，单列，不计入 21。
- 负例按独立条件计数。空窗无历史且无提供器时，4 个编辑器菜单、7 个标题项、15 个树项和 14 个有条件面板项共 40 项条件均不满足，4 个键位没有树命令可执行。9 个 never 项有效树下仍隐藏。空结果关闭 next/prev，缺少类型提供器时类型命令禁用，直接调用引用和调用层级会展示无提供器提示。清单命令归属未决 0。未满足条件不计作成功执行。

## 工作台逐项矩阵

以下命令省略 references-view. 前缀。无参数默认使用当前编辑器或树选择。行内和右键动作都以所在行作为对象。R 为 parity_lng_19_refview_workbench_test，C 为 parity_lng_19_calls_workbench_test，T 为 parity_lng_19_types_workbench_test，M 为 parity_lng_20_refmap_workbench_test。均位于 app/test，扩展名 .dart。焦点列描述工作台预期与观察，命令完成时的焦点行为通过选区、键盘后续动作、树或选择器检查，未逐项测量操作系统焦点。

| 命令 | 入口、条件、参数或键位 | 结果和焦点 | 证据 |
|---|---|---|---|
| findReferences | 编辑器和面板，引用提供器，Shift+Alt+F12 | 真实 TS 两文件四处，树获焦。缺提供器时直接执行保留树提示 | R M |
| findImplementations | 编辑器有实现提供器，面板，当前光标 | TS 一处实现，侧栏，source 为 vscode.executeImplementationProvider | R |
| clearHistory | 无结果有历史时标题，活动无结果时面板 | 清除工作区历史，树回到初始空态 | R C M |
| clear | 有结果时标题及面板，查找中可取消 | 取消旧请求，迟到结果不再写入。层级树回历史 | R C T |
| refresh | 有结果时标题及面板 | 以原文件、位置和方向重查，树重建 | R C T |
| pickFromHistory | 活动视图面板、历史按钮 | 选择器选项回树重查，无历史时保留空树 | R M |
| removeReferenceItem | 文件或引用项，行内、右键、Delete | 移除当前行或组，树保留其余结果，磁盘不变 | R |
| copy | 文件或引用项右键，Ctrl/Cmd+C | 剪贴板行列与文本，树选择不变 | R |
| copyAll | 文件或引用项右键 | 按文件分组复制所有结果，保留树 | R |
| copyPath | 仅文件项右键 | 复制文件路径，子项菜单隐藏此项 | R |
| refind | 历史项行内及右键，接受具体项。无参支持最近一次 | 以保存锚点重新请求，焦点回结果树 | R C T |
| showCallHierarchy | 调用提供器编辑器菜单，面板，Shift+Alt+H | TS 传入树获焦，支持递归与分页。缺提供器显示提示 | C |
| showOutgoingCalls | 传入树标题或调用子项右键 | 标题保留根，右键以选中项重建传出树，调用点可精确打开 | C |
| showIncomingCalls | 传出树标题或调用子项右键 | 传入树恢复展开页，保持树交互 | C |
| removeCallItem | 调用项行内、右键、Delete | 移除递归子项，保留另一条边和源文件 | C |
| next | F4，有结果且 canNavigate | 引用或层级移动至下一项，打开源选区，树保留 | R C T |
| prev | Shift+F4，同上 | 从目标回上一个结果，打开源选区 | R C T |
| showTypeHierarchy | 类型提供器编辑器菜单和面板 | 真实 clangd 双根同名 Twin 分开，默认子类型树 | T |
| showSupertypes | 非父类型树标题或类型子项右键 | 树显示 Interface 和 Base，原光标不动 | T |
| showSubtypes | 非子类型树标题或类型子项右键 | 子类型树恢复 Leaf 的展开状态 | T |
| removeTypeItem | 类型项行内、右键、Delete | 移除一个 Twin，保留另一个及 Leaf，打开正确源文件 | T |

## 取舍与复测

上游 src/tree.ts、navigation.ts、references/index.ts、calls/index.ts 和 types/index.ts 共享 references-view.tree。Alula 复用 LNG-19 侧栏和已注册命令。原有 editor.showCallHierarchy 和随附包共用 Shift+Alt+H，避免同上下文重复分派，编辑器焦点默认沿用 #23 速览，view 首选项下开侧栏，已展开层级时保留方向切换。此分流是本地兼容决策。F4 和 Shift+F4 同时要求树可导航。方向命令的标题只显示相反方向，右键可基于子项重建根。额外限制空树移除、无类型能力和无根方向操作，避免作用到其他树。

未验证真实 Electron 的键位仲裁、原生 Linux/macOS 键盘和像素、跨文件第三方 API、动态扩展装卸、历史锚点跨编辑漂移、多视图故障及压力矩阵。未增加永久活动栏图标或扩展宿主 API。仅记录固定版激活返回的 getInput 和 setInput 接口。现有提供器探测以可用的 TS 或已附加 LSP 为准，未逐一验证每个外部 LSP 的引用与实现能力。

Windows x64 先执行 `bash scripts/build_core.sh`，在 app 运行 `flutter test --no-pub --concurrency=1 test/parity_lng_20_refmap_workbench_test.dart test/parity_lng_19_refview_workbench_test.dart test/parity_lng_19_calls_workbench_test.dart test/parity_lng_19_types_workbench_test.dart test/keybindings_test.dart test/call_hierarchy_test.dart test/parity_lng_08_references_workbench_test.dart`。设置 ALULA_TEST_CLANGD 指向本地 clangd 20.1.8 并使用已安装的 TS SDK。联合回归 74/74 通过，包含真实 TS、真实 clangd、无提供器及注入延迟场景（regressions.log）。初测发现带参数处理遮蔽无参数 refind，修复后两条路径均验证。

复用每工作台最多 32 项历史，仅保存路径、方向、词和位置。工作区切换清空，不驻留缓冲、轮询或新增进程。对联合测试的 TS 与 clangd 服务使用 mem-probe tree，80 次采样按 PID 去重的私有字节峰值 230.9 MiB，结束残留 0（memory.json）。不同于 docs/baselines/2026-10-26/alula-w2-empty.md 的空窗整树口径。

## 提交前验证

Windows x64 的 cargo fmt --check、cargo test --workspace、Clippy 全目标 -D warnings、build_core、flutter analyze、bash init.sh 均通过。Flutter 单独执行 4 个 TS 用例，另外 503 个文件分四批，合计 3255 通过、9 跳过。首批的输入格式化和第三批的 FS-07 Git 装饰两个平台变体首次未等到预期结果，降低并发重跑两批均通过，未改动这些用例。见 E:/temp/alula467 下 build.log、analyze-final.log、final.log、remaining0.log 至 remaining3.log、remaining0-first-pass.log、remaining2-first-pass.log、harness.log（100/100）和 GitNexus graph.json。
