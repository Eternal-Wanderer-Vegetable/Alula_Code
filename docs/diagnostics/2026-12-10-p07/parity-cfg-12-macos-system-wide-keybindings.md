# parity-cfg-12 macOS 系统级快捷键（Issue #215）

## 固定参考

Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 在 macOS 通过 Electron 系统级键位服务分派用户显式声明的组合。组合冲突按文件中的首条规则处理。后台分派携带原参数，命令自行决定是否切换前台。Carbon 的 `RegisterEventHotKey` 以虚拟键码和修饰掩码注册组合，通过应用事件目标收到按下与松开。[固定版桌面规格](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/keybindings/electron-browser/systemWideKeybindings.specification.md) · [Electron 43.8.3](https://github.com/electron/electron/blob/v43.8.3/docs/api/global-shortcut.md) · [Carbon 事件管理](https://leopard-adc.pepas.com/documentation/Carbon/Reference/Carbon_Event_Manager_Ref/index.html)

Alula 用 Option、Control、Shift 和 Command 的 Carbon 标志注册。同一逻辑字符随当前布局转换为 macOS 虚拟键码，方括号物理键沿用其位置。首条选择、When 通知、原参数和命令可用性检查沿用共享工作台服务。

主窗口持有注册句柄。热重载增减注册，首次按下触发命令，松开使下一次按下可触发。Carbon 独占注册可报告已有 Carbon 所有者，系统按键、输入法或其他应用菜单键仍可能优先处理。系统拒绝结果传回工作台，运行日志保留对应 OSStatus。主窗口关闭释放所有句柄和事件处理器。注册数量受虚拟键码和修饰位约束，事件路径没有驻留轮询。

## 复测

1. 执行 `node tools/vscode-parity/parity-cfg-12-system-wide-keybindings.mjs <已构建的固定版源码目录>`。固定版 Windows、Linux 和 macOS 的选择器均使用共享用例。构建核心后在 `app/` 执行 `flutter test test/parity_cfg_12_system_wide_keybindings_test.dart`，验证 macOS 虚拟键码、Command/Option 修饰、逻辑布局与物理位置。
2. 构建 macOS Release，从 Platform Availability 运行 `Verify macOS system-wide shortcuts`。原生测试和产品共用 Swift Carbon 注册器。它用系统事件目标核对重复按下和松开，再用独立进程占用组合，检查 Release 应用在冲突解除和重载后取得注册。删除规则、退出和重启均通过尝试重新占用真实组合来验证。
3. 测试记录宿主 macOS 版本及中立系统按键投递结果。托管作业只为输入夹具授予辅助功能权限，Release 应用使用 Carbon 注册组合。若宿主允许投递，在前台保留独立测试窗口，以 Cmd+Option+Shift+F8 触发后台命令，核对实际文件路径、优先级及前台归属。宿主限制时，结果保留原生注册和 Carbon 处理器证据，系统全局按键投递留待实体设备复验。
4. 实体复验同样配置一条用户 Command/Option 组合，使另一应用处于前台，按键后用命令效果核对参数。再测试冲突提示、移除规则、正常退出后的重新注册及重启后的分派。

## 本地门禁

Windows `bash init.sh` 通过，Flutter 2,806 项通过、8 项跳过。Rust 格式、Flutter 静态分析、五个键位专项和 harness 100/100 通过。三个固定版平台映射器均与共享选择夹具匹配。
