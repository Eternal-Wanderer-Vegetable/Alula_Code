# parity-lng-08-symbols · 文档与工作区符号导航

关联 #414、P08 / feat-030、LNG-08。固定 Code-OSS 由同一文档符号树构建 Outline 和面包屑，快速访问根据提供程序结果渲染符号和容器。LSP 的层级 DocumentSymbol 和平面 SymbolInformation 分别保留原结构，容器标签用于显示和匹配。工作区候选可只带 URI，接受候选时向原提供程序请求位置。[固定版文档 Outline 和面包屑](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/codeEditor/browser/outline/documentSymbolsOutline.ts) · [固定版工作区符号快速访问](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/search/browser/symbolsQuickAccess.ts#L1197-L1243) · [LSP 文档符号](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/language/documentSymbol.md) · [LSP 工作区符号](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/workspace/symbol.md)

Outline、当前文档的面包屑和 `@` 均可使用语义符号。可复用的快照按文档 URI、缓冲版本、工作区和语言服务会话校验。无提供程序时回退到本地语法；提供程序返回空树时显示其空结果。平面容器保持平面。面包屑仍按 #266 的文件级种类设置和窗口级排序处理树。

ABI 78 声明 `location.range` 按需解析支持。快速访问 `#` 分批查询已启动的工作区根，保留根路径、同名符号及已有排序和筛选。URI-only 候选保留有界的原始提供程序项目与代次。接受候选前解析范围，取消或代次变化时丢弃结果。工作区查询和解析共享 16 个在途槽，工作台每批查询最多 4 个根，单根响应最多 2,000 条，未解析项目最多 8 KiB，累计至多 4 MiB。

| 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 层级、种类与排序 | 双根的 stdio 夹具有同名 Shared 和独立成员。Outline 和 `@` 显示 Field 及 Shared 容器，面包屑按名称排列左根成员，右根隐藏 Field。Escape 还焦给左编辑器 |
| 平面符号 | 第三个文件返回 SymbolInformation。FlatOnly 可经 FlatContainer 搜索并跳到声明的 UTF-16 偏移 3 |
| 两根与延迟解析 | 两个 Shared 同时可见，列表阶段没有解析请求。选择右根后仅向右根发送带原始数据的解析，emoji 后的定位为 UTF-16 列 18，编辑器获得焦点 |
| 取消和失效 | 后台接受 Pending 时再按 Escape，语言服务收到取消；迟到结果未打开文件。原生测试验证关闭并重新启动服务器后，旧代次不能解析 |
| 改名与版本 | 未保存编辑将 field 改为 renamed，面包屑随版本刷新，原文件字节未变。既有 Outline 和 `@` 回归覆盖切换到另一文档、迟到旧树和无提供程序回退 |
| 实际 rust-analyzer | Windows 实际服务返回嵌套 field，包含 BOM、CRLF 和 emoji 的缓冲区定位到 UTF-16 38。未保存改名后版本为 3，定位到 47，Enter 回到编辑器，磁盘字节保持原样 |

## 复跑

```sh
cargo test -p editor-lsp --test workspace_symbols
cargo test -p editor-core --test p08_workspace_symbol_resolution --test p05_workspace_symbols
cargo build -p editor-core --bin async_completion_fake_lsp
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_08_symbols_workbench_test.dart test/workbench_outline_snapshot_test.dart test/workbench_symbol_provider_boundaries_test.dart test/workbench_workspace_symbols_test.dart test/parity_cfg_07_breadcrumb_symbol_picker_test.dart)
(cd app && ALULA_TEST_REAL_OUTLINE=1 flutter test --no-pub test/workbench_outline_snapshot_test.dart --name 'real rust-analyzer Outline')
bash init.sh
```

[两根工作台夹具](../../../app/test/parity_lng_08_symbols_workbench_test.dart) · [原生解析、取消和代次夹具](../../../crates/editor-core/tests/p08_workspace_symbol_resolution.rs) · [#266 面包屑配置](../2026-12-11-p07/parity-cfg-07-breadcrumb-symbol-picker.md) · [实际服务器 Outline 前期记录](../2026-12-02-p05/p05.496-outline-snapshots.md) · [Release 内存基线](../../baselines/2026-10-26/alula-w2-empty.md)

本地原生解析夹具按 0.10 秒采样，Private Bytes 峰值 2.8 MiB，结束后无存活进程。空工作台 Release 历史峰值为 204.7 MiB，进程构成不同。原始采样在 `E:/temp/alula-414-symbol-memory.json`，实际服务器日志在 `E:/temp/alula-414-actual-ra.log`。

## N.2 回填

- 第 1–3 条。记录固定版符号树和打开行为，验证 Windows 两个根的完整工作台路径，以及 rust-analyzer 的真实文档符号。按需解析使用独立 stdio 测试服务。尚无 macOS 实机证据。
- 第 4 条。ABI 78 双端更新。以 UTF-8 测试服务和真实 rust-analyzer 检查 UTF-16 位置、BOM、CRLF、emoji 和只读查询。
- 第 5–7 条。最多保留四个文档的提供程序树，沿用当前会话和版本校验。已启动的根分批查询，相同完整位置去重；懒加载位置由其原提供程序解析。未启动的语言提供程序不参与搜索。
- 第 8 条。技术设计、里程碑、对照矩阵、功能证据、进度和交接已回填。
