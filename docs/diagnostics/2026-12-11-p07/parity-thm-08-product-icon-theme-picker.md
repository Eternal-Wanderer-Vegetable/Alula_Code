# parity-thm-08 产品图标主题选择器（#251）

## 固定参考与产品入口

参考 Code OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。命令 `workbench.action.selectProductIconTheme` 在首选项中打开已安装的产品图标主题。固定版发布打包排除 `vscode-colorize-tests`。在 Windows 参考构建使用同一排除项、独立档案和空扩展目录后，实际随附选择只有 Default。[固定版命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/themes/browser/themes.contribution.ts) · [发布扩展清单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/build/lib/extensions.ts)

本地夹具在已安装包 `alula-parity.product-icons-test` 中声明 `productIconThemes`。`Alula Test Product Icons` 使用同一份 Codicon 字体，只将 `explorer-view-icon` 改为 `U+EA87`。在固定参考中通过档案的安装登记加载该贡献。Alula 通过已有本地扩展目录和档案启用列表读取相同类型的声明。选择器预览 200 ms 后生效，取消恢复配置值，确认沿现有 JSONC 写入链保存 `workbench.productIconTheme`。

## 图标解析与回退

覆盖项优先使用自身定义，缺失或无效后按 #250 注册表沿别名查找可用覆盖，最后使用 Codicons 的默认字形。未指定 `fontId` 时使用声明中的第一个字体 ID。字体资源按 `src` 顺序读取，失败的来源交给下一来源。原生加载器使用带 Unicode cmap format 4 或 12 的 TrueType/OpenType 字体。缺失的字形、损坏的字体包装和原生加载器无法读取的封装会逐项回退。未知主题 ID 显示 Default 并保留原设置。[固定版产品图标解析](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/themes/browser/productIconThemeData.ts)

Flutter 引擎保留已注册的运行时字体。应用重用同一路径、修改时间和大小的字体，注册量上限为每引擎 64 个字体及 32 MiB 源字体数据，单文件上限为 4 MiB。失效字体与超限的新字体走相同的默认回退。字形表按已注册的产品图标构建。

## 桌面证据

| 状态 | 固定版 Explorer | 固定版 Search |
| --- | --- | --- |
| 清洁档案 | `U+EAF0` Codicon | `U+EC70` Codicon |
| 预览本地夹具 | `U+EA87` 夹具字体 | `U+EC70` Codicon |
| Esc 恢复 | `U+EAF0` Codicon | `U+EC70` Codicon |
| 确认及重启 | `U+EA87` 夹具字体，选择器定位夹具 | `U+EC70` Codicon |

固定版预览和取消期间，设置文件的字节保持原样。确认写入 `"alula-test-product-icons"`，重启后从同一档案恢复。Alula Windows desktop runner 第一个进程通过两项测试，覆盖图标别名、缺失字形、无效字体、选择器和未知主题。选中夹具前后，Explorer 图标区域像素发生变化，Search 区域逐字节一致，两者保留原有图标槽位。第二个进程使用同一档案，启动后直接回读已保存主题并通过一项测试。

## 复测

```sh
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_thm_08_product_icon_theme_picker_test.dart
flutter test -d windows --no-pub integration_test/product_icon_theme_picker_desktop_test.dart --dart-define=PRODUCT_ICON_THEME_PROFILE=<空的可写档案目录>
flutter test -d windows --no-pub integration_test/product_icon_theme_picker_desktop_test.dart --dart-define=PRODUCT_ICON_THEME_PROFILE=<同一档案目录> --dart-define=PRODUCT_ICON_THEME_PHASE=restart
flutter build windows --release --no-pub
```

## 检查记录

Windows 产品 Release 使用含 32 个普通目录及一个重叠根的同一工作区，分别以独立档案启动。配色为 Dark+，文件图标为 Minimal。定制测量的档案包含已启用的本地夹具及保存的产品图标主题 ID。每秒采集进程树 Private Bytes，持续 30 秒，稳态取末尾 40% 的中位数。

| 构建与产品图标主题 | 峰值 MiB | 稳态 MiB |
| --- | ---: | ---: |
| #250 基线 Default | 239.4 | 230.5 |
| #251 候选 Default | 236.6 | 229.8 |
| #251 候选本地夹具 | 249.8 | 227.5 |

每个状态只采一次，读数包含运行间波动。[历史 W2 空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 峰值 204.7 MiB、稳态 189.9 MiB，采样场景为空窗。

隔离工作区的完整候选补丁通过 bash init.sh，Flutter 414 个测试文件共 2904 项通过、9 项跳过。Rust 测试、Clippy、核心动态库构建、cargo fmt --check 和 harness 100/100 均通过。GitNexus 将共享图标解析和设置写入路径标记为 CRITICAL。Dart 未解析的调用点以源码和相关回归复核。
