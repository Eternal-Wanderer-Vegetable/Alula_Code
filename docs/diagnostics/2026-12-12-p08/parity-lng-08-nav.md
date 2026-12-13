# parity-lng-08-nav · 定义、声明、实现和类型定义导航

关联 #412、P08 / feat-030、LNG-08。沿用 P05 已接入的四个语言服务请求和打开、侧开、Peek 与历史路径。固定 Code-OSS 的跳转在目标选中范围起点揭示光标，Peek 保留结果的标识符范围。LSP LocationLink 的完整目标范围包含标识符选中范围。[固定版导航动作](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/gotoSymbol/browser/goToCommands.ts) · [LSP Definition](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/language/definition.md) · [LSP LocationLink](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/types/locationLink.md)

ABI 76 同时保留目标 URI、选中范围及 LocationLink 的完整范围。普通 Location 的范围继续作为导航和选中范围。Rust 换算服务坐标，已同步文件读取缓冲镜像，未打开文件沿用有界解码。缺失或不可用的完整范围保留可用的标识符位置。Peek 在当前预览高度允许时容纳完整目标范围，标识符高亮仍取选中范围。工作台核对源资源身份与版本，并验证请求开始时已打开的目标缓冲区版本。点选 Peek 时再次校验目标，直接跳转及侧开沿用目标起点，接受 Peek 结果使用选区。后退能恢复来源的非折叠选区。

| 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 四类语义请求 | 六个目标和来源文件有同名符号，另外放置一个无关同名文件。定义、声明、实现和类型请求分别返回自己的 URI 和范围，无关文件未出现在结果中 |
| 单目标、侧开和回退 | 定义定位到长文件第 44 行并滚动揭示。侧开保留源组和选区，后退恢复同一来源选区与焦点 |
| 多结果与完整范围 | 两个实现打开 Peek。第一处链接的完整范围包含第 1 行，预览可见该行；选择第二处普通 Location 后打开并选中四个 UTF-16 单元 |
| 只读、空结果与磁盘内容 | 操作系统只读的类型文件可导航，源和六个目标文件的字节保持原样。无类型位置时显示状态并保留光标 |
| 失序与未保存目标 | 请求等待期间更改已打开目标，旧响应不跳转。重新查询定位到当前目标缓冲区，保留未保存文本 |
| 编码 | 真实协议夹具使用 UTF-8，定义包含 BOM、CRLF 和 emoji。原生转换后选中列为 6–10，完整范围终点为 UTF-16 第 15 列。已有 Rust 和 Flutter 夹具继续验证引用、层级及源版本过期 |

## 复跑

```sh
cargo test -p editor-lsp definition
cargo test -p editor-core --test p01_async_completion --test p05_symbol_locations --test p05_references --test p08_lsp_document_sync --test p08_lsp_request_lifecycle
cargo build -p editor-core --bin async_completion_fake_lsp
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_08_nav_workbench_test.dart test/definition_targets_ffi_test.dart test/workbench_definition_navigation_test.dart test/call_hierarchy_test.dart)
bash init.sh
```

[工作台与真实测试子进程夹具](../../../app/test/parity_lng_08_nav_workbench_test.dart) · [原生定位夹具](../../../crates/editor-core/tests/p05_symbol_locations.rs) · [P05 的实际 rust-analyzer 验收](../2026-11-24-p05/p05.263-symbol-locations.md) · [Release 内存基线](../../baselines/2026-10-26/alula-w2-empty.md)

Windows 的原生定位夹具按 0.10 秒间隔取得 25 个样本，最多 2 个进程。Private Bytes 峰值为 2.86 MiB，尾部中位为 2.83 MiB。历史 Release 空工作台峰值 204.7 MiB，尾部中位 189.9 MiB，进程构成不同。原始采样为 `E:/temp/alula-412-nav-memory.json`。

## N.2 回填

- 第 1–3 条。记录固定版的打开与范围取值，验证 Windows 工作台与实际 stdio 连接的夹具服务。实际 rust-analyzer 的既有 Windows 与 Linux 证据见 P05，当前提交的实际服务器和 macOS 实机待复验。
- 第 4 条。ABI 76 双端同步并核对 UTF-8 线级位置和 UTF-16 文档位置。回归含 BOM、CRLF、emoji、只读及未保存缓冲区。
- 第 5–7 条。沿用 2,000 条候选及位置解码的文件上限。Peek 只持有候选涉及的已打开文档版本。未打开文件的结果无服务端文件版本，外部改写后恰好仍落于有效坐标的情况仍待验证。
- 第 8 条。技术设计、里程碑、对照矩阵、功能证据、进度和交接已回填。
