# parity-cfg-12 多窗口系统级快捷键（Issue #216）

## 固定参考

Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 为每个窗口保存首条规则获胜后的候选集，在主服务注册并集。触发时优先使用拥有该键的焦点窗口，其次使用存活拥有者中的最低窗口编号。触发包传递原命令参数，窗口焦点由命令自身决定。固定版测试覆盖正常关闭、异常销毁、失败重试、空集与退出。[固定版服务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/globalKeybindings/electron-main/globalKeybindingsMainService.ts)

## Alula 运行路径

- 主工作台和同一进程的辅助编辑窗独立选取有效规则。辅助窗口先完成同键首条选择，再按本窗口的命令集合过滤。窗口间通道发布键码及显示标签，实际参数随本窗的规则保留。
- 主窗持有系统注册并集，继续使用 Windows、Linux 和 macOS 各自的 runner。辅助窗口 ID 是 UUID，主窗固定为第一个拥有者，辅助窗按登记顺序使用稳定序号。每次触发检查当前焦点和拥有者状态，单次投递到一个窗口。
- 现有窗口列表事件回收退出窗口的注册，热重载空表撤销对应窗口的请求。仍有拥有者的组合保持注册，最后一个拥有者移除后释放。失败按拥有者通知，下一次有效规则发布会重试。最多接收现有焦点登记器准入的 32 个辅助窗，状态随窗口释放，原生路径没有固定轮询。
- 独立进程工作台各自拥有本进程的 runner 和窗口通道。该实现范围覆盖通过辅助编辑器创建的主辅窗组。

## 复测证据

1. 使用固定版 Electron 主进程运行 `out/vs/platform/globalKeybindings/test/electron-main/globalKeybindingsMainService.test.js`。12 项通过，含原命令参数、无焦点降级、关闭和异常销毁。
2. 在构建 Rust 核心后运行 `flutter test test/parity_cfg_12_system_wide_keybindings_test.dart test/parity_cfg_12_multi_window_system_wide_test.dart`。8 项通过，覆盖首条优先、共享键单次分派、多拥有者的焦点与固定降级、空表、窗口移除、失败告警与重试。
3. 构建 Windows Release，运行 `python -u tools/vscode-parity/windows-system-wide-keybindings.py <Release/alula_app.exe> <证据目录>`。辅助窗打开前 F6 可被测试进程占用，打开后由应用注册，关闭最后拥有者后再次可用。共享 F7 在辅助窗口前台和外部窗口前台时各切换一次锁定滚动，随后由存活主窗继续处理。辅助窗拥有焦点时，主窗专有 F8 执行热重载后的文件路径参数。外部进程占用 F10、解除、重载重试和清空、正常退出后的注销均复验。复测通过实际 Windows 按键与 `RegisterHotKey` 观察注册。
4. 多窗口原生输入证据来自 Windows Release。Linux 和 macOS 的共享路由走同一个 Dart 客户端，后端和设备复验范围见各自的 CFG-12 记录。

Windows `bash init.sh` 通过，Flutter 2,809 项通过、8 项跳过。Rust 格式、Flutter 静态分析和 harness 100/100 通过。

Windows Release 使用独立空配置做 30 秒单进程采样，Private Bytes 峰值 234.0 MiB、尾部中位数 214.7 MiB。#213 相同口径为 233.0 / 212.7 MiB，W2 空窗基线为 204.7 / 189.9 MiB。上述数值描述空窗场景，双窗注册释放由原生按键夹具复验。[#213 采样](parity-cfg-12-system-wide-keybindings.md) · [W2 空窗基线](../../baselines/2026-10-26/alula-w2-empty.md)
