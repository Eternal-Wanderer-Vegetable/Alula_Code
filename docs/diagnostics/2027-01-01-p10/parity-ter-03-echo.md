# P10 / TER-03 · 本地预回显与 PTY 校正（#858）

2027-01-01，Windows，main `42526414`。父项 #824，直接前置 #857 已关闭。P05、P07、Unix PTY #826 与 N.2 的既有未验证项仍然保留，阶段复核归 #911。

## 配置与实现

固定版 Code-OSS 1.145.0 的[配置声明](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/typeAhead/common/terminalTypeAheadConfiguration.ts)、[加载条件](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/typeAhead/browser/terminal.typeAhead.contribution.ts#L48-L64)、[预测与校正](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/typeAhead/browser/terminalTypeAheadAddon.ts) 和[上游测试](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminalContrib/typeAhead/test/browser/terminalTypeAhead.test.ts) 为对照。四项 preview 设置已在本仓库配置默认表、元数据和搜索表中。没有新命令、快捷键、菜单、AI 或 FFI 入口。

| terminal.integrated 下的键 | 上游和实际行为 | 夹具与检查 |
| --- | --- | --- |
| localEchoEnabled | 默认 off。on 装载预测器。auto 只允许远程工作区。独立渲染进程仍使用本地主会话，未模拟远程工作区。 | 面板、辅助窗配置热切换 on → auto → off。核对旧外观消息解码和非法类型。 |
| localEchoLatencyThreshold | 默认 30 ms。−1 禁用，0 跳过延迟门槛。正数取最近 24 个样本中正确回显的中位耗时，至少 6 个样本、正确率高于 30% 且中位值达到阈值才展示。 | 可控时钟下先输入 3 次 29 ms 和 3 次 30 ms，取上中位数 30，随后加入 10 ms 样本关闭显示。反复退格、补回，检查环形窗口上限。 |
| localEchoExcludePrograms | 默认 vim、vi、nano、tmux，按终端标题不区分大小写、转义后匹配单词边界。空数组清除排除。超过 128 项或单项超出 128 个 UTF-16 单元时关闭预测，避免截断排除规则。 | VIM.exe 和 tmux 命中，nvim 不命中 vim，x.y 按字面量。切换标题立即丢弃旧预测。 |
| localEchoStyle | 默认 dim，支持 bold、italic、underlined、inverted 和十六进制 RGB。 | 比对原网格的样式位和颜色，捕获 6 行对照图。 |

[设置解析和预测器](../../../app/lib/terminal/terminal_echo.dart) 从 [TerminalAppearance](../../../app/lib/terminal/terminal_colors.dart) 读取四个有效值并随已有外观消息传给辅助窗。主窗与辅助窗均使用 [TerminalViewport](../../../app/lib/terminal/terminal_viewport.dart)。输入只有在原控制器接受后才可能预览。预编辑、组合提交、粘贴、控制序列、非 ASCII、翻页、隐藏、失焦、关闭、标题或几何变化都会中止当前预测。每行首先等待真实字符确认，未回显的整串输入不可见。备用屏、非行尾、不可见光标和常见密码提示直接停用。新一行切换为不回显的交互程序已覆盖。ConPTY 通道没有提供任意进程的实时回显模式位，无法保证识别同一行内无提示且没有屏幕变化的模式切换。

[网格绘制](../../../app/lib/terminal/terminal_grid_painter.dart) 仅在 paint 时选择临时字符、样式和光标，编辑区域内按单格处理。选择、复制、查找源和辅助窗的屏幕快照仍取 TerminalScreen。每个活动视口最多跟踪一行、64 个待确认操作、24 个耗时样本。定时器只在等待确认时启动，限一个，等待时间为历史最大成功延迟的 1.5 倍，限制在 500–5000 ms。最后确认、超时或释放视口后取消，未增加常驻轮询。真实 PTY 数据无需撤销重写。正确回显逐步消去已匹配前缀，错误回显直接丢弃预测，无重新发送。

## 用例与结果

| parity-ter-03-echo 用例 | 操作和预期 | 实测 |
| --- | --- | --- |
| normal | [可控夹具](../../../app/test/parity_ter_03_echo_test.dart) 输入 abc，先确认 a，后确认 ab，再一次确认多字符 | 第一帧不显示，后续依次预览 bc、c，确认完归零。快照在输入前后逐字节一致。 |
| boundary | 退格不能越过提示符，退格中间帧不能丢弃其余预测 | 实测 Windows 会先移光标，再擦除。补充 BS、空格、BS 分帧用例，连同下个字符一起校正。越界、换行、宽字符、组合音标和控制序列交给真实回显。 |
| failure | 模拟拒写、超时、不同回显、IME 组合、隐藏与恢复 | 501 ms 后未确认的预测消失。拒写、输入法和隐藏均撤销显示。关闭或 auto 本地模式没有预测，正常字符仍只写一次。 |
| Windows | [工作台夹具](../../../app/test/parity_ter_03_echo.dart) 使用真实 ConPTY 和 PowerShell ReadKey(true)，人为延迟 180 ms 后回显，改写 x 为 X，再进入 Password 提示 | 首次 a 等确认，b 先显示再确认。擦除 b 后预测 x，真实结果为 aX，无重复。敏感测试值 dummy 不显示、不在快照中。辅助窗测试覆盖配置传递与恢复。 |

当前实现依据已解码的真实屏幕帧校正预测。在行尾之外、折行边界、方向键、非 ASCII 和未确认首字符时保守等待原始输出。阈值按每次确认重估，未引入上游的遥测和独立 100 ms 防抖。真实远程连接、Unix PTY、物理跨屏和额外终端应用仍待验证。

## 样式证据

固定版 `TypeAheadStyle._getArgs` 第 1258–1280 行提供 SGR 对照。[参考脚本](parity-ter-03-echo-reference.cjs) 加载锁定的 Electron 43.8.3、xterm 6.1.0-beta.304、addon-webgl 0.20.0-beta.300。相同 Consolas 14、黑底白字、9×18 格、DPR 1、隐藏光标。每行确认 `> a` 之后绘制 `bcd 123`。从上到下为粗体、暗淡、斜体、下划线、反色和红色。参考侧重放相同样式，延迟状态机另外使用行为测试覆盖。

[参考](parity-ter-03-echo-reference.png) · [实际](parity-ter-03-echo-actual.png) · [差分](parity-ter-03-echo-diff.png) · [逐行数据](parity-ter-03-echo-reference.json)。216×108 图像有 2086 / 23328 像素不同，主要是字形栅格和抗锯齿差异。未使用掩膜，未宣称像素一致。

复现时先从仓库根执行 `bash scripts/build_core.sh`，进入 app，把 `ALULA_ECHO_CAPTURE` 指向本报告所在目录的绝对路径，运行 `flutter test --no-pub test/parity_ter_03_echo_test.dart`，再从证据目录运行 `electron parity-ter-03-echo-reference.cjs <node_modules> <证据目录>`。常规回归不需要该环境变量。

## 回归

```sh
flutter test --no-pub --reporter expanded --concurrency=2 test/widget_test.dart test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/parity_thm_04_workbench_color_customizations_test.dart test/parity_thm_01_workbench_colors_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart test/quick_input_async_test.dart test/quick_open_query_test.dart test/quick_input_steps_test.dart test/quick_input_history_test.dart test/quick_input_groups_test.dart test/quick_input_focus_cycle_test.dart test/workbench_quick_open_query_test.dart test/workbench_quick_access_help_test.dart test/workbench_quick_access_contributions_test.dart test/parity_git_09_branch_test.dart test/parity_git_11_stash_ui_test.dart test/parity_git_11_stashview_ui_test.dart test/workbench_directional_move_test.dart test/editor_group_close_lifetime_test.dart test/editor_split_drop_test.dart test/editor_group_area_drop_test.dart test/editor_tab_preview_test.dart test/editor_tab_mru_test.dart test/editor_group_mru_close_test.dart test/editor_tab_cross_group_move_test.dart test/editor_tab_cross_group_copy_test.dart test/editor_tab_close_policy_test.dart test/open_editors_view_test.dart test/open_editors_group_close_test.dart test/open_editors_close_group_test.dart test/open_editors_sort_order_test.dart test/welcome_startup_test.dart test/welcome_page_test.dart test/parity_ter_03_echo_test.dart test/parity_ter_03_ime_test.dart test/parity_ter_09_gpu_test.dart test/parity_ter_09_colors_test.dart test/parity_ter_09_font_test.dart test/parity_lng_19_calls_workbench_test.dart test/parity_lng_06_words_workbench_test.dart test/workbench_typography_test.dart test/parity_ter_06_window_test.dart test/parity_ter_06_pipe_test.dart test/auxiliary_window_transfer_test.dart test/auxiliary_window_test.dart test/auxiliary_tab_split_drop_test.dart test/auxiliary_shared_editors_test.dart test/auxiliary_scroll_hold_test.dart test/auxiliary_palette_focus_test.dart test/auxiliary_focus_cycle_test.dart test/auxiliary_focus_context_test.dart test/auxiliary_compact_mode_test.dart test/editor_tab_tear_out_test.dart
```

定向 9 项全部通过。扩展回归首轮并发 4 时，Git 分支测试 `checkout starts at HEAD` 触发 30 秒测试超时。保持原断言与超时，单文件 4 项均通过（该例 22 秒），复跑 74 个文件并发 2 时 827 项通过、2 项跳过。

[mem-probe](parity-ter-03-echo-probe.json) 每 0.25 秒采样，共 250 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1555.4、尾部 40% 中位 509.5 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。 采样单独运行以上两个终端夹具的 9 项用例。末次采样树 916.1 MiB，随后 final_processes 为空。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 478 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4,315 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发 2。
