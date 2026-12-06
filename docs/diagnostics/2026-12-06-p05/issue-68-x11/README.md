# Issue #68 的 Linux X11 辅助窗复测

2026-12-06。Alula 源码提交为 622e47343488d2d53cfd7b8603572441b49a4d7e。两套 SDK 各自构建 Linux Release，Rust 核心相同。固定 SDK 为 Flutter 3.47.8，候选 SDK 为 Flutter 3.50.2。两端均使用同一工作区夹具。[Alula #68](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/68) · [Flutter #197516](https://github.com/flutter/flutter/issues/197516)

## Alula Release

环境为 WSL2 Ubuntu 24.04、Xvfb 21.1.12、Xfwm4 4.18、GTK 3.24.41、Mesa 25.2.8 软件渲染。客户区取证为 96 DPI、DPR 1。默认配置取消 GDK_GL，GLES 配置设置 GDK_GL=gles。辅助窗客户区为 780 × 560。

| Flutter / 引擎 | 默认 GL | GDK_GL=gles |
| --- | --- | --- |
| 3.47.8 / cf636b1dfb818dd6a3ff16e390e93b1a036969c8 | Alt+F4、标题栏关闭、重开绘制和未保存文本移交均通过。两次关闭各记录 1 条 shader 清理告警。 | 同样通过四项操作，两次关闭各记录 1 条告警。 |
| 3.50.2 / 243fd893673d44defeb76ee3f6d310a5f386b419 | 抓到主窗、项目、窄窗、布局和选择器后，夹具等待辅助窗口超时。运行日志包含等待 OpenGL 帧超时。 | 同样在打开辅助窗之前超时，关闭路径无法计数。 |

3.47.8 两组运行均保存初次与重开截图，四张辅助窗图片的 SHA-256 都为 8ad83ddb960adb836a3e0f5e10d48e2c6f11cd642568eec59754962de9e2f8ef。标题栏关闭前在辅助窗输入未保存的文本，主窗收到文档后执行保存，文件字节精确等于原夹具追加标记。两组日志都未见致命 GLX 错误。[重开画面](reopened-auxiliary.png) · [主窗保存后的画面](main-after-handoff.png) · [运行日志摘录](runtime-log.txt)

固定构建的可执行文件 SHA-256 为 fa75f7b451f469bf25fd725130aa85fd3c83bbf51404fd31f12f2a7323d7b154，引擎库为 360ff98cd21382014818e418a9b96dcddf93240751300627fe14816d5993a891。候选构建对应 74bf75c554e8f1a7bd437e68183f2a695e4524081e3305d7986cdab4068877aa 与 9f89cc8fff85d8a08e23a44b3eb571a1a18d253681720be6f23e098f378e43e1。

## Flutter 3.50.2 最小示例

使用上游 issue 中创建、绘制、脱离视图树、等待两个帧、再关闭的示例。为适配 3.50.2，只将 RegularWindowController 和 RegularWindow 换成 WindowController 和 Window。使用 Flutter 生成的 Linux runner，在同一 WSL2 上通过 Xvfb 启动，每种 GL 配置独立跑三次。六次运行均从 1 个视图变为 2 个，再关闭回 1 个，退出码均为 0。两种配置各 3/3 次出现 shader 清理告警。Alula 的辅助窗插件无需参与即可触发告警。[上游最小示例](https://github.com/flutter/flutter/issues/197516) · [3.50.2 窗口 API](https://github.com/flutter/flutter/blob/3.50.2/packages/flutter/lib/src/widgets/_window.dart)

Flutter PR #194520 修复共享 EGL display 的销毁时机。3.50.2 标签仍包含 eglTerminate，且最小示例继续触发 shader 清理告警。当前保持仓库的 Flutter 3.47.8 固定版本。[Flutter PR #194520](https://github.com/flutter/flutter/pull/194520) · [3.50.2 EGL 管理器](https://github.com/flutter/flutter/blob/3.50.2/engine/src/flutter/shell/platform/linux/fl_opengl_manager.cc)

## Hyper-V Ubuntu 26.04.1 来宾

来宾为 Ubuntu 26.04.1 LTS，内核 7.0.0-44-generic。登录桌面使用 Wayland，已连接的 card1-Virtual-1 由 hyperv_drm 提供。测试在来宾内另起 Xvfb 21.1.22 与 Openbox 3.6.1，使用 GTK 3.24.52 与 Mesa 26.0.8 软件渲染。Alula 使用与 WSL2 对照相同的 Release 文件。夹具仍使用 sample.txt 和 notes.txt。通过应用正常的工作区启动入口加载夹具，在编辑器标签菜单选「在新窗口打开」，然后用 Alt+F4 和标题栏按钮验证关闭路径。

| Flutter | 默认 GL | GDK_GL=gles |
| --- | --- | --- |
| 3.47.8 | 完成关闭、重开绘制和未保存文本移交。两次关闭各记录 1 条 shader 清理告警。 | 初跑 Alt+F4 后记录 1 条告警和 glibc 的 corrupted size vs. prev_size，随后重开超时。正常启动复跑完成操作，仍有 2 条告警。 |
| 3.50.2 | 完成相同操作，两次关闭各记录 1 条告警。 | Alt+F4 后记录 1 条告警和 glibc 的 free(): invalid next size (normal)，随后重开超时。 |

三组完成的运行都保存了重开画面，初次与重开客户区的 SHA-256 均为 d14b01c96f19b1e749b0be15d41944b8b9af184893f3336cf53788d182839b0a。三组均从主窗保存了辅助窗中尚未落盘的文本。Flutter 3.50.2 上游最小示例在同一个来宾的 Xvfb 下两种配置各完成 3 次关闭，6 次均记录告警，均退出 0。一轮固定版 GLES 的 GDB 运行完成关闭矩阵且未触发堆错误。现有日志确认了来宾 GLES 上的间歇性失败，堆损坏的写入点与 shader 告警之间的因果关系仍待验证。[来宾重开画面](hyperv-reopened-auxiliary.png) · [来宾主窗保存画面](hyperv-main-after-handoff.png) · [来宾日志摘录](hyperv-runtime-log.txt)

## 候选宿主修复

Linux runner 在 X11 辅助窗销毁时保留 Flutter 渲染器，等该窗的引擎销毁并让 GTK 处理已排队的重绘回调后，再于 GTK 线程释放该引用。释放前解除 GDK 的 GLX 上下文，释放后解除 shader 清理留下的 EGL 上下文。Dart 文档移交保持现有路径。候选构建的 runner SHA-256 为 c5c4104d511cbe201d2eb3f2a0a28ab20706f2672469ee5c7e22ecde9ff46859，仍使用此前的 Flutter 3.47.8 引擎库。

| 环境 | 默认 GL | GDK_GL=gles |
| --- | --- | --- |
| WSL2 Xvfb/Xfwm4 | 两次关闭与辅助窗重开绘制已执行，主窗保存未在夹具时限内完成。关闭日志无 shader 告警。 | Alt+F4、标题栏关闭、重开绘制、未保存文本移交均通过，0 条 shader 告警，无致命 GLX 错误。 |
| Hyper-V Ubuntu Xvfb/Openbox | Alt+F4 后主窗一度仍可见，随后进程日志报 corrupted size vs. prev_size，重开超时。关闭日志无 shader 告警。 | 同一完整矩阵通过，0 条 shader 告警，无致命 GLX 错误。 |

通过的 GLES 运行比较了初始和重开的辅助窗客户区原图，并在主窗保存后核对未保存编辑的文件字节。[候选构建来宾重开画面](hyperv-fixed-gles-reopened.png) · [候选构建日志摘录](close-fix-runtime-log.txt)

仅用于诊断的试验保留了共享 EGL 显示对象，来宾 GLES 完成一次矩阵。运行次数不足以确定堆错误来源或确认生命周期修复，试验库不属于候选构建。[Flutter 共享 EGL 显示对象变更](https://github.com/flutter/flutter/pull/194520)

## 复测命令

先用 Linux 工具链运行 scripts/build_core.sh，再在 app/ 构建 Release。脚本用独立 Xvfb 显示运行夹具。关闭操作都完成时会输出结论 JSON，若日志仍含 shader 清理告警或致命 X11 错误，则退出 1。

~~~bash
probe=docs/diagnostics/2026-12-06-p05/issue-68-x11/capture-auxiliary-close-x11.py
bundle=app/build/linux/x64/release/bundle/alula_app
commit=$(git rev-parse HEAD)

env -u GDK_GL python3 -B "$probe" "$bundle" /tmp/alula-68-default \
  --display-number 216 --alula-commit "$commit"
env GDK_GL=gles python3 -B "$probe" "$bundle" /tmp/alula-68-gles \
  --display-number 217 --alula-commit "$commit"
~~~

#68 仍开放。候选宿主修复已消除观测到的 shader 清理告警，仍需定位并消除来宾堆错误，以及完成全矩阵复测。#67 的物理显示验收仍需要直接接入实体显示器的 Linux 桌面。[Issue #67](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/67)
