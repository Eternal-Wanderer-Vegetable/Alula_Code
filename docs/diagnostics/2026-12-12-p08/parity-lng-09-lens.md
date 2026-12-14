# parity-lng-09-lens · 可见范围的 CodeLens

关联 #421、P08 / feat-030、LNG-09。LSP 有文档、解析和工作区刷新三个入口。ABI 84 按文档版本、语言服务代次和刷新代次约束请求，保留服务数据，并在 UTF-8/UTF-16/UTF-32 服务编码与编辑器 UTF-16 之间转换范围。工作台根据有效语言设置显示命令，按行与列排序。同列保留服务顺序。当前行提供命令面板入口。折叠和滚动沿用实际编辑器行布局。[固定版 CodeLens 控制器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/codelens/browser/codelensController.ts) · [LSP 3.17 CodeLens](https://raw.githubusercontent.com/microsoft/language-server-protocol/gh-pages/_specifications/lsp/3.17/language/codeLens.md)

| 夹具 | Windows x64 预期与实测 |
|---|---|
| 同一行命令与位置 | 服务逆序返回两个命令，界面按范围列排序、行内对齐，并为文本上方留出空间。点击第二项，协议报文核对命令名及参数。当前行入口用 Enter 执行第一项，原文保持一致 |
| 刷新和折叠 | 第一项触发服务端刷新，请求得到确认，重新读取并显示刷新批次命令。折叠隐藏作用域内的 CodeLens，外部命令仍可见。工作台夹具核对编辑区域和 CodeLens 的纵向关系 |
| 视口、滚动和关闭 | 1,600 行只请求一份列表，首次仅解析可见行。滚动后请求落到第 50 行之外，顶部命令移出视口。关闭释放会话，晚到响应无法生成命令。专项测试输出实际解析数量 |
| 失败和替换 | 人为延迟解析后替换文档文本，确认旧请求被取消。服务拒绝新的解析时，两个命令均不可执行 |
| 设置与双视图 | 禁用时无列表请求或命令。共享文档在两个组时热启用，两个视图分别加载可见 CodeLens，再禁用时两处同时移除 |
| 边界与真实服务 | Rust 用例覆盖 emoji、BOM、CRLF、非法字节边界和多行范围。Windows x64 的 rust-analyzer 公布支持列表及解析，ABI 84 成功读取临时 crate 的列表，返回为空。解析和执行由 UTF-8 协议夹具验证 |

## 复跑

```sh
bash scripts/build_core.sh
cargo build -p editor-core --bin async_completion_fake_lsp
cargo test -p editor-lsp code_lens
(cd app && flutter test --no-pub test/parity_lng_09_lens_workbench_test.dart test/editor_inline_overlay_test.dart test/editor_folding_test.dart)
bash init.sh
```

[工作台验收夹具](../../../app/test/parity_lng_09_lens_workbench_test.dart) · [协议夹具与日志](../../../crates/editor-core/src/bin/async_completion_fake_lsp.rs) · [Rust 范围验证](../../../crates/editor-lsp/src/code_lens.rs)

集成夹具进程树 Private Bytes 峰值为 1,251.5 MiB，包含 Flutter 编译器和测试宿主。空工作台 Release 基线为 204.7 MiB，运行场景不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) · 本地原始采样 E:/temp/alula-421-memory.json

## N.2 回填

- 第 1–3 条。按上游命令、设置和提供程序映射录入。Windows 工作台核对键鼠、点击落点、几何关系、折叠及滚动；验证 UTF-16 与线协议范围、偏移和原文本一致。Linux 与 macOS 实机的交互和视觉效果，以及实际服务的非空解析和命令执行仍待验证。
- 第 4 条。Rust、ABI 握手、Flutter 与编辑器布局回归独立执行。PR 检查保存完整仓库门禁结果。
- 第 5–7 条。每个编辑器持有一个同版本列表缓存，最多 4,096 项或 1 MiB，每行保留 24 项，单项 16 KiB。列表与解析等待上限 2.5 秒，每视图依次解析可见项。未完成请求随关闭、版本或代次变化取消，服务端刷新复用既有语言服务观察路径。执行限于该服务已公布的命令。
- 第 8 条。技术设计、里程碑、功能对照、功能状态证据、进度和交接已登记。
