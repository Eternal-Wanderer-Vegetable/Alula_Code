# P05.512 同文案排字复验

用同一夹具的 `sample.txt` 标签、正文片段及 Linux 空工作台的「资源管理器」标题检查排字。Windows 11 采集为 120 DPI，Linux X11 为 96 DPI。前值来自第一轮修复，后值来自本轮发布构建。[固定参考 Windows 原图](../windows/comparison.json) · [固定参考 Linux 原图](../linux/comparison.json) · [本轮 Windows 采集](windows/alula-capture.json) · [本轮 Linux 采集](linux/alula-capture.json)

## 标签与等宽正文

固定版标签的字号为 13 逻辑像素。本轮在 Windows 和 Linux 统一主窗标签的测宽和绘制样式，辅助窗共用标签样式，主窗保留预览斜体。Linux 请求 `system-ui`，本次采集主机的 Fontconfig 将该请求解析到 DejaVu Sans。浏览器与 Flutter 的字形栅格化结果以原图实测为准。[固定版本标签样式](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/editor/media/editortabscontrol.css) · [Alula 标签样式](../../../../../app/lib/workbench/editor_presentation.dart)

下表单位为物理像素。采样框按 `[左,上,右,下]` 记录，右边和下边为开区间。在未缩放的 PNG 采样框内选取三个 RGB 通道均至少为 112 的像素，取最小外接矩形。选区排除了相邻图标、关闭按钮及正文光标。原图和整体差分保留全部像素。

| 系统和状态 | 标签区域采样框，参考 / Alula | 固定版 `sample.txt` | Alula 前值 → 后值 |
| --- | --- | ---: | ---: |
| Windows 项目 | `[472,51,552,77]` / `[477,51,564,77]` | 72×16 | 70×14 → 73×16 |
| Windows 辅助窗 | `[30,51,113,77]` / 同框 | 72×16 | 72×16 → 72×16 |
| Linux 项目 | `[378,41,453,62]` / `[382,41,454,62]` | 68×13 | 58×11 → 61×12 |
| Linux 辅助窗 | `[25,40,99,62]` / `[25,40,100,62]` | 68×13 | 62×12 → 62×12 |

同一正文片段在各自系统上的字形边界尺寸一致。两行字形框的顶部间距在 Windows 为 24 物理像素，在 Linux 为 19 物理像素。项目正文的整段像素偏移不超过 1 物理像素。辅助窗同文案在 Windows 低 2 物理像素，在 Linux 低 1 物理像素。

| 系统和状态 | 共用采样框 `workspace` / `Second line` | 两端字形边界尺寸 | Alula 相对偏移 `(x,y)` |
| --- | --- | ---: | ---: |
| Windows 项目 | `[588,114,689,139]` / `[520,139,648,160]` | 85×17 / 104×13 | `(−1,0)` |
| Windows 辅助窗 | `[149,113,239,138]` / `[79,138,204,161]` | 85×17 / 104×13 | `(0,+2)` |
| Linux 项目 | `[477,90,563,110]` / `[419,109,521,128]` | 75×14 / 91×11 | `(−1,−1)` |
| Linux 辅助窗 | `[126,90,210,109]` / `[64,109,171,128]` | 75×14 / 91×11 | `(0,+1)` |

## Linux 简体中文标题

在独立 Xvfb 显示上用固定源码的桌面 NLS 构建，加载微软简体中文包 `1.131.2026090407`。参考的产品提交、语言包输入和打包产物均有指纹。实际渲染器报告 `zh-cn`、`zh-Hans`、Dark Modern，侧栏标题为「资源管理器」。两张空窗原图的侧栏背景均为 `#181818`。[中文参考原图](linux/empty.zh-cn.code-oss.png) · [构建和渲染器记录](linux/empty.zh-cn.code-oss-capture.json) · [本轮 Alula 原图](linux/empty.alula.png) · [官方语言包](https://marketplace.visualstudio.com/items?itemName=MS-CEINTL.vscode-language-pack-zh-hans)

使用相同采样框 `[52,40,124,67]`，固定版字形框为 `[62,46,120,58]`，Alula 为 `[56,52,112,62]`。Alula 五字字形宽 56、高 10，参考宽 58、高 12。Alula 字形左移 6、下移 6 物理像素。此结论覆盖 Linux 空工作台这一处同文案标题。其余中文标签、Windows 中文工作台排字和物理 Linux 显示设备仍待复测。
