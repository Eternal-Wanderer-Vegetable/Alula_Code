# parity-lng-20-npm · #463

固定 [Code-OSS 4bda721 / npm 10.0.0](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/npm)。本次是 P08 的编辑和命令映射。P11 的任务、终端、安装与调试执行均未实施或验收。下列命令的“执行”状态仅表示工作台完成命令分发。

## 命令、入口和归属

`package.json` 贡献 8 个命令，全部在 commandPalette 设为 false，无专用键绑定。另从 `src/npmMain.ts`、`npmView.ts`、`scriptHover.ts` 核对 3 个运行时补充项。工作台注册这 11 个 ID 并逐个隐藏。用“npm · 显示 NPM 脚本”入口 `npm.focus` 打开按清单分组的选择器，按需枚举，不常驻监听。上游为 Explorer 下默认隐藏的 npm 视图，`npm:showScriptExplorer` 取决于发现清单。这里以空结果提示处理无清单，未复刻持久树、折叠和缓存。

| 命令 | 目标与当前结果 | 后续执行所有者 |
| --- | --- | --- |
| npm.openScript | 包名行跳到 scripts 键，脚本行跳到脚本键起始引号。重读打开的文档 | P08 编辑 |
| npm.refresh | 标题刷新重新枚举，丢弃旧结果 | P08 编辑 |
| npm.packageManager | 文件夹 URI，按资源配置及锁文件显示安装器，多个锁提示 | P08 查询 |
| npm.scriptRunner（运行时） | URI，独立解析 runner，支持 node 与 vp | P08 查询 |
| npm.runScript | 行内及脚本操作的同一目标，预览 cwd、任务定义和参数 | P11 任务 |
| npm.debugScript | 同一清单和脚本，预览调试参数 | P11 JS 调试终端 |
| npm.runInstall | 包行预览 install，使用 manager | P11 任务 |
| npm.runSelectedScript | 本地 package.json 编辑器菜单，选择锚点落在脚本键至值末尾 | P11 任务 |
| npm.runScriptFromFolder | explorer 文件夹菜单，enableRunFromFolder 默认关闭，选首目录下的脚本 | P11 任务 |
| npm.runScriptFromHover（运行时） | 脚本名悬停按钮，documentUri 与 script | P11 任务 |
| npm.debugScriptFromHover（运行时） | 同一悬停位置和参数 | P11 JS 调试终端 |

- 上游 `onLanguage:json`、`workspaceContains:package.json`、`onTaskType:npm` 在本地按文件名和显式命令路由。沿用 LNG-01 的 .npmignore → ignore、.npmrc → properties 及 LNG-14 对 package.json / bower.json 的 JSON Schema。浏览器入口只有 JSON provider，本次只测本地桌面文件。查询通过状态输出，命令总线不返回扩展 API 字符串。
- 对应 `features/jsonContributions.ts` 的补全与悬停。默认清单片段、引号与冒号处的键和值使用已有补全管道，处理 dependencies、devDependencies、peerDependencies、optionalDependencies、catalog。以 node_modules 元数据提供本地名称、版本、^ 与 ~，受信且 fetchOnlinePackageInfo 开启时可显式向 registry.npmjs.org 查询最新版本，5 秒超时。未运行 npm view，未验证真实联网、代理、在线搜索或私有包。关闭在线信息仍保留本地提示。scriptHover 控制脚本按钮，消息采用纯文本。
- autoDetect、exclude 控制发现，scriptExplorerExclude 控制受信工作区的脚本过滤，scriptExplorerAction 选择打开或参数预览。packageManager 和 scriptRunner 各自按配置回退至根目录锁。runSilent 将 --silent 放在 run 后和脚本名前，node --run 例外。未模拟 which-pm 的安装痕迹、根外祖先、Yarn workspace 推断或所有 minimatch 语义。无效及重复键清单拒绝定位。未支持任意虚拟文件系统。
- 上游任务类型 npm 必填 script、可选相对 path，受 shellExecutionSupported 限制。调试Lens 由 debug.javascript.codelens.npmScripts 决定，never 无操作、top 对应 extension.js-debug.npmScript(cwd)、all 对应 extension.js-debug.createDebuggerTerminal(命令, 工作区, cwd)。终端错误末八行的 ms-vscode.npm-command 快速修复、任务组和这些调试命令均归 P11，本次未渲染 Lens 或执行命令。预览保留参数数组，无 shell、无进程启动。限制模式允许阅读，不显示执行预览。

