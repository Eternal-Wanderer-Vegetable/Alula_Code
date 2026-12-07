# Issue #67 的 Hyper-V Linux 来宾复验

2026-12-07。按 #67 的约定，在本机 Hyper-V Linux 来宾中实测。来宾通过即视为通过，未在实体显示器上实测的缺口转入长期留档。Alula 应用提交为 e907c63308adf2a9dc06acef8318c4aea371dff2，含 #68 候选宿主修复。参考为固定版 Code-OSS 4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e。[Issue #67](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/67) · [#68 关闭复测](../../2026-12-06-p05/issue-68-x11/README.md)

## 环境

来宾为 Ubuntu 26.04.1 LTS，内核 7.0.0-44-generic。登录会话为 Wayland，已连接的 card1-Virtual-1 由 hyperv_drm 提供。两端都在来宾内另起的 Xvfb 中运行，使用 Openbox 3.6.1 窗口管理器、GTK 3.24.52、Mesa 26.0.8 软件渲染、96 DPI、DPR 1。等宽字体解析为 DejaVu Sans Mono，中文为 Noto Sans CJK SC。[环境记录](environment.txt)

Alula 为 Release 构建，Dart 符号另存，引擎为 Flutter 3.47.8。可执行文件 SHA-256 为 378119900a17236b399fefbab16e9d4014a21bb2878bd4ecb90de7a608d218bb。Code-OSS 的 Electron 可执行文件与 #26 固定参考一致，SHA-256 为 be79f4206514ab4bcca03fc0752c1cceb8b69c0f8ded32cfcb78953777edbf5d。

## 六态

[来宾采集脚本](capture-guest.py)复用 #26 固定脚本的显示参数、夹具、窗口尺寸和客户区截图。来宾 Xvfb 上与固定脚本的三处差异如下。

- 合成的 F6、F7 按键在两端都没有触发用户快捷键。来宾 Code-OSS 还加载了该 checkout 自带的 Windows 版 native-keymap。两端改为把同一命令绑定到 Ctrl+Alt+6 和 Ctrl+Alt+7。每次按键前激活主窗。
- 来宾上 F8 打开文件夹对话框不稳定。Alula 先在无文件夹启动时拍 `empty`，再经工作区启动入口加载夹具，对应 Code-OSS 第二次 `--reuse-window` 启动。
- Alula 辅助窗经编辑器标签菜单的「在新窗口打开」打开，与 #68 关闭复测路径相同。

| 状态 | 客户区 | Alula | Code-OSS | 变化像素占比 | 平均最大通道差 | WSL2 收尾对照占比 |
| --- | --- | --- | --- | --- | --- | --- |
| 空窗 | 1200 × 760 | [图](empty.alula.png) | [图](empty.code-oss.png) | 18.10% | 5.28 | 18.11% |
| 项目 | 1200 × 760 | [图](project.alula.png) | [图](project.code-oss.png) | 21.30% | 4.28 | 21.52% |
| 窄窗 | 680 × 600 | [图](narrow.alula.png) | [图](narrow.code-oss.png) | 28.02% | 8.02 | 28.51% |
| 主侧栏在右 | 1200 × 760 | [图](layout.alula.png) | [图](layout.code-oss.png) | 22.14% | 4.46 | 22.36% |
| 选择器 | 1200 × 760 | [图](picker.alula.png) | [图](picker.code-oss.png) | 21.43% | 4.32 | 20.85% |
| 辅助窗 | 780 × 560 | [图](auxiliary.alula.png) | [图](auxiliary.code-oss.png) | 16.02% | 3.13 | 16.10% |

