# parity-cfg-13 用户语言片段（Issue #222）

固定 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 通过 Configure Snippets 打开当前档案的 `snippets/<语言 ID>.json`。Insert Snippet 以当前文档语言查找文件，加载前缀、正文和描述，选中后交给已有占位符控制器。固定版针对片段文件、片段服务与配置动作的 Electron 用例 38 项通过、1 项待定。[配置动作](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/snippets/browser/commands/configureSnippets.ts#L273) · [语言文件解析](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/snippets/browser/snippetsFile.ts#L266) · [选择和插入](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/snippets/browser/commands/insertSnippet.ts#L83)

## 运行行为

- 「文件 → 首选项 → 配置片段」和命令面板使用同一语言选择器。选中语言后打开当前档案的文件，首次创建空的 JSONC 对象，原文件字节保持可编辑。
- 插入片段时按当前文档扩展名选语言。选择器同时可以检索名称和前缀，支持前缀数组、逐行正文和描述。选中后交给已有的片段会话，使用原来的 UTF-16 选区、Tab 跳转和撤销。
- 片段文件在每次打开选择器时重新读取。外部新增、修改或删除在下次打开时生效。损坏文件提示读取失败并回到模板输入，仍可使用命令参数或手动模板。取消关闭选择器时，文档和选区保持原值。
- 从 JSONC 读取过程中如果活动文档、版本或选区变化，候选不会应用到变化后的编辑状态。

## 复测

1. 打开 Rust 文件，从首选项配置 Rust 语言片段。确认生成当前档案内的 `snippets/rust.json`。定义 Rust 和 Python 片段，两份文件使用相同前缀，正文和描述不同。
2. 切换到两种语言的文档，分别按名称和前缀选择。核对各自正文、首个选区、Tab 移到下一占位符和单次撤销。从已有选区进入选择器后按 Escape，核对原文档及选区。
3. 外部修改单个语言文件并重新打开选择器，确认旧候选消失。写入损坏 JSONC，再删除该文件并重试。核对另一种语言的候选仍可读。
4. 先构建核心库，在 `app/` 执行 `flutter test test/parity_cfg_13_language_snippets_test.dart test/workbench_snippet_test.dart`。

## 实际结果

- Windows Release 通过配置命令创建并打开 Rust JSONC。Rust 和 Python 同前缀片段各自插入正确文本，并核对第一个占位符。原生撤销通过测试热键调用 `editor.undo`。控件专项覆盖标准 Tab、Ctrl+Z、取消保留选区、外部修改、删除与损坏文件。
- 专项片段测试 32 项通过。`bash init.sh` 复跑通过，包含 Rust 全工作区测试、Clippy、核心构建及 Flutter 全量 2,824 项通过、8 项跳过。首轮一个测试文件因 Windows 本地套接字资源错误 10055 未能加载。`cargo fmt --check`、`flutter analyze --no-pub` 与 harness 100 项校验通过。
- Windows Release 空窗用 `mem-probe` 每秒采集一次，共 30 秒。进程树 Private Bytes 峰值 233.5 MiB、尾部中位数 213.2 MiB。#221 同口径为 232.8 / 211.6 MiB，W2 空窗基线为 204.7 / 189.9 MiB。[#221 采样](parity-cfg-14-temporary-profiles.md) · [空窗基线](../../baselines/2026-10-26/alula-w2-empty.md)
