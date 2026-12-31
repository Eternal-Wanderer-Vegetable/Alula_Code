# TER-01 · Unix PTY（#826）

2026-12-30，macOS 27.0（26A428，arm64）实机，基于 `857ae445`（#825 由 #912 合入 `5c3887b4`，#827 Windows ConPTY 由 #913 合入）。分支 `codex/issue-826-unix-pty`。

## 固定版映射与范围

核对本地 Code-OSS 1.145.0 源码 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`：

- [终端参数](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalProcess.ts#L151-L174)：Unix `name` 为 `xterm-256color`，启动参数包含完整 `env`、`cwd`、`cols`、`rows`。
- [启动前校验](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalProcess.ts#L206-L307)与 [spawn/data/exit 接线](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalProcess.ts#L309-L354)。
- [尾部输出排空与强制结束](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalProcess.ts#L385-L420)、[shutdown 与输入](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalProcess.ts#L472-L503)、[resize](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalProcess.ts#L547-L583)。

本切片交付真实 Unix 主从 PTY 和控制会话：传递绝对程序路径、参数、完整环境、绝对 cwd 与初始行列；支持输入输出、窗口变化、Ctrl+C 行规程中断、前台进程组回收、`waitpid` 信号/退出码区分和尾部输出排空。沿用 #825 的 `Session` 状态机和交互夹具；不新增 ABI、UI、命令、键位、设置、提供程序或离线资产。shell 发现与默认环境合并留给 #836–#838，进程树预算留给 #828，双向背压留给 #829，Flutter 异步桥接留给 #835。没有新增全局常驻结构。

## 实现位置与资源边界

- [Unix 后端](../../../crates/editor-terminal/src/unix.rs)：`Launch { executable, args, env, cwd }`、`UnixPty::{spawn, write, resize, recv, shutdown}` 与 `Drop`。`env` 是子进程的完整环境，后端不继承也不改写父环境；程序与 cwd 必须是绝对路径，后端不搜索 `PATH`。
- [原生适配层](../../../crates/editor-terminal/src/unix/native.rs)：`openpty` 创建主从 fd 并设置初始 `winsize`；`setsid` + `TIOCSCTTY` 建立控制终端，`dup2` 三个标准流，重置信号处置与信号掩码，`chdir` 后 `execve`。exec/目录错误经 CLOEXEC 管道同步回传 errno，失败子进程在返回前回收。文件描述符遵守 CLOEXEC，子进程只保留 slave 与错误管道到 exec。
- 读线程用 `poll` 同时等待 master 与唤醒管道，经 16 槽 × 8 KiB 有界通道发送 `Output::Bytes`；Linux 的 `EIO` 与 `BrokenPipe` 视为正常挂断。等待线程调用 `waitpid`，`WIFEXITED` 映射 `Exit::Code`，`WIFSIGNALED` 映射 `Exit::Signal`。等待线程持有通道完成端，读线程 EOF 与根进程退出都完成后才投递一次 `Output::Exited`，因此退出后的尾部输出不会丢失。
- 接收方被丢弃时读线程切换为持续排空并丢弃字节，使已填满 PTY 输出缓冲的子进程能结束写系统调用并接收待决终止信号；`Drop` 先断开接收方、向根进程组和当前前台进程组发送 `SIGKILL`，无读线程时先关闭 master，再回收根进程、唤醒并 join 读线程。`shutdown` 先更新会话状态并向根进程组与前台进程组发送 `SIGHUP`，之后可继续用 `recv` 排空尾部输出。
- 每个活动会话持有 1 个 PTY master fd、1 对唤醒管道 fd、读/等待 2 个线程及上述有界队列；`Drop` 后全部关闭/join，无后台轮询或闲置任务。测试在整组会话前后比较 `/dev/fd` 数量，未做加速器的内存采样。

## 夹具与用例

复用 [#825 交互夹具](../../../crates/editor-terminal/src/bin/parity-ter-01-contract.rs)：打印三个 `isatty`、`cwd`、`ALULA_TER_SENTINEL`、`TIOCGWINSZ`，逐行回显（上限 8192 字节），支持 `:size` 与 `:exit N`。

复跑命令（macOS arm64 实测）：

```bash
cargo test -p editor-terminal --test parity-ter-01-unix -- --nocapture
cargo test -p editor-terminal
```

`cargo test -p editor-terminal` 通过 15 项（8 项 Unix PTY、7 项 #825 契约）；Unix 8 项的实测如下，前缀均为 `parity-ter-01-unix`。

| 用例 | 操作与预期 | macOS arm64 实测 |
|---|---|---|
| parity-ter-01-unix-fixture | 从含空格和中文的临时目录启动夹具，初始 100×28；检查三个 TTY、cwd、哨兵；resize 到 112×31、1×1、65535×65535 后 `:size` 报告新尺寸；按字节把 `测试 826 中文` 拆成 3 次写入（切开 UTF-8 序列）后再换行，夹具回显完整原文；`:exit 37` 返回 37；退出后写入和缩放返回 `BrokenPipe`，重复 `shutdown` 成功 | 全部符合：`tty stdin=true stdout=true stderr=true`、cwd 为 `/private/var/.../终端 826 ...`、`sentinel=alula826 中文`、四种尺寸均报告正确、`echo=测试 826 中文`、`exit=37` 位于退出事件前、状态 `Exit::Code(37)` |
| parity-ter-01-unix-env-args | `/bin/sh -c` 接收含空格和中文的位置参数，环境只传哨兵；同时用 `/usr/bin/env` 直接启动并核对完整环境列表 | 参数为 `arg one 中文`、`arg2`；`ALULA_UNRELATED` 与 `HOME` 均未被继承；`/usr/bin/env` 只列出 `ALULA_TER_SENTINEL` 与 `ONLY_KEY`，退出 0 |
| parity-ter-01-unix-modes | `/bin/sh -c` 初始规范模式：写单字节 `X` 不换行，应回显但不完成 `dd` 读取；再写换行后读到 `DONE_` 并退出 0。另一会话执行 `stty -icanon -echo` 后写 `Z` 不换行，`dd` 应立即读取并输出 `GOT_`，且不回显 `Z` | 规范模式 `X` 被回显、400 ms 内未出现 `DONE_`，换行后 `DONE_` 出现并退出 0；非规范模式 `Z` 不回显，`GOT_` 立即出现并退出 0 |
| parity-ter-01-unix-interrupt | 启动 `/bin/sh -i`，运行 `sh -c 'printf "START%s" _; exec sleep 30'`，读到 `START_` 后写入字节 `0x03`，再发送 `printf 'ALIVE%s\n' _` 与 `exit 23` | 前台 `sleep` 被中断，shell 继续执行并输出 `ALIVE_`，最终 `Exit::Code(23)` |
| parity-ter-01-unix-shutdown | 运行 `printf 'RUN%s\n' _; sleep 30`，收到 `RUN_` 后 `shutdown`，再 `recv` 直到退出 | 根进程以 `Exit::Signal(SIGHUP)` 退出，会话关闭；后续写入/缩放为 `BrokenPipe`，重复 `shutdown` 成功 |
| parity-ter-01-unix-tail | 8 次启动短命令 `printf 'tail%s\n' 826`，启动后等待 25 ms 再读取 | 每次先读到 `tail826` 再收到 `Exit::Code(0)`，无尾部丢失或挂起 |
| parity-ter-01-unix-failure | 重复 3 轮：不存在程序（`NotFound`）、不存在 cwd（`NotFound`）、无执行权限文件（`PermissionDenied`）、相对程序/cwd（`InvalidInput`）、含 NUL 参数/环境值、含 `=` 环境键（`InvalidInput`）；启动检查点在 1..=4 取消均返回 `Interrupted`；整组前后比较 `/dev/fd` 数 | 错误类别全部一致，四个取消检查点都在对应计数处返回 `Interrupted`，前后 fd 数相等（无泄漏/残留子进程） |
| parity-ter-01-unix-drop-and-reclaim | 丢弃 4 个运行 `sleep 30` 的 shell、2 个持续输出 `lots-of-output-826` 的 busy shell（验证输出缓冲满时仍可回收）以及 2 个交互 shell 中前台 `exec sleep 30` 的作业；检查根 PID、前台作业 PID、`/dev/fd` 数 | `drop` 均返回；根 PID 与前台 PID 在 5 秒内不可再探测（`ESRCH`），整组前后 fd 数相等；busy 会话在接收方丢弃后经排空成功结束，未复现 `waitpid` 等待挂起 |
| parity-ter-01-unix-platform | 平台记录：Linux 与 macOS 共用 `cfg(unix)` 实现和同一组测试 | macOS 27.0 arm64 以上全部通过；Linux 未在本机运行（本机无 Linux 设备、容器或虚拟机），留待托管 Linux CI 复跑，不将 macOS 结果外推为 Linux 实测 |

## N.2 复跑与验收边界

- `cargo fmt --check`：通过。
- `cargo clippy --workspace --all-targets -- -D warnings`：通过。
- `bash scripts/build_core.sh`：通过（产物已就绪 `app/native/`）。
- `cargo test -p editor-terminal`：15 项通过（8 项 `parity-ter-01-unix` + 7 项 #825 契约；Windows ConPTY 测试在 macOS 按 `cfg(windows)` 跳过）。
- `cargo test --workspace`：未通过；在未修改的 `editor-git` `remote` 集成测试有 4 项本机既有失败（`delete_ref::deletion_denied`、`push::force::force_atomic`、`push::force::force_denied`、`push::publish_rejected`），串行复跑同样失败，未触及该 crate；未将本次改动计为引入这些失败，也未宣告全仓通过。`editor-terminal` 单独运行见上一条 15 项通过。
- `flutter analyze` / `flutter test` / `bash init.sh`：本机没有 Flutter 3.50.3 SDK（常见安装位置与 PATH 均无 `flutter`），未运行；本次改动只在 Rust `editor-terminal`，无 Dart/ABI/工作台路径修改。`Cargo.lock` 未变化。
- GitNexus 影响/变更分析：本会话对 `node .gitnexus/run.cjs` 的提权调用被拒绝，未执行图分析；`git grep editor-terminal` 显示目前只有工作区成员与自身引用，无既有跨 crate 调用方。

未验证项：Linux 实机交互（上述全部用例待托管 Linux CI/设备回填）、Flutter 工作台与 FFI 异步桥接（#835）、进程树监督与资源限额（#828）、双向背压上限（#829）、shell 发现与用户默认环境合并（#836–#838）。本记录不宣告 P10 阶段验收或工作台视觉/输入法验收。