差分不设容差和掩膜，任一 RGB 通道不同即计为变化。各状态来宾配对与 [#26 WSL2 收尾复拍](../../2026-12-03-p05/issue-26-visual/closeout/README.md) 的差值不超过 0.7 个百分点。来宾 Alula 与 WSL2 收尾的 Alula 截图之间，变化像素占比为 0.48%–6.15%。这些差异来自 #26 收尾后合入的工作台改动，包括资源管理器标题操作、分区行高、时间线分区和状态栏 ABI 版本，以及夹具临时路径。原始 SHA-256、未缩放差分 PNG 和跨环境对照见[对照结果](comparison.json)，由 [compare-pairs.py](compare-pairs.py) 生成。[Alula 采集记录](alula-capture.json) · [Code-OSS 采集记录](code-oss-capture.json)

## 辅助窗操作

[操作脚本](aux-ops.py)经同一标签菜单打开辅助窗，设为 780 × 560，再用 xdotool 依次按下、分 12 步移动、停留、松开，每步后从 X 服务器读回窗口几何。连续三次运行结果相同，三次结束时进程均存活。

| 操作 | 指针位移 | 读回几何 | 结论 |
| --- | --- | --- | --- |
| 初始 | — | 60, 60, 780 × 560 | 通过 |
| 标题栏空白处拖动 | +160, +110 | 207, 161，尺寸不变 | 通过 |
| 右下角缩放 | +90, +70 | 863 × 625 | 通过 |
| 右边缘缩放 | −120 | 753 × 625 | 通过 |

窗口管理器从首个移动事件的指针位置开始跟随，之后与指针 1:1 同步。故每次读回位移比指针少首步，即总位移的 1/12 取整。脚本按此计算期望值，容差 2 像素。三项读回与该期望逐像素相同。[运行 1](aux-ops-run1.json) · [运行 2](aux-ops-run2.json) · [运行 3](aux-ops-run3.json) · [拖动前](aux-initial.alula.png) · [缩放后](aux-after-resize.alula.png)

关闭、重开与文档移交由 [#68 关闭复测](../../2026-12-06-p05/issue-68-x11/README.md#hyper-v-来宾-ab-复测) 覆盖。在同一来宾和 Release 文件上，候选宿主修复多数运行通过 Alt+F4、标题栏关闭、重开绘制和未保存文本移交，无 shader 清理告警。首次关闭后的间歇性堆损坏转入长期留档。

## 结论与留档

按约定，#67 在 Hyper-V 来宾中复拍两端六态，并完成辅助窗拖动、边缘缩放、关闭、重开与文档返回，视为通过。以下事项转入[长期留档](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/173)，待完整 Alula 代码完成后再查。

- 直接连接实体显示器的 Linux 桌面，包括真实 Xorg、xfwm4 或其他合成窗口管理器，以及非 1 的 DPR。
- 来宾合成 F 键未触发两端快捷键，Code-OSS 来宾 native-keymap 为 Windows 构建。
- 首次关闭辅助窗后的间歇性堆损坏，见 #68 记录。

## 复测

在来宾内构建或复制 Release bundle 与固定 Code-OSS 运行时，然后执行以下命令。固定脚本位于 `docs/diagnostics/2026-12-03-p05/issue-26-visual/linux/capture-workbench-x11.py`。

~~~bash
here=docs/diagnostics/2026-12-07-p05/issue-67-linux-vm
pinned=docs/diagnostics/2026-12-03-p05/issue-26-visual/linux/capture-workbench-x11.py
bundle=app/build/linux/x64/release/bundle/alula_app
commit=$(git rev-parse HEAD)
reference=4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e

env -u GDK_GL python3 -B "$here/capture-guest.py" "$pinned" alula "$bundle" /tmp/alula-67/alula \
  --display-number 441 --alula-commit "$commit" --reference-commit "$reference"
python3 -B "$here/capture-guest.py" "$pinned" code-oss "$OSS/electron/electron" /tmp/alula-67/code-oss \
  --reference-root "$OSS/reference-linux" --display-number 442 \
  --alula-commit "$commit" --reference-commit "$reference"
env -u GDK_GL python3 -B "$here/aux-ops.py" "$pinned" "$bundle" /tmp/alula-67/aux-ops 432 "$commit"
~~~
