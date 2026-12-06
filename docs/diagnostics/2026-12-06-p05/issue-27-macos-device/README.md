# Issue #27 macOS 实机验收（Apple Silicon）

Reims-Go Intel 虚拟机的补充交互与退出观察见[虚拟机复验](../issue-27-macos-reims/README.md)。本页记录 MacBook Air M3 的实机结果。

2026-12-06 在 MacBook Air（Mac15,13、Apple M3、8 GB）上对 Alula Code 0.1.0 预览版执行窗口、辅助窗口、焦点与退出观察。设备运行 macOS 27.0（26A428，arm64），内建 2880x1864 面板以 1710x1107 逻辑点、DPR 2 显示；系统为浅色外观、`zh_CN`、系统字号 13。工具链为 Flutter 3.47.8 / Dart 3.13.7 / Xcode 27.2 / Rust 1.98.1（aarch64-apple-darwin），与 CI 固定的 Flutter 3.47.8 一致。完整设备与版本记录见 [environment.json](environment.json)。

## 取证方式

- 宿主可执行文件、FlutterMacOS.framework 与插件框架来自官方归档 `alula-code-v0.1.0-preview-macos-arm64.zip`（SHA-256 `2b1abcedc7990bba786ea75a1b3e376334e73bbe5edeb9e3482819513bdba81c`）。该标签提交 `641dddbb` 与当前 `app/`、`crates/` 源码一致（`git diff --stat 641dddbb HEAD -- app crates` 为空；本 PR 的辅助窗关闭修复和探针除外），因此宿主与插件的原生行为即预览版行为。
- 本机 Xcode 的 SwiftPM 包解析在受限执行环境中无法完成（嵌套 sandbox 拒绝 manifest 编译）。因此用 `flutter assemble` 从当前源码生成 `App.framework` 与 `flutter_assets`，注入官方宿主包后 ad-hoc 签名；Rust 核心由 `scripts/build_core.sh` 在本机构建。构建指纹与产物哈希见 [build.json](build.json)。
- 探针 [app/tool/macos_native_probe.dart](../../../../app/tool/macos_native_probe.dart) 在真实 macOS 窗口引擎中运行 `AlulaApp`，依次执行主窗移动/缩放/最小化/最大化/全屏、创建辅助窗口、移动与聚焦辅助窗口、关闭辅助窗口。每步结果写入 [window-probe.json](window-probe.json)。
- 退出观察使用 `open -n -W` 启动官方归档，并对应用进程发送 AppKit 终止请求（`NSRunningApplication.terminate`，与菜单 Quit 发出的终止请求同源），独立记录应用与 wrapper 进程状态，见 [release-quit.json](release-quit.json)。

## 结果

| 验收项 | 结果 | 证据 |
| --- | --- | --- |
| 主窗移动 | 通过：`(160,120)` | window-probe.json `window.move` |
| 主窗缩放 | 通过：`1000x700` | `window.resize` |
| 窗口控件：最小化/还原 | 通过 | `window.minimize` |
| 窗口控件：最大化/还原 | 通过 | `window.maximize` |
| 窗口控件：全屏/退出全屏 | 通过 | `window.fullscreen` |
| 辅助窗创建 | 通过：两个原生窗口（主窗 + 辅助窗） | `auxiliary.create` |
| 辅助窗移动/缩放 | 通过：`(0,417) 800x600` → `(420,300) 760x520` | `auxiliary.move` |
| 原生焦点切换 | 通过：辅助窗为 key window 时主窗失焦，主窗 `focus()` 后恢复 | `auxiliary.focus` |
| 辅助窗关闭 | 通过（修复后）：辅助窗从窗口列表移除，主窗存活 | `auxiliary.close` |
| 菜单（自绘/原生） | 未验证：需要 Accessibility 授权驱动菜单点击 | 本页“未覆盖” |
| 系统级键盘输入 | 未验证：需要 Accessibility 授权注入按键；键位逻辑由 `flutter test` 覆盖 | 本页“未覆盖” |
| 跨应用拖放 | 未验证：仓库的 macOS DnD 探针依赖 `xa11y` 授予的合成指针路由 | 本页“未覆盖” |
| 退出（菜单 Quit 路径） | 观察到缺陷/限制：终止请求后应用未退出 | release-quit.json |

