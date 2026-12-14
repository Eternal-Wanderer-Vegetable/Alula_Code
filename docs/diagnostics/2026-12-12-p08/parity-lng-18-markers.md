# parity-lng-18-markers · 按来源和版本维护 Problems

关联 #425、P08 / feat-030、LNG-18，延续 #24 的跨文件 Problems 分页、状态栏与 F8。ABI 88 的诊断所有者为当前语言服务连接。每个所有者按规范化 URI 替换、清空或读取发布，保留来源名称、版本、严重性、代码、标签和换算为 UTF-16 的关联位置。Rust 跨当前工作区根读取统一快照。Problems 行和导航按所有者识别同范围、同消息的诊断。[LSP 发布诊断](https://raw.githubusercontent.com/microsoft/language-server-protocol/gh-pages/_specifications/lsp/3.17/language/publishDiagnostics.md) · [固定版 MarkerService](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/markers/common/markerService.ts) · [#24 原有空闲发布证据](../2026-11-28-p05/p05.352-problems-idle-publications.md)

| 夹具 | Windows x64 预期与实测 |
|---|---|
| 双服务和 Unicode 元数据 | 两个受控语言服务发布同一个打开文件和同一个未打开文件。保留两份所有者身份，核对来源、版本、严重性、代码、标签及关联位置。UTF-8 坐标覆盖 BOM、emoji 和 CRLF |
| 大集合、替换及清空 | 未打开文件有 300 条警告，按 128、128、44 条分页。清空左侧后保留右侧 163 条。发布左侧的新版本后总数为 164。旧游标变为失效，同一快照的再次读取返回 unchanged |
| 版本和资源生命周期 | 拒绝打开文件的过期版本及已清空集合的迟到版本。原路径重命名后旧路径的迟到发布保持不可见，无变化的重命名保留诊断。关闭左根后仅保留右根，重启得到新的所有者并接收新发布 |
| 工作台空闲更新 | 两个根同时出现在 Problems 和状态栏。关闭全部编辑器后，右根下一次通过订阅发布，状态栏由 4 条变为 3 条。移除左根后只剩右根的 1 条，磁盘文件一致。原有 #24 分页、未打开跳转和诊断位置回归通过 |
| 真实 CSS 服务 | 两个 vscode-langservers-extracted 4.10.0 的 CSS 服务打开同一含 emoji 的 CSS 文件。ABI 88 合并为 2 个错误和 2 个警告，保留两个所有者及 CSS 代码。关闭一个根后得到 1 个错误和 1 个警告 |

## 复测

```sh
cargo test -p editor-lsp diagnostic_navigation
cargo test -p editor-core --test p08_workspace_markers --test p05_unopened_diagnostics
cargo build -p editor-core --bin async_completion_fake_lsp
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_18_markers_workbench_test.dart test/workbench_paged_problems_test.dart test/workbench_unopened_diagnostics_test.dart test/unopened_diagnostics_ffi_test.dart test/problems_resource_identity_test.dart test/diagnostic_anchor_refresh_test.dart)
bash init.sh
```

[双所有者原生验收](../../../crates/editor-core/tests/p08_workspace_markers.rs) · [工作台多根夹具](../../../app/test/parity_lng_18_markers_workbench_test.dart) · [分页和版本边界](../../../crates/editor-lsp/src/diagnostic_navigation.rs)

空闲工作区按连接订阅发布，合并每个连接的待确认信号。活跃工作区保留轻量服务状态观察，相同快照直接返回版本标识。每个所有者的估算缓存上限为 64 MiB，资源记录和版本水位各有 16,384 条上限。未打开标记分页最多 256 行，常规文本预算 512 KiB，单条超长诊断单独成页。打开的装饰响应最多 4,096 条，常规预算 4 MiB，计数覆盖缓存中有效的打开诊断。IPC 快照携带版本标识，工作台每次只保留当前页。

Windows 原生双服务夹具由 mem-probe 以 0.25 秒间隔采样，Private Bytes 峰值 10.0 MiB，结束时 0 个进程。空工作台 Release 基线峰值 204.7 MiB，运行场景不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) · 本地采样 E:/temp/alula-425-memory-final.json · CSS ABI 证据 E:/temp/alula-425-css-ffi.log

LSP 可省略文档版本，此类发布按连接到达顺序替换。未打开文件沿用 Problems 对错误、警告和信息的分页与导航范围，Hint 仍保存在连接缓存。macOS 原生窗口、真实诊断服务的多根长期运行和同场景 Release 内存待实测。
