# TER-22 · 打开新的外部终端（#846）

2026-12-31，Windows 10.0.26300 x64，基于 [#933](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/933) 的 `8a9cbbb3`，前置 #838 已完成。该命令启动独立应用，不创建面板、PTY 或 Git 会话，不更改 ABI 132。

## 固定版与实现映射

| Code-OSS 4bda7217 | Alula |
| --- | --- |
| [Open New External Terminal、快捷键及工作区选择](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/externalTerminal/electron-browser/externalTerminal.contribution.ts#L29-L109) | [命令面板](../../../app/lib/workbench/workbench_terminal_entry.dart) 注册 `workbench.action.terminal.openNativeConsole`。[快捷键](../../../app/lib/workbench/keybindings.dart) Windows/Linux Ctrl+Shift+C、macOS Cmd+Shift+C，条件 `!terminalFocus && !isSessionsWindow`。[工作台](../../../app/lib/workbench/workbench_external_terminal.dart) 多根用 QuickInput 选目录，单根用根，单文件取活动本地文件父目录，空窗显式取用户主目录。固定版空窗传 undefined 并预期回到 home。 |
| [应用级设置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/externalTerminal/electron-browser/externalTerminal.contribution.ts#L149-L166)、[Windows 参数](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/externalTerminal/node/externalTerminalService.ts#L36-L75)和[默认程序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/externalTerminal/node/externalTerminalService.ts#L126-L132) | [ExternalTerminalLaunch](../../../app/lib/terminal/external_terminal.dart) 读取 P07 `terminal.external.windowsExec`。默认取 Windows 目录下 System32 的 cmd.exe，WOW64 取 Sysnative。盘符大写，cmder 传目录，wt 传两个参数 `-d` 和 `.`。程序为绝对路径或在宿主 PATH 的绝对目录查找的名称。Windows 限 exe，拒绝批处理和含参数的命令行。用 CreateProcessW 分开传应用名、转义后的参数、cwd 和 Unicode 环境块，避免将路径拼入上游的 cmd /c start。 |
| [macOS](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/externalTerminal/node/externalTerminalService.ts#L213-L226)、[Linux](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/externalTerminal/node/externalTerminalService.ts#L296-L342)、[环境过滤](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/base/common/processes.ts#L104-L126) | `terminal.external.osxExec` 通过 /usr/bin/open -a 传入程序和目录，默认 Terminal.app。`terminal.external.linuxExec` 未指定时依次考虑 Debian、桌面会话、COLORTERM、TERM、xterm，ghostty 带独立的工作目录参数。宿主环境移除 Electron、Snap、GDK 和 VS Code 内部字段，保留固定版白名单。独立于集成终端的 env、cwd 和环境贡献。 |

## 复现

```powershell
bash scripts/build_core.sh
Push-Location app
flutter.bat test --no-pub --plain-name parity-ter-22-external --reporter expanded test/parity_ter_04_panel_test.dart
flutter.bat test --no-pub --reporter expanded --concurrency=5 test/parity_ter_04_panel_test.dart test/parity_ter_09_viewport_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_08_env_test.dart test/keybindings_test.dart test/parity_cfg_08_default_keybindings_test.dart test/layout_model_test.dart test/panel_position_integration_test.dart test/workbench_cycle_composite_views_test.dart test/title_bar_test.dart test/view_container_matrix_test.dart test/parity_fs_08_path_actions_test.dart test/parity_git_14_terminal_git_test.dart test/parity_git_14_terminal_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_untrusted_file_open_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart
Pop-Location
```

[专项 6 项](../../../app/test/parity_ter_22_external.dart) 使用[工作台夹具](../../../app/test/parity_ter_04_panel_test.dart)。测试先捕获工作台生成的实际启动计划，再用同一 Windows 入口加入自退出探针的固定参数和非敏感哨兵，隐藏窗口并读取临时目录中完整的 UTF-16 输出。生产启动不注入探针参数。组合回归 303 项通过。

| 用例 | 操作与预期 | 实测 |
| --- | --- | --- |
| parity-ter-22-external-normal | 空窗按 Ctrl+Shift+C，默认进程打印 cwd 和哨兵。另以单文件启动后执行命令 | cmd.exe 回报临时 home 路径和 `ALULA_EXTERNAL_SENTINEL=外部 🐙`，内置实例数 0、面板未打开。单文件计划取 single 🐙 目录 |
| parity-ter-22-external-boundary | 多根取消再选择第二根。验证终端聚焦和会话窗口条件。设用户程序为 PowerShell、项目程序为 wrong.exe，并指定错误的集成终端 cwd | 取消零启动，选择仅提交第二根。两种条件下均不匹配快捷键。PowerShell 输出完整的 `目录 🐙 & mkdir INJECTED & %PATH%` 路径与哨兵，未产生 INJECTED 目录，未注入集成变量 |
| parity-ter-22-external-failure | 指向缺失程序、无效目录、非程序文件与失效的启动请求 | 工作台提示检查路径且不回显程序名，无内置实例。目录和 CreateProcess 失败分类可辨。请求失效时未启动程序 |
| parity-ter-22-external-platform | Windows 上核对三平台结构及设置作用域，尝试批处理、附参命令、相对路径和 NUL | wt、cmder、Terminal.app、指定 .app、Debian 和 ghostty 的参数符合预期。工作区和文件夹设置不能替代应用程序，无效配置均被拒绝 |

窗口最多同时处理一次打开请求，程序查找和目录检查分别限 5 秒和 3 秒。Windows 在独立 isolate 完成创建，环境块上限 96 Ki 个 UTF-16 码元，关闭线程和进程句柄后由用户管理独立应用。无驻留列表或轮询。GitNexus 对工作台、快捷键表和启动对象报 CRITICAL，平台默认键位、路径解析及启动报 HIGH，已覆盖取消、作用域与错误路径。

[mem-probe](parity-ter-22-external-probe.json) 每 0.25 秒采样，共 148 个样本。含 Flutter 工具和编译器的进程树 Private Bytes 峰值 1756.0、尾部 40% 中位 1555.1 MiB，结束时进程列表为空。[空工作台 Release](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 / 189.9 MiB 的测量对象不同，不能据此推断应用内存增量。

未验证可见窗口的原生交互与像素、远程 URI 映射、实际 wt 或 cmder 以及 Linux/macOS 原生默认和自定义程序。成功创建进程不能证明第三方终端已显示窗口。资源管理器及 SCM 分派留给 #847，阶段复核留给 #911。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 473 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4200 通过、14 跳过）和 Harness 100/100。本轮 Flutter 并发为 4，PATH 包含 Flutter 自带的 Dart SDK。
