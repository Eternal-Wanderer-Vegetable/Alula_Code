# Linux 标签条和发布版复拍

使用固定 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的[客户区 DOM 记录](../../linux/code-oss-capture.json)。Alula 的诊断入口调用正常应用入口，并在原六态脚本发出请求后读取 `editor-tab-strip-editor` 的 Flutter `RenderBox`。同一 Xvfb 显示参数、夹具、侧栏状态和 DPR 下，三个场景的测量如下。

| 主窗状态 | 客户区 | Code-OSS 上缘–下缘 | Alula 改动前 | Alula 改动后 |
| --- | --- | --- | --- | --- |
| 项目 | 1200 × 760 | 36–68 | 35–66 | 35–67 |
| 窄窗 | 680 × 600 | 36–68 | 35–66 | 35–67 |
| 主侧栏在右 | 1200 × 760 | 36–68 | 35–66 | 35–67 |

坐标以客户区左上角为原点，单位为逻辑像素。原截图的 `y=67` 采样边界包含紧随标签条的分隔线。Linux 标准单行标签现在将该像素用于标签条，编辑器正文的起始位置与最小高度保持一致。对照只计算上下缘，Code-OSS 的 `.tabs-container` 未包含右侧编辑组操作区。原始读数见[改动前](tab-strip-renderbox-before.json)和[改动后](tab-strip-renderbox-comparison.json)。

正常 Release 入口另行复拍六个原始场景，使用相同的 `sample.txt` 和 `notes.txt`。各场景的原始 PNG、未缩放 RGB 差分和逐像素统计见[配对清单](pairs.json)和[对照结果](comparison.json)。[构建指纹](source-inputs.json)记录 Git 基础提交、应用源码变动和正常 Release 二进制 SHA-256。

[主机枚举](display-inventory.json)记录 Ubuntu 24.04.5 WSL2、WSLg 的 XWayland 和 Wayland 套接字，以及 DRM 设备。`card0` 由 `faux_driver` 提供，未枚举到物理连接器。本页的发布版和诊断入口都运行在 WSL2 内独立的 Xvfb/Xfwm4，96 DPI、DPR 1、软件渲染。物理 Linux 显示设备仍待验证。

## 复拍

在隔离 checkout 中按项目流程构建并复制 Rust 动态库，随后从仓库根目录运行以下命令。两个取证入口复用同一个 Linux 客户区脚本，正常发布版取证应在诊断构建覆盖 Flutter bundle 之前完成。

```bash
issue=docs/diagnostics/2026-12-03-p05/issue-26-visual
commit=$(git rev-parse HEAD)
reference=4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
bundle=app/build/linux/x64/release/bundle/alula_app

(cd app && flutter build linux --release)
env -u GDK_GL -u FLUTTER_LINUX_RENDERER -u FLUTTER_ENGINE_SWITCHES \
  python3 -B "$issue/linux/capture-workbench-x11.py" alula "$bundle" /tmp/alula-26-release \
  --display-number 153 --alula-commit "$commit" --reference-commit "$reference"

cp "$issue/closeout/linux/tab-strip-renderbox-probe.dart" app/tool/issue26_tab_strip_renderbox_probe.dart
(cd app && flutter build linux --release --target tool/issue26_tab_strip_renderbox_probe.dart)
python3 -B "$issue/closeout/linux/capture-tab-strip-renderbox.py" "$bundle" /tmp/alula-26-renderbox \
  --display-number 153 --alula-commit "$commit"
```
