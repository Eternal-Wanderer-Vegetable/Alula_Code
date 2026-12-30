# TER-03 · Unicode 列宽与 UTF-16 命中（#833）

2026-12-30，Windows 10.0.26300 x64，基于 [#920](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/920) 合并提交 `9a4f62bb`。#830 提供增量 UTF-8 解析，#832 提供主备屏和区域操作。

## 参考与实现

固定 Code-OSS 的 [terminal.integrated.unicodeVersion](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalConfiguration.ts#L555-L564) 默认 11。[加载入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L1165-L1174)与[依赖锁](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/package-lock.json#L5482-L5515)对应 @xterm/addon-unicode11 0.10.0-beta.301、@xterm/headless 6.1.0-beta.303。核对包 integrity 后使用插件注册的宽度提供者枚举 0 至 0x10FFFF，合并非单列区间生成[查找表](../../../crates/editor-terminal/src/vt/unicode11.rs)，附[上游 MIT 许可](../../../crates/editor-terminal/src/vt/unicode11.LICENSE)。两轮生成表及参考帧一致。

- [解析](../../../crates/editor-terminal/src/vt/parser.rs)累计的是传输字节，包含转义序列和非法输入。[网格](../../../crates/editor-terminal/src/vt.rs)在双列字符后保留零宽占位，组合符、变体选择符和 ZWJ 附着前格。行尾剩一格时双列字符移到下行。覆盖、删除或擦除跨越半格时先断开整对。
- [行内快照](../../../crates/editor-terminal/src/vt/width.rs)按需生成。空格与空单元格映射为单个空格，续格不贡献文本。用 unicode-segmentation 1.14.0（MIT 或 Apache-2.0）做扩展字素分段，只有同时位于单元格和字素边界的位置可命中。Hit 包含行内 UTF-8、UTF-16 与列的左闭右开范围，允许从字素内部命中整个范围。行内字节偏移不可当作原始 PTY 偏移。编辑 FFI 协议不变。
- [尺寸和区间移动](../../../crates/editor-terminal/src/vt/modes.rs)以完整单元格对为单位，缩小时丢弃被矩形边界截断的宽字符，放大不复活半格。跨行历史和软换行重排由 #834 继续。本次命中限定在单行。孤立组合符无前格时占一个可寻址格。单列窗口不写入放不下的双列字符。未将这些策略计入上游一致性样本。

## 复跑与结果

[生成脚本](../../../crates/editor-terminal/tests/fixtures/parity-ter-03-width.cjs)用 8×3、无历史、Unicode 11 的参考终端整块和逐字节双跑。常规 [Rust 测试](../../../crates/editor-terminal/tests/parity-ter-03-width.rs)直接读取[固定帧](../../../crates/editor-terminal/tests/fixtures/parity-ter-03-width.json)。只有刷新参考时才需要 Node 和 npm。

```powershell
npm install --prefix "$env:TEMP/alula-vt-ref" --ignore-scripts --save-exact @xterm/headless@6.1.0-beta.303 @xterm/xterm@6.1.0-beta.304 @xterm/addon-unicode11@0.10.0-beta.301
$env:NODE_PATH = "$env:TEMP/alula-vt-ref/node_modules"
node crates/editor-terminal/tests/fixtures/parity-ter-03-width.cjs
cargo test -p editor-terminal --test parity-ter-03-width -- --nocapture
```

| 用例 | 操作与预期 | 实测 |
| --- | --- | --- |
| parity-ter-03-width-normal | cjk、acute、emoji、family、flags、variants。比较每格的完整字符、宽度和光标 | 中、扩展汉字各 2 列。e 加组合音标占 1 列。👩🏾‍💻 占 6 列、7 个 UTF-16 单元。混合行内第 4–9 列、UTF-16 第 4–10 单元均指向同一字素 |
| parity-ter-03-width-boundary | margin、combinedMargin、resize、overwriteRight/Left、clearRight/Left、eraseHalf、delete。测试最后一列、退格后覆盖、两侧清行、删除和尺寸变化 | 行尾宽字符在下一行列 0 起始，续格宽 0。两侧覆盖后不保留旧半格。另做 32000 次固定种子随机写入、插删、切屏、缩放，每步检查双列配对、UTF-16 解码和双向命中 |
| parity-ter-03-width-failure | malformed 和 bom 分开输入，另向同一格连续附加 33 个两字节组合音标 | 非法字节后仍显示 ab!，CRLF 后 c 在下一行。BOM 不占格。超过 64 字节后记录 OverlongCell 于第 67 字节，后文仍可显示 |
| parity-ter-03-width-platform | Windows 本机，参考无界面终端与 Rust 使用同一份字节流。按 1、2、3、5 字节和整块回放 | 17 组 19 帧，共 95 次检查，字符、宽度、光标、软换行均一致。#830–#832 回归通过。未实测 Linux/macOS 原生 PTY、字体、键鼠、输入法和缩放显示 |

## 资源与限制

Windows x64 每格由 20 字节增至 40 字节。主备屏各 524288 格上限，格数据最多各 20 MiB，组合附加内容按需分配，每格另限 64 字节，整页最坏再增加 32 MiB 有效载荷。另计行元数据、分配开销和调整大小时的新旧页。覆盖、清除或释放行时回收。行映射由请求方持有，终端不缓存。

[Debug 测试进程树](parity-ter-03-width-probe.json)使用 `mem-probe watch --exe <测试 exe> --arg --nocapture --duration 25 --interval 0.02 --label parity-ter-03-width` 采样约 0.33 秒，16 个样本，Private Bytes 峰值和尾部 40% 中位均 0.9 MiB，结束无残留。与[空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md)峰值 204.7、稳态 189.9 MiB 的采样对象不同，短时小网格测试不能推算最坏开销或工作台增量。未实现版本 6 的可选切换或修改设置界面，未完成系统压力、完整视觉和阶段验收。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 462 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4135 通过、14 跳过）和 Harness 100/100。另在隔离的 Rust 1.101.0 上通过 editor-terminal 全目标 Clippy。
