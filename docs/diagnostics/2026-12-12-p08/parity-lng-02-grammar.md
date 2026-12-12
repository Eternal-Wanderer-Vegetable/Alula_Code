# parity-lng-02-grammar · TextMate 声明注册与引用核对

关联 [#383](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/383)、P08 / feat-030、LNG-02。固定参考为 Code OSS 1.145.0 开发快照 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 和其锁定的 `vscode-textmate` 9.3.2。沿用 [#252 随包语法及 notice](../2026-12-11-p07/parity-thm-10-offline-grammar-assets.md)。

## 贡献、夹具与实测

| 上游贡献 | Alula 入口与夹具 | 预期与 Windows x64 实测 |
|---|---|---|
| `contributes.grammars` 与 `TMScopeRegistry` | [生成器](../../../tools/vscode-parity/generate-bundled-grammars.mjs) 从固定 Git 对象取得来源和从零开始的声明序号。用 [随包索引](../../../app/assets/bundled_grammars/catalog.json) 和 [运行时查询测试](../../../app/test/parity_lng_02_grammar_test.dart) 按 manifest、语言 ID、scope 和资产路径回查。 | 51 个包、89 条声明、84 个 scope 和 84 份文件全部对账。15 条无 language 的声明仍能按 scope 查取。INI、YAML、Prompt 三组共享 scope 保留全部 8 条声明。每份文件的路径、内容哈希和 4 份 notice 与固定版相符。 |
| `TMGrammarFactory` 的语言和注入索引 | [BundledGrammarCatalog](../../../app/lib/workbench/bundled_grammars.dart) 按 manifest 声明顺序注册，同时保留重复声明。按精确注入目标回查贡献，并按 scope 的逐级前缀查询候选。 | 固定版工厂为 72 个有语法的语言 ID 选出的 scope 与声明顺序相符。Alula 选中 `cpp → source.cpp` 和 `php → text.html.php`，保留宏内嵌与 PHP 子语法。5 条注入贡献及 JavaScript 前缀和精确目标的候选顺序通过。 |
| `vscode-textmate` 依赖遍历及缺失规则回退 | [逐条报告](parity-lng-02-grammar.json) 记录 manifest、声明序号、引用和值域。[复跑脚本](../../../tools/vscode-parity/parity-lng-02-grammar.mjs) 调用固定版注册器和工厂，用真实语法和循环／缺文件夹具检查回退。 | 固定版 loader 从本地逐份读取全部 84 份，夹具中的依赖只尝试读取一次。缺失 scope、规则及依赖文件后，内外两处匹配仍能产出。缺失根文件报告无法建立语法。 |
| Flutter 离线资产读取与诊断 | [专项](../../../app/test/parity_lng_02_grammar_test.dart) 从 Flutter bundle 读取 84 份文件和 4 份 notice。独立 AssetBundle 夹具记录每次读取。原 #252 的 HTML 和共享 scope 探针一起复跑。 | 打开索引只读取索引文件。A → B → A 和重复指向不可用文件的引用各读一次。缺少的依赖被记录，根文件缺失和内容长度不符可观测。共 5 项专项通过。 |

[固定版工厂](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/textMate/common/TMGrammarFactory.ts) · [语言元数据校验](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/textMate/browser/textMateTokenizationFeatureImpl.ts) · [依赖遍历](https://github.com/microsoft/vscode-textmate/blob/v9.3.2/src/grammar/grammarDependencies.ts) · [规则编译](https://github.com/microsoft/vscode-textmate/blob/v9.3.2/src/rule.ts)

## #252 的 90 条未解析记录

| 数量 | #252 类型 | 固定版回退 |
|---:|---|---|
| 58 | `includeScope` | scope 注册表查无定义，缺失依赖不会阻止根语法加载。全量依赖遍历实际请求了其中 56 条对应的 scope；snippets 的 `source.syntax.regexp.tmLanguage` 和 SassDoc 的 `source.html` 只在静态清点中记录。 |
| 20 | `localRule` | 按源语法的局部 repository 检查，找不到的规则由引擎跳过。逐项证据来自生成器；可达的缺失局部规则回退由合成夹具实测。 |
| 1 | `includeRule` | Julia 引用的 `source.cpp#root_context` 缺少目标规则。C++ grammar 能加载，缺少的外部规则由引擎跳过。 |
| 3 | `embeddedLanguage` | JS、JSX、TSX 的 `jsx-tags` 是已注册语言 ID，保留嵌入 ID，没有独立 grammar 文件。 |
| 8 | `embeddedLanguage` | `smarty` 两处，`vs_net`、`dosbatch`、`coffee`、`objc`、`perl6`、`scala` 各一处。固定版丢弃未注册 ID 的嵌入元数据。 |

另有 0 条目前找不到目标的 `injectTo`。报告保留 #252 的原类型及引用原值。`requestedByRegistry` 只表示对应目标 scope 在这次全量遍历中曾被查询。

## 复跑

先取固定版构建产物和锁定的 Node 依赖。在 Alula 仓库根目录把 `<built-fixed-checkout>` 替换为固定版检出目录。脚本只读该目录和本地 Alula 资产。

```sh
node tools/vscode-parity/parity-lng-02-grammar.mjs <built-fixed-checkout> > grammar-report.json
git diff --no-index -- docs/diagnostics/2026-12-12-p08/parity-lng-02-grammar.json grammar-report.json
python tools/vscode-parity/offline-release-resources.py generate <built-fixed-checkout> <flutter-sdk> --check
bash scripts/build_core.sh
cd app
flutter test --no-pub test/bundled_grammars_test.dart test/parity_lng_02_grammar_test.dart
```

脚本会先运行 #252 生成器的 `--check`，该步逐个对照固定版来源、语法文件和 notice 的字节。逐声明的注册序号和原有资产排序分别记录，便于复查共享文件和口径。发布资源清单随 grammar 目录生成，目录 SHA-256 也纳入复跑。

## Windows x64 原生 Release 复测

用 Flutter 3.47.8 在独立构建目录生成 Release，并用空 APPDATA 与 LOCALAPPDATA 启动实际 `alula_app.exe`。用现有 [#252 归档校验器](../../../tools/vscode-parity/verify-bundled-grammar-artifact.py) 对照候选包内目录、84 份文件和 4 份 notice 的 SHA-256。

| 探针输入 | 实测 |
|---|---|
| `text.html.basic` | 正常读取 8 个 scope，含 CSS、JavaScript、Python 和两条注入语法。 |
| `source.js.regexp` | 读到含空格文件名的 5,864 字节 plist grammar。 |
| 在验证副本临时移出 CSS 资产，然后探测 `text.html.basic` 与 `source.css` | HTML 仍读到 7 个 scope，`unavailable` 记录 CSS 路径。以 CSS 为根时进程退出码 1。恢复 CSS 后全部资产哈希再次通过。 |

复跑方式为 `alula_app.exe --bundled-grammar-probe text.html.basic <report.json>`，然后运行 `python tools/vscode-parity/verify-bundled-grammar-artifact.py <Release/data/flutter_assets> <report.json>`。故障注入只需对构建产物副本操作，CSS 路径为 `assets/bundled_grammars/css--syntaxes--css.tmLanguage.json`。

## N.2 回填

- 第 1 条。固定版声明、来源、引用及不带 language 的条目逐项登记。#384 承接 Rust 行分词和增量 scope 栈，#385 承接注入及嵌入语言分派。
- 第 2、3 条。本切片验证资产查询与回退，未涉及界面或编辑写入。固定版使用 Windows 上的 Node 和真实引擎，Alula 在 Windows Flutter asset bundle 和原生 Release 上验证。Windows 未隔离网络，Linux 和 macOS 实机待验证。#252 的 Linux 发布产物断网记录适用于历史切片。
- 第 4 条。Windows x64 的 `bash init.sh --fast` 基线通过。候选的 `bash init.sh` 覆盖 Rust 工作区测试、Clippy、核心库构建及 Flutter 全量测试。Flutter 3,045 项通过、9 项跳过。`cargo fmt --check`、`flutter analyze --no-pub` 与 harness 100/100 通过。
- 第 5–7 条。索引由调用者按需创建，规模为 89 条声明及 90 条静态引用。遍历按 scope 去重，无网络、轮询、子进程或跨调用的语法字节缓存。故障夹具覆盖缺文件、损坏长度及循环。
- 第 8 条。docs/03、docs/11、feature_list、进度和交接已登记。GitNexus 全量变更检查覆盖本切片及发布清单哈希更新，无 partial 或 truncated。预编辑影响分析找到 CLI 和离线资源探针，以上述专项和 Release 复测为准。P08 的阶段状态沿用 docs/03。
