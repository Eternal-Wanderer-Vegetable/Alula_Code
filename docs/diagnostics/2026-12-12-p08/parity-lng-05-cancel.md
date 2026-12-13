# parity-lng-05-cancel · 语义请求失效与背压

关联 [#404](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/404)、P08 / feat-030、LNG-05。固定 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。该版本的 SuggestModel 在编辑器模型、语言或补全请求变化时取消旧请求，语义着色在 provider、文档或视图生命周期变化时取消在途读取。LSP 3.17 通过带原请求 ID 的 `$/cancelRequest` 通知取消，服务端可能仍返回结果。

[固定版补全请求](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/suggest/browser/suggestModel.ts#L167-L176) · [固定版语义词元](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/semanticTokens/browser/documentSemanticTokens.ts#L175-L211) · [LSP 3.17 取消规范](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/specification.md#cancelRequest)

Rust 按文档 ID、版本和语言挂接代次校验请求。URI 替换、重新打开或切换服务连接推进代次，最后一个视图关闭时释放挂接。Flutter 补全额外校验工作区代次、编辑器实例、资源、版本、输入和请求顺序，渲染列表和点击时使用同一快照。位置仍以 ABI 69 的 UTF-16 口径跨 FFI。

每个服务连接有 32 个语义请求槽，退出握手可再用一个槽。补全、语义词元和导航仍有原有的 FFI 分组上限，发请求前检查容量。发送使用 FIFO 写线程，排队预算为 96 帧、32 MiB，写线程同一时间最多持有一帧。普通请求及取消通知在 64 帧、16 MiB 边界让出容量，供文档同步和退出消息使用。队列无法接受同步消息时断开此连接，重连时按当前版本全量打开。deadline 由条件变量唤醒并主动释放登记，最长 60 秒。取消立即释放本地槽，已送达的请求尽力发送取消通知，未送达的排队帧可直接移除。编辑和保存路径无需等待服务端读取管道。已有初始化、退出握手和进程回收仍采用各自的有界等待。

| 夹具场景 | 预期与 Windows x64 实测 |
|---|---|
| 同一文档的新结果先返回 | 旧请求在线路之后返回，定义轮询未发布目标；工作台补全保留新列表，迟到答案未出现 |
| 切换工作区或关闭文档后返回 | 同 ID、同版本切换服务连接后拒绝旧代次。关闭并使用相同 ID 重开后，旧定义仍无目标，Rust 文本为原文 |
| 提示从出现到点击之间继续编辑 | 直接执行已构建的列表项回调，输入仍为新编辑内容，对应旧补全行被移除 |
| 请求突发、deadline 与忽略取消 | 32 个请求入队，第 33 次返回背压；不轮询时 4 个到期槽自动释放，剩余 28 个取消后回到 0；对端记录 32 次取消且未为挂起请求返回结果 |
| 服务暂停读取标准输入 | 512 KiB 全文同步排队后，编辑、原子保存与保存通知用时 18.16 ms（单次复测）。暂停期间到期的未发送请求在恢复后仍未出现。恢复后台服务依次收到全文和保存通知 |

## 复跑

```sh
cargo test -p editor-core --test p08_lsp_request_lifecycle -- --nocapture
cargo build -p editor-core --bin async_completion_fake_lsp
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_05_request_cancel_workbench_test.dart)
```

[协议夹具](../../../crates/editor-core/tests/p08_lsp_request_lifecycle.rs) · [Flutter 工作台夹具](../../../app/test/parity_lng_05_request_cancel_workbench_test.dart) · [内存基线与定义](../../baselines/2026-10-26/README.md)

`mem-probe watch` 以 0.25 秒间隔采集调试夹具的进程树 Private Bytes。13 个样本、最多 4 个进程，峰值 7.27 MiB，尾部中位 4.82 MiB。仓库最新空工作台基线 `alula-w2-empty` 的 Release 场景为 204.7 MiB 峰值、189.9 MiB 尾部中位。本次样本覆盖突发和停读的调试进程树，真实服务器与 Release 空工作台的同场景对比待测。本机采样明细为 `E:/temp/alula-404-cancel-memory.json`。

## N.2 回填

- 第 1–3 条。按固定版上游贡献记录新旧请求顺序与取消。Windows x64 的真实子进程协议测试和 Flutter 工作台测试具备可复跑入口，Linux 托管 CI 见关联 PR。macOS 实机和实际语言服务器的超时策略待测。
- 第 4 条。异步队列、deadline、连接失效和坐标协议位于 Rust，工作台调用用现有 FFI，UTF-16 ABI 69 延续。GitNexus、测试和门禁结果登记在 PR。
- 第 5–7 条。每个连接的写线程随管道关闭回收，deadline 线程在无请求时等待条件变量。登记了队列上限、峰值、主动释放和停读时保存数据的证据。
- 第 8 条。技术设计、里程碑、对照矩阵、功能证据、进度与交接已回填。
