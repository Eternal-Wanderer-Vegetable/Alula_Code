# parity-cfg-08 组合输入与快捷键分发（Issue #201）

## 固定参考与状态

固定版为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。键盘事件会将 IME 组合中的候选导航、确认和取消映射为 `KEY_IN_COMPOSITION`。键位服务对这些事件跳过预分发和实际执行，平台文本输入继续处理。 [事件规范与归一化](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/base/browser/keyboardEvent.ts) · [固定版分发](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/keybinding/common/abstractKeybindingService.ts)

Alula 以当前焦点的有效 composing 区间、Process 键和平台 AltGr 事件识别文本输入。编辑器、辅助窗、搜索查询和 Quick Input 的事件处理保留平台输入，并取消待续的快捷键序列。Windows 的右 Alt 配合系统生成的左 Ctrl 和可打印字符只走文本输入，独立的左 Ctrl+左 Alt 组合仍能执行命令。系统键位和文件格式保持兼容。

## 原生 Windows 对照

Windows 11 上使用三套实际输入配置、独立工作台用户目录及临时文件。切换前确认窗口归属，切换后核对线程 HKL，聚焦编辑内容，并通过原始扫描码发送一次键按下及抬起。初次复测使用外层窗口焦点时，部分键消息到达 `FLUTTER_RUNNER_WIN32_WINDOW`。重跑前确认 `FLUTTERVIEW` 持有键盘焦点。原生跟踪确认收到 `WM_CHAR @`、死键消息及 `WM_CHAR é`，拼音则经 `WM_IME_COMPOSITION` 提交 U+4F60。恢复常规 Release 构建后，Alula 再次通过表中的四项原生检查。

| 布局与操作 | Alula 保存文本 | 固定版保存文本 | 绑定命令效果 |
|---|---|---|---|
| 德语 `0407`，右 Alt+Q | `@` | `@` | 面板保持关闭 |
| 美式国际 `00020409`，引号死键后 E | `é` | `é` | 三个区域状态均无变化 |
| 微软拼音 `0804`，N、I、Space | 你 | 你 | 次侧栏保持关闭 |
| 退出组合后左 Ctrl+左 Alt+F6 | 无新增文本 | 无新增文本 | 两端侧栏均切换一次 |

临时增加德语键盘和美式国际键盘后，已核对恢复原语言列表、输入法条目、拼写和手写配置。Linux 和 macOS 的原生输入法、实体键盘及系统 Meta 路由留待有相应环境时复验。Widget 回归覆盖正文、搜索和快速选择器的文本输入与命令计数，其中 Cmd/Meta 为合成事件。

## 复测

1. 从仓库根构建 Rust 核心，再运行 `flutter build windows --release`。使用独立用户配置启动 Alula 和固定版 Code-OSS，在各自窗口打开仅含 `anchor` 的 UTF-8 临时文本。
2. 分别在键位文件中配置 `ctrl+alt+q` → `workbench.action.togglePanel`、`space` → `workbench.action.toggleAuxiliaryBar`、`ctrl+alt+f6` → `workbench.action.toggleSidebarVisibility`。每次切换布局后聚焦正文并选择全部文本，按上表键序列。通过保存文件和面板状态核对结果。
3. 在 `app/` 运行 `flutter test test/parity_cfg_08_composition_shortcuts_test.dart test/parity_cfg_08_keyboard_layout_test.dart test/keybindings_test.dart`。测试通过模拟 Windows 的 AltGr 键状态和平台编辑值，观察组合态的快捷键执行次数及 UTF-16 文本，然后核对正常 Ctrl+Alt 和 Meta 键位。搜索框仅在组合结束后提交一次，快速选择器保留组合期间的输入。

Windows 完整 `bash init.sh` 复跑通过，Flutter 2,662 项通过、8 项跳过。首次全量的 FS-04 跨根复制遇到临时文件读取占用（Windows errno 32），在独立临时目录中运行同一门禁后通过。Rust 格式、Flutter 分析与 harness 100/100 通过。GitNexus 全范围变更扫描识别 10 文件、26 符号。编辑器焦点和组合键入口的编辑前影响等级为 CRITICAL，依据源码调用和工作台回归核对。
