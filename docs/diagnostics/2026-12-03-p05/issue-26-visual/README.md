# P05.512 工作台整体视觉验收

[Issue #26](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/26) 要求在 Windows 和 Linux 上复测六类代表状态，保存同条件截图、环境和可复现的剩余差异。产品为 Alula `5d02e94fb38ec799764c4ef1588218ca7aa42d86` 的 Release 构建。参考为固定源码构建的 Code-OSS 1.145.0-dev `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。[N.2 共同 DoD](../../../03-里程碑计划与验收标准.md#n2-所有产品功能的共同-dod)

**本页记录修复前基线。** 基线有代表性的控件超过 1 逻辑像素误差，主题及实际排字条件也未相同。后续修复、同条件复拍和剩余项见 [PR #66 复验报告](fix/README.md)。

## 复现条件

- 使用隔离测试档案和两个 UTF-8/LF 纯文本文件。`sample.txt` 内容为 `Sample workspace\nSecond line\n`，`notes.txt` 内容为 `Notes for the visual fixture.\n`。项目名为 `visual-fixture`。打开项目的样本中，`sample.txt` 是活动文件。
- 窗口客户区分辨率为 1200×760、680×600（窄窗）和 780×560（辅助窗）逻辑像素。Windows 120 DPI 对应 1500×950、850×750 和 975×700 物理像素。Linux 配对使用 X11 96 DPI 环境。
- 固定参考使用 Dark Modern、零窗口缩放和 `monospace` 编辑器字体请求。Alula 使用发行版自带深色主题，编辑区请求 `monospace` 并有平台字体回退。参考工作台为英文，Alula 工作台含中文。两端的 UI 排字环境和实际字形未达到同一条件，颜色统计包含这些差异。
- 空工作台无项目、无标签。项目、窄窗和文件选择器使用左侧主侧栏。布局切换将主侧栏移至右侧。文件选择器用 `Ctrl+P` 查询 `sample`。辅助窗经移动当前编辑器命令打开，捕获新窗口客户区。
- 参考的首次运行 AI 引导、测试档案信任横幅及空白次侧栏与被测状态无关。对照使用隔离的 Code-OSS 设置来控制这些状态。脚本保留设置和采集步骤。
- 参考源构建在 Windows 工作区切换时报告缺少 `foreground_love`，Linux 报告缺少原生 `keymapping`。验收脚本核对窗口归属、选定标签、Explorer 方向和选择器查询。截图记录实际到达的视觉状态。

## 比较口径

客户端原图按坐标直接对应，PNG 不缩放。`*.diff.png` 是三通道逐像素绝对 RGB 差值。`comparison.json` 保存截图 SHA-256、物理像素尺寸、有差异的像素数量及每像素最大颜色通道差值的均值。颜色统计用于定位差异，几何以物理边界除以设备像素比后与 N.2 的 ≤1 逻辑像素门槛比较。

参考控件边界来自渲染器 DOM 客户区几何，量化到最接近的物理像素。Alula 边界来自原尺寸截图中无文字、无圆角的区域的颜色跳变。标签条比较相同采样列上的垂直边界。`pairs.json` 记录所选控件的采样框，`comparison.json` 记录四条边、宽和高的带符号差值。截图物理像素量化在 Windows 对应 0.8 逻辑像素，在 Linux 对应 1 逻辑像素。

抗锯齿掩膜为空，排除 0 像素。可见文案和字体回退、主题背景、边框、控件位置、窗体按钮、光标和文件选择器背景均保留在原图与差分中。现有样本无法将这些区域的字形栅格化差异与内容和几何差异独立归因。

## Windows 11，120 DPI

| 状态 | 所测控件最大误差（逻辑像素） | 可复现差异 | 原图及差分 |
| --- | ---: | --- | --- |
| 空工作台 | 25.6 | 主侧栏较窄。空编辑组的水印、快捷入口和空目录说明不同。 | [参考](windows/empty.code-oss.png) · [Alula](windows/empty.alula.png) · [差分](windows/empty.diff.png) |
| 打开项目 | 25.6 | 主侧栏较窄。Explorer 分组、编辑区背景、焦点边框和 minimap 仍有差异。 | [参考](windows/project.code-oss.png) · [Alula](windows/project.alula.png) · [差分](windows/project.diff.png) |
| 窄窗 | 130.4 | Alula 主侧栏比参考窄 130.4。对照在 680×600 下仍能看到不同的标题区菜单和编辑区域宽度。 | [参考](windows/narrow.code-oss.png) · [Alula](windows/narrow.alula.png) · [差分](windows/narrow.diff.png) |
| 移动主侧栏 | 21.6 | 主侧栏移至右侧后依旧比参考窄，两端右侧内容排列不同。 | [参考](windows/layout.code-oss.png) · [Alula](windows/layout.alula.png) · [差分](windows/layout.diff.png) |
| 文件选择器 | 27.2 | 列表选中行的底边低 27.2，选择器外框高 23.2。分组行、选区和背景遮罩亦有差异。 | [参考](windows/picker.code-oss.png) · [Alula](windows/picker.alula.png) · [差分](windows/picker.diff.png) |
| 辅助窗 | 0 | 所测标题栏、标签条和状态栏位置相符。正文区域、工具按钮和颜色仍可见差异。 | [参考](windows/auxiliary.code-oss.png) · [Alula](windows/auxiliary.alula.png) · [差分](windows/auxiliary.diff.png) |

主窗口状态栏比参考矮 4.0 逻辑像素，活动栏底边低 4.0。所测标题栏位置相符，主窗口标签条的垂直边界误差不超过 0.8。色值差分中，文件选择器有 13 个物理像素 RGB 完全相同，其余五态为 0 个。数值受大面积背景色差影响。[Windows 几何与差分数据](windows/comparison.json) · [Alula 窗口和构建指纹](windows/alula-capture.json) · [Code-OSS 窗口和渲染器指纹](windows/code-oss-capture.json)

## Linux X11，96 DPI

在 Ubuntu 24.04.5 的 WSL2 用户空间启动 Xvfb 21.1.12 和无合成的 Xfwm4 4.18，桌面为 1600×1000，截图取 X11 客户区原始像素。GTK 3.24.41 的主题为 Adwaita dark，使用 Mesa 软件渲染。Fontconfig 对 `monospace` 返回 DejaVu Sans Mono，对 `sans-serif` 与 `system-ui` 返回 DejaVu Sans。Alula 辅助窗默认 GL 路径出现纯色，日志报告无法将 OpenGL 上下文设为当前。同一 Alula 可执行文件使用进程级 `GDK_GL=gles` 后能显示辅助窗标签及样本正文。最终六张 Alula 原图使用 GLES 路径。[默认 GL 失败原图](linux/auxiliary.alula-default-gl.png) · [Alula 环境与截图指纹](linux/alula-capture.json) · [Code-OSS 环境与渲染器指纹](linux/code-oss-capture.json)

项目和窄窗的主要差异与 Windows 一致。主窗口状态栏比参考矮 4 逻辑像素，活动栏底边低 4。文件选择器外框高 24，选中行的底边低 29。辅助窗所测标题栏、标签条和状态栏位置一致，正文区颜色与字形存在差异。两端平台的辅助窗正文在客户区物理坐标 `(500,300)` 抽样，Alula 为 `#14161A`，Code-OSS 为 `#1F1F1F`。[Linux 几何与差分数据](linux/comparison.json) · [历史 GLES 复现](../../2026-11-22-p05/p05.177-auxiliary-active-editor-tab.md)

| 状态 | 所测控件最大误差（逻辑像素） | 原图及差分 |
| --- | ---: | --- |
| 空工作台 | 26 | [参考](linux/empty.code-oss.png) · [Alula](linux/empty.alula.png) · [差分](linux/empty.diff.png) |
| 打开项目 | 26 | [参考](linux/project.code-oss.png) · [Alula](linux/project.alula.png) · [差分](linux/project.diff.png) |
| 窄窗 | 130 | [参考](linux/narrow.code-oss.png) · [Alula](linux/narrow.alula.png) · [差分](linux/narrow.diff.png) |
| 移动主侧栏 | 22 | [参考](linux/layout.code-oss.png) · [Alula](linux/layout.alula.png) · [差分](linux/layout.diff.png) |
| 文件选择器 | 29 | [参考](linux/picker.code-oss.png) · [Alula](linux/picker.alula.png) · [差分](linux/picker.diff.png) |
| 辅助窗 | 0 | [参考](linux/auxiliary.code-oss.png) · [Alula](linux/auxiliary.alula.png) · [差分](linux/auxiliary.diff.png) |

Linux 的固定参考空工作台默认折叠主侧栏，Alula 默认展开。主配对用 `Ctrl+Shift+E` 打开参考 Explorer，两端显示主侧栏并保持无项目和无标签。[参考默认空工作台](linux/empty.code-oss-default-sidebar.png)

Linux 样本覆盖 X11 虚拟桌面。默认 GL 路径已复现辅助窗空画面，原生显示设备验收仍待执行。

## 历史证据

早期 [P00 空窗](../../2026-10-27-p00/reference-acquisition.md) 提供 Windows 125% 配对环境记录。该 Alula 构建早于本次验收。历史 [P05.128 文件选择器](../../2026-11-20-p05/p05.128-quick-input-density.md) 的 Windows 125% 夹具中，22/44 逻辑像素行高以及 493.51/493.52 逻辑像素窄视口列表宽度相符，并记录了面板位置和排字差异。[P05.175 辅助窗](../../2026-11-21-p05/p05.175-auxiliary-compact-native.md) 的 Windows 默认标题行为 34.975/35、紧凑标题行为 29.975/30 逻辑像素，正文起点仍有差异。历史样本的提交、输入内容或截取范围与本轮不同，因此仅引用各自已经测量的控件和环境条件。

## 采集与复算

Windows 需要 Python、Pillow、pywin32 和 Playwright，采集用 Windows 客户区截图及本地 Code-OSS 渲染器的 DOM 观测。可从仓库根目录运行以下命令，两个路径分别指向当前 Alula Release 可执行文件与已构建的固定 Code-OSS 检出。

```powershell
python tools/vscode-parity/capture-workbench-visual-windows.py --alula $AlulaExe --reference $CodeOssCheckout --output docs/diagnostics/2026-12-03-p05/issue-26-visual/windows
```

Linux 采集需要 Python 3、支持全局 WebSocket 的 Node.js、Xvfb、Xfwm4、`xwd`、`xwininfo`、`xprop`、`xdpyinfo`、`xdotool` 和 Fontconfig。`$linux_electron` 指向固定版 Linux Electron 43.8.3。`$code_oss_root` 包含固定版本的编译产物及目标平台原生模块。本次参考运行使用 Linux 的 `@vscode/sqlite3@5.1.12-vscode` 和 `@vscode/spdlog@0.15.8`。复跑前核对源码提交及二进制指纹。

```bash
evidence=docs/diagnostics/2026-12-03-p05/issue-26-visual/linux
alula_sha=5d02e94fb38ec799764c4ef1588218ca7aa42d86
reference_sha=4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
GDK_GL=gles python3 "$evidence/capture-workbench-x11.py" alula "$alula_exe" "$evidence" \
  --display-number 128 --alula-commit "$alula_sha" --reference-commit "$reference_sha"
python3 "$evidence/capture-workbench-x11.py" code-oss "$linux_electron" "$evidence" \
  --reference-root "$code_oss_root" --display-number 129 \
  --alula-commit "$alula_sha" --reference-commit "$reference_sha"
```

比较器在同一平台的 `pairs.json` 下读取原图与几何标记。重复生成差分不需要再次启动应用。

```powershell
$evidence = 'docs/diagnostics/2026-12-03-p05/issue-26-visual'
python tools/vscode-parity/compare-workbench-visual.py "$evidence/windows/pairs.json" --output "$evidence/windows"
python tools/vscode-parity/compare-workbench-visual.py "$evidence/linux/pairs.json" --output "$evidence/linux"
```

Windows 启动基线中有 1 个保存态比较测试失败。单独复跑该文件 14 项通过，完整 `bash init.sh` 重跑通过。Linux `flutter test --no-pub --reporter expanded` 通过。两端 Flutter 全量均为 2,267 项通过、3 项跳过。Windows 和 Linux 的 Rust 格式检查、workspace 测试、core build、严格 Clippy、Flutter analyze 及 Release 构建通过。

GitNexus `detect_changes` 使用 `all` 范围，`partial=false`、`truncated=false`。图谱给出的高风险涉及 7 条本次新增的截图脚本流程。按路径复核，提交内容为验收脚本、证据和台账。
