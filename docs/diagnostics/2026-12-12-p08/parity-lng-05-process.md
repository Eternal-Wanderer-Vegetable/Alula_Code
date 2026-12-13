# parity-lng-05-process · 外部语言进程按需启动和回收

关联 [#405](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/405)、P08 / feat-030、LNG-05。固定 Code-OSS 的 JSON 贡献在语言扩展激活时建立客户端，扩展停用时释放客户端。TypeScript 贡献按服务器角色配置并启动进程。本次记录对应工作台目前接入的 Rust provider。

[固定版 JSON 激活与停用](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/json-language-features/client/src/node/jsonClientMain.ts#L19-L63) · [固定版 TypeScript 进程启动](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/tsServer/spawner.ts#L56-L96)

工作台根据 Rust 文档所在的根启动或挂接进程。手动命令启动当前文档所属根，未打开 Rust 文件时可显式启动主根。已有 `--lsp-auto` 按打开的 Rust 文档触发，空窗口和只打开文件夹的场景保持零进程。可信工作区的同根视图复用进程，各根独立启动。移除根、切换工作区、撤销信任和退出都回收对应实例，关闭一个视图后同根进程仍可复用。启动和关闭握手在 Dart isolate 执行，关闭窗口等待已有回收任务完成。增加 ABI 70 的只读进程状态和仅挂接现有进程入口。FFI 的 UTF-16 口径延续。

Rust 的统一监管对语言进程使用 Windows Job Object 或 Unix 进程组。每个根独立推进启动、运行、退避和关闭，最多管理 64 个根。关闭可取消在途握手。启动失败退避从 250 ms 开始，上限 30 秒。首次崩溃可立即重试，连续崩溃进入有界退避。工作台报告失败并提供重试，状态检查复用现有诊断和资源监控节奏。正常退出先发送 `didClose`、`shutdown` 和 `exit`，拒绝退出由监管器强制回收。输出在读取线程解析，单帧头和正文分别受 8 KiB 与 32 MiB 上限约束。

[Windows Job Objects](https://learn.microsoft.com/en-us/windows/win32/procthread/job-objects) · [Rust Unix 进程组](https://doc.rust-lang.org/std/os/unix/process/trait.CommandExt.html#tymethod.process_group)

| 可控夹具 | 预期与 Windows x64 实测 |
|---|---|
| 空窗和同根复用 | 已加载可信双根工作区时进程数为 0。打开左根 Rust 文档时启动 1 个进程，分屏后左根 PID 保持一致 |
| 跨根隔离 | 打开右根时新增不同 PID。原生 fixture 中一个根卡在初始化，另一个仍进入 ready。取消前者后，后者及其子进程保持运行 |
| 撤销信任、退出 | 从受信状态撤销一个根后，双根工作区进入受限模式，两个根的进程都退出。重新授信并启动后，释放工作台再次回到零 |
| 启动失败和崩溃 | 缺少可执行文件时出现启动错误及退避。真实 PID 崩溃后首轮重启成功，第二次连续崩溃出现至少 500 ms 退避，期满后重新启动 |
| 输出阻塞及拒绝退出 | 对端突发写入 768 条约 4 KiB 消息后仍正常答复。过大的帧声明中止初始化。拒绝退出被强制回收，原生测试另用系统进程表验证父进程崩溃后子进程停止 |

## 复跑

```sh
cargo test -p editor-process --test process_supervision
cargo test -p editor-core --test p08_lsp_process_lifecycle -- --nocapture
cargo build -p editor-core --bin async_completion_fake_lsp
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_05_language_process_workbench_test.dart test/parity_lng_05_request_cancel_workbench_test.dart)
```

[进程夹具](../../../crates/editor-core/tests/p08_lsp_process_lifecycle.rs) · [工作台夹具](../../../app/test/parity_lng_05_language_process_workbench_test.dart) · [内存基线与定义](../../baselines/2026-10-26/README.md)

进程夹具以 0.25 秒间隔采集了 24 个 Windows Private Bytes 样本，最多同时有 7 个进程。峰值 7.67 MiB，尾部中位 4.04 MiB，采样结束为零进程。仓库 Release 空工作台基线 `alula-w2-empty` 为 204.7 MiB 峰值、189.9 MiB 尾部中位。当前数据用于调试进程夹具与回收验证，真实 rust-analyzer 及 Release 工作台的同场景对比待测。本机原始采样为 `E:/temp/alula-405-process-memory.json`。

## N.2 回填

- 第 1–3 条。对应固定版启动及释放贡献，使用 Rust 子进程夹具和真实 FFI 工作台夹具。Windows x64 为本地实测，Linux 托管 CI 见关联 PR。macOS 与实际 rust-analyzer 的行为待复验。
- 第 4 条。统一监管器管理子树，FFI 双侧更新到 ABI 70。工作台初始化与正常关闭使用后台 isolate，挂接现有资源时无握手等待。
- 第 5–7 条。记录了进程树、有界退避、跨根隔离、输出压力和重启证据。复用现有可见资源监控，空窗没有常驻语言服务。
- 第 8 条。技术设计、里程碑、对照矩阵、功能证据、进度与交接已回填。
