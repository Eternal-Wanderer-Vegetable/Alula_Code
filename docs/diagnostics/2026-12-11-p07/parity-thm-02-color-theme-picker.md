# parity-thm-02 颜色主题选择器（#241）

## 固定参考

在手动颜色模式下，Code-OSS 按浅色、深色、高对比度排列已安装主题，固定的 Light 2026 和 Dark 2026 位于各组首位。选择器打开时定位当前项，活动项经过 200 ms 防抖后预览。应用复用了已随附的 19 项主题、Quick Input 分隔行与活动项、编辑器焦点恢复及主辅窗已有配色通道。[固定版选择器、分组与菜单](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/themes/browser/themes.contribution.ts)

使用固定版构建产物中的 `ThemeConfiguration.writeConfiguration` 和 `WorkspaceService.deriveConfigurationTargets` 做受控调用。预览和恢复模式写入次数均为零，确认模式将更新委托给配置服务推导目标。无值返回 `USER`，已有用户值返回 `USER_LOCAL`，已有工作区覆盖返回 `WORKSPACE`，有效值相同返回空目标集。独立脚本还核对了 19 项排序和三平台随附键位投影。[颜色主题配置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/themes/common/themeConfiguration.ts) · [配置目标推导](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/configuration/browser/configurationService.ts)

## 交互和写入结果

| 场景 | 实际结果 |
| --- | --- |
| 命令面板以 `workbench.action.selectTheme` 打开 | 首个高亮选择为当前 Dark 2026。向下移动后 Abyss 随活动项预览，设置文件字节保持原样。 |
| 继续快速移动两次并按 Esc | 待执行的预览被取消，活动颜色恢复 Dark 2026。UTF-8 BOM、CRLF、注释及整个配置文件字节全部保持，文本编辑器原焦点节点重新取得焦点。 |
| 活动栏管理 → 主题 → 颜色主题 | 输入 Light 2026 并按 Enter 后，用户文件只替换主题值，文件夹设置仍缺省。用新会话路径重建窗口后读取 Light 2026。对当前项再次按 Enter 不产生写入。 |
| 命名工作区已有覆盖 | Ctrl+K Ctrl+T 打开选择器。Enter 只替换 `.code-workspace` 内已有的主题值，用户文件和子目录设置保持原字节。重新打开工作区生效 Light 2026，空窗生效用户 Dark 2026。 |
| 写入失败 | 预览 Dark 2026 后向工作区文件加入 JSONC 损坏条目，保留已有主题值。Enter 后显示一条失败提示并恢复 Light 2026，用户文件和失败前的工作区文件字节原样读回。 |
| 直接打开文件夹且已有覆盖 | 更新 `.vscode/settings.json` 中的窗口主题值，工作区清单保持原样。 |

默认入口还接入文件菜单的首选项 → 主题。Windows 和 Linux 的默认和弦为 Ctrl+K Ctrl+T，macOS 为 Cmd+K Cmd+T。直接打开文件夹时其设置属于窗口的工作区层。命名工作区上下文的文件夹层按配置架构限制窗口主题值。

## 复测

```sh
node tools/vscode-parity/parity-thm-02-color-theme-picker.mjs <已构建的固定版目录>
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_thm_02_color_theme_picker_test.dart test/activity_bar_test.dart
flutter test --no-pub integration_test/color_theme_picker_desktop_test.dart -d windows
```

Windows 定向测试 23 项通过。Windows Debug runner 的原生集成测试 3 项通过，使用实际包、编辑器、键位和设置文件，关闭挂载后以独立会话路径重新创建工作台并读回。Dart 静态检查通过。隔离工作区的完整候选补丁通过 bash init.sh，Flutter 404 个测试文件共 2878 项通过、8 项跳过。Rust 测试、Clippy、核心动态库构建、cargo fmt --check 和 harness 100/100 均通过。GitNexus 将共享 Quick Input 路径标记为 CRITICAL。图谱全文搜索扩展不可用，未解析的 Dart 路由以源码调用点及原生回归复核。
