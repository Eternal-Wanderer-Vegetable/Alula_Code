# parity-cfg-12 Windows 系统级快捷键（Issue #213）

## 固定参考

Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 在桌面端从用户规则选择 `systemWide: true` 的单段快捷键。同一加速键由文件中的首条规则占有。按键可在应用失焦时触发，命令接收到原始参数，窗口是否前置由命令决定。单修饰键跳过注册。固定版 Windows 映射器仍可为单独的 Shift 生成标签，桌面注册契约排除这一类型。[固定规格](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/keybindings/electron-browser/systemWideKeybindings.specification.md) · [固定选择器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/keybindings/electron-browser/systemWideKeybindings.ts)

Alula 的 Windows 主工作台通过 `RegisterHotKey` 注册显式用户规则，用 `WM_HOTKEY` 将按键送到现有命令服务。后台分派忽略规则的 When 条件，通知按快捷键去重。普通窗口内分派仍按已有条件及优先级处理。已有命令参数与命令自身的可用性检查继续适用。未注册成功的规则在配置或布局再次变化时可重试。

注册由主窗口拥有。同一加速键更新命令或参数时沿用现有注册，移除规则即注销，窗口销毁清理剩余注册。没有应用级键盘钩子和常驻轮询。Win32 编码空间限制了可注册组合数，Dart 仅保留当前有效映射、失败集合及每个加速键的 When 通知状态。其他桌面后端可复用选取函数和 [行为夹具](../../../app/test/fixtures/parity-cfg-12-system-wide.json)。

## 复测

1. 执行 `node tools/vscode-parity/parity-cfg-12-system-wide-keybindings.mjs <已构建的固定版源码目录>`。通过固定版键位解析器、Windows 映射器和后台键位选择器检查布尔开关、默认规则、原参数、When 状态、组合键及首条生效。
2. 构建 Rust 核心，在 `app/` 执行 `flutter test test/parity_cfg_12_system_wide_keybindings_test.dart`。复验第一条系统级规则与本地优先级、物理键转换、重复 When 与冲突通知、热重载保留注册、陈旧响应及关闭后拒绝分派。
3. 构建 Windows Release，执行 `python tools/vscode-parity/windows-system-wide-keybindings.py <alula_app.exe> <证据目录>`。测试使用独立用户配置、原生热键注册及外部前台窗口，后台按 Ctrl+Alt+Shift+F8。用磁盘最近文件记录确认首条规则的 `file.openRecent` 参数实际生效，重复规则未打开文件，外部窗口保持前台。
4. 外部进程先占用 Ctrl+Alt+Shift+F10，确认 Alula 无法触发该规则。外部释放后修改键位文件，确认 Alula 重新取得注册并打开参数中的文件。再按 Ctrl+Alt+Shift+F9，验证 `workbench.action.moveEditorToNewWindow` 使实际辅助编辑器窗口进入前台。
5. 删除全部规则，用 Win32 再次注册各组合验证释放。重新加回一条，正常关闭 Alula，再验证系统键已释放。Windows 原生脚本以上四组观测均通过，冲突通知内容和去重由方法通道测试对照。

## 本地门禁

Windows Release 构建、`cargo fmt --check`、`bash init.sh`、`flutter analyze --no-pub` 和 harness 100/100 均通过。Flutter 全量 2,804 项通过、8 项跳过，键位回归组 203 项通过。固定版 Windows 映射与选择模型对拍通过。

## 资源

Windows Release 用独立空配置启动，以 `mem-probe` 采集一个进程 30 秒。Private Bytes 峰值 233.0 MiB、尾部稳态 212.7 MiB。#212 同机相同口径分别为 231.4 / 212.7 MiB，仓库 W2 空窗基线为 204.7 / 189.9 MiB。原生热键的资源生命周期由占用、重试、移除和退出复测覆盖。[#212 采样](../2026-12-09-p07/parity-cfg-12-keybinding-troubleshooting.md) · [W2 基线](../../baselines/2026-10-26/alula-w2-empty.md)
