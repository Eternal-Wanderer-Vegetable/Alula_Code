# TER-21 · 终端有界队列与背压（#829）

2026-12-30，Windows 10.0.26300 x64，基于 `6814d33e`。前置 #828 由 [#916](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/916) 合入。

## 入口与约定

固定 Code-OSS [输出暂停](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalProcess.ts#L330-L341)、[写入](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalProcess.ts#L495-L502)与[确认恢复](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalProcess.ts#L611-L629)在已解码的字符上应用[水位](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/common/terminal.ts#L892-L913)。这里是 PTY 与 VT 解码器之间的[原始字节队列](../../../crates/editor-terminal/src/flow.rs)。水位按字节限制内存，不能把多字节序列计数等同于上游字符计数。没有改动文本位置或 FFI 的 UTF-16 约定。

- 每个方向分别计入已接收、已交付、已确认、未确认峰值、暂停与恢复次数、关闭及错误状态。最大批次 8192 字节，未确认数包含尚未交付的部分。达到 100000 字节暂停，严格低于 5000 再恢复。每个流一个字节缓冲区，另有读线程栈上 8192 字节和写线程当前批次。容器分配容量可大于有效载荷，内核缓冲与调用方已经保留的数据不计入水位。
- [ConPTY](../../../crates/editor-terminal/src/conpty.rs)读线程仅在本会话上等待条件变量，独立写线程完成管道写入后确认。write 返回成功表示整批入队，调用方应检查 flow_status 及最终统计。超长返回 InvalidInput，空间不足返回 WouldBlock，调用方保留该批次稍后重试。正常退出随最终事件提供输入写入情况，取消或显式关闭允许放弃剩余数据。
- [监督接口](../../../crates/editor-terminal/src/conpty/supervisor.rs)按完整启动键收发。recv_batch 的 end 是该代累计交付末端，处理后按顺序确认。重复确认无副作用，倒退、超过已交付量或错误代际被拒。退出等最后一批确认；同步 recv 在交付时自动确认，不能混用尚未确认的显式批次。读写线程在关闭时唤醒，控制操作无需排队占用数据额度。只用于后台宿主，UI 不应直接阻塞等待读取、启动或回收。

## 复跑与观察

执行 `cargo test -p editor-terminal --lib -- --nocapture` 与 `cargo test -p editor-terminal --test parity-ter-21-flow -- --nocapture`。另单独运行[真实 ConPTY 用例](../../../crates/editor-terminal/tests/parity-ter-21-flow.rs)六轮。首次夹具将 System32 和 cmd.exe 写成带正斜线的路径，cmd 报无法创建目录或文件后退出。改用原生路径逐段拼接，额外记录提前结束时的输出前缀。

| 用例 | 操作与预期 | 实测 |
| --- | --- | --- |
| parity-ter-21-flow-normal | 0–255 循环至 700037 字节，慢读 1 ms，每批确认，逐字节比较含 37 字节尾部 | 全量相等，最高 100000，暂停与恢复各 7 次，最后积压为零 |
| parity-ter-21-flow-boundary | 填满后只取不确认，分别确认至剩余 5000 和 4999，拒绝超额、陈旧、未交付的确认与过长写入 | 取出未释放额度，5000 仍暂停，4999 恢复一次。末尾未确认时限时读返回 Timeout，确认后才返回预设错误 |
| parity-ter-21-flow-failure | 读线程被满队列阻塞时取消。Windows 同时灌满输出、写入至 WouldBlock，验证拒收未改变累计接收量，另一会话继续交互 | 生产者被唤醒。采样轮两次输入累计入队 106496，已写 8192，未确认峰值 98304。另一会话正确回显。含输入和回显的取消、工作区关闭分别约 31 和 130 ms |
| parity-ter-21-flow-platform | cmd 连续生成 12000 个编号行，暂停后慢消费，逐行核对序号、内容、尾行和退出码。ConPTY 可自行生成控制序列 | 连续六轮各交付并确认 444980 字节，峰值 100000，暂停与恢复各 1 次。无缺行或乱序，退出码 0。未验证 Unix PTY |

[采样与夹具日志](parity-ter-21-flow-probe.json)来自 `target/debug/mem-probe.exe watch --exe <集成测试 exe> --arg --nocapture --duration 25 --interval 0.1 --label parity-ter-21-flow`。12 个样本的进程树 Private Bytes 峰值 21.8 MiB，末端 40% 中位 13.3 MiB，结束进程列表为空。测试约 1.15 秒，不能据此判断长期稳态。最近[空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md)为峰值 204.7 MiB、稳态 189.9 MiB，采样对象不同，不能推出应用内存增量。

本次不增加可见页面、命令、菜单、键位、配置或离线资产。工作台线程的端到端集成、字符解码、渲染与 IME、三平台设备交互、断网、磁盘满和压力恢复留待后续。未验收 P10 或 N.2 全阶段。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 448 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4135 通过、14 跳过）和 Harness 100/100。
