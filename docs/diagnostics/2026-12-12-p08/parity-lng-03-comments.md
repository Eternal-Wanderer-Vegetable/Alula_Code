# parity-lng-03-comments · 按语言应用注释与括号规则

关联 [#389](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/389)、P08 / feat-030、LNG-03。固定 Code-OSS 版本为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。

[逐语言规则](../../../app/lib/editor/bundled_language_editing.g.dart)列出语言 ID、配置来源、行注释及缩进标记、块注释、匹配括号、自动闭合及 token 限制、包围和边界覆盖。生成器执行固定版的 `LanguageConfigurationFileHandler`、`ResolvedLanguageConfiguration` 和 `CharacterPairSupport`。75 条分别对应 69 个配置声明、5 个无配置 ID 和内置纯文本。纯文本有三种自动闭合括号、七种包围规则，缺省无注释。没有可用注册的语言使用空配置。默认自动闭合模式按语言决定，跟踪自动生成的闭合符供默认跳过和成对删除使用。

| 固定版贡献 | Alula 入口与夹具 | 预期与 Windows x64 实测 |
|---|---|---|
| `LineCommentCommand` 和 `BlockCommentCommand` | 现有行／块注释命令从活动语言取配置；[工作台夹具](../../../app/test/parity_lng_03_comments_test.dart)、既有 `workbench_line_comment_test.dart` 和 `workbench_block_comment_test.dart` | HTML 行注释命令包围整行内容，保留首部缩进，撤销恢复正文和 UTF-16 光标。Makefile 在制表符前插入 `# `，取消后恢复。纯文本无行注释，切换同一文档到 Python 后立即使用 `#`。既有 Rust 夹具验证 BOM、CRLF、保存和分屏。 |
| `CharacterPairSupport`、输入及成对删除 | 有效语言规则接入普通键盘输入、选区包围与 Backspace；工作台夹具及 `workbench_bracket_pair_test.dart`、`workbench_bracket_delete_test.dart` | HTML 输入 `<!--` 得到 `<!---->`，逐字符输入闭合符移过现有文本。Python 对称引号区分字面量、注释和代码。切换语言后保持正文，用户写入 `autoClosingBrackets=never` 后下一个按键立即按新值处理。既有 Rust 测试覆盖多光标同时生成、删除、单步撤销、共享文档及包围有代理对的选区。 |
| `BracketMatchingController` / `LanguageBracketsConfiguration` | 转到与选择命令使用 Rust 有界 UTF-16 匹配。[Rust 夹具](../../../crates/editor-lang/src/language_editing.rs)和 [FFI 夹具](../../../app/test/core_sync_test.dart) | JavaScript 跳过字符串中的伪闭合符，匹配外层括号，工作台检查光标和选区。Rust 和 Dart 互校代理对内部的无效偏移、BOM／CRLF、多字符分隔符、两类注释及大文件窗口的绝对位置。 |

[固定版语言配置读取](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/codeEditor/common/languageConfigurationExtensionPoint.ts) · [固定版括号行为](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/bracketMatching/browser/bracketMatching.ts)

## 复跑

```sh
node tools/vscode-parity/generate-bundled-language-editing.mjs <built-fixed-checkout> --check
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_lng_03_comments_test.dart test/core_sync_test.dart \
  test/workbench_line_comment_test.dart test/workbench_block_comment_test.dart \
  test/workbench_bracket_pair_test.dart test/workbench_bracket_delete_test.dart
```

## N.2 回填

- 第 1–3 条。生成表与固定版对账通过，真实 Rust 核心及工作台 Widget 测试验证上表行为。测试中的模拟平台键位分别保留标识。三平台桌面原生按键、IME 和像素差分待验证。
- 第 4 条。ABI 双端升为 66。Windows 的 format、Rust、Clippy、core、Flutter 全量与 analyzer 证据见交付 PR。GitNexus 调用图将共享输入入口标为 HIGH、Dart FFI 桥标为 CRITICAL，相关入口经过专项和全量测试。
- 第 5–7 条。静态表在进程内只读共享。检查读取一个最多 65,536 UTF-16 单元的 Rust 快照，释放文档锁后计算，无新增进程、轮询或跨文档扫描缓存。跨窗口匹配、多选区相隔超过同一窗口以及需要更早状态的多行语法属于有界检查缺口。正则、嵌入语言和各语法特有词法的逐场景匹配尚待实测。原生进程资源采样见交付 PR。
- 第 8 条。里程碑、矩阵、功能清单、进度与交接已同步。