## 托管与实机归档

| 项目 | 托管（GitHub Actions） | 本机实机 |
| --- | --- | --- |
| 构建/打包 | macOS arm64 与 Intel 归档从标签构建，解包启动并加载随包核心（[发布补发运行 47255040536](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/47255040536)，记录见 [发布记录](../../../releases/v0.1.0-preview.md)） | `flutter assemble` 生成 App.framework，注入官方 arm64 宿主包；Rust 核心本机构建（[build.json](build.json)） |
| 平台 | macOS 15 托管 runner（arm64 打包 / Intel 平台矩阵） | macOS 27.0 arm64，MacBook Air M3，1710x1107 点 / DPR 2（[environment.json](environment.json)） |
| 启动/退出 | Release 包启动冒烟与 native-titlebar Quit 由 AX helper 驱动 | 启动/窗口存在与 AppKit 终止观察；终止请求未退出（[release-quit.json](release-quit.json)） |
| 辅助窗与窗口控件 | 托管不覆盖真实窗口操作 | 主窗移动/缩放/最小化/最大化/全屏，辅助窗创建/移动/焦点/关闭（[window-probe.json](window-probe.json)） |
| 拖放/菜单/系统键盘 | hosted pointer route 不可用时明确 skip | 无 Accessibility 授权，未验证 |

托管结果保留原归属，不提升为设备验收；本页只登记在真实设备、当前提交基线和上述会话状态下实际观察到的结果。

## 发现与修复：辅助窗关闭会退出整个应用

修复前的实机探针在 `auxiliary.move` 之后请求关闭辅助窗口，整个应用以 0 退出且没有写下 `result.json`；[aux-close-before.json](aux-close-before.json) 保留了该前缀运行。根因是 `window_manager` 的 macOS `destroy()` 实现直接调用 `NSApp.terminate(nil)`：辅助窗关闭路径 `_closeNativeWindow` 在 macOS 分支调用它，于是关闭任意辅助窗都会退出应用。

修复（[auxiliary_window.dart](../../../../app/lib/workbench/auxiliary_window.dart)）：

- macOS 分支改为 `windowManager.close()`，只关闭辅助窗自己的 `NSWindow`；Windows 继续使用原来的 `close()`，Linux 继续使用 `destroy()`。
- 新增 `_closingNativeWindow` 守卫：`windowManager.close()` 会同步再发一次 close 事件，守卫避免重复走文档移交/销毁流程。

修复后同一探针全部步骤通过，应用在辅助窗关闭后继续运行并正常写出结果。

## 退出观察

两个模式均在窗口出现后请求终止应用：

- 自绘标题栏：终止请求后 15 秒观察窗内应用仍存活、窗口仍在屏，`open -W` wrapper 也保持存活；强制 `SIGTERM` 后 wrapper 以 0 退出。
- 原生标题栏（`--native-titlebar`）：同样未退出，wrapper 保持存活，强制终止后 wrapper 退出 0。

wrapper 的 0 退出码只能说明 wrapper 回收了子进程，不能作为应用正常退出的证据；应用存活始终判失败。这与 Issue 记录的历史 macOS Quit 限制一致：菜单 Quit 的原生 AX 路径仍需要在具备 Accessibility 授权的机器上验证。本次没有延长超时、没有放宽判定，也没有修改退出行为。

## 未覆盖与下一步

- 菜单：自绘菜单栏需要真实指针点击；macOS 原生 `NSMenu` 只能通过 Accessibility 读取/触发。本机 `AXIsProcessTrusted()` 为 false，且无法在无人值守环境授予。
- 键鼠与拖放：仓库的 macOS 原生 DnD 探针使用 `CGEventPostToPid` + `xa11y/setup-a11y`。本机没有 Accessibility 授权，也没有 Screen Recording 授权（`CGPreflightScreenCaptureAccess()` 为 false），因此无法做系统级输入与像素对照。
- 复验建议：在同一设备为测试 helper 授予 Accessibility（以及截图所需的 Screen Recording）后，重新运行 macOS hosted 流程中的 native DnD 与 native Quit 步骤，并按托管/实机分别归档。
- 会话状态：本记录在解锁的活动桌面会话执行。之后桌面会话锁定，重复运行探针时 `activated=false`、全屏与焦点步骤无法成立；这是桌面会话限制，不作为产品回归，重新解锁后可复跑。
- 分支最终 rebase 到上游 `main` `9c827d30`；辅助窗关闭逻辑在合并后未改动，辅助窗专项 17/17 通过。锁定会话下无法重跑窗口探针，实机记录保留在 `08fe752f` 基线。

