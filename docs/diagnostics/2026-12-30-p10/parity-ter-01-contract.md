# TER-01 · PTY 会话契约与交互夹具（#825）

2026-12-30，基于 Alula `a3d357f5`，P10 / feat-032。P01 提供进程归属与异步请求约定。P05、P07 的工作台与设置验收尚未结束，本切片不依赖它们的 UI。

## 固定版映射

核对本地 Code-OSS 1.145.0 源码 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。
[ITerminalChildProcess](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/common/terminal.ts#L798-L852) 的 ready、data、exit、input、resize、shutdown 对应 [Session::dispatch](../../../crates/editor-terminal/src/lib.rs) 的 Ready、Output、Exited、Input、Resize、Close。
[TerminalProcess](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalProcess.ts#L339-L418) 允许退出后继续排出数据。Alula 由读端在最后一块后投递 OutputClosed，等待端投递 Exited，二者齐备后只交付一次 Finished。平台后端负责在发布数据前确认有效 PID，负责取消时回收迟到的句柄，以及异常断开时结束读端。

沿用 [P01.1](../2026-10-29-p01/p01.1-async-completion-contract.md) 请求号、版本失效、挂起、超时和幂等取消语义。启动键含窗口、终端、代次、请求号，重启必须换代。工作区归属复用 [P01.3](../2026-10-30-p01/p01.3-process-resource-supervision.md) 的 ProcessMetadata 和 Terminal 类型，启动失败沿用 I/O ErrorKind。输入输出借用字节切片，行列为非零网格尺寸。无 UTF-16 偏移、ABI 或编辑器修改。

本切片不注册命令、菜单、上下文、键位、设置或提供程序，无新增可见界面、实验开关、AI 或离线资源。没有常驻任务、进程表或历史缓冲。会话由调用方持有，除归属字符串外仅保存定长状态。夹具逐行限制 8192 字节，额外读一个字节检测越界。没有接入应用运行路径，未作应用内存改善声明。

## 复跑

```powershell
cargo test -p editor-terminal --test parity-ter-01-contract
cargo build -p editor-terminal --bin parity-ter-01-contract
$exe = (Resolve-Path target/debug/parity-ter-01-contract.exe).Path
$env:ALULA_TER_SENTINEL = 'win 中文'
$wd = New-Item -ItemType Directory -Force "$env:TEMP/终端 825"
Push-Location $wd
& $exe
$LASTEXITCODE
Pop-Location
```

在[夹具](../../../crates/editor-terminal/src/bin/parity-ter-01-contract.rs)中依次输入 `你好👩‍💻`、`:size`、`:exit 37`，每次回车。Windows 实际终端输出如下，末行是父进程读取的退出码。只读取指定的非敏感哨兵。

```text
tty stdin=true stdout=true stderr=true
cwd=E:\alula-p10-tmp\终端 825
sentinel=win 中文
cols=80 rows=24
echo=你好👩‍💻
cols=80 rows=24
exit=37
37
```

[自动化用例](../../../crates/editor-terminal/tests/parity-ter-01-contract.rs)在 Windows 通过 7/7。

| 用例 | 操作与预期 | 实测 |
|---|---|---|
| parity-ter-01-contract-normal | 真实终端读三个 TTY、目录、哨兵、尺寸和回显，退出 37 | 上述记录与预期一致 |
| parity-ter-01-contract-bytes | BOM、ZWJ、肤色、组合音标、CRLF、控制字节、非法 UTF-8 两字节切片往返，保留原字节。零行列拒绝 | 通过，尺寸上限交由平台适配器再次校验 |
| parity-ter-01-contract-race | 先退出后尾块和 EOF，重复退出不覆盖首个码。反序时先关闭、排空，再收信号 | 两种顺序均单次完成，Windows 32 位码与 Unix 信号可区分 |
| parity-ter-01-contract-cancel | 启动取消、超时、找不到程序、延迟 ready、重复关闭，错窗口、实例、代次或请求号 | 均无二次启动、越权写入或重复关闭效果 |
| parity-ter-01-contract-pipe | 重定向三个句柄，读目录、哨兵，拒绝 256 后改为 37，另测 EOF 与超长输入 | 三个 false，无尺寸，错误后可继续。EOF 退出 0，超限退出 2 |
| parity-ter-01-contract-unix | Linux/macOS 终端中运行 `ALULA_TER_SENTINEL='unix 中文' cargo run -q -p editor-terminal --bin parity-ter-01-contract`，同样输入，预期三个 true、TIOCGWINSZ 当前尺寸、对应目录和哨兵、退出 37 | 尚未实测，信号事件仅为受控输入，Unix PTY 见 #826 |

Windows 手工记录使用已有终端宿主。Alula 自建 ConPTY、交互 shell、缩放和中断见 #827，进程监督和背压见 #828、#829。未进行工作台视觉、IME、键鼠或三平台设备验收。

## N.2

专项命令见上。完整门禁按仓库顺序运行，Windows 手工夹具退出后再启动 Cargo，避免链接器替换运行中的程序。

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 438 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 全量 4135 通过、14 跳过）、`node scripts/validate_harness.mjs`（100/100）。首次全量运行与手工夹具争用 exe，退出夹具后完整重跑通过。

GitNexus 1.6.12 在索引新增文件后报告 critical。检查结构化结果，受影响步骤均标为测试专用常量 `KEY`，该节点的 ID 为空，关联包含 Dart 窗口等跨语言流程。`cargo tree -i editor-terminal --workspace` 只有新 crate 自身，当前无工作台或 FFI 调用。保留图谱告警，运行结果以上述独立验证为准。
