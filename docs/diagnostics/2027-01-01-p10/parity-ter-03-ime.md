# P10 / TER-03 · 终端预编辑、提交和组合键（#857）

Windows，2027-01-01，基线 `51a322f5`。父项 #824，直接前置 #840、#854 已关闭。保留 P05、P07、Unix PTY #826 和 N.2 实机缺口。#911 阶段复核另行进行。

## 对照和实现

[固定版 terminalInstance.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts#L1249-L1251) 监听 xterm 的 textarea 焦点，第 1357 行处理释放时缺失的 blur。Code-OSS 1.145.0 锁定 `@xterm/xterm@6.1.0-beta.304`。对应源码位置如下。

| 固定版入口 | Alula 路径 | 约束 |
| --- | --- | --- |
| `src/browser/CoreBrowserTerminal.ts` 417–429、864、941、1029–1040 | `app/lib/terminal/terminal_viewport.dart` 的 Focus、_key、_syncInput 和 _dropInput | 主面板、编辑器和独立辅助窗共用。活动终端取得主焦点后才接入文本输入。可打印键、AltGraph 和 Windows Ctrl+Alt 组合交还平台，避免物理键和输入法各写一次。方向、回车、退格、Tab、Esc、复制粘贴与 Ctrl+C 保留原有控制路径。组合期间候选键交给输入法，Esc 结束当前客户端，旧 ID 的迟到事件失效。 |
| `src/browser/input/CompositionHelper.ts` 的 compositionstart、compositionupdate、_finalizeComposition | `app/lib/terminal/terminal_ime.dart` 的 TerminalIme | 接收全量状态或增量。以 UTF-16 下标保存当前合成区，已确认的前缀只发一次。空的合法合成区表示组合开始。清空合成区时只提交剩余文字，再清空平台编辑状态。已入队的连续 WM_CHAR 可能携带已提交的旧前缀，增量路径使用 oldText 区分。最终由原 TerminalSurface.send 发送 UTF-8。 |
| 同文件 updateCompositionElements 与 CoreBrowserTerminal.ts 338–358 | TerminalPreedit、TerminalIme.position、_schedulePosition | 预编辑和插入点绘在网格上层，右边界裁剪，渲染期间隐藏原光标。候选定位用当前光标格和实际变换，随屏幕、缩放、固定尺寸滚动更新。不改终端历史、编辑器或 FFI。 |
| Windows Flutter 3.50.3 `shell/platform/windows/text_input_plugin.cc` 68–107、126–210 与 `text_input_manager.cc` 的 MoveImeWindow | TextInputConnection 加当前视图 ID | 组合中间的 commit 可能紧跟新一轮 change，直到 end 才清除合成区。按键 Enter 在组合中不发送回车，忽略额外的 done 动作。 |

没有新增命令、配置、菜单、provider 或 AI 入口。每个获得焦点的视口最多一个输入客户端，保留一个编辑值，上限 100000 UTF-16 单元，绘制用 TextPainter 每次释放。滚动监听最多两轴，每帧最多一次待执行定位回调。失焦、会话更换、隐藏、关闭和卸载均撤销输入。发送沿用 256 项及 100000 字节队列预算，越界或拒写后丢弃当前事务，不自动重放。没有后台输入轮询。

## 用例和结果

| parity-ter-03-ime 用例 | 操作和预期 | 实测 |
| --- | --- | --- |
| normal | `app/test/parity_ter_03_ime_test.dart` 输入 ni hao，候选移动、删除、确认后只写一次，下一次回车才执行 | 组合期间 PTY 输入为空，得到 `你好` 和单独的 CR。 |
| boundary | 快速输入、连续相同 Emoji、ZWJ、分解音标、韩文分段提交、光标靠右下角、缩放与横向滚动 | UTF-8 序列吻合。早到的连续增量、已确认的韩文前缀都没有重复。光标格移动并限于边界，固定尺寸滚动 12 个逻辑像素后变换平移 −12。 |
| cancel / failure | Esc、焦点移走、窗口停用、隐藏、替换会话、关闭、卸载、空提交、旧客户端迟到、超长和拒写 | 旧值不发送，重新获得输入权后能写入新字符。 |
| editor | `app/test/parity_ter_04_panel_test.dart` 中打开实际文件，改为含 😀 的未保存文字，选中代理对，组合期间新建终端，切回并分别输入 | 两个 PowerShell 会话只收到各自字符，原 Rust 文档版本和编辑选择值不变。回到编辑器后一次 Ctrl+Z 还原 saved，磁盘原文保持不变。 |
| layout | 模拟 Ctrl+右 Alt+V、死键后接 e，再从输入通道交付 @、é；Windows 原生消息另测最终字符 | 物理键阶段无输出，未触发粘贴。系统仅加载 0804，按用户选择保留真实 AltGr 和死键布局未验，不修改用户设置。 |
| platform / IMM | 在独立 Windows 桌面运行原生 Release，读取系统组合和候选定位，取消 ni hao、连续输入、再确认中 | 最终版本 3/3 通过，见下。 |

## Windows 取消缺陷和修复

Flutter 3.50.3 的 `flutter_window.cc` 在 `WM_IME_COMPOSITION` 的 lParam 为 0 时才主动清空合成文本。真实 0804 布局调用 `ImmNotifyIME(CPS_CANCEL)` 时，诊断记录的最后三条消息是两次 `WM_IME_COMPOSITION(0x1b8)`、一次 `WM_IME_ENDCOMPOSITION`，没有清空消息，也没有 GCS_RESULTSTR。引擎的 ComposeEndHook 提交旧预编辑，修复前 PowerShell 回读了 `bmkgaGFv`（ni hao）。确认路径可见 `WM_IME_COMPOSITION(0x1c00)` 携带结果字符串。

在 `app/windows/runner/flutter_window.cpp` 中，`alula/window_host.setTerminalIme` 只在终端客户端持有焦点时为当前引擎视图安装 TerminalImeProc。只保留一位待处理状态。收到结果或清空时复位。若还有未决预编辑就直接结束，先向 Flutter 传入缺失的空组合。消息同时携带结果与下一段预编辑时保留下一段的待处理状态。注销连接、销毁窗口时移除。新旧连接交接时用标识保护新连接。排查时的消息追踪没有留在产品里。

## Windows 原生复现

1. 先从仓库根运行 `bash scripts/build_core.sh`，在 app 下执行 `flutter build windows --no-pub --release --target tool/terminal_ime_native_smoke.dart`，把 `native/alula_core.dll` 放到生成的 Release 目录。需要 Windows 中文输入法、Windows PowerShell 及支持 IMM 的输入上下文。
2. 设置 `ALULA_TERMINAL_IME_SMOKE_DIR` 为独立空目录，在 Release 目录启动 `alula_app.exe`，保持本窗口获得焦点。这里用单独的 Win32 CreateDesktop 启动测试应用，未切换用户桌面。读取输出 result.json 的 passed、samples 和 final。探针只向本进程 Flutter 子 HWND 送消息。Flutter 构建期间要等测试进程释放 icu4x.dll。
3. [探针源码](../../../app/tool/terminal_ime_native_smoke.dart) 用 `ImmSetCompositionStringW` 送入 ni hao，以 CPS_CANCEL 取消，断言尚未发出任何 PTY 输入。连续 WM_CHAR 送入 `你好@éé😀`。再由 IMM 送入 zhong、替换为中、CPS_COMPLETE。临时 PowerShell 按 UTF-8 读取并将实际文本再编码成 Base64 作为独立字节对照。两行分别为 `5L2g5aW9QMOpZcyB8J+YgA==` 和 `5Lit`，另有逐字符 [回显](parity-ter-03-ime-echo.png)。这能检查实际交付给 shell 的内容，未直接截获底层管道。
4. [实测 JSON](parity-ter-03-ime-native.json) 对照布局后的视图变换与 GetGUIThreadInfo、ImmGetCandidateWindow。行 1 和行 4 的候选定位分别为物理坐标 (430,359)、(430,426)，两次均与系统插入点重合，和 Flutter 变换后的位置逐轴相差不超过 1 个物理像素。保留手动拼音选词、候选列表外观、实体 AltGr 和死键、跨显示器、辅助窗真实 IME、Linux 与 macOS 未验项。

## 固定版图像对照

使用锁定的 Electron 43.8.3、xterm 6.1.0-beta.304 和 addon-webgl 0.20.0-beta.300。把探针输出 preedit.png 和 result.json 复制到本目录对应的 actual.png 和 native.json 文件名，运行 `electron parity-ter-03-ime-reference.cjs <node_modules> <本目录>`。脚本加载版本固定的 xterm，向 textarea 送 composition 事件并记录输出。参考侧在预编辑时无输出，确认后只输出一次“你好”。这部分没有模拟完整 Code-OSS 外壳。

两侧均为 64×10 格、9×18 逻辑像素、Consolas 14、黑色背景、相同 PID 和 ni hao。图像取 576×180，逻辑 DPR 1，Windows 系统插入点按实际 DPR 1.25 单独核对。预编辑左上角均为 (0,18)。全图有 1317 / 103680 像素不同，包含 Flutter 的预编辑底色、下划线、插入点以及字形栅格差异。未使用抗锯齿掩膜，不宣称全图相同。

[参考](parity-ter-03-ime-reference.png) · [实际](parity-ter-03-ime-actual.png) · [差分](parity-ter-03-ime-diff.png) · [数据](parity-ter-03-ime-reference.json) · [脚本](parity-ter-03-ime-reference.cjs)

[mem-probe](parity-ter-03-ime-probe.json) 每 0.1 秒采样，最后一轮 19 个样本。包含隔离桌面启动器、Release 探针、ConPTY 和 PowerShell 的进程树 Private Bytes 峰值 292.3 MiB，尾部中位 246.3 MiB。两轮结束时均无存活子进程。与[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 对象不同，短时样本不能给出输入客户端本身的内存增量。

## 回归复现

从 app 目录运行以下命令。

```sh
flutter test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart test/parity_ter_03_ime_test.dart test/parity_ter_09_gpu_test.dart test/parity_ter_09_colors_test.dart test/parity_ter_09_font_test.dart test/parity_lng_19_calls_workbench_test.dart test/parity_lng_06_words_workbench_test.dart test/workbench_typography_test.dart test/parity_ter_06_window_test.dart test/parity_ter_06_pipe_test.dart test/auxiliary_window_transfer_test.dart test/auxiliary_window_test.dart test/auxiliary_tab_split_drop_test.dart test/auxiliary_shared_editors_test.dart test/auxiliary_scroll_hold_test.dart test/auxiliary_palette_focus_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_compact_mode_test.dart test/editor_tab_tear_out_test.dart
```

最终扩展回归 73 个文件，818 项通过，2 项跳过。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 478 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4,306 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。
