# parity-cfg-12 Linux 系统级快捷键（Issue #214）

## 固定参考

Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 固定 Electron 43.8.3。用户规则按文件顺序选出首次占用该组合的单段快捷键，后台分派沿用原始参数，忽略键位 When，命令自行决定是否呈现窗口。X11 使用 X Server 的被动抓取。Wayland 由桌面门户根据应用身份和桌面提供的权限绑定。[固定版桌面规格](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/keybindings/electron-browser/systemWideKeybindings.specification.md) · [Electron 43.8.3](https://github.com/electron/electron/blob/v43.8.3/docs/api/global-shortcut.md#usage-on-linux) · [XGrabKey](https://xorg.freedesktop.org/releases/X11R6.9.0/doc/html/XUngrabKey.3.html) · [GlobalShortcuts 门户](https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.GlobalShortcuts.html)

Alula 的 Linux 和 Windows 共用资格判断、冲突通知去重、热重载及实际命令入口。X11 注册处理锁定修饰状态与系统 `BadAccess`，同一物理按键保持期间只分派一次。窗口关闭或删除规则后只注销应用持有的组合。原生处理器在有活动 X11 注册时监听事件，未使用轮询。

Wayland 会话使用 `org.freedesktop.portal.GlobalShortcuts`。安装时可将 bundle 中的 `share/applications/com.alula.alula_app.desktop` 放入桌面可发现的 applications 目录，并使桌面入口能找到 `alula_app`。需要有效桌面应用标识以及实现该接口的门户后端。支持身份注册的门户使用独立 D-Bus 连接登记应用标识。门户可接受、部分接受或拒绝规则，原生桥只分派已接受的标识。重配或窗口关闭时清理请求、信号以及会话。

## 复测

1. 在 `app/` 执行 `flutter test test/parity_cfg_12_system_wide_keybindings_test.dart`，用同一共享夹具验证 Windows 和 Linux 的首条优先、条件与原参数。执行 `node tools/vscode-parity/parity-cfg-12-system-wide-keybindings.mjs <已构建的固定版源码目录>` 核对固定版两套映射及选择结果。
2. 构建 Linux Release，在隔离 Xvfb 中运行 `python3 tools/vscode-parity/linux-system-wide-keybindings.py <alula_app> <证据目录>`。外部 X11 客户端保持键盘焦点，触发实际文件命令并检查原参数。该客户端预占组合，验证 X Server 拒绝后重试。连续热重载后检查一次按键只保存一份片段，并用原生再注册验证删除规则和退出后释放。
3. 在 headless Weston 使用真实 Wayland Flutter 引擎。先检测系统是否暴露 `GlobalShortcuts`，再在隔离的 D-Bus 会话中运行 `/usr/bin/python3 tools/vscode-parity/linux-wayland-shortcuts-portal.py <alula_app> <证据目录>`。受控门户覆盖身份注册、绑定选项、部分拒绝、激活回调、重新绑定与会话清理。它送出门户信号作为测试输入，真实桌面的同意界面、保留键策略与硬件按键仍需对应桌面会话验证。
4. Platform Availability 的 Linux 作业记录两种实验会话、进程日志、实际 X Server 分派与 Wayland 门户探测结果。

## 本地门禁

Windows `bash init.sh` 通过，Flutter 2,805 项通过、8 项跳过。Rust 格式、Flutter 静态分析、四个键位专项和 harness 100/100 通过。固定版 Windows 和 Linux 选择器均与共享夹具匹配。

Linux 作业使用 `mem-probe` 在 X11 注册成功与注销后采集同一候选进程树。历史 W2 基线是 Windows 空窗的 30 秒稳态采样，本次 Linux 样本记录注册生命周期中的瞬时值。[历史基线](../../baselines/2026-10-26/alula-w2-empty.md)
