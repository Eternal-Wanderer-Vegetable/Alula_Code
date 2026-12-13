# parity-lng-07-signature · 参数提示、重载和参数高亮

关联 #411、P08 / feat-030、LNG-07。固定 Code-OSS 的参数提示模型按服务端声明的字符触发，编辑与光标移动重查，保留选中的重载索引，并用签名内的 UTF-16 范围着色。[命令与快捷键](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/parameterHints/browser/parameterHints.ts) · [触发与取消模型](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/parameterHints/browser/parameterHintsModel.ts) · [签名与参数呈现](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/parameterHints/browser/parameterHintsWidget.ts) · [LSP Signature Help](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/language/signatureHelp.md)

ABI 75 暴露提供者能力、触发字符和版本化请求。在工作台输入且提供者声明支持时自动请求，活动会话内的重触发附带先前签名和当前选中的重载。文档版本、位置、语言和工作区变化使旧请求失效。服务器报告当前调用，退出内层后可回到外层。签名中的参数标签与文档可分别显示。对 UTF-16 标签范围检查边界并拒绝拆分代理对，字符串标签按同名参数出现顺序匹配。浮窗以光标为锚点，展示 Markdown 和代码段，重载通过方向键或按钮切换，循环行为遵循设置。Escape 回到编辑，自动提示禁用时仍可从命令或默认快捷键调用。

| 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 协商与触发 | 仅已挂接的服务声明的字符触发。测试服务用 UTF-8 接收 emoji 后的文档位置，FFI 保留签名标签的 UTF-16 范围 |
| 同名和可选参数 | 显示必填标记、可选标记和相应文档。签名自身的活动参数优先于整个响应的索引。无效代理对范围无高亮 |
| 重载、焦点和弹层 | 上下方向键和按钮切换重载，保持编辑器焦点并把选择随重触发传给服务。检查弹层边界、Markdown 标记和围栏代码 |
| 嵌套调用与失序响应 | 进入内层调用时显示内层签名，关闭内层恢复外层。在测试服务故意延迟内层响应时，取消后晚回包未覆盖外层 |
| 关闭、撤销和禁用 | 结束外层及撤销触发输入时服务返回空，浮窗关闭且磁盘保持原文。禁用自动触发时，Ctrl/Cmd+Shift+Space 仍可调用，Escape 关闭 |
| 请求和数据边界 | 确认同一服务收到选中的重载、文档关闭回收请求。最多 16 个重载、每个 32 个参数，单个标签和文档片段 4 KiB，合计文本 32 KiB |

## 复跑

```sh
cargo test -p editor-lsp signature_help
cargo test -p editor-core --test p08_signature_help
cargo build -p editor-core --bin async_completion_fake_lsp
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_07_signature_workbench_test.dart test/parity_lng_07_hover_workbench_test.dart test/parity_cfg_08_default_keybindings_test.dart test/keybindings_test.dart)
bash init.sh
```

[原生协议夹具](../../../crates/editor-core/tests/p08_signature_help.rs) · [工作台夹具](../../../app/test/parity_lng_07_signature_workbench_test.dart) · [Release 内存基线](../../baselines/2026-10-26/alula-w2-empty.md)

Windows 原生协议夹具按 0.10 秒间隔取得 11 个样本，最多 2 个进程，Private Bytes 峰值和尾部中位均为 2.81 MiB。历史 Release 空工作台的峰值和尾部中位分别为 204.7 MiB 和 189.9 MiB，进程构成与该协议夹具不同。原始采样为 `E:/temp/alula-411-signature-memory.json`。

## N.2 回填

- 第 1–3 条。记录固定版命令、模型、呈现和原生协议，覆盖 Windows 工作台与真实子进程。macOS 实机、Linux 桌面输入和各实际语言服务器仍待复验。
- 第 4 条。双端 ABI 75，同时验证 emoji、CRLF、BOM，区分文档位置编码与不可拆分的签名标签偏移。
- 第 5–7 条。签名数据与工作台会话有上限。120 毫秒合并连续输入后重查，空响应清理浮窗，版本或挂接代次已变的响应不发布。
- 第 8 条。技术设计、里程碑、对照矩阵、功能证据、进度和交接已回填。
