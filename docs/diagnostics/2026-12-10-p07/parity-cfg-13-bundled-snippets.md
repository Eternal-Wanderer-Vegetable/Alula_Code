# parity-cfg-13 随附片段与文件模板（Issue #224）

锁定的 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 清单包含 17 条片段贡献，共引用 15 份源文件。发行包携带原始文件、MIT 许可及贡献目录。目录逐项记录语言、扩展标识、原路径和 SHA-256。[仓库贡献清单](../../plans/vscode-builtin-manifests.json) · [离线资源目录](../../../app/assets/bundled_snippets/catalog.json)

## 入口与覆盖

| 语言 ID | 包内文件 | 入口 |
|---|---|---|
| `bat` | `batchfile.code-snippets` | 插入片段 |
| `coffeescript` | `coffeescript.code-snippets` | 插入片段 |
| `c` | `c.code-snippets` | 插入片段 |
| `cpp` | `cpp.code-snippets` | 插入片段 |
| `csharp` | `csharp.code-snippets` | 插入片段 |
| `fsharp` | `fsharp.code-snippets` | 插入片段 |
| `groovy` | `groovy.code-snippets` | 插入片段 |
| `html` | `html.code-snippets` | 插入片段、使用片段填充文件 |
| `java` | `java.code-snippets` | 插入片段 |
| `javascript` | `javascript.code-snippets` | 插入片段、使用片段填充文件 |
| `javascriptreact` | `javascript.code-snippets` | 插入片段、使用片段填充文件 |
| `markdown` | `markdown.code-snippets` | 插入片段 |
| `php` | `php.code-snippets` | 插入片段 |
| `swift` | `swift.code-snippets` | 插入片段 |
| `vb` | `vb.code-snippets` | 插入片段 |
| `typescript` | `typescript.code-snippets` | 插入片段、使用片段填充文件 |
| `typescriptreact` | `typescript.code-snippets` | 插入片段、使用片段填充文件 |

「插入片段」在用户和项目候选后显示当前语言的随附候选，按名称、前缀或描述搜索，选中后沿用 P04 的选区插入和片段会话。「使用片段填充文件」按贡献语言列出五条 `isFileTemplate` 入口。选中后一次性替换当前文件缓冲，首个占位符可编辑，Tab 继续跳转，撤销恢复原正文。选择的语言用于当前文档内后续的片段查找，语言 provider 由 P08 分阶段交付。[固定版插入入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/snippets/browser/commands/insertSnippet.ts) · [固定版文件模板入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/snippets/browser/commands/fileTemplateSnippets.ts)

## 复测

1. 构建 Windows Release，对 `data/flutter_assets/assets/bundled_snippets/` 中的文件逐一计算 SHA-256，与离线目录和锁定提交的 `git show` 原始字节核对。
2. 打开 JavaScript、Markdown 和 TypeScript JSX 文档。由命令面板运行「插入片段」，选择 Method Definition、Insert unordered list 和 Private Method Definition，核对来源、正文、占位符和撤销。
3. 在含 Emoji、CRLF 和 BOM 的长 HTML 文档打开「使用片段填充文件」。检查模板分组和普通方法候选的过滤。选中 `html doc` 后核对全文件替换、`title` 选区和 Tab 到文件模板的最后停靠点。分别复测取消保留原选区和一次撤销恢复全文。
4. 运行 `app/test/parity_cfg_13_bundled_snippets_test.dart`。它验证全部 17 个贡献可见，并模拟 Swift 资源缺失，核对具体路径报出及剩余贡献可用。

## 实际结果

- 固定 Code-OSS Electron 的片段文件、服务、配置和文件模板用例 39 项通过、1 项待定。
- Windows Release 内的 17 条贡献映射和 15 个文件 SHA-256 均与锁定提交一致，MIT 许可原始字节随包。原生 JavaScript、Markdown 及清单末项 TypeScript JSX 均可选中、插入和一次撤销。HTML 文件模板替换含 Emoji、BOM 和 CRLF 的长文档后可以一次 Ctrl+Z，复选模板并以 Tab 跳到最终停靠点，确认磁盘原始字节保持原样。
- 片段专项 38 项通过。最终 `bash init.sh` 通过 Rust 全工作区测试、Clippy、核心构建及 Flutter 全量，Flutter 2,830 项通过、8 项跳过。`cargo fmt --check`、`flutter analyze --no-pub` 及 harness 100 项校验通过。
- Windows Release 空窗用 `mem-probe` 每秒采集一次，共 30 秒。进程树 Private Bytes 峰值 235.3 MiB，尾部中位数 214.6 MiB。#223 同口径为 231.8 / 211.0 MiB，W2 空窗基线为 204.7 / 189.9 MiB。[#223 采样](parity-cfg-13-workspace-snippets.md) · [空窗基线](../../baselines/2026-10-26/alula-w2-empty.md)
