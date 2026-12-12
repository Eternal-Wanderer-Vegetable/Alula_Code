# parity-thm-07 文件图标主题选择器（#249）

## 固定参考与实现

固定 Code-OSS 版本为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。选择器通过 `workbench.action.selectIconTheme` 打开，初始定位当前主题。已安装项依次为 None、Minimal (Visual Studio Code)、Seti (Visual Studio Code) 和 VS Code Modern Icons，默认 Seti。上下键以 200 ms 防抖预览，取消恢复已保存主题，确认通过原有设置写入路径更新 `workbench.iconTheme`。[固定版命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/themes/browser/themes.contribution.ts) · [固定版设置写入](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/themes/common/themeConfiguration.ts)

主窗的 Explorer、编辑器标签、Open Editors 与 Quick Open 使用同一个图标主题和完整文件路径。工作区有对应设置时写入该层，其余情况沿用当前用户档案的设置路径。None 写作 JSON `null`。用户层选择默认 Seti 时清除本项覆盖。未知 ID 回退到随附 Seti。None 保留资源行原有图标槽位及可点击区域。辅助编辑器窗通过启动载荷和已有带版本号的属主消息读取图标主题。缺少载荷字段时沿用旧版 Seti 默认值。

## 对照与复验

| 行为 | 固定参考与本地验证 |
| --- | --- |
| 默认与名称 | 固定版实际选择器列出上述四项，首次打开时活动项为 Seti。 |
| 预览 Minimal 与取消 | `Readme.MD` 的 Seti 字形换成 `document-dark.svg`。设置字节保持，Esc 恢复先前图标及编辑器焦点。 |
| 确认 Minimal 与回读 | 设置写入 `"vs-minimal"`，重新打开工作台时显示 Minimal 并将其设为活动项。 |
| 预览、取消与保存 None | 预览清空图标且保持设置文件，Esc 恢复 Minimal，确认写入 `null`。工作台重新打开后保持无图标，选择器定位 None。 |
| 现有资源表面 | 固定版四处资源标签的实际 CSS 读取均随选择更新，依次为 Seti `U+E04D`、`document-dark.svg` 和无图标。Windows 集成测试核对同一绝对路径和相同切换顺序，文件内容保持原样。 |
| 无效 ID | Windows 集成测试确认回退 Seti，确认活动的 Seti 后清除用户层无效 ID。 |

Windows Release 多引擎夹具在四个真实辅窗中取得五帧。每次回收窗体后先等文件回到主窗，再把同一个文档移到新辅窗。第二个辅窗保持打开时，主窗用选择器确认 None，同一辅窗清空图标。之后重开辅窗与重新启动进程各一次，均从设置和启动载荷读到 None。两次进程正常结束，文件内容保持原样。

| 辅窗状态 | 22 × 16 图标区域内 `#c5c5c5` 像素 |
| --- | ---: |
| 首次和重开 Minimal | 各 29 |
| 同一辅窗切换 None | 0 |
| 重开辅窗与重启进程后的 None | 各 0 |

五张 717 × 513 PNG 的样本区域均为 `[6, 42.5, 22, 16]`。重新读 PNG 得到相同计数。Minimal 两帧的 SHA-256 均为 `78c49f170d19168321e2c73f71ae7fee7a49a1cbadf3371a66a4f503de1868a7`，None 三帧均为 `a0d25591d5fb07ff0309bfae041986f03ddb8f0b16c9844dc7509fe9f46e062a`。

## 复测

固定版 Windows Code-OSS 使用隔离的 `--user-data-dir` 和同一个 `Readme.MD`。打开 Explorer 的 Open Editors 视图，使用 Command Palette 中的 File Icon Theme，依次预览并取消、保存 Minimal 和 None。逐次重启进程，检查选择器活动行、`User/settings.json`，以及 Explorer、标签、Open Editors 和 Quick Open 的资源图标。

```sh
node tools/vscode-parity/generate-file-icon-themes.mjs <已构建的固定版目录> --check
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_thm_07_file_icon_picker_test.dart
flutter test -d windows --no-pub integration_test/file_icon_picker_desktop_test.dart
flutter build windows --release --no-pub --target tool/parity_thm_07_auxiliary_file_icons.dart
```

将 `ALULA_THM249_FIXTURE_DIR` 指向空目录。以 `ALULA_THM249_MODE=change` 运行测试构建的 `alula_app.exe` 并等待结束，再以 `ALULA_THM249_MODE=restart` 用同一目录启动第二次。两个进程分别输出 `accepted-change.json` 和 `accepted-restart.json`。各 `<windowId>-<theme>.json` 记录实际辅窗图标区域与颜色像素计数，对应 PNG 保存在同一目录。

## 检查记录

Windows 产品 Release 使用同一份含 32 个普通目录及一个重叠根的工作区，分别以独立档案启动。配色为 Dark+，每秒采集进程树 Private Bytes，持续 30 秒。稳态取末尾 40% 样本的中位数。

| 构建与主题 | 峰值 MiB | 稳态 MiB |
| --- | ---: | ---: |
| #248 基线 Minimal | 242.7 | 220.1 |
| #249 Minimal | 241.0 | 221.0 |
| #249 None | 237.2 | 224.8 |

每种状态只采一次，读数包含运行间波动。[历史 W2 空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 峰值 204.7 MiB、稳态 189.9 MiB，采样场景为空窗。

隔离工作区的完整候选补丁通过 bash init.sh，Flutter 412 个测试文件共 2900 项通过、8 项跳过。Rust 测试、Clippy、核心动态库构建、cargo fmt --check 和 harness 100/100 均通过。GitNexus 将工作台、Quick Input 和辅助窗口的共享路径标记为 CRITICAL。Dart 未解析的引用以源码和桌面回归复核。首轮分片遇到两项 Windows 临时目录清理占用，降低并发完整重跑该分片后通过。
