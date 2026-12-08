# CFG-04 设置 JSONC 补全与诊断

Issue #180 对照 Code - OSS 1.145.0，固定提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。设置键沿用 #176 的纳入清单和 #177 的按平台注册表。枚举、作用域、联合类型和弃用信息从固定版桌面注册表投影到 Dart。用户设置、单根工作区、保存的多根工作区和各根目录分别识别。多根工作区只在顶层 `settings` 下应用设置清单，`[markdown][plaintext]` 等组合覆盖只接受可按语言覆盖的设置。 [固定版 schema 注册](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/configuration/browser/configurationService.ts#L1180-L1300) · [工作区文档 schema](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/api/common/configurationExtensionPoint.ts#L379-L482)

## 用例与对照

固定版在 Windows 上启动，加载 #176 的 93 份随附清单。用该版本锁定的 `vscode-json-languageservice@6.0.0-next.4` 读取运行中工作台实际注册的 schema，执行 JSONC 补全和验证。作用域提示另与固定版的 `UnsupportedSettingsRenderer` 对照。 [固定版设置诊断](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/preferencesRenderers.ts#L606-L729) · [固定版语言服务锁文件](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/json-language-features/server/package-lock.json#L55-L72)

| 用例 | 固定版 | 本地证据 |
| --- | --- | --- |
| `parity-cfg-04-key` | 用户设置的 JSONC 光标位置给出 `editor.wordWrap`。 | Emoji 注释、CRLF、BOM 和尾逗号后仍定位到键。存在冒号和值时只替换键。 |
| `parity-cfg-04-enum` | `editor.wordWrap` 给出 `off`、`on`、`wordWrapColumn`、`bounded`。 | 所有枚举项按注册顺序出现。应用后保留相邻标点和空白。 |
| `parity-cfg-04-scopes` | 语言覆盖可建议 `editor.wordWrap`。应用级设置只适用于默认配置文件的用户设置，窗口级设置不能写入多根工作区的单个根，语言覆盖只应用于语言可覆盖项。 | 同一清单按用户、工作区、根目录和组合语言覆盖过滤。错误作用域提示覆盖整个属性。现有 Problems 面板以信息项呈现提示。 |
| `parity-cfg-04-diagnostics` | `git.githubAuthentication` 的弃用警告覆盖整个属性。错误类型的 `editor.tabSize` 警告覆盖 `"wide"` 值，`tasks` 中同名片段没有设置诊断。 | 逐项断言弃用、类型、错误作用域和枚举的诊断种类、严重度与 UTF-16 范围。 |
| `parity-cfg-04-workbench` | 设置编辑器的补全和问题导航作用于当前文档。 | 真实 Rust 文档经过工作台设置命令打开。选择建议并保存，检查磁盘回读。修改类型错误后编辑器下划线和 Problems 行随版本清除。 |
| `parity-cfg-04-modal` | 根目录设置使用根目录 schema，语言覆盖再限定键集合。 | 通过实际根目录选择器打开模态编辑器，按 Ctrl+Space 接受 `"on"`，验证保留原排版及另一条作用域提示。 |

在标签及设置模态编辑器使用 Ctrl+Space，标签也可调用命令面板的「触发补全」。补全沿用 Alula 的 Quick Input。提交候选前核对文档身份、版本、选区和作用域。语法与 schema 诊断可在编辑器查看。标签中的类型、弃用和作用域信息进入 Problems，模态编辑器提供本文件诊断列表。每个打开的设置文档只缓存当前版本的诊断，最多 200 条，分析上限为 4 Mi UTF-16 code units。缓存使用文档弱引用，关闭文档后可回收，设置诊断无需 LSP 或常驻轮询。

## 复测

先在固定版 Windows Code - OSS 开发桌面准备 [CFG-01 的随附清单和隔离用户目录](../2026-12-07-p07/parity-cfg-01.md#复测)，监听本机端口后采集并对账。

```bash
node tools/vscode-parity/capture-cfg-01.mjs --source /path/to/code-oss --port 9280 --output /tmp/cfg-04-registry.ndjson --settings-schema
node tools/vscode-parity/cfg-04-settings-schema.mjs --check /tmp/cfg-04-registry.ndjson
```

固定版手动复测可打开用户设置 JSON，在 `"editor.wordWrap": ""` 的引号间按 Ctrl+Space，随后加入 `"git.githubAuthentication": true`。另存工作区，在 `tasks` 与 `settings` 各放入 `"editor.tabSize": "wide"`，并在设置段加入 `"window.openFoldersInNewWindow": "on"`。在多根中的单个根打开 `.vscode/settings.json`，加入 `"workbench.colorTheme": "Dark 2026"`，然后在 `[markdown]` 内检查 `editor.wordWrap` 补全和同一个主题键的作用域提示。

```bash
bash scripts/build_core.sh
cd app
flutter test --no-pub --reporter expanded test/parity_cfg_04_settings_schema_test.dart test/parity_cfg_04_settings_json_test.dart test/parity_cfg_04_jsonc_edit_test.dart test/text_diff_test.dart test/core_sync_test.dart test/modal_editor_test.dart test/workbench_paged_problems_test.dart test/workbench_unopened_diagnostics_test.dart
flutter analyze --no-pub
```

## 门禁与边界

- Windows 专项和相邻回归 81 项通过，Flutter 静态检查零问题。固定版 Windows 注册表复采有 2,130 个设置和 32 个默认覆盖，产品 schema 投影 1,767 个设置的额外元数据，生成物逐字节对账通过。CFG-01 原始清单、默认值对账及 `cargo fmt --check` 通过。
- 干净基线首次全量遇到一条 FS-02 临时目录文件占用，2,489 项通过、6 项跳过。FS-02 独立复跑 5 项通过。
- Linux 和 macOS 的可用键复用 CFG-01 的平台默认值表。额外 schema 元数据主要来自 Windows 注册表，Windows 未注册的键回退到 CFG-01 Linux 或源码证据。Linux 和 macOS 原生界面交互及像素对照尚未执行。动态扩展 schema、工作区兄弟段的完整语言服务和任意外部 schema 由后续语言服务切片处理。
- Windows Release 构建通过。在两个隔离目录中，空工作台标题为「欢迎 - Alula Code」，启动设置夹具的标题为「schema.code-workspace - Alula Code」，会话回读确认配置文档已打开。用 `mem-probe tree` 按 1 秒间隔各采集 45 次进程树 Private Bytes，最后 5 个点取均值。空工作台峰值 229.4 MiB、稳态 221.1 MiB，设置夹具峰值 267.8 MiB、稳态 244.8 MiB。相对 2026-10-26 的空 MVP 稳态 179.2 MiB，本轮空工作台高 41.9 MiB。历史样本与当前启动工作台的功能范围不同，设置夹具也包含一个已打开的编辑器。 [Windows 内存基线](../../baselines/2026-10-26/README.md)
- GitNexus 前置分析在 `831e92e6` 的独立工作树执行。命令上下文为 CRITICAL，117 个直接调用方；命令注册、现有诊断投影和定位入口为 LOW，模态打开为 MEDIUM。补全命令回调与固定版采集回调的图谱结果为 UNKNOWN，已核对其源码注册位置。变更检查覆盖 13 个文件、89 个符号和 344 条候选流程，含跨文件同名符号的保守关联。
- 最终 Windows 完整门禁 `bash init.sh` 通过。Rust workspace tests、Clippy 和核心库构建均通过，Flutter 2,497 项通过、6 项跳过。Harness 为 100/100。
