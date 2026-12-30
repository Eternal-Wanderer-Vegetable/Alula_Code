# TER-04 · 终端退出与重启（#841）

2026-12-31，Windows 10.0.26300 x64。基于 [#928](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/928) 的 `d8f10eca`。本票更新 #840 的退出策略，普通退出自动移除，显式 waitOnExit 保留末帧。

## 固定版与行为

| Code-OSS 4bda7217 | Alula 实现 |
| --- | --- |
| [子进程检测](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/childProcessMonitor.ts#L110-L136) | 复用 [ConPTY 的独立作业](../../../crates/editor-terminal/src/conpty.rs)。[Win32 查询](../../../crates/editor-terminal/src/conpty/native.rs) 读取活跃数，只有 shell 与单个子进程时按句柄核对作业成员，返回文件名去扩展名。通过[监督器](../../../crates/editor-terminal/src/conpty/supervisor.rs)、[会话状态请求](../../../crates/editor-core/src/terminal_host.rs)和[控制器](../../../app/lib/terminal/terminal_view_controller.dart)传递 hasChildProcesses 与可选 childName。Rust 与 Dart ABI 从 131 升至 132。查询失败保守提示。仅在需要决策或显式 status 时查询，不使用后台计时器。 |
| [终止](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalService.ts#L430-L445)和[关窗](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalService.ts#L650-L667) | [工作台命令](../../../app/lib/workbench/workbench_terminal_panel.dart)使用前缀 workbench.action.terminal.。kill 处理活动项，killAll 处理快照中的全部实例。terminal.integrated.confirmOnKill 设为 panel 或 always 时仅在有作业时确认，editor 与 never 不弹面板确认。confirmOnExit 的 always 对活跃实例提示，hasChildProcesses 只在有作业时提示，never 不提示。ignoreProcessNames 只过滤单个伴随程序。关闭取消后恢复焦点，[主窗口](../../../app/lib/workbench/workbench_page.dart)确认后等待释放再交给系统。 |
| [退出处理](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts#L1734-L1816) | 正常退出静默，非零状态按 showExitAlert 显示通知。主动终止先解除绑定，迟到完成不会再通知。[newWithProfile](../../../app/lib/workbench/workbench_terminal_profiles.dart) 参数 waitOnExit 支持 true 或最多 1024 个 UTF-16 单元的消息。等待时显示状态和提示、拒绝输入，第一个非修饰键移除。最后一项按 hideOnLastClosed 决定隐藏或回到空态。 |
| [重新启动](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts#L1957-L1963) | [面板模型](../../../app/lib/terminal/terminal_panel.dart)在 relaunch 时先按名称重新解析当前有效配置、环境与安全确认，再解除旧控制器、等待回收并使用原 ID、位置和行列创建新代次。启动失败只保留配置名与等待提示，可关闭错误或重试。模型继续限 16 项、1 个待启动，作业句柄仅由等待线程长期持有，查询端持弱引用。 |

## 复现

```powershell
cargo test -p editor-terminal --test parity-ter-04-lifecycle
cargo test -p editor-core --lib ffi::terminal::
bash scripts/build_core.sh
Push-Location app
flutter.bat test --no-pub --reporter expanded --concurrency=5 test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/modal_editor_test.dart test/auxiliary_window_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart
Pop-Location
```

[原生测试](../../../crates/editor-terminal/tests/parity-ter-04-lifecycle.rs) 1 项，FFI 4 项，[面板入口](../../../app/test/parity_ter_04_panel_test.dart)含[生命周期用例](../../../app/test/parity_ter_04_lifecycle.dart) 9 项，Flutter 组合回归共 266 项通过。

| 用例 | 操作与预期 | 实测 |
| --- | --- | --- |
| parity-ter-04-lifecycle-normal | 交互 PowerShell 启动前台 cmd，终止时先取消再确认，随后关闭空闲 shell | 取消后原 PID 存活并恢复焦点，确认后 PID 消失。空闲时无对话框。最后一项默认隐藏。非零退出显示 17 并回退到另一实例。showExitAlert=false 下 17 和 0 均无退出通知 |
| parity-ter-04-lifecycle-boundary | 关闭含后台标签前台作业和另一个活动 shell 的窗口。另测空闲 always、ignoreProcessNames=[cmd]、hideOnLastClosed=false | 取消后第二实例仍可输入，确认后两个 PID 均在关闭回调前消失。always 对空闲实例也询问。单个 cmd 被忽略时直接关闭。关闭后可按设置保留空面板 |
| parity-ter-04-lifecycle-failure | 缺目录时关闭错误，或建目录后重试指定配置。等待按键，检查修饰键、普通键和写入 | 关闭错误未误杀原会话。重试后子进程回报 DIR=absent，退出码 17 与 FINISHED 同屏，写入被拒，Shift 保留，空格移除 |
| parity-ter-04-lifecycle-platform | 两个独立 Windows 作业，嵌套 cmd 进入及退出。另在面板打印旧标记后 relaunch 并回读尺寸 | 检测从空闲转为有单个 cmd 再回空闲，第二作业不受影响。重启后原 PID 已消失，新实例 ID 与尺寸不变、PID 已变，旧控制器拒写，新屏无旧标记且能响应命令 |

[mem-probe](parity-ter-04-lifecycle-probe.json) 每 0.25 秒采样，60 个样本，含 Flutter tools 和编译器的进程树 Private Bytes 峰值 1604.6、尾部 40% 中位 1509.8 MiB，结束列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 为不同对象，不能推断应用增量。GitNexus 对共享 ABI、控制器、面板与工作台预警 CRITICAL，remove 报 HIGH，核对了关闭、重启和主动移除路径。

作业成员反映进程存活，无法判定 shell 内建命令是否忙，也不区分同一作业内后台与前台子进程。实际验证覆盖 Windows 组件、真实 ConPTY、关闭窗口回调，未操作实体桌面的系统关闭按钮。完整视觉、Unix PTY #826、Linux/macOS 实机、持久会话恢复、编辑器内终端与任务回调仍未验收。本票不含 #911。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 473 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4176 通过、14 跳过）和 Harness 100/100。Rust 1.101.0 对 editor-terminal 和 editor-core 全目标 Clippy 同样通过。
