# P10 / TER-09 · GPU 选项和渲染回退（#856）

2027-01-01，Windows，main `6e9747a4`。父项 #824，直接前置 #855 已关闭。P05、P07 与 N.2 保留验收缺口。基于现有视口、样式、帧通道与 ConPTY，未更改 ABI、会话所有权、命令、菜单、快捷键和 AI 入口。

## 版本和实际路径

[固定版配置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalConfiguration.ts) · [选择规则](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L614-L645) · [创建、失败与上下文丢失](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L908-L978) · [释放](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L1053-L1071)。

| 设置或事件 | 固定 Code-OSS 1.145.0 快照 | Alula 运行路径 |
| --- | --- | --- |
| `terminal.integrated.gpuAcceleration = auto`（默认，非法值回到本档） | 尝试 WebGL，初始化失败后优先走 DOM | Windows 通过 `app/windows/runner/flutter_window.cpp` 的 `alula/terminal_renderer` 查询所在 Flutter 引擎的 `GetGraphicsAdapter`，读取 DXGI 描述并释放引用。成功才启用纹理。拒绝 Microsoft Basic Render Driver。当前视口出现故障后自动档继续直接绘制。 |
| `on` | 显式尝试加载 WebGL | 再次尝试适配器查询。引擎能提供硬件时用 Flutter 3.50.3 `ui.Picture.toImageSync` 栅格化字形，按实际 DPR 和格宽缩放后缓存，再由 `drawImage` 绘制。适配器不可用、请求超时或图片失败则回退。 |
| `off` | 卸载 WebGL，走 DOM | 不探测，释放终端纹理，直接用 `TextPainter` 画当前网格。整个 Flutter 窗口的合成后端仍由引擎控制。此档仅停用终端额外的 GPU 纹理路径。 |
| `terminal.integrated.enableImages` | 同时决定 allowTransparency | `app/lib/terminal/terminal_colors.dart` 将该开关与档位随现有主题快照发给浮窗。开启时两个路径均保留终端背景 Alpha。关闭时强制底色不透明。此处仅覆盖透明背景能力，未实现图片传输协议，也未启用顶层窗口穿透。 |

`app/lib/terminal/terminal_viewport.dart` 对每个挂载视口持有一份 `terminal_renderer.dart`。配置、控制器、度量或可见性变化使旧请求过期，不轮询设备。探测超时 2 秒。失去上下文或内存压力时释放全部图片。单视口 LRU 至多 512 张、RGBA 载荷估算上限 4 MiB、单边至多 4096 像素。超限字形直接绘制。已有段落缓存另计。关闭视图时清空缓存，诊断计数按需读取。平台通道缺失的宿主走直接绘制。Windows 之外未声明硬件路径可用。

## 同页像素对照

[固定版字体与 xterm 对照](parity-ter-09-font.md) · [固定版主题与 xterm 对照](parity-ter-09-colors.md)。本票额外比较同一个 Windows Release 引擎内的两条绘制路径。通过 `app/tool/terminal_gpu_native_smoke.dart` 启动 PowerShell，保留中英文、组合重音、选区、光标、进程号与首条回显，冻结可见页。两次调用 `terminal_grid_painter.dart`，分别直接绘制和使用字形纹理。相同 Windows 默认字体栈、字号 14、125% 缩放、40 列 10 行、360×200 设备像素。无抗锯齿掩膜。

| 直接绘制 | 字形纹理 | RGBA 绝对差 |
| --- | --- | --- |
| ![直接绘制](parity-ter-09-gpu-reference.png) | ![纹理](parity-ter-09-gpu-actual.png) | ![差分](parity-ter-09-gpu-diff.png) |

[最后一轮测量](parity-ter-09-gpu-metrics.json) 两侧背景 Alpha 均为 128，光标零基坐标 (0,4)。最初把已栅格化的字形缩到格内，出现明显边缘差异。改为在纹理中按物理格尺寸先布局与缩放，重跑时 43 / 72,000 个像素不同，集中在字形边缘。三轮回显带不同 PID，逐轮只比较同一份页面。

## 操作、预期和结果

