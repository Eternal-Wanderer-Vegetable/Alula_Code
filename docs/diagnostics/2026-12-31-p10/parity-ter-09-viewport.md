# TER-09 · 独立终端视口（#839）

2026-12-31，Windows 10.0.26300 x64。基于 [#926](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/926) 的 `43fbe9e4`，前置 #835 已合并。范围为独立宿主，工作台接入交给 #840。

## 交互映射

| 固定 Code-OSS 入口 | 实现与约束 |
| --- | --- |
| [挂载](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L510)和[焦点](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L840-L845) | [TerminalViewport](../../../app/lib/terminal/terminal_viewport.dart) 按下取得焦点，隐藏时移除绘制与焦点。可替换宿主。[控制器](../../../app/lib/terminal/terminal_view_controller.dart) 独占桥并保留最新一页，隐藏时继续消费和确认数据。所有者关闭会话或工作区切换都会释放桥。 |
| [选择和输入](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L320-L326) | [网格](../../../app/lib/terminal/terminal_grid_painter.dart) 按列命中整组 UTF-16 单元，反向拖动同样适用，软换行不拼 LF。帧改变后清空旧选择。支持普通字符、回车、退格、Tab、Esc、应用/普通方向键与无选择时 Ctrl+C。服务队列按序写出，每轮最多 16 笔，待写上限 256 笔和 100000 字节。 |
| [尺寸](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L562-L564)和[滚动](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L764-L776) | 布局结束后按单元格取整，默认 9×18，最小 1×1，最大 512 列、256 行且总量 ≤32768。只留最新尺寸与有界滚动增量。滚轮经 [TerminalBridge](../../../app/lib/bridge/alula_terminal.dart) 向 [Rust 会话](../../../crates/editor-core/src/terminal_host.rs) 请求滚动，历史与换行仍由 VT 管理。输入回到底部。 |
| 输出和样式 | [Frame](../../../crates/editor-core/src/terminal_frame.rs) 输出可见行差异和光标、模式等元数据，初始和 resize 发整页，调色板仅随整页或颜色变化发送。旧帧丢弃，缺帧报错。用 [Rust](../../../crates/editor-core/src/ffi.rs) / [Dart](../../../app/lib/bridge/alula_core.dart) ABI 131 校验新命令与载荷。绘制按样式区段解析背景、前景、反色、暗色、粗斜体、隐藏、下划线和删除线，焦点决定实心或空心光标。 |

控制器在工作线程上一次只挂一个读请求，空闲最多阻塞 48 ms，超时不生成帧、不查状态、不触发绘制。收到数据后更新页面并 ACK，释放后终止。绘制时遍历当前可见网格，未实现脏矩形局部重绘。每个视图最多持有 512 个 TextPainter，按最近使用淘汰，隐藏、切换会话或销毁时释放。

## 可复现测试

```powershell
cargo test -p editor-core --lib ffi::terminal::
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub --reporter expanded --concurrency=5 test/parity_ter_09_viewport_test.dart test/parity_ter_08_env_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart
Pop-Location
```

[独立宿主与 PowerShell 夹具](../../../app/test/parity_ter_09_viewport_test.dart) 5 项通过，含回归 64 项通过。Rust 终端 FFI 4 项通过。

| 用例 | 操作与预期 | 实测 |
| --- | --- | --- |
| parity-ter-09-viewport-normal | ConPTY 运行交互式 PowerShell。发送 SGR、中文与 Z，进入、退出 1049 全屏并退出子进程 | 中占列 [0,2)，粗体、前景 1，光标 (3,0) 可见。切换 alternate 再恢复中Z，退出码 37。组件拖动选中 READY，按 a 和回车回显 ECHO=a，焦点随隐藏释放，再挂载显示隐藏期间写入的行。滚轮 -54 回看 3 行 |
| parity-ter-09-viewport-boundary | 最小尺寸后连续 101 次变更。检查缓存、宽字符、游标与回滚 | 仅发生两次 resize，进程回报 80×12。超大尺寸钳制到 512×64，513 个字形后剩 512，释放后 0。反选宽字符、Emoji 与组合音标保持完整。回看 10 行光标在视口外，键入回到底部 |
| parity-ter-09-viewport-failure | 重放旧帧、跳号、缺行、超额输入、工作区切换与退出后键入 | 旧帧未覆盖新行，跳号与不完整整页报错，120000 字节被拒，切换后读取终止且待写归零，关闭后拒绝写入 |
| parity-ter-09-viewport-platform | Windows 下输出 240000 个数字，同时键入并编辑保存另一个 Rust 文档 | 收到 TAIL 和后续回显，含 BOM、ZWJ、肤色、组合音标与 CRLF 的文件逐字节一致。未 resize 的会话只收到初始整页，稳定后观察 200 ms 版本未变化。原生回看和调色板变更可单独产生增量 |

## 视觉对拍

在 Windows 的临时目录中安装 @xterm/xterm 6.1.0-beta.304 与 playwright-core，将 NODE_PATH 指向该目录下的 node_modules。用 [参考脚本](../../../tools/vscode-parity/parity-ter-09-viewport.cjs) 生成[输入与网格](parity-ter-09-viewport-reference.json)。两端使用同一台机器、Consolas 14、DPR 1、黑底白字、24×5、185×85 px。Flutter 侧按同一内容构造固定样式帧并以实测格宽绘制，Windows 进程通路另测。

```powershell
$env:ALULA_TER09_CAPTURE = $env:TEMP
node tools/vscode-parity/parity-ter-09-viewport.cjs $env:ALULA_TER09_CAPTURE
Push-Location app
flutter test --no-pub --reporter expanded test/parity_ter_09_viewport_test.dart
Pop-Location
Remove-Item Env:ALULA_TER09_CAPTURE
```

| Edge 159.0.4402.78 xterm.js | Flutter 3.50.3 | RGB 绝对差，无抗锯齿掩膜 |
| --- | --- | --- |
| ![参考](../../../tools/vscode-parity/goldens/parity-ter-09-viewport-reference.png) | ![实测](../../../tools/vscode-parity/goldens/parity-ter-09-viewport-actual.png) | ![差异](../../../tools/vscode-parity/goldens/parity-ter-09-viewport-diff.png) |

三段背景的闭区间分别为 x=0–61、62–122、123–184，y=17–33，四边误差均为 0。修复了非整数列宽背景抗锯齿导致的暗缝。仍有 1861 / 15725 个像素不同，集中在字体栅格化、基线和下划线。未判定完整像素一致。未覆盖完整 Code-OSS 桌面、IME、多 DPI、闪烁、全部主题与字体、Unix PTY #826、Linux/macOS 实机或极端资源压力。#911 留待阶段复核。

[测试进程树](parity-ter-09-viewport-probe.json) 包含 Flutter tools 与编译器。mem-probe 每 0.25 秒采样，19 个样本，Private Bytes 峰值 809.8、末端 40% 中位 774.7 MiB，结束列表为空。与 [Release 空工作台](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 测量对象不同，不能据此计算工作台开销。GitNexus 对共享 ABI 绑定报 CRITICAL、同名 get 报 HIGH，已核对桥、测试和视图内缓存调用。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 472 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4167 通过、14 跳过）和 Harness 100/100。另用 Rust 1.101.0 对 editor-core 全目标执行 Clippy，零警告。
