# parity-lng-09-inlay · 行内提示与局部刷新

关联 #422、P08 / feat-030、LNG-09。ABI 85 按视口范围查询类型和参数提示，显示分段标签、空白间距和悬浮说明。工作台接入提示开关及修饰键模式，显式双击采纳文本编辑，修饰键单击执行提供程序提供的跳转或命令。设置按资源求值。[固定版行内提示控制器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/inlayHints/browser/inlayHintsController.ts) · [LSP 3.17 Inlay Hint](https://raw.githubusercontent.com/microsoft/language-server-protocol/gh-pages/_specifications/lsp/3.17/language/inlayHint.md)

| 夹具 | Windows x64 预期与实测 |
|---|---|
| 原文与行内布局 | 类型、参数和分段标签进入编辑器布局。含 emoji、UTF-8 BOM 和 CRLF 的文件保持原文及磁盘字节，左移光标对应原 UTF-16 位置，整段复制得到编辑器中的原始文本 |
| 悬浮及采纳 | 悬浮解析类型说明，双击应用合法的同文档编辑。撤销恢复原文。无效范围保持原文 |
| 跳转和命令 | 不按修饰键的单击保留当前文档。Ctrl 单击带位置的分段选中目标符号。独立命令分段向已公布的服务命令传递对应参数 |
| 显隐、高 DPI 和长行 | 延长源行并开启换行，在设备像素比 2 下核对提示位于后续视觉行。组合键按住时显示，松开时移除。文档文本与位置保持不变 |
| 滚动、刷新和关闭 | 模拟 1,000 行文件的首批慢响应，滚动后发出新区间查询，迟到响应取消，旧提示未出现。刷新得到确认并替换同区域提示。关闭源视图后停止查询 |
| 真实 Rust 服务 | Windows x64 rust-analyzer 通过 ABI 85 返回类型和参数提示，解析类型提示获得文本编辑。对含 emoji 的临时 crate 应用编辑后，`cargo check --offline` 通过 |

## 复跑

```sh
bash scripts/build_core.sh
cargo build -p editor-core --bin async_completion_fake_lsp
cargo test -p editor-lsp inlay_hint
(cd app && flutter test --no-pub test/parity_lng_09_inlay_workbench_test.dart test/parity_lng_09_lens_workbench_test.dart test/editor_inline_overlay_test.dart)
bash init.sh
```

[工作台验收夹具](../../../app/test/parity_lng_09_inlay_workbench_test.dart) · [UTF-8 协议夹具](../../../crates/editor-core/src/bin/async_completion_fake_lsp.rs) · [Rust 范围与协议转换](../../../crates/editor-lsp/src/inlay_hints.rs)

Windows 集成夹具进程树的 Private Bytes 峰值为 1,202.7 MiB，包含 Flutter 编译器和测试宿主。空工作台 Release 基线为 204.7 MiB，运行场景不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) · 本地原始采样 E:/temp/alula-422-memory-final.json

## N.2 回填

- 第 1–3 条。通过工作台核对展示、位置、剪贴板、编辑、撤销、协议轨迹和取消。Rust 原生用例核对 UTF-8、UTF-16、UTF-32 严格边界。Linux 和 macOS 实机、跨平台视觉逐像素对照仍待验证。
- 第 4 条。Rust、ABI 握手、Flutter 与行布局回归独立运行。PR 检查保存完整门禁结果。
- 第 5–7 条。每个视图持有一个范围结果和一个待解析交互，请求按 24 行划分视口批次。原生限制视口结果为 768 条或 512 KiB，列表与解析等待上限 2.5 秒。版本、服务代次、刷新批次和关闭使旧结果失效。提示使用相邻的单 UTF-16 码元字素保留输入布局，无法选取这种锚点时省略该提示。
- 第 8 条。技术设计、里程碑、功能对照、功能状态证据、进度和交接已登记。