## 夹具和实测

Windows x64，本机原始证据在 `E:/temp/alula463/`。固定版源码用 `upstream.cjs` 选取 preferred-pm.ts 与 tasks.ts 原函数，经随包 TypeScript 转译，模拟 workspace、文件系统锁和空安装痕迹，结果在 `upstream.log`。逐个比对 8+3 命令及 7 个锁状态，空目录、依次累加 bun.lockb、bun.lock、yarn.lock、shrinkwrap.yaml、pnpm-lock.yaml、package-lock.json 分别得到 npm、bun、bun、yarn、pnpm、pnpm、npm。从 yarn 起提示多个锁。Yarn install、node --run、vp run 三个覆盖值及 apps/ui 子目录名匹配。没有调用外部包管理工具。

在仓库根执行 `bash scripts/build_core.sh`，随后在 app 下执行

```sh
flutter test --concurrency=1 test/parity_lng_20_npm_workbench_test.dart test/parity_lng_07_hover_workbench_test.dart test/parity_lng_14_json_workbench_test.dart test/parity_lng_11_tsimport_workbench_test.dart
```

- focus.log 4 项、regressions.log 13 项通过。无效 JSON、重复脚本、越界路径、扫描关闭、排除模式、UTF-16 及 BOM/CRLF 用例通过。脚本名含空格保持单一参数，嵌套任务带 path，cwd 为清单目录。
- 双根中相同 build app 分别预览 Yarn 调试与 pnpm 任务，文件夹入口只列所选根，node_modules 不入脚本列表。从依赖悬停读取本地 1.4.2，补全插入 ^1.4.2 后 Rust 全文与预期一致，磁盘字节未变。点击另一根命中 Emoji 后脚本引号。受限场景悬停及选区命令均无执行弹框。未进行原生三平台几何、IME、全配置组合、真实执行或网络验收。
- 单次读取限制为 64 Ki UTF-16 单元或磁盘 64 KiB。按根最多扫描 8192 条目与 513 个目录，最多读取 64 份清单，选择器以 512 行为预算。补全每个依赖目录最多 512 项、最多 40 个名称，工作区代次变化丢弃结果。mem-probe 记录联合回归 JSON/TS 服务 98 个样本，去重私有峰值 282.6 MiB，结束残留 0，见 memory.json、memory-unique.json。与[空窗基线](../../baselines/2026-10-26/alula-w2-empty.md)对象不同，不推算整机增量。

Windows x64 门禁通过。cargo fmt、cargo test --workspace、Clippy、build_core、Flutter analyze 和 bash init.sh 均完成。500 个 Flutter 测试文件中 TS 修复的 4 个变体单独执行，其余 499 个文件分四组，共 3235 通过、10 跳过。见 build.log、final.log、analyze-final.log、remaining0.log 至 remaining3.log、harness.log（100/100）及 GitNexus graph.json。

### 同一补全列表的 CI 回归

[#553 首次 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49710013651) 的 npm 四项全部通过。TS 导入补全在 Linux 断言 alpha 只有一个候选时返回两个匹配，类似 [#552](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49701034153) 的 beta、feature。复测时在 TS 路径请求后额外等待详情并记录元素身份。Windows 上旧查找器对 beta 命中两次相同 Element（685209160），标题和副标题均为 beta。测试改按 ListTile 的标题计数，保留 findsOneWidget 和来源、插入、撤销断言。三种路径含同名副标题均只命中一行，探针与 TS、npm 四变体合计 12 项通过，见 probe.log、probe-fixed.log。移除临时探针后重新跑完整门禁，计数不变。
