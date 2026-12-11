# CFG-07 窗口标题模板与 Profile（#260）

## 固定参考

在 Code OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 执行编译的 `labels.template`，并以 Win32、Linux 和 Darwin 桌面条件执行同一提交的默认模板、默认分隔符和标题包装逻辑。每种平台复测空窗、单文件、命名档案的脏文件、连续条件分隔符、显式空分隔符、字面量、空白和未闭合变量，共 24 个结果。Windows 和 Linux 按条件显示应用名和文本脏标记。macOS 使用长破折号，默认显示文档、工作区与档案，空窗回退到应用名。macOS 的显式 `${dirty}` 仍可独立使用。[标题与平台默认值](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/titlebar/windowTitle.ts) · [条件分隔符](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/base/common/labels.ts#L347) · [变量定义](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/workbench.contribution.ts#L877)

## 实际用例

`parity-cfg-07-window-title-templates` 使用空窗、无工作区文件与双根工作区，核对文本脏状态及保存后的标题。通过设置外部写入检查语言 ID、相对与绝对文件路径、活动目录、工作区文件路径、根别名、工作树根、分支、Git 文件状态和焦点。默认档案为空时，相邻分隔符合并。当前窗口改用命名档案时通过已有切换命令写入关联，测试以同一会话日志重挂工作台。删除标题与分隔符设置恢复带命名档案的默认标题。外部更新档案名称时刷新标题。

Windows 桌面用例同时读取工作台控件及 `window_manager.getTitle()`，后者调用系统的 `GetWindowText`。本地窗口的 `${remoteName}` 留空。Linux 与 macOS 的默认值通过固定参考及平台参数单测复验。

## 复测

- `bash scripts/build_core.sh`，然后在 `app/` 运行 `flutter test test/workbench_window_title_test.dart test/title_bar_test.dart test/parity_cfg_07_window_title_templates_test.dart`。
- 在 Windows 上从 `app/` 运行 `flutter test integration_test/window_title_templates_desktop_test.dart -d windows`。
- `bash init.sh`、`cargo fmt --check`、`flutter analyze`、`node scripts/validate_harness.mjs`。

隔离候选通过 bash init.sh，Flutter 422 个测试文件共 2920 项通过、9 项跳过。Rust Workspace、Clippy、核心库构建、cargo fmt --check、Flutter analyze 和 harness 100/100 均通过。32 项定向用例及 Windows 桌面集成通过。测试门禁分别运行此前偶发失败的字体别名与搜索上限测试，其余文件分批执行。

GitNexus 预编辑将复用的语言查询评为 CRITICAL（107 个受影响符号与 11 条流程）。既有方法的未解析调用点以源码核对，预提交运行全量图谱变更分析。
