# parity-thm-09 光标词元和作用域检查器（#255）

## 固定参考与产品行为

使用原生 Windows Code OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。在隔离的用户目录和项目中，通过 F1 执行 `Developer: Inspect Editor Tokens and Scopes`，以同一文本和光标位置读取窗口实际渲染的面板行。语义案例使用本地 provider 通过标准 API 提供 `function`、`static`、`readonly`。夹具保留原生窗口显示的字段、顺序和内容。[固定版命令和面板](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/codeEditor/browser/inspectEditorTokens/inspectEditorTokens.ts) · [夹具](../../../app/test/fixtures/token_scope_inspector.json)

Alula 主编辑视图注册同一命令 ID `editor.action.inspectTMScopes`。检查器读取实际绘制所用的版本化快照和样式解析器，以 UTF-16 绝对范围查找当前词元。面板显示语言、标准词元类型、实际前景及背景、对比度和字形、语义类型与修饰符、规则来源及覆盖属性，以及从内层到外层排列的 TextMate scope 和词法前景选择器。逗号并列的 TextMate 选择器只列出命中分支。没有稳定快照时显示 `No current token`。

检查器打开时监听活动编辑字段的输入值，沿用 caret overlay 的布局和可见范围。设置及主题更新后使用新的样式。切换活动文档、按 Escape、再次运行命令或点关闭按钮后，活动字段不再持有检查面板。随后的光标移动不会重新打开面板。检查器共用正在运行的语义服务和高亮快照。

## 实际对照

| 场景 | 固定版与 Alula 的结果 |
| --- | --- |
| Dark+，JSONC 第 4 行第 8 列，嵌套键，无语义 provider | `label`，5 字符，`jsonc`，`String`，`#9CDCFE` / `#1E1E1E`，对比度 11.18。6 层 scope，词法选择器 `support.type.property-name` |
| Dark+，JSONC 第 4 行第 2 列，与嵌套键同一文档 | 4 个可见空格标记，`Other`，`#D4D4D4` / `#1E1E1E`，11.24。4 层父 scope，`No theme selector` |
| 检查器开启期间切换到 Monokai | 同一 `label` 呈 `#66D9EF` / `#272822`，9.02，斜体，命中 `support.type`。作用域栈顺序不变 |
| Dark+，Rust `demo`，上一行含代理对 | 4 字符，`function`，修饰符顺序 `static readonly`。用户规则给出 `#FD6040`、粗体和斜体，关闭下划线和删除线。词法来源保留三层作用域和 `entity.name.function` 的 `#DCDCAA` |

Windows 原生 runner 通过上述四种状态的面板比较，也测试实际输入的命令、文档切换、Escape、关闭按钮和关闭后的光标移动。Rust 用例同时读取正文 `RenderEditable` 的 `demo` span，确认前景、粗体和斜体与面板一致。

## 复测

```sh
python tools/vscode-parity/capture-token-inspector-reference.py <隔离临时目录> <已构建的固定版> --check
bash scripts/build_core.sh
cargo build -p editor-core --bin async_completion_fake_lsp
cd app
flutter test --no-pub test/parity_thm_09_token_scope_inspector_test.dart
flutter test -d windows --no-pub integration_test/token_scope_inspector_desktop_test.dart --dart-define=TOKEN_INSPECTOR_FIXTURES=<app/test/fixtures绝对路径> --dart-define=SEMANTIC_TEST_LSP=<受控LSP绝对路径>
```

固定版采集脚本使用 Python Playwright 连接本地 Code OSS 的 Chromium 调试端口。应用原生复测使用仓库内同一个受控 Rust LSP。

## 检查记录

隔离工作区的候选应用通过 bash init.sh，Flutter 418 个测试文件共 2,911 项通过、9 项跳过。Rust 测试、Clippy、核心库构建、cargo fmt --check、Flutter 静态检查及 harness 100/100 均通过。首轮三个子进程用例未找到 dart.exe，补齐 SDK 可执行文件路径后，两组定向复测通过。第二轮搜索上限用例将含搜索词的会话文件写在搜索根目录，退出其他桌面和测试进程后独立复测通过。最终 bash init.sh 运行全部测试文件，包括独立搜索用例和三个分片。GitNexus 将共享编辑器和主题解析标为 CRITICAL，已复验编辑器正文、颜色主题以及语义覆盖和旧响应。

Windows x64 Release 构建通过。使用同一个 60 函数 Rust 工作区和 rust-analyzer，在检查器关闭的正常编辑路径对比 #254 与 #255 的 Release 进程树 Private Bytes。每个版本启动一次，每秒采样，共 45 秒，结束时均有 3 个进程。基线峰值 676.1 MiB、稳态 626.6 MiB，候选峰值 631.7 MiB、稳态 626.1 MiB。[历史 W2 空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 峰值 204.7 MiB、稳态 189.9 MiB。
