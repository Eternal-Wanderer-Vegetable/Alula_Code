# parity-lng-03-snip · 文件模板与光标语言的片段选择

关联 [#391](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/391)、P08 / feat-030、LNG-03。固定 Code-OSS 版本为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。

| 固定版贡献 | 实现入口 | 预期与 Windows x64 实测 |
|---|---|---|
| `InsertSnippetAction` 读取光标位置的有效语言，再按资源读候选 | 工作台沿用用户、工作区及随附目录；Rust 通过固定版 TextMate 规则栈查询 UTF-16 光标，Dart 在后台 isolate 读取结果。 | HTML 脚本和其中的空行得到 JavaScript，样式段得到 CSS。Markdown 的 JS 围栏内保留 JavaScript，结束标记和未知围栏回到 Markdown。TSX 使用 TypeScript JSX 语言及随附贡献。16 个固定版位置通过。 |
| `SnippetsService` 根据语言、资源和 Profile 解析片段 | [用户片段目录](../../../app/lib/workbench/user_language_snippets.dart)接受随附语言 ID；全局和工作区路径范围、同名前缀与来源仍由原目录解析器处理。 | JavaScript 用户与项目同名、同前缀均出现，分别选择后得到各自正文。随附 Method Definition、CSS 用户片段与 TSX 私有方法可检索。按正式 Profile 激活并重载后，嵌入 JavaScript 候选跟随所选档案。单次撤销恢复正文和选区。 |
| `ApplyFileSnippetAction` 使用所选模板语言、完整文档范围和占位符 | 工作台通过共享文档的语言切换入口更新模式和相关消费者。注释变量用所选语言配置展开。 | 无标题文档取消时保持模式、文本、选区。选择 HTML 模板后状态栏切换到 HTML，模板停在 title。一次撤销恢复正文和选区，模式保持 HTML。撤销后同一文档的脚本内仍可检索 JavaScript 片段。 |
| 随附扩展的 `contributes.snippets` | 复用 [#224 的离线目录](../../../app/assets/bundled_snippets/catalog.json) 和既有固定样本。 | 17 条贡献引用 15 个资源文件，无新增重复。JavaScript JSX、TypeScript JSX 与共用资源各按声明语言独立出现。 |

[固定版插入片段](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/snippets/browser/commands/insertSnippet.ts) · [固定版文件模板](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/snippets/browser/commands/fileTemplateSnippets.ts)

## 复跑

```sh
node tools/vscode-parity/parity-lng-03-snip.mjs <fixed-checkout> --check
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_lng_03_snip_test.dart test/parity_cfg_13_bundled_snippets_test.dart \
  test/parity_cfg_13_language_snippets_test.dart test/parity_cfg_13_workspace_snippets_test.dart \
  test/parity_cfg_13_profile_snippets_tasks_test.dart test/workbench_snippet_test.dart test/core_sync_test.dart
```

固定版对拍使用 vscode-textmate 和锁定的 Oniguruma。找不到已命名的内层语言时使用外层，JSON with Comments 的旧用户片段文件在专属语言文件缺失时仍可读取。词法查询限于固定版已接入的 HTML 和 Markdown 嵌入根，超出有界前缀或未命中时使用外层。原生 TextMate 视图词元和语义主题入口维持各自的版本契约。

## N.2 回填

- 第 1–3 条。固定版位置夹具涵盖 UTF-16、Emoji、CRLF、空行、语言退出点及未知围栏。Windows x64 工作台专项使用真实 Rust 核心，覆盖清单、前缀、来源、Profile、文件模板模式更新、取消、占位符与一次撤销。真实系统按键、IME 及 Linux/macOS 原生与像素差分待验证。
- 第 4 条。Rust 与 Dart 共同使用 ABI 68，过期读返回空。完整门禁与对应提交的 CI 见 PR。GitNexus 将共享 FFI 桥标为 CRITICAL，相关入口做了定向和全量验证。
- 第 5–7 条。按需扫描最多 256 Ki UTF-16、16,384 行、每行 20,000 字节和规则栈深度 64。点查询随调用释放，无额外持久索引。Windows x64 使用同一段 44,640 UTF-16 的 HTML，读取 28 个相同光标并验证 JavaScript。ABI 67 读取单点相交词元，ABI 68 读取语言 ID。首项用时 45.910 / 26.702 ms，后续中位 25.859 / 8.619 ms，`mem-probe` 进程树 Private Bytes 峰值 19.8 / 19.2 MiB，每次 4 个样本。采样含 Python 和 DLL，属于单点调用，完整编辑器基准见 [历史基线](../../baselines/2026-10-26/README.md)。
- 第 8 条。里程碑、矩阵、功能清单、进度与交接已回填。
