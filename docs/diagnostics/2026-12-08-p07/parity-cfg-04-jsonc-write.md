# CFG-04 设置 JSONC 局部写入

Issue #179 对照 Code - OSS 1.145.0，固定提交为
`4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。固定版按对象路径查找属性，普通设置的点分 ID 是一个键。工作区目标先经过顶层 `settings`，语言覆盖再经过 `[语言]`。写入前校验配置文件和工作副本。 [属性定位与局部编辑](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/base/common/jsonEdit.ts) · [目标解析与写入校验](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/configuration/common/configurationEditing.ts) · [固定版配置写入测试](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/configuration/test/browser/configurationEditing.test.ts)

| 用例 | 对照与实际证据 |
| --- | --- |
| `parity-cfg-04-update` | 更新 `["[dart]", "editor.tabSize"]`。被转义的键按解码结果匹配，未改动的值、行/块注释、CRLF、Emoji、BOM 和尾逗号逐字节相同。重复设置相同值时无写入 |
| `parity-cfg-04-append` | 补入缺失的工作区 `settings` 段。新增的分隔逗号位于旧值与行注释之间，`folders`、`tasks` 及原来的混合行尾保留 |
| `parity-cfg-04-remove` | 删除对象的首、中、末项及带尾逗号的唯一项。分隔符按位置移除，周围注释和空白逐字节相同，剩余文本可解码 |
| `parity-cfg-04-initialize` | 空文件和仅含注释的文件初始化为对象，保留 BOM 和原有注释。JSON `null` 是值，删除操作由独立构造入口表示 |
| `parity-cfg-04-duplicates` | 按现有 JSONC 读取器更新最后一个同名键，删除时移除该层的全部同名键，旧值不会重新生效 |
| `parity-cfg-04-invalid` | 目标之外的损坏语法同样会阻止写入。报告原文的 UTF-16 偏移和行列，验证 Emoji 后的错误位置、未闭合块注释和非对象路径 |
| `parity-cfg-04-write` | 工作台命令对真实磁盘 UTF-8 字节执行 Rust 原子保存。验证用户和文件夹目标独立、工作区兄弟段保留、两个编辑分栏复用同一 Rust 文档、Emoji 选区随写入变化、撤销重做与保存点、重开、脏缓冲区阻止写入、损坏文件原始字节保留，以及原始 NUL 触发带位置的拒绝 |

工作台作用域由内部命令 `alula.configuration.writeSetting` 接收。调用方传入 `SettingsJsonWrite`，指定用户、工作区或当前文件夹，以及 `JsoncPropertyEdit.set` 或 `.remove`。已保存的多根工作区命令自动补上 `settings` 路径段。旧的「打开工作区设置 (JSON)」也通过同一属性编辑器补入空段。

局部写入范围服从 #179 的逐字节要求。固定版 `jsonEdit.ts` 的 `withFormatting` 可能重新排版受影响行。此处保留目标范围之外的空白和注释，包括夹在逗号和相邻属性之间的内容。文件读取上限为 4 MiB，保存复用现有原始 UTF-8 FFI；常规编辑器保存契约和 ABI 保持原有版本。

## 复测

从仓库根目录运行以下命令。Windows 可用 Git Bash，也可先运行 PowerShell 的 `scripts/build_core.ps1`。

```bash
bash scripts/build_core.sh
cd app
flutter test --no-pub --reporter expanded test/parity_cfg_04_jsonc_edit_test.dart test/parity_cfg_04_settings_json_test.dart test/text_diff_test.dart test/core_sync_test.dart test/modal_editor_test.dart test/parity_fs_03_test.dart test/parity_fs_06_test.dart test/parity_fs_06_file_nesting_test.dart
flutter analyze --no-pub
```

固定版复测使用上述 SHA 的 `src/vs/base/common/json.ts`、`jsonEdit.ts` 和 `jsonFormatter.ts`。以两空格与 CRLF 为格式参数，对含 `folders`、`tasks` 和 `settings` 的对象执行 `setProperty` 与 `applyEdits`，再用允许尾逗号的 `parse` 回读。依次更新 `["settings","[dart]","editor.tabSize"]`、以 `undefined` 删除同一键、对没有 `settings` 的工作区新增该段、对空文件写入 `null`。另对 `{"ok":true,"😀":[1,,]}` 的 CRLF 夹具收集解析错误。在 Windows Node 24 实跑上述五项均通过。

## 验证

Windows 基线 `bash init.sh --fast` 通过，Flutter 2,481 项通过、6 项跳过。Windows 专项及相邻回归 83 项通过、1 项跳过。双分栏及 Emoji 选区断言在专项复跑通过。测试使用真实 Rust 动态库，并直接将磁盘字节与预期 UTF-8 比对。`flutter analyze --no-pub` 和 `cargo fmt --check` 通过。

Windows 首轮完整门禁有一条 SRC-02 用例在切换搜索状态后发生 `pumpAndSettle` 超时。该文件单独复跑 3 项通过。补测 NUL 后用 6 个 Flutter 测试进程复跑 `bash init.sh`，Rust 测试、Clippy、核心库构建和 Flutter 全量全部通过。Flutter 2,490 项通过、6 项跳过。Repository Harness 100/100。

GitNexus 在 `74079f24` 的独立工作树执行前置分析。`maskJsonc` 的直接调用方为 JSONC 解码、设置初始化和工作区文件属性定位，风险 LOW。`_registerCommands` 直接调用方为 `initState`，风险 LOW。`_openWorkspaceSettingsFile` 的命令回调引用由源码确认。`AlulaDoc` 类级别 CRITICAL，直接依赖 45 项，涉及工作台、编辑器和搜索；此处增加原子保存封装，常规保存路径由 FFI 和工作台回归覆盖。刷新包含改动的索引之后，工作树范围差异分析覆盖 12 个文件、56 个符号，无部分结果或截断。

平台证据为 Windows 工作台与真实 FFI 的集成测试。此切片提供设置写入能力，图形设置页及其行交互由 #185–#188 跟踪。
