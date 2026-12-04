# P05.512 排字终验

本轮在 Windows 11 的 120 DPI 和 Linux X11 的 96 DPI 上复拍已有场景。参考仍为固定 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。标签和正文沿用相同夹具。中文复验使用已实际加载简体中文包的参考，范围为空窗的「资源管理器」。[前一轮排字记录](../closeout/typography.md) · [Windows 发布构建](windows/alula-capture.json) · [Linux 发布构建](linux/alula-capture.json)

## 字体和正文基线

固定版 Linux 标签的 CDP 实际平台字体为 DejaVu Sans，`sample.txt` 的 10 个字形均来自该字体，字号 13 逻辑像素，正常字距。它的 Canvas 字符前进宽度为 69.2847 逻辑像素。Linux 原生 Flutter 探针中，`system-ui` 为 61.9321，`sans-serif` 为 69.2847。探针的五个文件名在两种斜体状态下，`sans-serif` 都与显式 DejaVu Sans 一致。Linux 标签改用 Flutter 可解析的 `sans-serif`，继续由主机字体配置确定字体。本轮同时按固定版测量修正普通主窗标签的文件名左边距，并让测宽采用相同留白。[探针及 CDP 原始数据](linux-font-probe.json) · [Windows 参考标签和行框](windows/reference-tab-and-line.json)

原生 Flutter 探针用相同位置、字体和 19 逻辑像素行框隔离 Material 行距继承。Material 2 原来的字母基线为 15.1506，Material 3 为 14.3467。显式等分字形上下的行间留白后，两种主题均为 14.3467，内容上缘和逐行间距保持一致。Windows 和 Linux 的主窗与辅助窗共用这项正文样式。[样式源码](../../../../../app/lib/workbench/editor_presentation.dart) · [原生行框探针](linux-font-probe.dart)

## 原图测量

以下为原始客户区 PNG 中的物理坐标，框的右边和下边为开区间。取采样区域中三个 RGB 通道均至少为 112 的像素，计算最小外接矩形。选择采样区时避开相邻图标、操作按钮和光标。测量保留文字渲染差异，原图无需缩放。

| Linux 96 DPI | 固定 Code-OSS | 本轮 Alula |
| --- | --- | --- |
| 项目标签 `sample.txt` | `[382,46,450,59]` | `[381,47,449,60]` |
| 辅助窗标签 `sample.txt` | `[29,45,97,58]` | `[29,45,97,58]` |
| 项目正文 `workspace` | `[482,93,557,107]` | `[481,92,556,106]` |
| 项目正文 `Second line` | `[424,112,515,123]` | `[423,111,514,122]` |
| 辅助窗正文 `workspace` | `[129,92,204,106]` | `[129,92,204,106]` |
| 辅助窗正文 `Second line` | `[71,111,162,122]` | `[71,111,162,122]` |

Linux 主窗与辅助窗标签字形尺寸均为 68×13。项目正文各边相对参考最多差 1 物理像素，辅助窗正文样本的字形框相同。[Linux 项目原图](linux/project.alula.png) · [Linux 辅助窗原图](linux/auxiliary.alula.png) · [参考原图索引](../linux/comparison.json) · [复算坐标与原图指纹](linux/tab-and-editor.json)

| Windows 120 DPI | 固定 Code-OSS | 本轮 Alula |
| --- | --- | --- |
| 项目标签 `sample.txt` | `[477,59,549,75]` | `[476,59,548,75]` |
| 辅助窗标签 `sample.txt` | `[36,58,108,74]` | `[36,58,108,74]` |
| 项目正文 `workspace` | `[594,116,679,133]` | `[593,116,678,133]` |
| 项目正文 `Second line` | `[527,140,631,153]` | `[526,140,630,153]` |
| 辅助窗正文 `workspace` | `[153,115,238,132]` | `[153,116,238,133]` |
| 辅助窗正文 `Second line` | `[86,139,190,152]` | `[86,140,190,153]` |

Windows 主窗与辅助窗标签的字形尺寸均为 72×16。辅助窗两行正文的位置差从低 2 物理像素缩小为低 1 物理像素。与参考逐边比较，上表六个样本的最大误差为 1 物理像素。[Windows 项目原图](windows/project.alula.png) · [Windows 辅助窗原图](windows/auxiliary.alula.png) · [参考原图索引](../windows/comparison.json) · [复算坐标与原图指纹](windows/measurements.json)

## 简体中文空窗标题

Windows 空窗「资源管理器」的固定参考字形框为 `[76,59,151,72]`，本轮 Alula 为 `[77,59,151,72]`，左侧相差 1 物理像素。[Windows 中文参考原图](windows/empty.zh-cn.code-oss.png) · [Windows 中文参考采集](windows/empty.zh-cn.code-oss-capture.json) · [Windows Alula 原图](windows/empty.alula.png)

Linux 空窗「资源管理器」字形框从 `[56,52,112,62]` 调整到 `[61,47,121,59]`。实际加载简体中文包的固定参考为 `[62,46,120,58]`，四边各差 1 物理像素。Linux 采集使用 Xvfb 虚拟桌面，设备显示验收另行跟踪。[Linux 中文参考](linux/reference-explorer-heading.json) · [Linux 中文字形测量](linux/explorer-heading.json)

## 重跑原生字体探针

在 Linux 上使用与发布构建相同的 Flutter SDK。临时项目只依赖 Flutter SDK，探针在首帧读回 `TextPainter` 与 `RenderEditable` 的测量后退出。将 `probe_source` 指向本目录的 `linux-font-probe.dart`。

```bash
probe_root="$(mktemp -d -t issue26-font.XXXXXX)"
flutter create --platforms=linux --no-pub --project-name=alula_type_probe "$probe_root"
cp "$probe_source" "$probe_root/lib/main.dart"
cat > "$probe_root/pubspec.yaml" <<'YAML'
name: alula_type_probe
version: 0.1.0
environment:
  sdk: '^3.12.0'
dependencies:
  flutter:
    sdk: flutter
YAML
cd "$probe_root"
flutter pub get --offline
flutter build linux --release --no-pub
xvfb-run -a -s '-screen 0 800x600x24 -dpi 96 -nolisten tcp' \
  env GDK_BACKEND=x11 LIBGL_ALWAYS_SOFTWARE=1 \
  build/linux/x64/release/bundle/alula_type_probe
```

参考字体通过本地 Chromium 调试协议读取。固定版打开相同夹具的活动文件后，先启用 `DOM` 和 `CSS`，查找 `.tabs-container .tab.active .label-name`，再调用 `CSS.getPlatformFontsForNode`。对同一个节点用 `Range.getBoundingClientRect()` 读取布局宽度，并将 `getComputedStyle(element).font` 交给 Canvas 测量实际字符前进宽度。
