# parity-lng-04-detectui · 语言检测命令与状态栏反馈

关联 [#393](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/393)、P08 / feat-030、LNG-04。固定 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。

| 固定版贡献 | Alula 入口与 Windows x64 实测 |
|---|---|
| `editor.detectLanguage`、编辑器焦点上下文、三平台 Shift+Alt+D | 命令面板和固定版派发投影已接入。用剪贴板粘贴不同语言，按键重新读取当前版本。扩展名和明确资源关联优先。无识别结果时出现警告，正文、文档版本和 dirty 状态保持。 |
| 状态栏 `status.languageDetectionStatus`，未命名文档延迟 1 秒，有内容语言差异时提供接受动作 | 提示紧邻语言模式，提示文本带当前快捷键，状态栏方向键可以到达并用 Enter 接受。匹配当前语言或 JSONC → JSON 时隐藏。可以保留提示并继续编辑，选择语言始终显式，旧结果随版本、编辑器或手动模式切换失效。 |
| 语言选择菜单的 `Auto Detect` 与 `workbench.editor.languageDetection` | 有内容才显示自动识别。先检查路径和首行，未命中时调用本地模型。两根同名文件分别配置纯文本自动检测，自动应用只在启用的资源触发。显式命令按用户操作重检。 |
| `workbench.editor.languageDetectionHints` 和历史偏好开关 | 关闭自动应用与未命名提示后，后台资源读取计数为零。仅关闭自动应用时，仍可按提示设置接受候选。固定版的历史优先、经典优先和失败回退顺序均在原 worker 上验证。固定依赖锁未提供可选 regexp 模型，本地仍使用同一离线 neural 结果。 |

[命令与提示贡献](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/languageDetection/browser/languageDetection.contribution.ts) · [语言模式选择](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/editor/editorStatus.ts) · [模型选择顺序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/languageDetection/browser/languageDetectionWebWorker.ts)

## 复测

```sh
node tools/vscode-parity/parity-lng-04-detectui.mjs <built-fixed-checkout>
node tools/vscode-parity/parity-lng-04-detect.mjs <built-fixed-checkout> --check
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_lng_04_detectui_test.dart test/parity_lng_04_detect_test.dart \
  test/parity_lng_03_lang_test.dart test/status_bar_focus_test.dart
```

[工作台夹具](../../../app/test/parity_lng_04_detectui_test.dart)输入含重复 Python 脚本、Rust、右根显式 Markdown 关联和缺权重资源。上游复测检查 3 个键位清单，并用可控的 neural 与 regexp 返回值执行固定 worker 的 5 条分派路径。真实模型分数和拒绝在 [#392 夹具](../../../tools/vscode-parity/fixtures/lng-04/detection.json)复测。

## N.2 回填

- 第 1–3 条。Windows x64 的 Flutter 工作台和真实 Rust 核心完成 14 项定向测试。覆盖忽略、键盘接受、Shift+Alt+D、手动回改、真实粘贴命令、菜单错误、焦点回到编辑器、两根配置及明确关联。剪贴板通过 Flutter 测试通道。Linux/macOS 实机按键及系统剪贴板、上游商业包 regexp 模型与 Notebook 提示待验证。
- 第 4 条。复用 ABI 69、当前文档和版本校验。编辑、语法刷新及检测调度的入口是此次关键风险。完整门禁和精确提交的 CI 见 PR。
- 第 5–7 条。每窗口最多一个推断，关闭或换文档清除失效请求与提示引用。两项关闭时工作台测试观测到零权重读取。沿用 [#392 的 Windows 原生调用采样](parity-lng-04-detect.md)记录同一模型的 10,000 UTF-16 上限、耗时和进程树 Private Bytes。状态栏端的整机交互内存轨迹待补。
- 第 8 条。里程碑、矩阵、功能清单、进度和交接已回填。
