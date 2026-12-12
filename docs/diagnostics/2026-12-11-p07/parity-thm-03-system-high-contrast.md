# parity-thm-03 系统高对比与主题恢复（#243）

## 固定参考与优先级

以固定版 Code-OSS 的主进程宿主颜色转换和 `ThemeConfiguration` 为参考。两项检测均从窗口采用的配置读取，`window.autoDetectHighContrast` 在应用层默认开启。宿主高对比生效时，优先读取匹配明暗的高对比首选键。退出高对比后，普通明暗检测开启时读取当前明暗的首选键，关闭时恢复手动 `workbench.colorTheme`。选择器处在高对比模式时优先展示高对比组，确认写入该模式的首选主题。[固定版宿主颜色解释](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/theme/electron-main/themeMainServiceImpl.ts) · [主题配置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/themes/common/themeConfiguration.ts) · [主题选择器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/themes/browser/themes.contribution.ts)

固定参考脚本实际运行构建产物中的宿主解释与主题配置，遍历 3 个桌面、4 种开关组合、5 次状态；Flutter 测试对相同序列核对实际工作台颜色。Linux 的固定版宿主把高对比视为深色。这也影响关闭高对比检测、仅开启普通明暗跟随的组合：进入高对比时使用普通深色首选项。

## 平台信号与实测

| 平台 | 采用的系统来源与适用性 | 本次证据 |
| --- | --- | --- |
| Windows | Flutter Windows 通过 `SPI_GETHIGHCONTRAST` 获取高对比状态，窗口主题变更后更新无障碍标记，亮度取高对比的窗口背景亮度。[Windows 标记](https://github.com/flutter/flutter/blob/737ba8f885dc774b53b442759999a312c9461e4e/engine/src/flutter/shell/platform/windows/flutter_windows_engine.cc) · [窗口事件](https://github.com/flutter/flutter/blob/737ba8f885dc774b53b442759999a312c9461e4e/engine/src/flutter/shell/platform/windows/flutter_window.cc) · [亮度](https://github.com/flutter/flutter/blob/737ba8f885dc774b53b442759999a312c9461e4e/engine/src/flutter/shell/platform/windows/settings_plugin.cc) | 本机 Windows x64 runner 使用可控 Flutter 派发信号验证工作台，系统高对比开关保留在来源对照范围。 |
| macOS | 主窗口监听 `NSWorkspace.accessibilityDisplayOptionsDidChangeNotification`，读取“增强对比度”和“反转颜色”，明暗继续来自 Flutter 的 macOS 亮度。取消订阅或关闭原生窗口时释放 AppKit 观察者。[Apple 对比度](https://developer.apple.com/documentation/appkit/nsworkspace/accessibilitydisplayshouldincreasecontrast) · [通知](https://developer.apple.com/documentation/appkit/nsworkspace/accessibilitydisplayoptionsdidchangenotification) | AppKit 接入与模拟的 macOS Flutter 派发覆盖。 |
| Linux | Flutter Linux 通过 XDG Settings portal 的 `org.gnome.desktop.a11y.interface/high-contrast` 读取高对比并更新无障碍标记。GNOME 回退实现报告普通对比。[portal](https://github.com/flutter/flutter/blob/737ba8f885dc774b53b442759999a312c9461e4e/engine/src/flutter/shell/platform/linux/fl_settings_portal.cc) · [回退](https://github.com/flutter/flutter/blob/737ba8f885dc774b53b442759999a312c9461e4e/engine/src/flutter/shell/platform/linux/fl_gnome_settings.cc) · [标记](https://github.com/flutter/flutter/blob/737ba8f885dc774b53b442759999a312c9461e4e/engine/src/flutter/shell/platform/linux/fl_settings_handler.cc) | 固定 SDK 源码与 Flutter Linux 派发夹具。 |

Windows 编辑器从 Dark 2026 进入 Default High Contrast 并退出后恢复原主题。实际正文由 `#bbbebf` 变为 `#ffffff` 再恢复，文本与原焦点节点保持。高对比时打开 Quick Input，实际活动行边框为 `#f38518`，Esc 回到原编辑焦点。四种开关组合中配置文件字节保持一致。固定版颜色生成器同时核对了随附 19 项主题及色值。

## 复测

```sh
node tools/vscode-parity/parity-thm-03-high-contrast-theme.mjs <已构建的固定版目录>
node tools/vscode-parity/generate-color-themes.mjs <已构建的固定版目录> --check
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_thm_03_high_contrast_theme_test.dart test/parity_thm_03_system_color_theme_test.dart test/parity_thm_01_editor_colors_test.dart
flutter test --no-pub integration_test/high_contrast_theme_desktop_test.dart -d windows
```

在 macOS 构建 `flutter build macos --release --no-pub` 后，可使用“辅助功能 → 显示”中的对比度和反转设置核对 AppKit 通道。定向测试共 9 项通过，Windows 原生 runner 运行两项可控输入验证通过，Dart 静态检查通过。隔离工作区的完整候选补丁通过 bash init.sh，Flutter 406 个测试文件共 2886 项通过、8 项跳过。Rust 测试、Clippy、核心动态库构建、cargo fmt --check 和 harness 100/100 均通过。GitNexus 将窗口初始化、清理和主题路由标记为 CRITICAL。图谱全文搜索扩展不可用，未解析的调用以 Dart 和 AppKit 源码以及桌面回归复核。
