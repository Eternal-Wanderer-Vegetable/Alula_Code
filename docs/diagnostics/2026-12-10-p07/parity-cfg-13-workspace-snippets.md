# parity-cfg-13 全局和工作区片段（Issue #223）

固定 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 从当前档案读取用户语言和全局片段，从当前工作区所有根读取 `.vscode/*.code-snippets`。候选按资源 URI 应用作用域和文件规则，再交给已有 Insert Snippet 选择器和片段会话。[片段发现与排序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/snippets/browser/snippetsService.ts#L317) · [文件规则](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/snippets/browser/snippetsFile.ts#L146) · [选择器分组](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/snippets/browser/snippetPicker.ts#L26)

## 运行行为

- `snippets/<语言 ID>.json` 仍由文件名确定语言。用户全局和项目 `.code-snippets` 的 `scope` 可指定逗号分隔的语言列表，空列表适用于任何语言。选择器展示当前档案的语言文件、全局文件或工作区根与项目文件。
- 所有当前工作区根均可贡献候选。`include` 与 `exclude` 支持字符串和数组。无斜杠的模式匹配文件名，有斜杠的模式匹配完整文件路径，均不区分大小写。命中任一排除规则始终隐藏候选，空 `include` 数组匹配不到任何文件。
- 用户候选排在工作区候选前。组内先按使用顺序，随后按来源和名称。同名时以文件路径稳定排序。最近 100 条记录按档案保存，使用同一文件名和片段名的前缀别名共享使用记录。
- 插入入口按需读取当前根目录和档案，单个片段文件上限 4 MiB。读取线程在返回候选前关闭文件句柄。文件增删、外部编辑和工作区根变更在下次打开时生效。损坏文件隔离报错，其余来源继续显示。

## 复测

1. 建立 `alpha`、`beta` 两个根，在档案 `snippets/` 下写入 `rust.json` 和 `global.code-snippets`，在两根 `.vscode/` 写入项目片段。三个来源使用相同前缀、不同名称和正文。
2. 在两根各打开 Rust 文件，再切到 Python 文件。检查候选来源、最初顺序、使用后的顺序和实际插入文本。以大小写不同的扩展名、带 `#` 和空格的文件名、基于目录的匹配及同时命中排除的文件复验。
3. 外部修改、删除或损坏一个片段文件，重新打开选择器，核对候选与其他来源。将一根从工作区移除，关闭并重新打开窗口，核对移除项和使用记录。退出临时档案后尝试记录一次使用，确认档案目录保持已回收状态。
4. 先构建编辑核心，在 `app/` 执行 `flutter test test/parity_cfg_13_workspace_snippets_test.dart test/parity_cfg_13_language_snippets_test.dart test/workbench_snippet_test.dart`。

## 实际结果

- 固定 Code-OSS Electron 用例 38 项通过、1 项待定。补充固定版对拍使用原有片段文件加载和路径匹配，并执行固定版服务的过滤和排序方法。12 组路径规则及 9 组双根候选对拍通过，覆盖作用域、排除、最近使用、移除和刷新。
- Windows Release 用隔离档案和双根工作区验证了同前缀的全局、语言和项目正文、Rust 与 Python 的实际插入及 Ctrl+Z。外部替换片段后立即读取新正文，移除根后重开窗口仍只使用保留根。
- 35 项专项测试通过。最终 `bash init.sh` 通过 Rust 全工作区测试、Clippy、核心构建和 Flutter 全量，Flutter 2,827 项通过、8 项跳过。`cargo fmt --check`、`flutter analyze --no-pub` 和 harness 100 项校验通过。
- Windows Release 空窗用 `mem-probe` 每秒采集一次，共 30 秒。进程树 Private Bytes 峰值 231.8 MiB，尾部中位数 211.0 MiB。#222 同口径为 233.5 / 213.2 MiB，W2 空窗基线为 204.7 / 189.9 MiB。[#222 采样](parity-cfg-13-language-snippets.md) · [空窗基线](../../baselines/2026-10-26/alula-w2-empty.md)
