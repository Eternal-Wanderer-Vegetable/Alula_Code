# parity-lng-05-sync · 语言服务位置编码协商和文档增量

关联 [#403](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/403)、P08 / feat-030、LNG-05。固定 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，协议基准采用 LSP 3.17。

Rust 在初始化时声明 UTF-16、UTF-8 和 UTF-32，服务端未指定时使用 UTF-16。FFI ABI 69 的版本与 UTF-16 坐标保持原契约。Rust 在发请求时转换坐标，发布给 Flutter 的诊断、导航、层级、文档符号和语义词元采用 UTF-16 口径。命名目标优先用已打开的快照，对未打开的本地普通文件使用有界读取。行越界或落入代理对、UTF-8 字节序列中间时拒绝为可编辑位置。LSP 读取位置按协议处理超出有效行尾的列。增量端点落在 CRLF 内部时退回当前全文范围替换。

发布同步状态以规范化 URI、语言和版本为键。一个文档的多个视图共享 Rust 内容与服务端镜像。修改 URI 或语言时先关闭原镜像，再以当前版本和全文打开。增量通知内的各项变更按其各自的前一状态换算。仅支持全量同步的服务收到不带 range 的全文变更。失去连接时编辑继续提交到 Rust，按已有启动与打开流程重连后，以当前版本和全文重建新服务端镜像。

[LSP 3.17 位置与编码](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/types/position.md) · [LSP 3.17 增量通知](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/textDocument/didChange.md) · [固定版工作台文档层](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/api)

| Windows x64 协议对端 | 实测 |
|---|---|
| UTF-8、UTF-16、UTF-32 增量 | 同一含 BOM、代理对、ZWJ、组合字符和 CRLF 的文本回放。通过 FFI 打开与编辑后，逐步比较服务端镜像、Rust 全文和版本 |
| UTF-8 全文 | 仅协商全文同步，服务端收到无 range 的全文，镜像与 Rust 相同 |
| 坐标返回 | 同文档诊断、定义和语义词元范围还原为 UTF-16。另用带空格路径及 BOM 的未打开文件验证跨文件定义 |
| 版本、范围、多视图 | 非法批次包含一项可执行操作和一项越界操作，整个批次保留原文及版本。关闭一个视图后服务端仍保留文档，最后一个视图关闭后镜像移除 |
| URIs、模式与重连 | 重开时替换语言，迁移 URI 后原镜像关闭。UTF-8 增量服务退出后提交一次本地编辑，再启动并打开，新的镜像恢复到当前版本 |

## 复跑

```sh
cargo test -p editor-buffer protocol_position_boundaries_preserve_bom_zwj_combining_and_crlf
cargo test -p editor-core --test p08_lsp_document_sync
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/core_sync_test.dart test/text_diff_test.dart)
```

`mem-probe watch` 以 0.25 秒间隔采集协议镜像测试的进程树 Private Bytes，22 个样本中最多同时有 2 个进程，峰值 2.75 MiB，尾部中位 2.72 MiB。仓库最新 `alula-w2-empty` 基线测量 Release 空工作台的同一指标，峰值 204.7 MiB、尾部中位 189.9 MiB。本次采样对应调试协议对端及测试进程，整机空工作台和真实服务器稳态的同场景测量待复验。`E:/temp/alula-403-sync-memory.json` 保存本机采样明细。

[协议镜像测试](../../../crates/editor-core/tests/p08_lsp_document_sync.rs) · [内存基线及口径](../../baselines/2026-10-26/README.md)

## N.2 回填

- 第 1–3 条。Rust 缓冲区、FFI 与真实子进程协议对端依次验证四种组合及生命周期。Windows 本地和托管门禁、Linux 托管检查以 PR 为据。实际语言服务器的三种编码组合和 macOS 实机待复验。
- 第 4 条。位置和同步协商留在 Rust，Dart 现有 UTF-16 协议和 ABI 69 沿用。GitNexus、Rust、Flutter 与完整门禁结果见 PR。
- 第 5–7 条。每个服务端镜像共享 Rust Rope 节点，按打开 URI 管理，关闭时释放。磁盘目标转换缓存随单次结果结束释放。用 `mem-probe` 登记进程树范围与测量边界。
- 第 8 条。架构、里程碑、矩阵、功能清单、进度与交接已回填。
