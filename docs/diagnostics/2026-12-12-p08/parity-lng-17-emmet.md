# parity-lng-17-emmet · Emmet 缩写、建议与语言映射

2026-12-15，Issue #454。固定版 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的 Emmet 扩展锁定 `@vscode/emmet-helper` 2.11.0 和 Emmet 2.4.11。Alula 将固定依赖及解析器随应用打包，通过 ABI 110 将有上限的 UTF-16 文档快照交给工作区的 Emmet 进程，建议接入现有列表，展开接入现有片段和编辑事务。请求过期时丢弃结果。工作区关闭时停止该进程。[上游 manifest](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/emmet/package.json) · [固定依赖锁](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/emmet/package-lock.json)

## 命令贡献

| 命令 | 固定版贡献 | 交付状态 |
|---|---|---|
| `editor.emmet.action.expandAbbreviation` | 编辑器核心动作、命令入口与条件 Tab 绑定 | 工作台菜单和命令入口接到同一展开路径，快捷键优先于 Emmet 拦截 |
| `emmet.expandAbbreviation` | 扩展激活入口，运行时注册 | 工作台兼容命令，按当前编辑器设置选用语法 |
| `workbench.action.showEmmetCommands` | manifest 声明并在运行时注册 | 打开预筛选 Emmet 的命令面板 |
| `editor.emmet.action.wrapWithAbbreviation`、`removeTag`、`updateTag`、`matchTag`、`balanceIn`、`balanceOut` | manifest 声明并在运行时注册 | 结构编辑动作已登记 |
| `editor.emmet.action.prevEditPoint`、`nextEditPoint`、`mergeLines`、`selectPrevItem`、`selectNextItem`、`splitJoinTag`、`toggleComment` | manifest 声明并在运行时注册 | 结构编辑与导航动作已登记 |
| `editor.emmet.action.evaluateMathExpression`、`updateImageSize`、`incrementNumberByOneTenth`、`incrementNumberByOne`、`incrementNumberByTen`、`decrementNumberByOneTenth`、`decrementNumberByOne`、`decrementNumberByTen`、`reflectCSSValue` | manifest 声明并在运行时注册 | 数值、图像与属性动作已登记 |

表中使用 `editor.emmet.action.` 作为同一单元格内其余动作的前缀。固定版的补全与可选行内提供者由运行时代码注册。[上游运行时注册](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/emmet/src/emmetCommon.ts) · [编辑器核心 Tab 条件](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/emmet/browser/actions/expandAbbreviation.ts)

## 设置贡献

| 设置 | 固定版默认 | 生效路径 |
|---|---|---|
| `emmet.triggerExpansionOnTab` | `false` | 可写文本编辑器没有更高优先级的 Tab 操作时尝试展开 |
| `emmet.showExpandedAbbreviation` | `always` | 建议列表的总开关，支持仅标记与样式表语法的取值 |
| `emmet.showAbbreviationSuggestions` | `true` | 转交固定版候选引擎 |
| `emmet.showSuggestionsAsSnippets` | `false` | 改变候选类型和片段排序。插入结果保留 tabstop |
| `emmet.includeLanguages` | `{}` | 应用内建 PHP、Handlebars 映射和合法的用户映射 |
| `emmet.excludeLanguages` | `[markdown]` | 过滤源语言与映射后的语法 |
| `emmet.syntaxProfiles` | `{}` | 保留 JSX、XML 和 XSL 的默认自闭合样式以及用户配置 |
| `emmet.variables` | `{}` | 交给固定版引擎渲染变量 |
| `emmet.extensionsPath` | `[]` | 在可信工作区按目录加载 `snippets.json` 与 `syntaxProfiles.json` |
| `emmet.preferences` | `{}` | 传递给固定版展开与建议引擎 |
| `emmet.optimizeStylesheetParsing` | `true` | 长 CSS 的简单规则可用局部解析，其他上下文验证有上限的全量快照 |
| `emmet.useInlineCompletions` | `false` | 已登记固定版的额外行内提供者。此项验收覆盖建议列表 |

## N.2 对照与复测

| 夹具 | 预期与实测 |
|---|---|
| HTML、JSX、CSS、映射语言 | 固定 helper 对照 HTML 列表、JSX input、CSS margin、纯文本映射、XML 和 HTML 文档缩写。六组展开文本、UTF-16 范围与候选逐项一致 |
| 上下文 | 排除语言、HTML 标签属性、CSS 注释、无效缩写与 JSX 成员表达式不进入建议。长 CSS 局部与全量解析结果一致 |
| 工作台命令与建议 | 文件名包含 Unicode 与 Emoji，文件使用 BOM、CRLF。命令和候选均提交同一类片段事务。首个占位符、Tab 跳转和一次撤销通过 |
| Tab 与多光标 | 纯文本映射后两个光标一并展开，一次撤销。无效缩写执行普通缩进，用户绑定优先，关闭工作台后回收 Emmet 进程 |
| 打包 | 从锁独立离线恢复运行依赖，并使用打包路径运行 `emmet_server.mjs --verify` |

~~~sh
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
node --test scripts/html-language-server/emmet_engine.test.mjs
node scripts/html-language-server/emmet_server.mjs --verify
python scripts/install_tsserver.py
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_17_emmet_workbench_test.dart)
bash init.sh
~~~

Windows 工作台记录见 `E:/temp/alula-454-regressions.log`，固定版函数对照见 `E:/temp/alula-454-upstream-parity.log`，离线模块校验见 `E:/temp/alula-454-offline-package.log`。Windows 的 Emmet 进程树采样 51 次，Private Bytes 峰值 33.1 MiB，工作台关闭后未观察到剩余 Emmet 进程。Windows 内存采样见 `E:/temp/alula-454-memory.json`。macOS 原生桌面、ARM64 设备和同负载 Release 窗口内存待验证。[引擎夹具](../../../scripts/html-language-server/emmet_engine.test.mjs) · [工作台夹具](../../../app/test/parity_lng_17_emmet_workbench_test.dart) · [参考内存基线](../../baselines/2026-10-26/alula-w2-empty.md)
