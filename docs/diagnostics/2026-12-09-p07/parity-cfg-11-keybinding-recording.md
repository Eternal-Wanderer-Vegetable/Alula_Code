# parity-cfg-11 按键录制与系统布局入口（Issue #210）

## 固定参考

固定 Code-OSS 版本为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。搜索录制在截获按键后生成带引号的键位查询。定义控件用 Enter 确认，Escape 先清除已录制键，再关闭空捕获。最多保留两段，第三段重新开始。定义和搜索均显示布局映射及用户设置文本。[固定版录制控件](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/keybindingWidgets.ts)

Alula 在图形键位表提供「录制按键」，选中行后可按 F2 或从行菜单录制新规则。搜索和定义只接收当前捕获焦点的按键。定义保留选中命令及其条件，将新规则追加到活动键位文件的原始 JSONC 中。重复规则沿用现有文件，未保存编辑、损坏内容及发生冲突的磁盘版本通过工作台现有配置写入路径处理。显示区单独呈现按键名称、物理位置和将写入 JSON 的文本。

## 平台入口

固定版的应用内布局选择器只随 Web 入口注册。Electron 桌面布局服务直接读取系统布局与变更事件。Alula 桌面提供系统设置入口，录制跟随系统当前布局。[固定版 Web 注册](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/workbench.web.main.ts#L148-L151) · [固定版桌面布局服务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/keybinding/electron-browser/nativeKeyboardLayout.ts)

| 桌面 | 布局入口和使用条件 |
|---|---|
| Windows | 键位表打开系统「语言和区域」。已添加的键盘可通过系统输入源切换。 |
| macOS | 键位表打开 macOS 13 及以上的「键盘」设置，输入源位于「文本输入」。 |
| Linux | GNOME、KDE Plasma、Xfce 在相关桌面组件可用时启动各自的键盘设置。其他桌面从系统输入源菜单切换。 |

[Windows Settings URI](https://learn.microsoft.com/en-us/windows/uwp/launch-resume/launch-settings-app#time-and-language) · [macOS 输入源](https://support.apple.com/guide/mac-help/change-input-sources-settings-mchl84525d76/mac) · [GNOME 设置](https://manpages.debian.org/experimental/gnome-control-center/gnome-control-center.1.en.html) · [Xfce 键盘设置](https://manpages.debian.org/trixie/xfce4-settings/xfce4-keyboard-settings.1.en.html)

## 复测

1. 执行 `node tools/vscode-parity/parity-cfg-11-keybinding-recording.mjs <已构建的固定版源码目录>`。Windows 映射器覆盖 US、瑞士德语、单键和两段键位，8 项比对通过。
2. 构建 Rust 核心后在 `app/` 运行 `flutter test test/parity_cfg_11_keybinding_recording_test.dart test/parity_cfg_11_keybindings_search_test.dart test/parity_cfg_11_keybindings_table_test.dart test/parity_cfg_08_keyboard_layout_test.dart test/parity_cfg_08_composition_shortcuts_test.dart test/keybindings_test.dart`。67 项通过，涵盖载入两套映射、命令拦截、两段录制、回焦、原始文件字节和保存后真实分派。
3. 在桌面应用键位表启用录制，按单一组合以及两段组合。用 Escape 返回搜索框。对一条命令按 F2，查看录制名称、物理位置及 JSON 文本，取消一次后重新录制并保存。切换布局后用同一物理键重复操作，核对活跃键位文件。

## 本地门禁

Windows `bash init.sh` 通过。Flutter 2,787 项通过、8 项跳过。Rust 格式、Flutter 静态分析及 harness 100/100 通过。

Windows Release 构建成功。原生探针确认实际加载德语与美式国际键位并切换工作台线程 HKL。当前和既有对照版本均出现 Windows 客户区白屏，原生 Windows 录制与写盘仍需复验。退出探针后已逐项核对语言列表、输入法与原 HKL `0x08040804` 恢复。Linux 平台验证以隔离 Xvfb 中的两个 XKB 组、真实 XTest 键事件及生产键位表检查界面标签和磁盘规则，运行命令在 Platform Availability 工作流中。[原生 Linux 测试](../../../app/integration_test/keybinding_recording_linux_test.dart)

空工作台使用同一 Windows Release，每秒采样一次进程树 Private Bytes，共 30 秒。稳态为尾部 40% 的中位数。该次采样对应上述白屏环境。

| 构建 | 峰值 MiB | 稳态 MiB |
|---|---:|---:|
| [存档 W2](../../baselines/2026-10-26/alula-w2-empty.md) | 204.7 | 189.9 |
| #209 单次采样 | 229.1 | 209.9 |
| 本切片单次采样 | 227.7 | 208.5 |
