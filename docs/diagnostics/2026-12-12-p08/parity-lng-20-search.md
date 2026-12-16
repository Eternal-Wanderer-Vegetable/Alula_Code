# parity-lng-20-search · search-result 与 Search Editor（#466）

## 固定版分工

Windows x64，固定 [Code-OSS 4bda7217 / search-result 10.0.0](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/search-result)。在已有桌面编译产物的参考检出上执行 `node tools/vscode-parity/parity-lng-20-search.cjs <检出目录>`。探针检查 HEAD 和清单，通过记录调用的 vscode API 执行 out/extension.js 的 activate 及四个提供器，见 E:/temp/alula466/activate.log。未启动 Electron 和浏览器入口。

- 清单只贡献 languages、grammars、configurationDefaults。onLanguage:search-result 激活，别名 Search Result，扩展名 .code-search，作用域 text.searchResult，默认 editor.lineNumbers 为 off。支持虚拟和非信任工作区。语言关联与语法资产已随包交付，本次启用 Rust TextMate 根及编辑器视图读取，保留现有 ABI 和文档大小预算。
- src/extension.ts 与激活探针均为 **0 条独立命令**，无独立菜单、键位或 AI 接入。编辑器通用命令消费四个 exclusive 语言提供器。工作台核心继续负责 [#118](../2026-12-07-p06/issue-118-search-editor-file.md) 的 search.action.openNewEditorFromView、保存、重开、位置选择，以及 [#119](../2026-12-07-p06/issue-119-search-editor-rerun.md) 的 search.action.openNewEditor、search.action.openEditor、search.action.openNewEditorToSide、search.action.focusQueryEditorWidget 和 rerunSearchEditorSearch。无新增命令注册。

## 夹具与实测

复用 tools/vscode-parity/fixtures/src-12/search-editor.json。中文文件名，before、prefix Needle😀、next suffix、after 四行，CRLF，跨行正则。探针与 LNG-20 新测试使用相同正文及两行简化查询头。工作台落盘用 UTF-8 BOM，定义位置使用从零开始的 UTF-16 坐标。

| 场景 | 预期和观察 |
|---|---|
| 实际搜索、取消保存、保存、关闭重开 | SRC-12 调用真实 rg 并逐字核对序列化结果。重开是 search-result，隐藏行号，输入控件收到 text.searchResult 的实际 Token 栈，文件标题的链接指向样本，正文无文件标题链接。原有位置选择跨行选区 [14,27) |
| 文件符号 | workbench.action.gotoSymbol 可见 样本.txt。固定版符号从第 5 行标题直到第 8 行最后一个匹配结尾，不延伸到末尾上下文 |
| 补全 | 前四行入口，前五行排除已有 Query、Flags 等指令。实打 # 插入 Including，无重复井号。Flags 排除已用 RegExp，插入 CaseSensitive 并撤销。第五行之后没有此补全。短头部也可编辑 |
| 定义 | editor.action.revealDefinition 作用于文件标题时速览仅列源行 1、2。第 7 行第 20 列转到源行 1 第 15 列，验证 Emoji 后的光标。单测覆盖省略段前后的源列与失效，省略段内部不跳转。数字前缀定位行首 |
| 文档链接 | 标题含冒号，范围第 5 行 [0,7)，editor.action.openLink 打开实际源文件。支持现有根标签路径、上游「根 • 路径」和单根相对路径 |
| 前缀装饰 | 固定版 RESULT_LINE_REGEX 捕获两个空格，isContext 与单空格比较，激活时实测 0 淡化、4 加粗。按此结果保留两类前缀加粗。语法作用域仍区分 matchLinePrefix 和 contextLinePrefix |
| 无效路径、过期、空结果 | ../missing.txt、已改变的行文本、No Results 分别提示无法定位、匹配过期、未找到，保留原文。三组均重搜到样本、撤销恢复原结果，磁盘原件不变。源验证先读打开缓冲，否则在工作线程解码磁盘版本，守卫过期请求 |

复测先执行 `cargo test -p editor-lang --test search_result`、`bash scripts/build_core.sh`，再在 app 运行 `flutter test --no-pub --concurrency=1 test/parity_lng_20_search_workbench_test.dart test/parity_src_12_editor_test.dart test/parity_src_13_editor_rerun_test.dart`。独立 Rust 语法用例通过（grammar.log），9 个新用例通过，联合 SRC-11、12、13、语法、符号、补全和配置测试共 36/36（regressions.log）。

## 资源与未验证项

语法根由 editor-lang 按需编译一次，沿用原有单文档缓存和有界视图。标题链接按行读取，符号与定义按请求解析，上限 2 Mi UTF-16、16384 个文件及行记录、512 个符号或跳转结果。磁盘源文件先检查 8 MiB 上限。联合运行由 mem-probe tree 监测测试进程树，按 PID 去重 279 次采样峰值 381.5 MiB 私有字节，退出后剩余 0（memory.json）。此为含 Flutter 测试框架的负载，不能与 docs/baselines/2026-10-26/alula-w2-empty.md 空窗口或 #118 的 Dart AOT 测量直接比较。

本地导航限制在工作区根内的文件路径，空窗用已保存搜索文档的父目录。未覆盖 settings、untitled、家目录、外部 URI、虚拟文件系统或跨根同名歧义的完整矩阵。未验证 Linux/macOS 原生桌面、IME、像素、故障压力和全部嵌入语法。P08 阶段状态保留。

## Linux 运行器依赖

[首轮 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49732189373) 的分片 0 在三个重搜恢复用例超时，同批 SRC-03 的 ripgrep 探测明确跳过。CI 原先未提供 rg，夹具目录也没有 Git 仓库可回退。Flutter 分片增加按需安装和版本检查，保留所有断言，支持轮转分片后继续执行真实重搜。通过 YAML 结构对比确认仅增加该步骤，本机执行 Bash 语法与已有 rg 的分支。实际 Linux 安装与回归以修复提交上的 GitHub CI 为准。

[第二轮 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49734644028) 的三个恢复场景通过。启用 rg 后 SRC-06 的边界测试读到 2 个文件共 500 个匹配。Windows 临时将 rg --json 启动推迟 700 ms，确认 limits.txt 的 499 次之外，session.json 持久化查询贡献了第 500 次（delay6.log）。测试改用单独的 workspace 子目录，布局、会话和按键文件保留在父目录。相同延迟下三次只搜到 limits.txt（499、500、501），详见 after6.log。提交前移除诊断日志和延迟，保留原断言。

## 提交前验证

Windows x64 首轮 Clippy 指出新测试用 to_string 进行比较的分配，改用直接比较。重跑 cargo fmt --check、cargo test --workspace、Clippy 全目标 -D warnings、build_core、flutter analyze 和 bash init.sh 均通过。Flutter 单独跑四项 TS 用例，其余 502 个文件分四批，合计 3251 通过、10 跳过。见 E:/temp/alula466 下 initial.log、build.log、analyze-final.log、final.log、remaining0.log 至 remaining3.log、harness.log（100/100）与 GitNexus graph.json。

SRC-06 隔离后的完整门禁同样通过（3251 通过、10 跳过）。第三批首次运行已有 TS 组织导入的 timeout 场景未等到保存快照，见 remaining2-first-pass.log。保留断言，以并发 4 重跑全批得到 966 通过、1 跳过。
