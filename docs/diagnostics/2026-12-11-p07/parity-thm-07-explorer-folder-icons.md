# parity-thm-07 Explorer 目录与根目录图标（#248）

## 固定参考与产品路径

固定版 Code-OSS 提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 分别生成普通目录和工作区根的选择器。普通目录可按名称及直接父目录限定，根目录有自己的名称规则与展开态规则。根目录省略通用图标设置时在同一外观下采用普通目录图标。展开和浅色或高对比选择器各有具体度，缺失定义让位给仍可匹配的有效定义。Seti 的随附文件图标主题没有目录定义。[固定版目录选择器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/themes/browser/fileIconThemeData.ts)

Explorer 以各行实际资源路径、根目录标记和该行展开状态查找图标。图标槽与展开箭头分开，目录图标使用 16×16 的固定槽。矢量遮罩沿用行文字颜色，普通图像用资源本色，目录主题省略定义时图标槽留空。交互沿用同一行的鼠标、焦点和键盘分派。

## 固定版对拍与 Windows 原生复测

用固定版加载器和实际资源类名生成 192 项 CSS 对照。Seti、Minimal、Modern Icons 的 144 项覆盖四种外观、普通和根目录及折叠和展开。另用 48 项受控规则覆盖特别名称、父目录限定、展开优先、外观覆盖、缺失定义及根目录默认回退。[固定参考夹具](../../../app/test/fixtures/folder_icon_themes.json)

Windows Debug runner 在同一个多根工作区把 `outer/Shared` 既放在 `outer` 树内，又作为一个工作区根。分别在同一目录的根行和嵌套行检查四种状态。

| Minimal Dark+ 状态 | 工作区根行 | 普通目录行 |
| --- | --- | --- |
| 折叠 | `root-folder-dark.svg` | `folder-dark.svg` |
| 展开 | `root-folder-open-dark.svg` | `folder-open-dark.svg` |

切换到 Seti 后，两个 16×16 目录槽均为空，根行和嵌套行的标签起点各自保持，嵌套多一层 14 px。两行的箭头跟随各自状态。验证选中、树焦点、左右方向键折叠与展开，根行与嵌套行的展开状态独立。原生 2 项通过，定向 7 项包含文件图标、文件嵌套和树键位回归。Dart 静态检查与普通 Windows Release 构建通过。GitNexus 对共享图标入口标记 CRITICAL，未解析的 Explorer 行调用经源码和原生复现核查。隔离工作区的完整候选补丁通过 bash init.sh，Flutter 411 个测试文件共 2898 项通过、8 项跳过。Rust 测试、Clippy、核心动态库构建、cargo fmt --check 和 harness 100/100 均通过。

## 复测

```sh
node tools/vscode-parity/generate-file-icon-themes.mjs <已构建的固定版目录> --check
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_thm_07_explorer_folder_icons_test.dart
flutter test --no-pub -d windows integration_test/explorer_folder_icons_desktop_test.dart --dart-define=FOLDER_ICON_THEME_FIXTURE=<夹具绝对路径>
```

## 进程树内存

Windows Release 在相同的重叠根工作区独立启动，每次自动打开同一个 `overlap.code-workspace`。父根有 32 个普通目录及一个重叠根目录。使用 Dark+，对进程树 Private Bytes 每秒采样 30 秒，稳态取最后 40% 的中位数。

| 构建与图标主题 | 峰值 MiB | 稳态 MiB |
| --- | --- | --- |
| #247 基线 Minimal | 246.0 | 219.9 |
| #248 候选 Minimal | 244.3 | 218.6 |
| #248 候选 Seti | 238.2 | 216.6 |

各状态只采一次，差值含运行间波动。[历史 W2 空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 峰值 204.7 MiB、稳态 189.9 MiB，采样场景为空窗。
