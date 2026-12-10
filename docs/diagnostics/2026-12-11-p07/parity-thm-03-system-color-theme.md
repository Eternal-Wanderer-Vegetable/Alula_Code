# parity-thm-03 系统明暗与首选主题（#242）

## 固定参考与产品路径

Code-OSS 的 `ThemeConfiguration` 根据自动检测和宿主亮度选择配置键。受控运行固定版构建产物得到四组结果。关闭检测时，系统亮和暗均读取 `workbench.colorTheme`。开启后，亮模式读取 `workbench.preferredLightColorTheme`，暗模式读取 `workbench.preferredDarkColorTheme`。独立脚本也执行了固定版切换命令，验证关闭检测时按相反类别的首选值切换，开启时发出带“打开设置”动作的信息提示。[固定版配置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/themes/common/themeConfiguration.ts) · [固定版主题命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/themes/browser/themes.contribution.ts)

Alula 按已有窗口配置层读取 `window.autoDetectColorScheme` 和首选主题。工作台使用当前窗口的 `MediaQuery.platformBrightnessOf`，系统事件复用同一配色投射及已登记辅窗的主题通知。关闭或卸载工作台会解除它对 MediaQuery 的依赖。运行中修改首选值立即影响对应系统模式。自动模式下从颜色主题选择器确认时，保存到当前模式的首选键。手动切换命令在检测开启时打开用户设置并定位 `@id:window.autoDetectColorScheme`。[Flutter 亮度事件与依赖](https://api.flutter.dev/flutter/widgets/WidgetsBinding/handlePlatformBrightnessChanged.html)

## 桌面事件来源与覆盖

| 桌面 | 本版本原生来源 | 验证方式 |
| --- | --- | --- |
| Windows | `AppsUseLightTheme` 的 DWORD 值和 `RegNotifyChangeKeyValue`。旧系统缺少该设置时，Flutter 返回浅色。[引擎源码](https://github.com/flutter/flutter/blob/737ba8f885dc774b53b442759999a312c9461e4e/engine/src/flutter/shell/platform/windows/settings_plugin.cc) | 双启动的本机 Windows x64 runner、原生注册表通知、工作台实际标题栏配色。 |
| macOS | `NSUserDefaults.AppleInterfaceStyle`，由 `AppleInterfaceThemeChangedNotification` 驱动变更。[引擎源码](https://github.com/flutter/flutter/blob/737ba8f885dc774b53b442759999a312c9461e4e/engine/src/flutter/shell/platform/darwin/macos/framework/Source/FlutterEngine.mm) | 本地 SDK 固定源码和 Flutter macOS 平台派发夹具。 |
| Linux | XDG Settings portal 的 `org.freedesktop.appearance/color-scheme` 和 `SettingChanged`，portal 不可用时退到 GNOME GTK 主题后缀，缺少暗色偏好时使用浅色。[portal](https://github.com/flutter/flutter/blob/737ba8f885dc774b53b442759999a312c9461e4e/engine/src/flutter/shell/platform/linux/fl_settings_portal.cc) · [回退入口](https://github.com/flutter/flutter/blob/737ba8f885dc774b53b442759999a312c9461e4e/engine/src/flutter/shell/platform/linux/fl_settings.cc) · [GNOME](https://github.com/flutter/flutter/blob/737ba8f885dc774b53b442759999a312c9461e4e/engine/src/flutter/shell/platform/linux/fl_gnome_settings.cc) | 本地 SDK 固定源码和 Flutter Linux 平台派发夹具。 |

Windows 夹具把测试 runner 的 HKCU 映射到专用临时注册表树，实际使用 Flutter Windows 引擎的读取和监听。第一进程以浅色启动，实际名为 Quiet Light → Abyss → Quiet Light。第二进程以深色启动，实际名为 Abyss → Quiet Light → Abyss。每步均验证平台亮度、已应用主题与标题栏颜色。两次卸载工作台后再次变更亮度，均无异常。关闭测试进程后恢复 runner 源码并删除专用树，真实系统偏好值前后相同。另行构建了普通 Windows Debug 入口。[Win32 进程内注册表重映射](https://learn.microsoft.com/en-us/windows/win32/api/winreg/nf-winreg-regoverridepredefkey)

Flutter 平台派发夹具覆盖三个桌面平台的亮暗启动、往返、热改首选值、关闭检测和卸载后发布事件。Windows 命令场景验证切换结果和设置写入、检测开启时提示和精准跳转、自动模式颜色选择器写入浅色首选键。复用的 #239 和 #241 回归随定向集共 9 项通过。Windows 原生两次测试进程各通过 1 项。Dart 静态检查通过。隔离工作区的完整候选补丁通过 bash init.sh，Flutter 405 个测试文件共 2882 项通过、8 项跳过。Rust 测试、Clippy、核心动态库构建、cargo fmt --check 和 harness 100/100 均通过。GitNexus 将共享工作台主题选择和保存路径标记为 CRITICAL。图谱全文搜索扩展不可用，未解析的 Dart 路由以源码调用点及原生回归复核。

## 复测

```sh
node tools/vscode-parity/parity-thm-03-system-color-theme.mjs <已构建的固定版目录>
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_thm_03_system_color_theme_test.dart test/parity_thm_02_color_theme_picker_test.dart test/parity_thm_01_workbench_colors_test.dart
```

在 Windows 隔离检出根目录运行以下命令，最后重新构建普通 Debug 入口。

```powershell
.\tools\vscode-parity\parity-thm-03-windows-native.ps1 -Checkout (Get-Location).Path
Set-Location app
flutter build windows --debug --no-pub
```
