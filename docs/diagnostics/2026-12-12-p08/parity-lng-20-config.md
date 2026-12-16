# parity-lng-20-config · 配置辅助包动态编辑（#465）

## 固定版与复测入口

Windows x64。参考 [Code-OSS 4bda7217 的 configuration-editing 10.0.0](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/configuration-editing)。在含该提交及该包编译产物 out、jsonc-parser 依赖的检出目录上运行 `node tools/vscode-parity/export-lng-20-config.cjs <检出目录>`，脚本先校验 HEAD。用记录调用的 API 执行桌面 JS 入口、查询实际提供器并生成 configuration_proposals.g.dart。API 中的语言、上下文键和扩展列表是可控夹具，未启动 Electron 或真实扩展宿主。输出在本机 E:/temp/alula465/activate.log。

清单激活为 onLanguage:json、onLanguage:jsonc、onProfile、onProfile:github。清单贡献只有 languages 和 28 个 jsonValidation 条目，原有文件关联与静态 Schema 见 LNG-14、CFG-04，不重复注册。没有新增命令、菜单、快捷键、配置开关或 AI 依赖。模块装载注册一项符号提供器，激活注册七项补全和一个 github 配置内容处理器。后者沿用 P07 配置导入导出，本次未连接 GitHub。

## 动态提供器与观察结果

先在根目录执行 `bash scripts/build_core.sh`，再到 app 执行 `flutter test --no-pub --concurrency=1 test/parity_lng_20_config_workbench_test.dart`。对照 src/configurationEditingMain.ts、settingsDocumentHelper.ts、extensionsProposals.ts 与测试的同名文件夹具。竖线为插入点。无额外触发字符。工作台用 editor.completion，设置专用入口沿用 QuickInput，普通入口沿用建议列表。与 Schema 同名或 JSON 引号包装的同名候选保留动态项。

| 注册与条件 | 预期及实测 |
|---|---|
| settings.json，JSONC | window.title 的 21 个变量、workbench.editor.label.patterns 的 4 个变量。双根 left/.vscode 中将 `${active\|XX}` 整体改为 `${activeEditorShort}`，前置 Emoji 不变 |
| 同一设置提供器 | files.associations 新键 2 个片段，值来自已注册的语言。files.defaultLanguage 加 activeEditorLanguage。多语言覆盖仅在第二段起替换当前方括号，排除其他段已选的语言。files.exclude、search.exclude、explorer.autoRevealExclude 共用新键 6 项、值 2 项。remote.portsAttributes 3 项 |
| 同一设置提供器 | settingsSync.ignoredExtensions 与 remote.extensionKind 包含内置项，按数组或对象已有 ID 排除，空白远程键带 ui 后缀 |
| extensions.json，按文件名 | recommendations 数组元素替换包括双引号。空窗实测插入已安装的 ms-vscode.js-debug。排除 vscode. 前缀及 Microsoft.vscode-markdown、已列 ID 和重复项，候选耗尽给 Example |
| *.code-workspace，按文件名 | 只在 extensions.recommendations 走上述推荐清单，夹具已列 example.b 时只给 example.a |
| launch.json，JSONC | 双根 left/.vscode 实测 program 字符串中的 `${fi\|XX}` 替换为 `${fileBasename}`，对应 17 个变量。属性名及 JSON 模式无该提供器 |
| tasks.json，JSONC | 无工作区、普通目录的同名文件同样得到 17 项，command 字符串同上替换。单测 `{"command":"${fi\|le}"}` 覆盖 UTF-16 [12,19)，闭合括号之后另起插入点。other.json 无候选。文件名匹配与任务 Schema 的路径判定各自独立 |
| *.code-workspace，JSONC | 顶层 tasks、launch 内的字符串值共用上述 17 项，settings 分支无变量。不生成上游未提供的按根枚举项，不执行命令 |
| keybindings.json 的 JSONC 与 package.json 的 JSON 共用一个上下文提供器 | 前者数组项的 when，后者 contributes 下 menus、views 各组的数组项、viewsWelcome 数组项和 keybindings 对象或数组项的 when。按本地实时上下文键名、类型建议，不读取值。editorTextFocus 插入与替换范围分别为 [10,12)、[10,25)。实测未知 missing.command 不变，command 和 contributes.commands.enablement 不注册该补全 |
| Launch Targets，JSONC launch.json | 工作台执行 workbench.action.gotoSymbol 可见 😀 Run。按对象范围取 name，跳过未闭合或无名项，避免沿用上一项的名字。单测核对 CRLF 后第二行偏移 |

工作台五组逐一检查唯一可见候选、应用后 Rust 全文、一次 undo 恢复和带 BOM 的原始磁盘字节不变。首轮修正测试的闭括号位置、文件名内同前缀和可见候选假设。专项 6/6 通过。与 LNG-06、LNG-14、LNG-20 npm 和 ext、CFG-04、符号和建议单测联合运行 55/55 通过，见 regressions.log。未宣称所有模板逐条完成 UI 插入。

## 资源与边界

按请求解析，上限 256 Ki UTF-16 单元，最多 512 个候选或目标。仅需要扩展清单时异步读当前配置，工作区或配置切换和文档过期丢弃结果。无新增驻留服务。联合回归时用 mem-probe tree 观察当前检出的 JSON 和 Markdown Node 服务，按 PID 去重 227 次采样峰值 197.2 MiB 私有字节，结束残留 0（memory.json）。与 docs/baselines/2026-10-26/alula-w2-empty.md 的空窗整机进程树口径不同，不能据此做优化比例推断。

本地上下文键集随工作台注册变化，未覆盖外部扩展宿主的全部描述。未验证真实 GitHub、浏览器入口、Linux/macOS 原生交互、像素差、IME、压力故障或完整多视图矩阵。P08 总项保持原状态。

## 提交前验证

Windows x64 的 cargo fmt --check、cargo test --workspace、Clippy 全目标 -D warnings、build_core、flutter analyze 与 bash init.sh 全部通过。见 E:/temp/alula465 下 build.log、analyze-final.log、final.log。Flutter 先隔离四个 TS 用例，其余 501 个文件分四批运行，共 3242 通过、10 跳过，详见 remaining0.log 至 remaining3.log。仓库检查见 harness.log（100/100）和 GitNexus graph.json。
