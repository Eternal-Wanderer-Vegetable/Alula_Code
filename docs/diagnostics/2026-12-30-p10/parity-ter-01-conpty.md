# TER-01 · Windows ConPTY（#827）

2026-12-30，Windows 10.0.26300，基于 `5c3887b4`。前置 #825 由 [#912](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/912) 合入，#826 需要 Unix 设备，仍待验证。

## 范围与入口

- 固定 [Code-OSS TerminalProcess](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalProcess.ts#L161-L187) 选择 ConPTY、设置初始行列，并在 [收发和退出](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalProcess.ts#L327-L418) 和 [输入与缩放](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalProcess.ts#L495-L579) 处理交互。
- [Rust 后端](../../../crates/editor-terminal/src/conpty.rs)接收 #825 的会话、绝对可执行路径、已按宿主规则引用的可信命令尾和绝对工作目录。继承父环境。独立启动配置与环境合并留给 #836–#838。[Win32 适配层](../../../crates/editor-terminal/src/conpty/native.rs)动态检查系统三个导出，缺失返回 Unsupported。固定版的具体构建号策略、私有 ConPTY DLL 和光标继承选项尚未复现。本次不捆绑外来 DLL，无新增离线资产。
- 参照 [Microsoft 创建流程](https://learn.microsoft.com/windows/console/creating-a-pseudoconsole-session) 创建双向管道与属性列表。第一次从重定向宿主启动时，夹具读到三个 false。按 [microsoft/terminal#11276](https://github.com/microsoft/terminal/issues/11276) 设置启动标志，避免复制宿主的标准句柄，重跑得到三个 true。
- 每个实例拥有进程、输入端和伪控制台。读线程发送至多 16 个 8 KiB 块，另有读缓冲及在途块。等待线程阻塞等候进程退出并[关闭伪控制台](https://learn.microsoft.com/windows/console/closepseudoconsole)，读取继续到 EOF。两端都结束后交付一次退出码。放弃会话先断开收件方，终止根进程并回收线程。该接口供后台工作线程使用，当前没有 UI、命令、键位、设置、菜单、提供程序、AI、编辑器文本或 ABI 改动。进程树预算、双向背压和 Flutter 接入分别由 #828、#829 和 #835 跟进。

## 用例与复跑

`cargo test -p editor-terminal -- --nocapture`。实际使用 [Windows 宿主测试](../../../crates/editor-terminal/tests/parity-ter-01-conpty.rs) 与 [#825 交互夹具](../../../crates/editor-terminal/src/bin/parity-ter-01-contract.rs)。10 项通过，其中一项包含下列多次原生启动。

| 用例 | 操作和预期 | Windows 实测 |
|---|---|---|
| parity-ter-01-conpty-shell | 分别由 cmd.exe 和 Windows PowerShell 运行带空格和中文目录中的 probe.exe，三个标准流应为 TTY | 两者均 true，cwd 包含 `终端 827`，仅哨兵 `alula827` 被打印 |
| parity-ter-01-conpty-size | 初始 100×28，超出有符号行列上限拒绝，再调至 112×31 后输入 `:size` | 两者均符合，非法尺寸不破坏会话 |
| parity-ter-01-conpty-input | 输入 `测试 827` 和 `:exit 37` | 两者都有夹具前缀 echo，末尾 exit=37 位于退出事件前，非零码保持，失效后写入和缩放返回 BrokenPipe |
| parity-ter-01-conpty-interrupt | 在两个 shell 各自运行的前台程序中发送字节 03，验证 shell 继续接收指令 | cmd 恢复提示符并展开环境变量，退出 9。PowerShell 恢复自定义提示符，退出 17 |
| parity-ter-01-conpty-failure | 在四个启动检查点取消，重复尝试不存在的程序、无效 cwd 和嵌入 NUL，注入缺少 API 和无效句柄错误码 | 取消返回 Interrupted，错误启动均拒绝，缺失返回 Unsupported，错误码 6 保留。旧系统缺失导出仅为模拟 |
| parity-ter-01-conpty-drain | 12 次启动短命令，延后读取尾块，再丢弃正在大量输出的会话 | 12 次均有 tail827 和退出 0，丢弃时没有挂起。独立测试进程句柄 131 → 131 |

句柄对照使用 GetProcessHandleCount。初次尝试缺失程序时观察到 93 → 131，单独用 Rust 标准库 Command 启动同一缺失路径也复现 93 → 131。此后以同进程完成对照后的数量为基线，计入重复失败、取消、正常退出和未读输出关闭。没有推断首次增量的内部归属。

从 PowerShell 直接跑测试时 Ctrl+C 正常，从 Git Bash 启动的首轮全仓测试则超时。追加探针看到中断后的命令仍由夹具回显。Windows 允许进程[继承忽略 Ctrl+C 的标志](https://learn.microsoft.com/windows/console/setconsolectrlhandler)。交互夹具在自己的 stdin 为 TTY 时恢复默认处理，不改宿主，也不改变重定向行为。两种宿主重跑均通过，Git Bash 下进程句柄 136 → 136。实际应用主动忽略信号的情况不保证中断。

### 进程树采样

在 `cargo build -p mem-probe` 后，对上述集成测试 exe 执行 `target/debug/mem-probe.exe watch --exe <test.exe> --arg --nocapture --duration 8 --interval 0.25`。见[原始采样](parity-ter-01-conpty-probe.json)。11 个样本，Private Bytes 峰值 56.9 MiB，最后一次有效样本 10.0 MiB，结束进程列表为空。采样时测试自身记录 128 → 128 个句柄。最近的[空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md)为峰值 204.7 MiB、稳态 189.9 MiB，覆盖完整 Release 应用。本次为独立 Debug 测试进程树，不能据此计算应用内存增量或优化比例。

### 验收边界

未在旧版 Windows、Unix 或 Flutter 工作台实测。当前证据仅覆盖 Windows 系统 ConPTY 和 Rust 生命周期，未宣告工作台视觉或 P10 阶段验收。

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 441 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4135 通过、14 跳过）和 Harness 100/100。GitNexus 全范围检查风险低，未返回 partial 或 truncated 告警。
