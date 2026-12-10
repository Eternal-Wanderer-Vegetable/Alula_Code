# parity-thm-07 随附文件图标与文件关联（#247）

## 固定参考与产品路径

固定 Code-OSS 提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的扩展清单有三个文件图标主题。生成器检查 Seti 的关联与字形定义和固定版相同，桌面继续用已有的等价 TTF。随附 Minimal 和 Modern Icons 的 JSONC/JSON 及 127 张原始 SVG 按相对路径从固定提交取出，并保留 MIT 声明。Modern Icons 的图像按文字前景着色，Minimal 使用图像本身的颜色。运行时由离线包加载，主题解码缓存以三个随附 ID 为上限。SVG 渲染使用 `flutter_svg` 2.5.1。[固定版加载器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/themes/browser/fileIconThemeData.ts) · [固定版文件类名](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/common/services/getIconClasses.ts) · [SVG 渲染库](https://pub.dev/packages/flutter_svg/versions/2.5.1)

| 设置 ID | 类型 | 浅色与高对比 |
| --- | --- | --- |
| `vs-seti` | TTF 字形及主题颜色，固定版默认 | 浅色查找对应字形颜色，高对比缺项时用基础规则 |
| `vscode-modern-icons` | 单色 SVG 遮罩 | 同一图形使用当前文字颜色 |
| `vs-minimal` | SVG 文件图像 | 浅色用浅色图像，高对比用主题基础图像 |

在主工作台编辑器标签和文件搜索的现有图标入口应用窗口 `workbench.iconTheme`，热重载包含显式空值。保留 22×16 的装饰区域。文件名、父目录限定、所有后缀段和语言 ID 形成与固定版对应的匹配候选。具体度最高的可用定义获胜，同分按固定版的 CSS 定义顺序比较。缺失定义让位给下一个可用候选，没有适用定义时显示空白。目录图标及独立辅窗设置属于后续切片。

## 对拍与 Windows 取样

固定版 `FileIconThemeLoader` 生成规则，`getIconClasses` 生成资源对应的类名。三主题各用普通文件、特殊文件名、复合后缀、语言和默认项测试四种颜色外观，共 132 项。另有 24 项使用受控主题检查父目录限定、缺失定义和无可用图标。每项对照实际字形及前景，或图像资源名及遮罩模式。[对拍夹具](../../../app/test/fixtures/file_icon_themes.json)

在 Windows 原生 Debug runner 中，位于同一工作台和标签的 `Readme.MD` 依次切换图标主题及外观。通过 Flutter 渲染边界在标签 22×16 区域取像素，每色通道容差 1。

| 场景 | 对照来源 | 命中像素 |
| --- | --- | --- |
| Seti Dark+ | 字形 `U+E04D`，`#519ABA` | 3 |
| Modern Icons Dark+ | `info.svg` 以当前文字颜色 `#E6E0E9` 渲染 | 10 |
| Minimal Dark+ | `document-dark.svg`，`#C5C5C5` | 29 |
| Minimal Light+ | `document-light.svg`，`#424242` | 29 |

另验证 Minimal 高对比选择基础图像、显式空值清空图案、标签标识和区域尺寸保持。源码文件内容一致。原生 2 项、定向 8 项通过。127 张随附 SVG 均通过运行时使用的矢量解码器设置验证。Dart 静态检查、依赖锁校验和 Windows Release 构建通过。仓库 CI 使用 Flutter 3.47.8，新增依赖在锁文件中的 Flutter 下限为 3.44.0。GitNexus 预编辑时将共享图标入口标记为 CRITICAL，扫描包含 140 个代码与资产文件，未解析的流程沿工作台配置、实际标签和本地图像绘制复核。隔离工作区的完整候选补丁通过 bash init.sh，Flutter 410 个测试文件共 2896 项通过、8 项跳过。Rust 测试、Clippy、核心动态库构建、cargo fmt --check 和 harness 100/100 均通过。

Windows 托管打包初次在 Flutter SDK 安装步失败，runner 缺少 `unzip`，应用尚未进入编译。Release 工作流为缺少该命令的 Windows runner 提供系统 `tar.exe` 解压入口。本地强制进入该路径，用 Git Bash 对含空格和嵌套路径的 ZIP 验证入口及解压原字节。应用候选与全量门禁验证的补丁哈希一致。[首轮 Windows 打包日志](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/48667593320/job/149584967049)

## 复测

```sh
node tools/vscode-parity/generate-file-icon-themes.mjs <已构建的固定版目录> --check
bash scripts/build_core.sh
cd app
flutter pub get --enforce-lockfile
flutter test --no-pub test/parity_thm_07_file_icon_themes_test.dart test/editor_tab_file_icon_test.dart
flutter test --no-pub -d windows integration_test/file_icon_themes_desktop_test.dart --dart-define=FILE_ICON_THEME_FIXTURE=<夹具绝对路径>
```

## 进程树内存

同一份 `Readme.MD` 在 Windows Release 中用 Dark+ 独立启动，四个会话均从本地文件打开。每秒采样进程树 Private Bytes，共 30 秒，稳态取最后 40% 的中位数。

| 构建与图标主题 | 峰值 MiB | 稳态 MiB |
| --- | --- | --- |
| #246 基线 Seti | 235.5 | 216.9 |
| #247 候选 Seti | 233.1 | 226.6 |
| #247 候选 Modern Icons | 236.3 | 232.7 |
| #247 候选 Minimal | 234.7 | 216.8 |

每种状态只采一次，差值含运行间波动。[历史 W2 空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 峰值 204.7 MiB、稳态 189.9 MiB，采样场景为空窗。
