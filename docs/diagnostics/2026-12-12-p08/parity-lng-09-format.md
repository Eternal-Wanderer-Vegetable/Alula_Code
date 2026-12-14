# parity-lng-09-format · 文档与选区格式化及默认格式器

关联 #419、P08 / feat-030、LNG-09。工作台用已有语言提供程序注册表按资源 URI、语言、信任以及文档和选区能力选择格式器。一个适用提供程序可直接使用；多个或已配置的实现失效时可选择新的默认格式器。“使用格式器格式化”也可仅执行一次。默认值通过现有 JSONC 配置写入 `editor.defaultFormatter` 的语言块，并沿用已生效的配置层。当前工作台接入运行中的 rust-analyzer，其他可用格式器可通过同一注册接口提供实现。[固定版默认格式器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/format/browser/formatActionsMultiple.ts) · [固定版多选区处理](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/format/browser/format.ts) · [LSP 文档格式化](https://raw.githubusercontent.com/microsoft/language-server-protocol/gh-pages/_specifications/lsp/3.17/language/formatting.md) · [LSP 范围格式化](https://raw.githubusercontent.com/microsoft/language-server-protocol/gh-pages/_specifications/lsp/3.17/language/rangeFormatting.md)

| 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 文档格式化及选项 | 快捷键通过单一提供程序执行，传入 8 列制表符及“使用制表符”。在 emoji 后转换 UTF-8 编辑位置并保留光标。编辑先进入缓冲区，保存保留原有 UTF-8 BOM 和 CRLF。撤销恢复原文，再保存恢复原始字节 |
| 多选区 | 两个光标展开为各自行，由同一服务处理，未选行保持原文。结果合成一次编辑且保留两个光标，撤销一次恢复原文 |
| 选择器、配置和资源 | 两个有效 Rust 格式器可选择。清理失效默认值时设置新 Rust 默认值，保留 JSONC 注释和其他设置。再次执行选择已配置格式器，一次性选择另一个实现保留原默认值。纯文本资源没有匹配格式器，保留原文并给出提示 |
| 非法及过期结果 | 服务返回不存在的行时保留文档版本及原文。等待期间编辑触发取消，迟到结果未覆盖用户草稿 |

Windows x64 的 rust-analyzer 1.97.1 通过 ABI 82 返回涉及 emoji 的文档格式化编辑。应用到临时 Rust crate 后，`cargo fmt --check` 与 `cargo check --offline` 均通过。该服务公布了整篇格式化，选区请求由本地 UTF-8 协议夹具复测。

## 复跑

```sh
bash scripts/build_core.sh
cargo build -p editor-core --bin async_completion_fake_lsp
(cd app && flutter test --no-pub test/parity_lng_09_format_workbench_test.dart test/parity_lng_05_provider_registry_test.dart test/parity_lng_08_workspace_edit_test.dart)
bash init.sh
```

[工作台夹具](../../../app/test/parity_lng_09_format_workbench_test.dart) · [格式化协议子进程](../../../crates/editor-core/src/bin/async_completion_fake_lsp.rs) · [提供程序注册表](parity-lng-05-registry.md) · [工作区编辑规划器](parity-lng-08-workspace.md)

Windows 集成夹具的 mem-probe 进程树 Private Bytes 峰值为 1,236.6 MiB，包含 Flutter 编译器和测试宿主。空工作台 Release 基线为 204.7 MiB，两者运行场景不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) · 本地原始采样 E:/temp/alula-419-memory.json

## N.2 回填

- 第 1–3 条。复核固定版独立文档与选区命令、选择器和默认值配置。Windows x64 运行真实 Rust 整篇格式化，多个实现由工作台注册夹具复测。
- 第 4 条。ABI 82 双侧握手。协议响应转换为 UTF-16，复用已有行列、代理对、重叠及版本校验，覆盖 emoji、制表符、CRLF 和 BOM。
- 第 5–7 条。一次显式请求最多合并 128 个非重叠选区，原生响应限制为 16,384 项和 2 MiB。沿用语言服务请求槽和取消机制。实际其他语言服务、Linux 与 macOS 原生窗口及输入时和保存时触发另行验收。
- 第 8 条。技术设计、里程碑、对照矩阵、功能证据、进度与交接已登记。
