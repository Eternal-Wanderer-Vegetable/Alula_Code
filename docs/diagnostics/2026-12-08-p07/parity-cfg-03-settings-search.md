# P07 CFG-03 设置编辑器本地文本搜索（Issue #189）

## 范围与固定参考

Settings 编辑器在作用域选择下方提供本地搜索。搜索同时检查设置 ID、拆分后的 key label、连续 ID 子串，以及固定版设置说明和 keywords。描述匹配要求每个查询词都出现在同一设置的搜索文本中。结果同步计算，不请求自然语言服务，也不读取网络。搜索框保留点击聚焦；它不加入现有 Tab 顺序，以免改变 CFG-02 已验收的目标与目录键盘导航。聚焦搜索框后可用 Escape 清除并返回原分类。

侧边目录只显示当前作用域中有结果的分类，并显示该分类的去重结果数。父分类计数包括其子分类设置；“常用”仍可显示同一设置，因为它是独立的快捷分类。键盘 Escape 和清除按钮清空搜索并恢复进入搜索前的分类；Escape 同时把焦点还给该分类。

搜索文本来自 Windows 固定版运行时设置注册表：Code - OSS `1.145.0`，commit `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，tree `1eda2e0b7d26792acb7ded9945676df13e36c18b`。排序和描述搜索实现对照固定版 [`preferencesSearch.ts`](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/preferencesSearch.ts) 与 [`settingsTreeModels.ts`](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/settingsTreeModels.ts)。

## 离线数据与复采

`cfg-03-settings-search.ndjson` 是固定版 Windows 注册表精简快照。采集器仅在 `--settings-search` 模式输出描述字段，不改变现有 CFG-01 或 CFG-04 默认路径。生成器从 CFG-01 已纳入清单中选取可搜索设置，并写入 `app/lib/configuration/settings_search_metadata.g.dart`。

复采时按 [CFG-01 记录](../2026-12-07-p07/parity-cfg-01.md)准备固定版启动器和 pinned manifests，使用独立 user-data、extensions 目录及回环 CDP 端口，然后运行：

```powershell
node tools/vscode-parity/capture-cfg-01.mjs --source C:/path/to/code-oss --port 9280 --output docs/diagnostics/2026-12-08-p07/cfg-03-settings-search.ndjson --settings-search
node tools/vscode-parity/cfg-03-settings-search.mjs --write docs/diagnostics/2026-12-08-p07/cfg-03-settings-search.ndjson
node tools/vscode-parity/cfg-03-settings-search.mjs --check docs/diagnostics/2026-12-08-p07/cfg-03-settings-search.ndjson
```

固定快照包含 2,130 个注册设置，其中 2,113 个提供描述或 keywords。CFG-01 纳入的 1,767 个非语言设置键全部与 Windows 参考清单对应；1,757 个有离线搜索文本，10 个没有描述的设置仍可通过 ID/key 搜索。

## 固定用例与结果

| Case | 查询 | 预期结果 |
|---|---|---|
| `parity-cfg-03-exact-id` | `editor.fontSize` | 精确 ID 行排在文本编辑器结果首位；“常用”计数为 1，文本编辑器计数为 4，因为其他三项固定版描述引用该 ID。每个分类中同一 key 只计一次。 |
| `parity-cfg-03-description-multiword` | `add multiple cursors with the mouse` | 描述命中 `editor.multiCursorModifier`；该 Editor 分类只有这一项。查询词需全部匹配。 |
| `parity-cfg-03-no-match` | `qzxv-no-such-local-setting` | 显示无结果状态，不保留上一条查询的行。 |
| `parity-cfg-03-current-query` | 先输入 `editor.fontSize`，再输入 `window.zoomLevel` | 只显示后一个查询的结果；同步本地匹配没有过期异步结果。 |
| `parity-cfg-03-clear-focus` | 在“字体”分类搜索后按 Escape 清除 | 查询为空，原“字体”分类恢复并重新获得焦点；清除按钮也恢复原搜索结果。 |

## 验证

- `app/test/parity_cfg_02_settings_editor_test.dart` 与 `app/test/parity_cfg_03_settings_search_test.dart`：合计 7 项通过，确认 CFG-02 Tab 导航未改变，CFG-03 覆盖精确 ID 首位、分类计数、多词描述、快速替换查询、无结果和 Escape/按钮恢复。
- `cargo fmt --check`：通过；`cargo test --workspace`、`cargo clippy --workspace --all-targets -- -D warnings` 与 `bash scripts/build_core.sh`：通过。
- `flutter analyze`：0 issues。
- `cfg-03-settings-search.mjs --check`：通过，投影 1,757 项离线搜索文本。
- 完整 `bash init.sh`：Rust 测试、Clippy 和 core 构建通过；Flutter 首轮为 2,561 通过、8 跳过、5 失败。失败只在全量运行时出现：FS-07 三个平台 decoration、SRC-06 搜索计数和 Git changes Space 用例。分别单独重跑 `parity_fs_07_test.dart`（3/3）、SRC-06 指定用例（1/1）和 Git changes 指定用例（1/1）均通过；CFG-02/03 专项通过。全量波动没有修改相邻功能。
- GitNexus 刷新后覆盖 3,682 个文件；变更分析识别 12 个文件、58 个符号、5 条受影响流程，风险为 Medium。图谱构建只追踪 503 条流程，因候选预算未遍历的 1,874/2,074 个入口不能视为未受影响；本切片另以目标专项测试、引用搜索和离线投影校验补充验证。

## 相关实现

- `app/lib/workbench/settings_search.dart`：本地规范化、key/描述匹配和稳定排序。
- `app/lib/workbench/settings_editor.dart`：搜索栏、分类计数、空结果和焦点恢复。
- `app/lib/configuration/settings_search_metadata.g.dart`：固定版离线描述数据。
- `tools/vscode-parity/capture-cfg-01.mjs` 与 `cfg-03-settings-search.mjs`：复采和可重复投影。
