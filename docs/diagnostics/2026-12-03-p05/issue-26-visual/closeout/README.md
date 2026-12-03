# P05.512 工作台视觉补充复验

使用固定 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`、Dark Modern 和同一工作区夹具。Windows 11 为 120 DPI，Linux X11 为 96 DPI。六种状态及未掩膜差分与先前复验共用参考原图。[Issue #26](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/26) · [PR #66](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/66) · [原始基线](../README.md) · [前一轮修复复验](../fix/README.md)

## 标题区与标签条

- Windows 默认隐藏系统标题栏时，主窗口的三个系统按钮区域原先均为客户区。工作台用 46 逻辑像素宽的按钮接回最小化、最大化、还原和关闭，通过现有 Windows 窗口接口执行。Linux X11 的固定参考按钮中心距右边缘为 80、48、16 逻辑像素，Alula 使用对应的 32 逻辑像素槽位。
- Windows、Linux 辅助窗把窗口按钮、紧凑模式和置顶放在同一条标题行。标题栏空白区可以拖动窗口，关闭继续走文档移交。Linux 隐藏 GTK 装饰后使用 5 逻辑像素的透明边缘命中区，窗口最大化时禁用。
- Linux 的项目、窄窗、右侧主侧栏三个状态，实际标签条由 `y=[35,66]` 调整为 `y=[35,67]`。固定版 DOM 为 `y=[36,68]`，上下缘各差 1 逻辑像素。两端行高均为 32 逻辑像素。原先同色交界线与独立分隔条令 PNG 扫描误判了实际下缘，本次读取 Flutter RenderBox，并保留探针和原始数据。[Linux 实测](linux/README.md)
- Windows/Linux 的编辑器标签统一使用 13 逻辑像素字号，测宽与绘制用相同样式。对照同一文件名和正文中的相同字符串，记录字形边界、字距和光栅差异。[排字复验](typography.md)

## 覆盖范围

- Windows 使用本机桌面的发布构建。采集完成后用鼠标点击两窗的按钮，记录实际最小化、最大化、还原和关闭状态。辅助窗置顶、取消置顶与关闭后文档回到主窗也有断言。`--native-titlebar` 的三个系统按钮均返回相应的 Win32 非客户区命中码，窗口正常退出。[Windows 六态差分](windows/comparison.json) · [窗口操作](windows/alula-capture.json) · [原生模式](windows/native-caption.json)
- Linux 发布构建的显示复验运行在 WSL2 中的 Xvfb/Xfwm4。实际鼠标拖动右缘、下缘和右下角均能改变辅助窗尺寸。WSLg Wayland 有启动和提交画面的记录，环境中无直接接入的 DRM connector。物理 Linux 显示设备未验证。[Linux 显示清单](linux/display-inventory.json) · [辅助窗操作](linux-gl-lifecycle.md)
- X11 辅助窗显式关闭仍可触发固定版 Flutter 引擎的 shader 清理告警。原始 EGL 跟踪记录了上下文绑定失败，关闭和同文档重开有独立运行证据。上游仍跟踪该告警。[Linux GL 生命周期](linux-gl-lifecycle.md)

## 构建与门禁

Windows 与 Linux 完整门禁各通过 2,274 项 Flutter 测试，3 项跳过。最后加入辅助窗边缘拖拽后，两端各重跑 50 项受影响测试和 Flutter 静态分析，均通过。Rust 格式、工作区测试、严格 Clippy、核心库构建和两端 Flutter Release 构建均通过。录制在提交前完成，`gitBaseCommit` 是录制时的基础提交，实际构建的源码和动态库由指纹记录绑定。[Windows 构建指纹](windows/source-inputs.json) · [Linux 构建指纹](linux/source-inputs.json)

Windows 可在原六态采集命令上追加 `--verify-alula-caption`，在六张截图保存后验证标题栏操作。[Windows 采集脚本](../../../../../tools/vscode-parity/capture-workbench-visual-windows.py) · [Linux 复拍命令](linux/README.md)
