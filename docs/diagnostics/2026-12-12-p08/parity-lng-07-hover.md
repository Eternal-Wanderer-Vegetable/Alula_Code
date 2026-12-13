# parity-lng-07-hover · 可取消的 Hover 与安全链接

关联 #410、P08 / feat-030、LNG-07。固定 Code-OSS 版本的控制器负责延时、保持与离开关闭，计算器在同一文本位置汇集参加者，Markdown 参加者呈现语言提供者的内容。协议支持 Markdown、纯文本、旧版代码段和可选范围。[控制器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/hover/browser/contentHoverController.ts) · [参加者汇集](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/hover/browser/contentHoverComputer.ts) · [Markdown 参加者](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/hover/browser/markdownHoverParticipant.ts) · [LSP Hover](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/language/hover.md)

工作台汇集当前位置的同版本诊断与 Hover 响应。服务范围经 ABI 74 转成 UTF-16，缺失时采用当前语言词边界。诊断可先显示，语言服务返回后补入同一浮窗。离开当前范围、编辑、切换文档、滚动或关闭后取消旧请求。鼠标可按设置启用、禁用或仅按下修饰键时启用。Windows 和 Linux 使用 Ctrl+K Ctrl+I，macOS 使用 Cmd+K Cmd+I。键盘打开时固定并保留编辑焦点，再调用可转移焦点到浮窗，Escape 关闭后恢复焦点。

Markdown 链接沿用工作台文档链接入口。相对文件链接基于源文件 URI 解析，经现有工作区信任和打开流程，支持行定位。命令、脚本、数据 URI 和网络文件路径仅显示为文字。HTTP 和 HTTPS 交给工作台既有提示，外部浏览器启动及可信域交互归 P14。图片以替代文字显示。

| 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 多来源、延时与晚到结果 | UTF-8 子进程在首行 emoji 后给出诊断和两处不同范围。等待期间先显示同位置诊断。移至快目标并释放慢回包，快目标内容保持，服务收到取消 |
| 鼠标离开、固定与滚动 | 离开后按设定延时关闭。固定时离开保持，滚动后关闭。禁用鼠标时只有键盘触发产生请求 |
| 焦点、空内容与窄窗 | 在编辑器发送默认双键和弦可打开，重复调用可聚焦，Escape 恢复。空内容保持关闭。窄窗右下方锚点回退至上方，长围栏代码换行且可滚动 |
| 链接与切换文档 | 命令链接无交互入口。本地链接打开目标并跳至第二行，切换后原悬停关闭。分类夹具覆盖网络文件、危险方案与带凭据网页链接 |
| 请求途中编辑 | 发出延迟请求后编辑源缓冲并释放返回，迟到 Hover 未打开，Rust 权威缓冲与输入一致，磁盘保持原文 |
| 原生协议 | UTF-8 位置发出并转换回精确 UTF-16 范围，检查 Markdown、纯文本、旧版代码、空回包以及关闭文档时回收。解析输出限制在 12 段、单段 16 KiB、合计 48 KiB |

## 复跑

```sh
cargo test -p editor-lsp hover
cargo test -p editor-core --test p08_hover
cargo build -p editor-core --bin async_completion_fake_lsp
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_07_hover_workbench_test.dart test/parity_lng_06_resolve_workbench_test.dart test/parity_cfg_08_default_keybindings_test.dart)
bash init.sh
```

[原生协议夹具](../../../crates/editor-core/tests/p08_hover.rs) · [工作台夹具](../../../app/test/parity_lng_07_hover_workbench_test.dart) · [Release 内存基线](../../baselines/2026-10-26/alula-w2-empty.md)

Windows 原生协议夹具使用 0.10 秒间隔采样，共 12 个样本。Private Bytes 峰值和尾部中位均为 2.78 MiB。历史 Release 空工作台峰值为 204.7 MiB，尾部中位为 189.9 MiB。上述场景的进程构成不同。协议夹具原始报告位于 `E:/temp/alula-410-hover-memory.json`。

## N.2 回填

- 第 1–3 条。记录固定版参加者和控制器、Windows 工作台和原生协议、右下角窄窗和复测步骤。实机 macOS、Linux 桌面输入和实际语言服务器的 Hover 视觉表现待复验。
- 第 4 条。ABI 74 双端同步，原生夹具含 emoji、CRLF 和 Unicode 内容，工作台验证中途编辑与 Rust 全文一致。
- 第 5–7 条。复用语义请求槽位，诊断片段最多 12 段，每段 2048 个 Unicode 标量。位置或文档失效时取消等待，浮窗关闭时释放。链接交给既有工作台入口。
- 第 8 条。技术设计、里程碑、对照矩阵、功能证据、进度与交接已回填。
