# parity-lng-20-ext · #464

[固定版 extension-editing 10.0.0](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/extension-editing) · P08 清单编辑。本次没有安装、管理或运行第三方扩展，P13 的运行时权限和生命周期不在本项中。

## 贡献和实际注册

固定版声明 onLanguage:json 和 onLanguage:markdown，.vscodeignore 走 ignore。无独立命令、专属快捷键、菜单或设置。实测使用编译后的 out/extensionEditingMain.js 与 out/extensionEditingBrowserMain.js，分别调用 activate，在本地模拟 vscode.languages 注册接口、workspace 事件和诊断收集，记录方法与 selector 后 dispose。结果见 Windows x64 `E:/temp/alula464/activate.cjs` 与 `activate.log`，未运行完整上游扩展宿主。

| 上游注册与文件 | 桌面 / 浏览器 | 当前入口与实测 |
| --- | --- | --- |
| registerCompletionItemProvider，package.json | 有 / 有 | configurationDefaults 给出语言片段和语言 ID。工作台把 [ja] 替换到右引号并能单步撤销 |
| registerCodeActionsProvider，package.json | 有 / 无 | 按诊断范围生成 Remove activation event，进入工作区编辑预览，应用后重新诊断并可撤销 |
| registerDefinitionProvider，package.json | 有 / 有 | %title% 定位同目录 package.nls.json 顶层键。缺失文件返回空，工作台命中 Emoji 后的 UTF-16 位置 |
| registerDefinitionProvider，package.nls.json | 有 / 有 | 只认顶层属性名，返回本地声明 |
| registerReferenceProvider，package.nls.json | 有 / 有 | 在同目录 package.json 精确匹配字符串值，实测两处，含声明为三处 |
| registerReferenceProvider，package.json | 有 / 有 | 同一引用收集器，支持 includeDeclaration，读取已打开 NLS 文档优先于磁盘 |
| extension-editing 诊断集合与 **/package.json 监听 | 有 / 无 | JSON 改动后重新发布。Markdown 监听同目录清单创建、修改与删除，关文档或关服务释放 |

静态关联依据清单注册五组。package.json 的 vscode-extensions Schema 与 npm Schema 并存。其余按 *language-configuration.json、*icon-theme.json 排除 *product-icon-theme.json、*product-icon-theme.json、*color-theme.json 匹配。配置和主题实测分别给出 brackets、folder、iconDefinitions、tokenColors，产品图标不提供 folder。普通 npm 文件也按文件名匹配 Schema 和提供器，只有字符串类型 engines.vscode 才启用扩展专属检查。

## 来源与边界

[导出工具](../../../tools/vscode-parity/export-lng-20-extension-schemas.mjs) 对固定提交校验后用其 esbuild 及 Playwright 执行注册模块。按[生成说明](../../../scripts/html-language-server/extension_schema_data.NOTICE.md)复测。离线载入 45 个贡献点、75 个语言 ID（含 plaintext），用 CFG-01 观测值投影 1660 个设置的基本类型与边界，保留外部设置键。没有穷举运行中安装的扩展或动态贡献。两次导出 SHA-256 相同，数据为 `1B203A471A1197002FED773C8643871A6BA8B59B35095C4C41D7D017D2CB947B`，固定版 validateWhenClauses 为 `A5685339C9E09762D184658D9FBA66CB7FBA1007810345D7A56134BBB2166421`。

- commands、languages（带 configuration）、authentication、customEditors、views、walkthroughs、notebookRenderer、terminal.profiles 与 terminal.quickFixes 对应隐式激活。1.75 起提示冗余及保留的 onNotebookSerializer。onTaskType 未列入上游冗余前缀。星号为信息。修复尾项时兼顾前一个逗号以保持严格 JSON 可读。
- 检查 menus、views、viewsWelcome、keybindings 的 when 和 commands 的 enablement，映射转义字符位置。检查 API 提案版本和产品限定名单，当前产品未列指定扩展，未实测非空名单。图标、徽章及 Markdown 图片检查非 HTTPS、data、相对链接仓库、SVG 和内嵌 SVG。使用 MarkdownIt 与常见 HTML 图片模式，未覆盖所有 HTML 实体和跨块范围。Markdown 读取已保存的同目录清单，未保存的 JSON 变更只在 JSON 服务即时可见。
- 专属处理上限 512 Ki UTF-16 单元，磁盘旁文件 512 KiB，单文档最多 256 项专属诊断、512 条清单引用及可选声明，单条条件至多 4096 单元。Markdown 服务最多监听 32 个关联文档所在目录，按事件更新，无常驻轮询。三平台原生视觉和完整宿主互操作未验。

## 复测和结果

在仓库根构建核心，使用项目锁定的语言服务依赖和随包 Node。原始日志位于 `E:/temp/alula464/`。

```sh
bash scripts/build_core.sh
(cd scripts/html-language-server && node --test *.test.mjs)
(cd app && flutter test --concurrency=1 test/parity_lng_20_ext_workbench_test.dart test/parity_lng_20_npm_workbench_test.dart test/parity_lng_14_json_workbench_test.dart test/parity_lng_15_markdown_workbench_test.dart test/parity_lng_15_markdown_links_workbench_test.dart test/parity_lng_08_code_action_workbench_test.dart)
```

node-all.log 中 36 项通过。直接调用覆盖 1.74 / 1.75 边界。真实进程从扩展切换到普通项目后专属诊断清除，非法 commands 数字定位在第 27 个 UTF-16 偏移，未打开 NLS、打开覆盖和缺失文件分别命中预期。README 与 CHANGELOG 在无清单、创建扩展清单、添加 HTTPS 仓库、删除清单时分别为 0、2、1、0 条诊断。focus.log 工作台用例通过，regressions.log 联合回归 9 项通过。BOM、CRLF、Emoji、快速修复与撤销后 Rust 全文和磁盘字节符合预期，销毁工作台后 JSON 服务 idle。mem-probe 累计 127 样本，JSON 与 Markdown 服务进程去重私有峰值 174.1 MiB，残留 0。见 memory.json 与 memory-unique.json，和[空窗基线](../../baselines/2026-10-26/alula-w2-empty.md)对象不同。

Windows x64 的 cargo fmt、cargo test --workspace、Clippy、build_core、Flutter analyze 和 bash init.sh 均通过。501 个 Flutter 文件中 TS 修复四变体单跑，其余 500 个分四组，合计 3236 通过、10 跳过。生成器转义多行字符串后复跑 36 项 Node 和 cargo test -p editor-core --test p08_json_service -- --ignored 的 2 项真实服务测试，全部通过。见 build.log、final.log、remaining0.log 至 remaining3.log、analyze-final.log、rust-ext-explicit.log、harness.log（100/100）和 GitNexus graph.json。