| 编号 | 夹具与操作 | 实测 |
| --- | --- | --- |
| parity-ter-09-gpu-normal | `app/test/parity_ter_09_gpu_test.dart` 切换 auto、off、on，对比绘制结果、选区和光标，检查关闭后释放。 | 重画稳定。纹理创建抛错时当帧逐字节匹配直接路径。透明确认 128，关闭后 255。 |
| parity-ter-09-gpu-boundary | 1、1.25、1.5、2 倍 DPR，530 个不同样式，插入 512×512 纹理并请求超限尺寸。切换可见性、模拟内存压力、销毁。 | 数量与字节上限通过。离开后已创建数等于释放数。 |
| parity-ter-09-gpu-failure | 模拟设备不可用、超时异常、异步结果晚于关闭、栅格化失败，显式重试。 | 旧探测不会恢复已失效纹理，自动档不反复重试，on 可恢复。 |
| parity-ter-09-gpu-platform | `app/test/parity_ter_09_gpu.dart` 在真实 ConPTY 与模拟浮窗间切换三档和透明设置，回迁后发送 size。独立 Release 程序运行五轮 off → on → 模拟丢失 → auto，最终 on 重试，循环调整 32/40 列。 | 同一会话和设置随视图回迁，行列与回显有效。Release 每轮均检测到 NVIDIA GeForce RTX 5080，22 次 ACK 都来自启动时记录的 PowerShell PID。 |

[三轮原生运行记录](parity-ter-09-gpu-native.json) · [末轮 mem-probe 原始采样](parity-ter-09-gpu-probe.json)。使用非活动 Windows 桌面独立启动，程序退出码均为 0，检查报告与进程树。每轮使用独立新进程，纹理统计在单轮内累计。

| 轮次 | 纹理创建 / 释放 | 复用 | 不同像素 | 进程树 Private Bytes 峰值 / 尾部 40% 中位 MiB | 结束进程数 |
| --- | --- | --- | --- | --- | --- |
| 1 | 154 / 154 | 2,107 | 27 | 302.2 / 297.2 | 0 |
| 2 | 154 / 154 | 2,218 | 21 | 302.0 / 297.7 | 0 |
| 3 | 149 / 149 | 2,308 | 43 | 297.7 / 293.9 | 0 |

采样间隔 0.10 秒。包含隔离桌面启动器、Release 测试应用及真实会话。[空工作台 Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 测量对象不同。以上为短时资源回收检查，未测显存、驱动分配或长期内存趋势。故障注入针对纹理创建与丢失通知，没有重置真实驱动或破坏共享引擎。引擎级崩溃、设备物理移除、Linux/macOS 原生渲染与 Unix PTY 未验证。未签收 N.2 或 #911。

## 复跑

根目录运行 `bash scripts/build_core.sh` 后进入 app。测试入口使用独立输出目录。原生测试需要可用的硬件适配器。直接运行可在当前桌面打开测试窗口。取证时通过隔离启动器运行同一文件。Windows 构建时 cargokit 路径解析和 media_kit 产生提示，Release 构建和实际启动均完成。

```powershell
flutter build windows --no-pub --release --target tool/terminal_gpu_native_smoke.dart
$runner = (Resolve-Path build/windows/x64/runner/Release).Path
Copy-Item -LiteralPath native/alula_core.dll -Destination "$runner/alula_core.dll" -Force
$env:ALULA_TERMINAL_GPU_SMOKE_DIR = (New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid()))).FullName
Start-Process -FilePath "$runner/alula_app.exe" -WorkingDirectory $runner -WindowStyle Hidden -Wait
Get-Content "$env:ALULA_TERMINAL_GPU_SMOKE_DIR/result.json"
flutter test --no-pub test/parity_ter_09_gpu_test.dart test/parity_ter_04_panel_test.dart --plain-name parity-ter-09-gpu
flutter test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart test/parity_ter_09_gpu_test.dart test/parity_ter_09_colors_test.dart test/parity_ter_09_font_test.dart test/parity_lng_19_calls_workbench_test.dart test/parity_lng_06_words_workbench_test.dart test/workbench_typography_test.dart test/parity_ter_06_window_test.dart test/parity_ter_06_pipe_test.dart test/auxiliary_window_transfer_test.dart test/auxiliary_window_test.dart test/auxiliary_tab_split_drop_test.dart test/auxiliary_shared_editors_test.dart test/auxiliary_scroll_hold_test.dart test/auxiliary_palette_focus_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_compact_mode_test.dart test/editor_tab_tear_out_test.dart
```

定向 6 项通过。扩展回归 72 个文件，803 项通过、2 项跳过。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 478 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4,291 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。
