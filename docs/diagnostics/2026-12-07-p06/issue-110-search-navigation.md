# Issue #110 搜索命中导航与复制

搜索结果可单击预览，Enter 打开并聚焦编辑器，F4 与 Shift+F4 依次选择下一条和上一条命中。导航沿结果树的排序取下一条，按需展开目标的父项并滚动到目标。引用速览继续优先使用自己的 F4 键位。右键「在侧边打开」、修饰键加单击和 Ctrl/Cmd+Enter 复用已有侧开与共享文档逻辑。

右键菜单提供复制路径和复制匹配。路径按当前平台格式输出。复制匹配包含起始行和 UTF-16 列、后续行号及预览文本。固定版的 CRLF 预览在最后一行末尾会保留一个回车，夹具比较 LF 规范化后的剪贴板内容。

回跳沿用已配置的文件解码和 Rust 文档。工作台比较命中预览与当前文档，核对通过后应用半开 UTF-16 选区。文件消失、行越界或预览文本已变时，面板显示明确状态。新查询和并发的更新导航通过代次保护，避免旧导航写入选区。

## 复测

```powershell
node tools/vscode-parity/parity-src-07.mjs E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub -j 1 test/parity_src_07_test.dart test/parity_src_06_test.dart test/parity_src_04_test.dart test/parity_src_01_test.dart test/keybindings_test.dart
```

固定版夹具以真实 ripgrep 和搜索匹配模型核对中文、Emoji、CRLF 跨行的位置，再调用固定版 SearchView 的导航、侧开及复制命令。Alula 通过真实 ripgrep、Rust 文档以及 Flutter 键盘与右键输入核对选区、顺序、焦点、侧开、剪贴板内容和失效反馈。键位单测验证引用速览优先级与平台默认键位。Windows 全量检查通过，Flutter 2442 项通过、6 项跳过，静态分析无问题。WSL2 搜索和键位回归 74 项通过。

## 覆盖边界

固定版的编辑器、剪贴板和树导航使用测试服务。Alula 的剪贴板由 Flutter 平台通道夹具读回。macOS 实机、原生桌面焦点和搜索编辑器导航另行验收。 [固定版导航](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/search/browser/searchView.ts) · [固定版复制](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/search/browser/searchActionsCopy.ts)
