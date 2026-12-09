# parity-cfg-08 键盘布局与物理键位（Issue #200）

## 固定参考

参考 Code-OSS 提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。复测脚本运行该版本的 Windows 和 Linux 键盘映射器，使用随源码维护的 US 与瑞士德语布局夹具。对拍键位标签、按键事件的分发标识，以及含物理键的两段组合。

| 布局 | KeyY 位置产生的字符 | `ctrl+shift+[KeyY]` 标签 | `ctrl+shift+y` 命中的位置与标签 |
|---|---|---|---|
| US | Y | Ctrl+Shift+Y | KeyY，Ctrl+Shift+Y |
| 瑞士德语 | Z | Ctrl+Shift+Z | KeyZ，Ctrl+Shift+Y |

[固定版解析器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/base/common/keybindingParser.ts) · [Windows 映射器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/keybinding/common/windowsKeyboardMapper.ts) · [Linux 和 macOS 映射器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/keybinding/common/macLinuxKeyboardMapper.ts)

## 产品行为与验证

- 方括号中的代码解析为物理键，可与逻辑键混用组成两段键位。按键事件携带物理键和逻辑键，重合时按有效的用户规则顺序择一执行。键位文件按原文读取。
- 主窗口和辅助窗口订阅已有桌面插件的布局通知，更新菜单标签并清除未完成的键位序列。窗口释放时移除监听器。没有系统映射时以方括号代码显示物理键。
- Windows 与 Linux 工作台变体验证 US → 瑞士德语即时切换、冲突处理、两段组合、标签、JSON 字节和屏幕卸载后监听器释放。事件输入进入真实工作台的焦点分发，布局通知由测试夹具提供。
- Windows Release 在主机已加载的 HKL `0x08040804` 下验证实际物理 `Ctrl+Shift+[KeyY]` 切换侧栏，临时用户键位文件字节一致。另一次独立启动验证同一位置同时匹配物理和逻辑绑定时后写的逻辑规则生效。主机运行中切换两套系统布局和 Linux、macOS 原生键盘设备复验保留。

## 复测

1. 运行 `node tools/vscode-parity/parity-cfg-08-keyboard-layout.mjs <固定版已构建检出>`。核对 Windows 和 Linux 各两组标签与分发。
2. 从仓库根构建核心库，进入 `app/` 运行 `flutter test test/parity_cfg_08_keyboard_layout_test.dart test/parity_cfg_08_default_keybindings_test.dart test/keybindings_test.dart`。
3. 用独立用户配置启动桌面应用。绑定 `ctrl+shift+[KeyY]` 到 `workbench.action.togglePanel`，随后绑定 `ctrl+shift+y` 到 `workbench.action.toggleSidebarVisibility`。US 布局下按 KeyY 只切换侧栏。切到瑞士德语布局，按 KeyY 切换面板，按 KeyZ 切换侧栏。查看菜单标签和键位 JSON 字节。

Windows 完整 `bash init.sh` 的 Flutter 为 2,661 项通过、8 项跳过。Rust 工作区测试、Clippy、核心库构建、`cargo fmt --check`、`flutter analyze --no-pub`、键位和标题栏专项 86 项、harness 100/100 与 GitNexus 全范围变更检查通过。
