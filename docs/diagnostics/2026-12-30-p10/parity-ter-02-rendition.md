# TER-02 · SGR 样式与 OSC 调色板（#831）

2026-12-30，Windows 10.0.26300 x64，基于 #830 的 [#918](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/918) 合并提交 `06e44d34`。

## 对照方法

固定 Code-OSS [写入](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L558-L560)与[主题传入](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L1101-L1149)使用[锁定的 @xterm/xterm 6.1.0-beta.304](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/package-lock.json#L5509-L5515)，MIT，已核对包完整性值。未挂载 DOM 的样本没有返回颜色查询字节，改用真实 Edge 159.0.4402.78 的无头模式，在本地空白页创建并打开独立的 8×2 终端，使用默认主题，采集第一行每格、onTitleChange 和 onData。选项与测试两侧一致。另测自定义初始主题。这里未启动完整 VS Code 工作台。

[生成脚本](../../../crates/editor-terminal/tests/fixtures/parity-ter-02-rendition.cjs)仅用于刷新[固定样本](../../../crates/editor-terminal/tests/fixtures/parity-ter-02-rendition.json)，两轮生成结果一致。普通 [Rust 测试](../../../crates/editor-terminal/tests/parity-ter-02-rendition.rs)只读已登记样本，无需 Node 和 Edge。

```powershell
npm install --prefix "$env:TEMP/alula-vt-ref" --ignore-scripts --save-exact @xterm/xterm@6.1.0-beta.304 playwright-core@1.66.1
$env:NODE_PATH = "$env:TEMP/alula-vt-ref/node_modules"
node crates/editor-terminal/tests/fixtures/parity-ter-02-rendition.cjs
cargo test -p editor-terminal --test parity-ter-02-rendition -- --nocapture
cargo test -p editor-terminal --test parity-ter-02-vt
```

## 范围与结果

[分片解析](../../../crates/editor-terminal/src/vt/parser.rs)只在收到 BEL 或完整 ESC + 反斜杠后提交 OSC。[屏幕](../../../crates/editor-terminal/src/vt.rs)在写入时保存[字形和逻辑色](../../../crates/editor-terminal/src/vt/rendition.rs)，反色保留独立标志，原有索引随[会话调色板](../../../crates/editor-terminal/src/vt/osc.rs)变化。回复由会话持有者取出，解析器本身不执行系统操作。默认、索引和 RGB 三类分开比较。每条流按分块长度 1 到原始字节数全跑，合计 477 次、3816 个单元格。检查每次的最终标题和完整响应，逐字节时也检查中间标题。#830 的 150 组继续通过。

| 用例 | 操作与预期 | 实测 |
| --- | --- | --- |
| parity-ter-02-rendition-normal | flags、bright、extended、colon、erase、reset 组合和局部取消加粗、暗淡、斜体、下划线、闪烁、反色、隐藏、删除线及前背景色 | 逐格一致。含 0 和 255 索引，RGB 0/64/255、18/52/86，擦除仅保留背景 6，RIS 恢复默认样式 |
| parity-ter-02-rendition-boundary | title、index、special 用 BEL 和 ST 分别结束，拆开多字节标题和终止符。OSC 0/2、4、10–12、104、110–112 查询、变更与恢复 | 标题 first → 终端;📚。#abc 返回 a0a0/b0b0/c0c0，rgb:f/8/0 返回 ffff/8888/0000，恢复第 1 项后第 80 项仍保留自定义值。所有回复与参考逐字节一致 |
| parity-ter-02-rendition-failure | unknown、OSC 52、取消、非法 UTF-8、未完成 ST、两种结束符各 8 MiB 过长标题。另发 1000 次背景色查询，延后读取 | 无剪贴板或外部调用，标题和调色板未变，仍显示两个 !。超长各记录一次，恰达上限时正常。327 条完整响应可取，673 条超额计数，取完后可再次查询 |
| parity-ter-02-rendition-platform | 同机 Edge 参考与 Windows Rust 核心，另建两会话验证自定义主题 | 拆开的 ST 补齐前未应用标题或生成回复，恢复后前景回复 0101/0202/0303，另一会话保持默认。未验证 Unix PTY、原生渲染或实际 shell 往返 |

## 资源与未验项

OSC 有效载荷至多 4096 字节，过长后只保留丢弃状态。每会话一份当前和初始调色板、一个标题、最多 8192 字节待取的完整响应。超额丢弃整条并累加 dropped_replies，关闭释放。Windows x64 当前每格 20 字节，主屏沿用 524288 格上限，格数据最大 10 MiB，另计行和容器元数据。用 `mem-probe watch --exe <Debug 集成测试 exe> --arg --nocapture --duration 25 --interval 0.02 --label parity-ter-02-rendition` [采样](parity-ter-02-rendition-probe.json)约 0.14 秒，7 个样本，Private Bytes 峰值和末端 40% 中位均 0.9 MiB，结束无进程。此为小网格短测试，与最近[空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md)峰值 204.7、稳态 189.9 MiB 负载不同，不代表工作台内存增量。

没有改变 UTF-16 编辑/FFI 协议或工作台命令、菜单、键位、配置。未实现下划线颜色或线型渲染，未验证完整主题集成、IME、三平台设备和系统压力恢复。备用屏和输入模式留给 #832。N.2 整体及 #911 未复核。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 455 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4135 通过、14 跳过）和 Harness 100/100。
