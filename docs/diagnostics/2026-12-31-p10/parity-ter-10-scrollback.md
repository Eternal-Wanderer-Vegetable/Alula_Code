# TER-10 · 有界滚动历史与重排（#834）

2026-12-31，Windows 10.0.26300 x64，基于 [#921](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/921) 合并提交 `f4cb4b98`。#832 和 #833 已合入。

## 入口与语义

固定 Code-OSS [scrollback 配置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalConfiguration.ts#L329-L333)默认 1000 行，交给 [xterm 初始化](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L252)和[翻页、回底、清除命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L766-L805)。

- [主屏历史](../../../crates/editor-terminal/src/vt/history.rs)由 Terminal 持有，set_scrollback 可实时改变行数。按需要分配，按最早行优先淘汰，满时复用行。额外硬上限是 100000 行和 524288 格，取三者中最小容量。统计项区分请求值、有效容量、存量、格数、淘汰行数和显式清除量。备用屏不向主屏历史写入。
- [解析入口](../../../crates/editor-terminal/src/vt.rs)区分 ED 2 清当前屏、ED 3 清历史和 clear_buffer 保留提示行。上滚时按距底部的偏移保留阅读位置，超出范围时钳到最早存量。标记使用行身份的弱引用，不持有内容，清除、淘汰或区域替换后不可解析。多个带标记的旧行合并到同一行时保留第一个，其余失效。切到备用屏时主屏标记暂不可见。
- [尺寸调整](../../../crates/editor-terminal/src/vt/modes.rs)按软换行合并、重新按完整格分割，去掉宽字符行末填充。保留样式、组合后缀与有效锚点。当前光标所在逻辑行沿用参考默认 reflowCursorLine=false，交给 shell 重绘。备用屏仅作矩形调整。重排按新容量逐行生成，在确认必被淘汰时跳过单行扩容。

## 对拍

[生成程序](../../../crates/editor-terminal/tests/fixtures/parity-ter-10-scrollback.cjs)从固定版 headless + Unicode 11 采集 8×3 起始网格，[参考帧](../../../crates/editor-terminal/tests/fixtures/parity-ter-10-scrollback.json)连续两轮一致。常规[集成测试](../../../crates/editor-terminal/tests/parity-ter-10-scrollback.rs)不需要 npm。只有刷新样本时需要前三条命令。

```powershell
npm install --prefix "$env:TEMP/alula-vt-ref" --ignore-scripts --save-exact @xterm/headless@6.1.0-beta.303 @xterm/xterm@6.1.0-beta.304 @xterm/addon-unicode11@0.10.0-beta.301
$env:NODE_PATH = "$env:TEMP/alula-vt-ref/node_modules"
node crates/editor-terminal/tests/fixtures/parity-ter-10-scrollback.cjs
cargo test -p editor-terminal --test parity-ter-10-scrollback -- --nocapture
```

| 用例 | 操作与预期 | 结果 |
| --- | --- | --- |
| parity-ter-10-scrollback-normal | scroll、shrink、height。输出 0–7，翻页、追加、回底、动态改容量，增减行数 | 上滚一页从 5 到 3。追加 8 时保持 3，追加 9 淘汰首行后变 2，首行仍显示 3。高度 3→5→2 时基线 5→3→6 |
| parity-ter-10-scrollback-boundary | zero、region、reflow、wide。零容量和局部区域，改变列数，检查编号和 CJK 跨行 | 零容量仅保留屏内行。100 个带绿色、汉字和组合音标的长行在 16→11→27→16 列间重排，0040 保持在阅读锚点，完整输出文本和样式一致 |
| parity-ter-10-scrollback-failure | clear、alt。淘汰、缩容到零、切屏、清除不同缓冲区、跨会话解析标记 | 不会把旧标记映射到复用行。ED 2 后保留 5 行历史，ED 3 后为 0，clear_buffer 保留 last 到行 0。备用屏清除不破坏主屏及阅读位置 |
| parity-ter-10-scrollback-platform | Windows x64，参考与 Rust 每步比较历史与可见行文本、软换行、视口、基线和光标 | 9 组 38 帧一致。128×2 输入 10000 行时保留 4096、淘汰 5903，缩至零累计淘汰 9999。1×1 输入 100003 行保留 100000，改为 4096 列保留 128、累计淘汰 99875 |

## 资源与限制

Windows 上格存储额外上限约 20 MiB，组合内容最多另计 32 MiB，容器、行元数据和调整大小过程中新旧缓冲区另计。10 万窄行扩为 4096 列的用例暴露出大量无效临时分配，跳过确定淘汰的行后同一组 4 个 Debug 测试从 3.93 秒降至 0.07 秒。单次观测，未作通用吞吐断言。

[采样](parity-ter-10-scrollback-probe.json)使用 `mem-probe watch --exe <测试 exe> --arg --nocapture --duration 25 --interval 0.005 --label parity-ter-10-scrollback`。实跑约 0.08 秒，8 个样本，进程树 Private Bytes 峰值 23.2 MiB，尾部 40% 中位 8.7 MiB，结束进程列表为空。与最近[空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md)峰值 204.7、稳态 189.9 MiB 的采样负载不同，不能推算工作台增量或长期稳态。

本次仅交付核心配置和控制入口。工作台设置、快捷键、UI 滚动、查找和 shell 标记接入待后续，未更改 FFI。未实测 Unix PTY、三平台设备、资源故障及完整视觉，不认定阶段复核通过。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 466 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4135 通过、14 跳过）和 Harness 100/100。隔离 Rust 1.101.0 的 editor-terminal 全目标 Clippy 同样通过。
