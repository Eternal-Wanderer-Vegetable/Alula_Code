# TER-12 · 终端快捷键、组合键与 shell 输入（#859）

2027-01-01，#824 / feat-032，直接前置 #840。本文只覆盖键盘分派。鼠标报告、Alt 点击与 Tab 焦点归 #860。#826 保留 Unix PTY 实测，#911 单独复核。

## 参考与范围

- 固定 Code-OSS [terminalInstance.ts L1177–1218](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalInstance.ts#L1177-L1218) 按组合键、跳过 shell 的命令、平台保留键、xterm 输入顺序分派。[配置服务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalConfigurationService.ts#L57-L76) 与 [跳过列表](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminal.ts#L508-L669) 包括 accessibility、find、history、suggest 的 ID。
- [sendSequence](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/sendSequence/browser/terminal.sendSequence.contribution.ts#L181-L264)、[剪贴板](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/clipboard/browser/terminal.clipboard.contribution.ts#L248-L308) 及仓库 `app/assets/default_keybindings/{windows,linux,macOS}.json` 提供平台规则。Windows Ctrl+E 默认由 quickOpen 占用，删除绑定或从跳过列表移除才发 05。
- Windows，Flutter 3.50.3，1420×960、DPR 1、默认终端主题与字体。PowerShell 通过 `SetConsoleMode(STD_INPUT_HANDLE, 0x200)` 打开 VT 输入并关闭行模式、处理和回显，以 CR 为边界打印每字节十六进制。夹具同时记录 `CommandService.onWillExecute`，从屏幕回读实际子进程输出。合成 Flutter 键事件，真实 ConPTY。对照来自固定版源码、仓库键位数据和实际执行的 xterm 解析器，未对 Code-OSS 桌面做端到端录制。没有改动字形栅格、布局、文件持久化或 FFI。

## 实现与逐项实测

以下路径均相对 `app/`。用例名以 `parity-ter-12-keys` 开头。

| 用例 | 入口与操作 | 预期与实测 |
|---|---|---|
| ConPTY receives control | `test/parity_ter_12_keys.dart`，移除 quickOpen 的拦截，Ctrl+C/A/E、Ctrl+Backspace/Delete | 子进程收到 `030105171B64`，仅两次 sendSequence。Home、End、左、F2、F8 为 `1B5B481B5B461B5B441B4F511B5B31397E`，命令数不变 |
| default Ctrl+E | 默认按键后 Esc 退出快速打开并回终端，Ctrl+A | quickOpen 一次，实收只有 01 |
| selection | 拖选 KEYS-READY 的部分字符，连按两次 Ctrl+C | 首次复制并清选区，剪贴板以 YS- 开头，随后中断。copyAndClearSelection 一次，实收 03 |
| user rules | Ctrl+Q 终端与编辑器同键不同条件，移除 Ctrl+Delete 的默认 sendSequence，Ctrl+K Ctrl+E 自定义 Z | 两次命令，实收 `511B5B333B357E5A`。前缀后 Esc、等待 6 秒、失焦再聚焦，各接 Ctrl+E（已移除 quickOpen 绑定），实收 `050505` |
| user skip addition | 自定义命令加入跳过列表，Ctrl+Q 按下与重复，随后无效 Ctrl+K F9，再按 Ctrl+A | 命令一次，无效后缀清除等待，只有 01 到达 shell |
| sendToShell | Ctrl+Q、Ctrl+K Ctrl+E | 直送开启且允许组合键，实收 115A、一次命令。直送关闭，移除 sendSequence 与 quickOpen 拦截、禁止组合键，实收 110B05、零命令 |
| VT matrix | `test/parity_ter_12_keys_test.dart`，xterm 6.1.0-beta.304 的 `src/common/input/Keyboard.ts` | 384 项输出摘要一致，见下 |
| shell type | Windows cmd/pwsh，macOS 逻辑键映射，离开终端 | Ctrl+Backspace 分别 08/17，Alt+左为 ESC [1;5D。Cmd+左/右/退格为 01/05/15，Option+退格为 17。编辑器删词不触发 sendSequence |
| ordered overrides | 加入、移除、再次加入、非法条目、Meta、旧帧 | 按序覆盖，旧帧使用默认值。任意自定义命令名不发送到渲染进程 |
| live cursor mode | 按住上键，切换 DECCKM 后重复，再 Home、退出模式、End，拒写 F10，提交字符 a | 先 CSI A 后 SS3 A、SS3 H、CSI F，拒写不重放、不冒泡，a 仅由文本通道提交一次 |

`lib/workbench/keybindings.dart` 把带参数的键位与用户覆盖、移除放在同一解析器内。终端绑定排在通用编辑器绑定后、具体拆分窗格导航前。`lib/workbench/workbench_terminal_keys.dart` 与 `workbench_terminal_panel.dart` 依据实际焦点、选区和启动进程筛选。沿用 `workbench_page.dart` 的组合键状态和 5 秒超时。键位未拦截时，`lib/terminal/terminal_viewport.dart` 只写一次当前 surface，普通文本和 AltGr 仍归 IME。应用光标模式逐个事件读取。平台保留 Alt+F4 和启用助记键时的 Alt 不转成 VT。

`lib/terminal/terminal_keys.dart` 与 `terminal_skip_shell.dart` 使用固定 180 个命令 ID，另保留 Alula 既有 focusTabs，避免破坏 Ctrl+Shift+反斜杠。仅注册并启用的命令可执行，列出 ID 不代表已实现命令。每份配置最多 4096 个覆盖，单个 ID 最多 512 个 UTF-16 单元。主窗最多缓存面板和编辑器两份外观快照，跟随配置替换。沿用每会话 256 项、100000 字节输入上限。`terminal_panel.dart`、`terminal_dimensions.dart` 复用同一回调。`terminal_colors.dart`、`terminal_window.dart` 与 `workbench/auxiliary_terminal.dart` 传递有效键盘选项、有限的本地命令覆盖和 shell 类型，保留子进程本地默认键位和原会话。主窗任意用户键位与组合命令没有跨进程转发，浮窗不获得主窗命令执行权限。

未验证 Linux/macOS 原生行为、真实 AltGr 和死键布局、系统菜单实机及 PowerShell shell integration 专用扩展序列。shell 类型取启动程序，未探测运行中嵌套 shell。未作可视化像素验收。编辑器选区与撤销、IME、拆分导航、关闭和回迁沿用扩展回归用例。

## 复现

在 `@xterm/xterm@6.1.0-beta.304` 源码运行 `evaluateKeyboardEvent(event, cursor, false, false)`。依次遍历 keyCode 8、9、13、27、35–40、45、46、112–123，每个先 false 后 true 的 cursor，内部按 Shift=1、Alt=2、Ctrl=4 的位掩码 0–7，Meta=false。取各结果 `key ?? null` 的紧凑 JSON 数组 UTF-8，无尾换行。Node 24.22.1 执行参考实现和 Flutter 测试输出的 SHA-256 均为 `f0daa98281acf38d5dcda460052f22c0bd73d5ecd38cc9b4cac73a67411ccbfc`。

```sh
bash scripts/build_core.sh
cd app
flutter test --no-pub --plain-name parity-ter-12-keys test/parity_ter_12_keys_test.dart test/parity_ter_04_panel_test.dart
flutter test --no-pub --reporter expanded --concurrency=4 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_context_collision_test.dart test/keybindings_document_boundary_test.dart test/keybindings_line_boundary_test.dart test/parity_cfg_08_composition_shortcuts_test.dart test/parity_cfg_08_keyboard_layout_test.dart test/parity_cfg_09_chord_sequences_test.dart test/parity_cfg_09_keybinding_precedence_test.dart test/parity_cfg_10_keybindings_reload_test.dart test/parity_cfg_11_keybinding_row_edits_test.dart test/parity_cfg_11_keybindings_search_test.dart test/parity_cfg_11_keybindings_table_test.dart test/parity_cfg_12_keybinding_troubleshooting_test.dart test/parity_cfg_12_system_wide_keybindings_test.dart test/parity_ter_12_keys_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart test/parity_ter_03_echo_test.dart test/parity_ter_03_ime_test.dart test/parity_ter_09_gpu_test.dart test/parity_ter_09_colors_test.dart test/parity_ter_09_font_test.dart test/parity_lng_19_calls_workbench_test.dart test/parity_lng_06_words_workbench_test.dart test/workbench_typography_test.dart test/parity_ter_06_window_test.dart test/parity_ter_06_pipe_test.dart test/auxiliary_window_transfer_test.dart test/auxiliary_window_test.dart test/auxiliary_tab_split_drop_test.dart test/auxiliary_shared_editors_test.dart test/auxiliary_scroll_hold_test.dart test/auxiliary_palette_focus_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_compact_mode_test.dart test/editor_tab_tear_out_test.dart
```

Windows 7 个真实 ConPTY 用例与 4 个跨平台逻辑及视图用例通过。测试显式指定 TargetPlatform.windows，防止 Flutter 测试默认模拟平台漏掉 Windows Ctrl+C。早期夹具误将默认 Ctrl+E 当成 shell 输入，按固定版拆开默认与移除两种情形。原键位清单曾漏算 3 个新增按键组合，现使用带参数的终端键位清单，保持数量相等与逐项可解析断言。88 个文件扩展回归并发 4，911 项通过、2 项跳过。

[mem-probe](parity-ter-12-keys-probe.json) 每 0.25 秒采样，共 301 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1572.9、尾部 40% 中位 429.2 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。 专项用例末次样本进程树 201.6 MiB，随后 final_processes 为空。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 478 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4,326 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 4。
