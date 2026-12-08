# CFG-06 单语言和组合语言设置覆盖

Issue #183 对照 Code - OSS 1.145.0，固定提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。共享夹具由固定版的 `ConfigurationModelParser`、`Configuration.getValue` 和 `Configuration.inspect` 运行，并用固定版语言设置 Schema 的准入规则筛选块内键。 [配置模型](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/configuration/common/configurationModels.ts) · [语言设置 Schema](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/configuration/common/configurationRegistry.ts)

调用方通过 `WorkspaceConfiguration.forResource(uri)` 选择资源对应的层，再把当前语言 ID 传给 `inspect` 或 `getValue`。组合块按有序语言列表合并，同一列表在更高层补值时保留首次出现的位置。匹配的单语言块最后覆盖组合块。语言值最终叠加到普通有效值上。对象递归合并，数组、标量和显式空值按键替换。检查结果的 `source` 指向最后应用的贡献层，`layerValues` 保留各层普通值。没有语言 ID 的查询只读取普通值。

| 用例 | 核对内容 |
| --- | --- |
| `parity-cfg-06-left-markdown-single`、`left-same-resource-yaml`、`right-*-single` | 两个同名根和 Markdown、YAML 两种语言，同一 URI 更换语言 ID 后重新求值。目录普通值与用户单语言值冲突时使用用户语言值，并返回用户层。 |
| `parity-cfg-06-later-combination-*`、`deleted-reversed-block-falls-back` | 同一组合跨层合并，顺序反转的组合独立，空白和重复语言 ID 规范化。先出现但未定义当前键的组合保留原来的位置。 |
| `parity-cfg-06-default-language-beats-plain-folder`、`folder-language-beats-default-language`、`merged-objects` | 使用随附的 Markdown、YAML 默认覆盖。对象保留多层成员，单语言的默认成员覆盖组合成员。 |
| `parity-cfg-06-false-override`、`null-override`、`single-array-beats-combination`、`empty-array-replaces` | 显式 false、null、数组整体替换，以及这些值对应的来源。 |
| `parity-cfg-06-non-language-window-setting`、`unknown-language` | 窗口设置在语言块中无效，并覆盖无匹配语言、带后缀的无效键和非对象语言块。 |
| `parity-cfg-06-deleted-folder-block-falls-back`、`outside-roots`、`rootless-*`、`language-not-set` | 删除磁盘上的语言块后重读，检查根外与无资源的层选择，以及有资源但无语言时回退到普通配置。 |

## 复测

```bash
node tools/vscode-parity/parity-cfg-06-language-overrides.mjs /path/to/built-code-oss
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_cfg_06_language_overrides_test.dart test/parity_cfg_06_configuration_scopes_test.dart test/parity_cfg_05_configuration_layers_test.dart
flutter analyze --no-pub
```

Dart 回归使用带 BOM、CRLF、Emoji 注释、尾逗号的实际 JSONC 文件，工作区设置从 `settings` 段读取。语言切换从同一资源查询接口重读。编辑器缩进选项和状态栏交互由后续切片接入。 [#258](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/258)

## 实测

- 固定版共享夹具 21 项通过，复跑原有资源作用域夹具 13 项通过。
- GitNexus 前置图谱绑定独立工作树基线 `59a45a19`。`ConfigurationLayers` 与 `inspect` 为 LOW，分别查到 2 个和 1 个直接关联，未识别到受影响流程。`getValue` 和检查结果类型为 UNKNOWN，源码确认工作台窗口级与目录级 Explorer 读取及定向测试调用。
- Windows 基线 `bash init.sh --fast` 通过，Flutter 2,522 项通过、6 项跳过。改动后 Windows 专项与相邻回归 102 项通过，覆盖设置作用域、设置 Schema、Explorer 排列与自动定位、搜索忽略、真实 Rust 核心同步和 UTF-16 diff。Flutter 静态检查零问题。
- Windows `bash init.sh` 完整门禁通过。Flutter 2,544 项通过、6 项跳过，Rust 测试、Clippy 和核心库构建通过。另运行 `cargo fmt --check`，Harness 验证 100/100。
- 提交前 GitNexus 变更分析覆盖 9 个文件，映射到 14 个基线符号或文档段，风险为 LOW。
