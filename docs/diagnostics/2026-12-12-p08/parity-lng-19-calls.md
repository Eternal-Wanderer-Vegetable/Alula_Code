# parity-lng-19-calls · 传入与传出调用层级

2026-12-16，P08 / feat-030，#461。基准为 [Code-OSS 4bda7217 references-view/calls](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/references-view/src/calls) 和 [TypeScript 调用层级适配器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/callHierarchy.ts)。复用 #23 的准备、分页、方向缓存、分支取消与选区导航，以及 #460 的主侧栏位置。保留单一层级会话，显式编辑器命令打开 Peek，references-view 命令打开侧栏。

## 真实 TypeScript 结果

[工作台测试](../../../app/test/parity_lng_19_calls_workbench_test.dart) 用本地默认 tsserver，在受信任的临时工作区打开 entry.ts。coreTask 在 Emoji 后声明，调用自身一次、调用 lib.ts 的 ping 两次。lib.ts 的 invoke 两次调用 coreTask。many.ts 另有 55 个调用者。文件带 BOM 和 CRLF，窗口为 1540 × 1120、DPR 1。对照上游源码与 Windows x64 工作台实测。

| 贡献或场景 | 操作与预期 | 实测 |
| --- | --- | --- |
| references-view.showCallHierarchy、prepareCallHierarchy | 光标置于 coreTask，首次打开侧栏应以该符号为根并查询传入 | 先后可见根、自调用、invoke。50 个子节点后有显示更多，展开后包含 caller54，分页入口消失 |
| provideCallHierarchyIncomingCalls | 展开递归边一层再折叠，取 invoke 的第二处调用 | 出现深度 2 的 coreTask。调用点数量为 2，点击第 2 项跳至 lib.ts 的最后一个 coreTask，选区与全文位置相同 |
| references-view.showOutgoingCalls、provideCallHierarchyOutgoingCalls | 切换传出，按发起调用的文件解析 fromSpans | 根下出现自身与 ping。第 2 个调用点选择 entry.ts 最后一个 ping。展开跨文件 ping 得空子列表，节点进入叶子态 |
| references-view.removeCallItem、showIncomingCalls | 从传出移除自调用，往返方向 | 传入保留已展开的第 2 页，传出仍只有 ping 子项，未改文件 |
| editor.refocusCallHierarchy、editor.closeCallHierarchy | 将 ping 重定位为根并关闭 | 仅剩 ping，提示没有传出调用，关闭后层级消失 |
| editor.showCallHierarchy、editor.showIncomingCalls | 同一位置显式打开 Peek、切回传入 | 恢复传出方向。切回传入后显示 ping 和 coreTask，边含 2 个调用点。entry.ts 的磁盘字节不变 |

上游最低版本为 TS 3.8。协议仍使用通用 tsserver 请求和既有层级结果类型，未新增 FFI 符号。准备请求绑定源文档。展开仅允许两个调用层级命令使用工作区内的目标文件，仍以来源文档版本与 TS 服务、项目代际校验结果。工作区外部依赖的继续展开未覆盖。Alt+Shift+H 沿用 #23 的 Peek 与切换方向键位，侧栏可由命令面板进入。未核对上游扩展与编辑器同键的最终覆盖顺序。

## 其他夹具与边界

- [Rust 单元测试](../../../crates/editor-core/src/ffi_tsserver.rs) 验证工作区边界、父目录、同前缀目录和普通请求的文件绑定。Dart 构造数据验证 UTF-16 列与错误坐标丢弃。普通 txt 打开侧栏显示没有调用层级提供程序。
- [既有层级回归](../../../app/test/call_hierarchy_test.dart) 启动 async_completion_fake_lsp，切换方向核对取消请求，释放延迟响应后保持当前树、选中行与源选区。另验无提供程序、稳定 Peek、翻页、滚动和选区恢复。此项为协议夹具。未用真实 rust-analyzer 复验。
- 单会话两方向共用最多 4096 个节点与 32768 个调用点，超限先驱逐非活动方向。单次 TS 解码最多 4096 条边、16384 个调用点。显示更多每次增量 50 项，递归边按用户操作展开。关闭、切换工作区或服务失效时丢弃会话。
- 真实 TS 测试、协议测试与源码核对各自独立。三平台原生视觉、IME、拖放、压力恢复与跨窗口未验。

```bash
python scripts/install_tsserver.py
cargo fmt --check
cargo test -p editor-core --lib only_call_expansions
cargo build -p editor-core --bin async_completion_fake_lsp
bash scripts/build_core.sh
(cd app && flutter analyze && flutter test test/parity_lng_19_calls_workbench_test.dart test/call_hierarchy_test.dart)
bash init.sh
```

本地日志目录 `E:/temp/alula461/`。unit.log、focus.log 各 1 项 Rust、3 项 Flutter 通过。regressions.log 覆盖 5 文件 69 项。mem-probe 对回归中的 TS 等服务采样 72 次，同一时点按 PID 去重，私有内存合计峰值 495.9 MiB，退出残留 0，见 memory.json 和 memory-unique.json。与[空窗基线](../../baselines/2026-10-26/alula-w2-empty.md)负载不同，未据此评估优化比例。

Windows x64 完整门禁通过。cargo fmt、cargo test --workspace、Clippy、build_core、Flutter analyze 和 bash init.sh 见 build.log、analyze-final.log、final.log。498 个 Flutter 文件中 TS 修复 4 个变体独立执行，其余 497 个文件分四组，合计 3230 通过、9 跳过。另见 remaining0.log 至 remaining3.log、harness.log（100/100）和 GitNexus graph.json。
