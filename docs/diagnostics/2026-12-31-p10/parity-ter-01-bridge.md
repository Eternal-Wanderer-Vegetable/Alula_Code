# TER-01 · 终端异步 FFI 桥接（#835）

2026-12-31，Windows 10.0.26300 x64，基于 [#922](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/922) 合并提交 `e87f31d4`。依赖 #829、#831 和 #834 已合并。

## 映射与所有权

| 固定 Code-OSS 入口 | 实现与观测 |
| --- | --- |
| [创建](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalProcessManager.ts#L248-L328)和[释放](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalProcessManager.ts#L214-L228) | [Dart 实例](../../../app/lib/bridge/alula_terminal.dart)为每个启动建立一个后台 isolate。先校验动态库 ABI，再调用[绑定](../../../app/lib/bridge/alula_terminal_ffi.dart)及[原生入口](../../../crates/editor-core/src/ffi_terminal.rs)。ABI 128 → 129 双侧同步，旧库需重建。每次请求也校验版本，返回 JSON 用现有 alula_string_free 释放。 |
| [尺寸和输入](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalProcessManager.ts#L637-L710) | [Windows 会话](../../../crates/editor-core/src/terminal_host.rs)按 window、terminal、generation 与新分配的 handle 校验身份。绝对路径和独立的可信启动参数交给 TerminalSupervisor。输入字节通过 Base64 保真传输。尺寸变更先校验，成功时返回完整屏幕。 |
| [输出确认与退出](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalProcessManager.ts#L732-L751) | [增量屏幕](../../../crates/editor-core/src/terminal_frame.rs)逐行比较，初始与 resize 返回全量，其他事件只发改变的行，含序号、行号、换行、正文、字素、样式、视口、光标、标题和输入模式。调用者处理后 acknowledge，最后一批确认后才允许退出。退出帧包含最后的屏幕和退出码，宿主回收进程。 |

同一行 spans 为列起止及 UTF-16 起止，零基、右端不含。styles 为结束列、属性位、前景、背景。低位依次是粗体、暗淡、斜体、下划线、闪烁、反色、隐藏、删除线。-1 表示默认色，0–255 为索引，0x01RRGGBB 为真彩。响应里的 end 和 bytes 是 PTY 字节累计末端和本批字节数，不可当文本坐标。查询回复单列 replies，供会话所有者按需回写。

每次最多一批未确认输出，最长读取等待 250 ms。无常驻轮询，UI 只发消息。每实例最多 16 个在途请求，释放另有通道额度，释放时先屏蔽迟到事件。调用方必须在工作区切换时调用 workspaceChanged，或在销毁时 await release。注册表锁不等待 PTY 读写和回收。最多 64 个实例，每窗口 16，每工作区 8。每次 JSON 最多 192 KiB，写入最多 100000 字节，屏幕最多 512 列、256 行且不超过 32768 格。每实例缓存一屏比较副本，另有 #829 管道和 #834 历史限制。挂起请求按序完成，正常退出、显式释放或宿主错误结束后清除所有权。

## 复跑与结果

```powershell
cargo test -p editor-core --lib ffi::terminal::
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_ter_01_bridge_test.dart
flutter test --no-pub test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart
Pop-Location
```

[真实动态库测试](../../../app/test/parity_ter_01_bridge_test.dart)内含无外部文件的 Windows PowerShell 夹具。重建后连续 4 轮，每轮 4 项通过。编辑与合并回归共 49 项通过。原生 3 项通过。

| 用例 | 操作与预期 | 实测 |
| --- | --- | --- |
| parity-ter-01-bridge-normal | 启动 80×12，输入 abc，调整到 90×14 并由进程读取尺寸，输出 Emoji 和组合音标，带尾行退出 | 初始 12 行、回显少于 12 行、resize 14 行，夹具报告 90×14。FINAL_LINE 未确认时拒绝继续读，确认后退出码 37，未确认量 0 |
| parity-ter-01-bridge-boundary | 同一段 BOM、ZWJ、肤色、组合音标、CRLF、汉字、SGR 按字节拆分和合包。另输出 220000 字节并延后确认 | 全量相同，数据更新 2 行，未变时 0 行。👩🏾‍💻 为列 [1,7)、UTF-16 [1,8)，后续 e 加组合音标为列 [7,8)、UTF-16 [8,10)。慢消费达到 100000 后暂停，确认后恢复并读取尾标记 |
| parity-ter-01-bridge-failure | 旧版握手、损坏和超大 JSON、非法网格、重复打开和释放、跨代确认、等待期间换工作区 | 返回明确错误，重复释放安全，旧会话不可读取或释放新句柄。旧读返回空，新会话正常应答。150 ms 后台等待读取期间主 isolate 5 ms 计时器多次触发 |
| parity-ter-01-bridge-platform | Windows x64 真实 alula_core.dll、PowerShell 交互，另在 Rust 导出函数测试中启动 cmd | 两条路径均通过。Unix 返回 UnsupportedPlatform，#826 保持开放。未实测 Linux/macOS 原生 PTY |

首次 Dart 样本通过 contains 比较嵌套数组时误用列表身份，实际日志已有 [1,7,1,8]。改为在确定位置逐值检查并补测下一字素。未放宽文本校验。

[内存采样](parity-ter-01-bridge-probe.json)使用 `mem-probe watch --exe <editor-core 单测 exe> --arg ffi::terminal:: --arg --nocapture --duration 25 --interval 0.005 --label parity-ter-01-bridge`。约 0.08 秒共 7 个样本，Private Bytes 峰值 7.7 MiB、末端 40% 中位 5.2 MiB，结束列表为空。与[空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md)峰值 204.7、稳态 189.9 MiB 比较对象不同，不包含 Flutter 或长期运行开销。

本次只提供异步桥接和调用者接口，未接通工作台生命周期、设置、键位、菜单或渲染。未验证 UI 帧率、IME、三平台真机、应用异常终止和压力恢复，未执行 #911。GitNexus 预检对共享绑定和版本校验报告 CRITICAL，旧校验实现和内存释放路径保留。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 469 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4139 通过、14 跳过）和 Harness 100/100。Rust 1.101.0 的 editor-core 全目标 Clippy 也通过。GitNexus 变更分析为 HIGH，识别 7 条以 dispatch 为起点的路径，含分配、占用、启动键和回收。
