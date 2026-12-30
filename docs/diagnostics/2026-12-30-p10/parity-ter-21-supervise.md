# TER-21 · Windows 终端进程树监督（#828）

2026-12-30，Windows 10.0.26300 x64，基于 `fae22abd`。#827 的 ConPTY 可用，Unix PTY 仍待 #826。#914 将 Swift 扫描改在发布时运行，#915 修复 TypeScript 导航夹具。两项修复后的 [CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52731975675) 和 [CodeQL](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52731975606) 首轮通过。

## 映射与范围

固定版 [PtyService 生命周期](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/ptyService.ts#L314-L354) 按 id 注册进程和工作区，退出时注销。[销毁入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/ptyService.ts#L162-L174) 关闭所属 PTY。此次映射到后台工作线程的 [TerminalSupervisor](../../../crates/editor-terminal/src/conpty/supervisor.rs)。按窗口与终端 id 排他，操作必须匹配完整启动键，工作区身份来自宿主，独立于可变 cwd。

- 默认每个宿主 64、窗口 16、工作区 8 个槽，启动上限 10 秒，分级关闭宽限 250 ms。这些是可构造的本地策略，未声称上游具有相同数字。启动前检查容量，超额返回带作用域的 QuotaExceeded。取消时通知启动线程，仍在系统调用中的请求占用额度直到清理完毕。等待超时不会强制中断内核调用，迟到的结果不得接管新会话。宿主应及时领取启动结果并消费输出至退出事件，或主动取消。无定期轮询，退出前保留未交付的输出。
- [进程库](../../../crates/editor-process/src/process_scope.rs) 与原有 Git/LSP 路径共用不可继承、[最后一个句柄关闭时终止整组](https://learn.microsoft.com/windows/win32/api/winnt/ns-winnt-jobobject_basic_limit_information)的 Job。[Windows 创建层](../../../crates/editor-terminal/src/conpty/native.rs) 通过 [PROC_THREAD_ATTRIBUTE_JOB_LIST](https://learn.microsoft.com/windows/win32/api/processthreadsapi/nf-processthreadsapi-updateprocthreadattribute) 在创建时分配，避免先运行再收编的窗口。[ConPTY 等待线程](../../../crates/editor-terminal/src/conpty.rs) 在根退出时关闭 Job，移除 Terminal 登记，再关闭控制台。依靠内核句柄而非 PID 遍历回收。
- 工作区关闭限定窗口与工作区，窗口关闭覆盖该窗口内所有工作区。先关闭输入、在共享宽限内排空，仍未结束则由 PTY 析构终止根和整组。显式取消立即回收，关闭时允许放弃剩余字节。此处只提供 Rust 工作线程接口，未接入 UI、FFI 或 Shell 配置。队列、水位与慢消费者隔离属于 #829。

## 复跑与观察

使用[三代交互程序](../../../crates/editor-terminal/src/bin/parity-ter-21-supervise.rs)和[集成用例](../../../crates/editor-terminal/tests/parity-ter-21-supervise.rs)。执行 `cargo test -p editor-terminal --test parity-ter-21-supervise -- --nocapture`，另跑 `cargo test -p editor-terminal --test parity-ter-01-conpty` 验证 cmd、PowerShell、Ctrl+C、缩放、启动四处取消、退出尾部和满缓冲关闭。前者持有各子进程的只读等待句柄，避免将监督表删项误当成操作系统已回收。

| 用例 | 操作与预期 | Windows 实测 |
| --- | --- | --- |
| parity-ter-21-supervise-normal | 两窗口各启动根、子、孙三代，按工作区核对父子链与 Terminal 标记。关闭左侧后右侧仍交互 | 左 43156 → 38808 → 52508，右 11860 → 53208 → 54664。左侧关闭后右侧返回 reply=alive |
| parity-ter-21-supervise-boundary | 工作区、窗口、宿主上限分别设为 1、2、3。重复启动及三级超限须被拒，释放后同槽新代可用 | 重复键 AlreadyExists，三种 QuotaExceeded 均区分作用域。左侧新根 42184，旧键取消未影响新代 |
| parity-ter-21-supervise-failure | 零启动时限、缺失程序、启动中关闭四轮、拒绝读取和父进程意外退出均须回收 | TimedOut 和 NotFound，取消后额度归零。refuse 后 7.63 ms 内整组退出，本次未耗尽宽限。crash 返回 23，子 49576 与孙 43620 均已终止 |
| parity-ter-21-supervise-platform | Windows 关闭 30 秒后复查全部进程句柄、登记和宿主资源 | 两次运行均无遗留。首次预热后 144 → 144，采样运行 141 → 141。Unix 设备和进程组待 #826 |

进程号取自同一轮[采样记录](parity-ter-21-supervise-probe.json)。运行 `cargo build -p mem-probe` 后，使用 `target/debug/mem-probe.exe watch --exe <集成测试 exe> --arg --nocapture --duration 45 --interval 0.15 --label parity-ter-21-supervise`。201 个样本中进程树 Private Bytes 峰值 8.1 MiB，尾部中位 2.1 MiB，结束进程列表为空。对照最近的[空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md)峰值 204.7 MiB、稳态 189.9 MiB，本次是 Debug 夹具进程树，不能据此推断应用增量或优化比例。

未改变编辑协议、文本、选区、编码、保存或撤销语义。无可见页面、键位、菜单或新增离线资源。未验证真实多窗口 UI、跨平台视觉与 IME、断网、磁盘满、压力恢复或持久化重连。P10 与 N.2 不作阶段验收。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 444 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4135 通过、14 跳过）和 Harness 100/100。