## 影响面（GitNexus 不可用）

本机没有本地索引，`npx gitnexus@latest analyze` 因 `@ladybugdb/core` 原生绑定安装失败而无法建立索引。改动面改用源码核对：`_closeNativeWindow` 与 `onWindowClose` 是 `_AuxiliaryEditorAppState` 的私有方法，调用点只有本文件的文档移交/关闭按钮/拖回标签与主窗回收路径；`mem-probe` 改动仅给 Linux `/proc` 测试加平台门。`flutter analyze` 0 issues，依赖该关闭路径的辅助窗用例在首次全量运行中通过。

## 门禁

- `cargo fmt --check`：通过。
- `cargo test --workspace`：通过（macOS 上 mem-probe 的 /proc 快照断言按平台跳过；见 `tools/mem-probe`）。
- `cargo clippy --workspace --all-targets -- -D warnings`：通过。
- `bash scripts/build_core.sh`：通过（aarch64-apple-darwin）。
- `flutter analyze`：0 issues。
- `flutter test`：首次全量运行 2,272 通过、3 跳过、4 失败；4 个失败全部由测试进程的 `TMPDIR` 位于仓库内导致（`git_integration_test` 把仓库内临时目录判成 git 仓库，另 3 个用例因此留下 git 子进程定时器）。用系统临时目录重跑这 4 个文件 48/48 通过；干净 `TMPDIR` 的全量复跑结果见 PR CI。
- 首次在 macOS 实机运行 `cargo test --workspace` 暴露 `mem-probe` 的 Linux `/proc` 断言在 macOS 上必然失败；本 PR 为 3 个快照测试与 `/proc` 集成测试加上平台门，保持 Linux/Windows 覆盖不变。

## 复现

```bash
# 1. 构建 Rust 核心（aarch64）
bash scripts/build_core.sh

# 2. 用当前源码生成探针 App.framework
cd app
flutter assemble --output=/tmp/alula-probe/ \
  -dTargetPlatform=darwin -dBuildMode=release \
  -dTargetFile=tool/macos_native_probe.dart \
  -dConfiguration=Release -dSrcRoot="$PWD" -dAction=build \
  -dSdkRoot="$(xcrun --sdk macosx --show-sdk-path)" -dArchs=arm64 \
  release_macos_bundle_flutter_assets
cd ..

# 3. 注入官方 arm64 预览包并签名
ditto -x -k alula-code-v0.1.0-preview-macos-arm64.zip /tmp/alula-host
rm -rf /tmp/alula-host/alula_app.app/Contents/Frameworks/App.framework
ditto /tmp/alula-probe/App.framework \
  /tmp/alula-host/alula_app.app/Contents/Frameworks/App.framework
install -m 755 app/native/libalula_core.dylib \
  /tmp/alula-host/alula_app.app/Contents/MacOS/libalula_core.dylib
codesign --force --deep --sign - /tmp/alula-host/alula_app.app

# 4. 运行窗口探针
ALULA_MACOS_PROBE_DIR=/tmp/alula-probe-evidence \
  /tmp/alula-host/alula_app.app/Contents/MacOS/alula_app

# 5. 退出观察（helper 也可由 tools/vscode-parity/macos-device-probe.swift 编译）
swiftc -O -framework AppKit -framework CoreGraphics \
  tools/vscode-parity/macos-device-probe.swift -o /tmp/alula-macos-device-probe
open -n -W -a /tmp/alula-host/alula_app.app &
app_pid=$(pgrep -n -f alula_host/alula_app.app/Contents/MacOS/alula_app)
/tmp/alula-macos-device-probe --quit "$app_pid" 15
```
