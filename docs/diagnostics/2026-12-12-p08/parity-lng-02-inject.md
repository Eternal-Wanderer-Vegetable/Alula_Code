# parity-lng-02-inject · 嵌入语言与注入语法

关联 #385、P08 / feat-030、LNG-02。固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，引擎为其锁定的 vscode-textmate 9.3.2 和 vscode-oniguruma 1.7.0。

| 固定版贡献 | Alula 入口与夹具 | 预期与实测 |
|---|---|---|
| HTML 的 `text.html.derivative` 委托 `text.html.basic`，通过外部 include 分派脚本与样式 | [随附声明](../../../app/assets/bundled_grammars/catalog.json) 与 [Rust 注册及分词](../../../crates/editor-lang/src/bundled_textmate.rs) | 保留 HTML 根及标签 scope。脚本为 `javascript`，样式为 `css`，结束标签外回到 `html`。空元素无子语言内容。HTML 属性仍含字符串 scope，`meta.tag string.quoted` 将标准类型设为 `Other`。 |
| Markdown 围栏、容器嵌套及未知语言 | [固定版逐词元夹具](../../../crates/editor-lang/tests/fixtures/parity-lng-02-inject.json) | 引用内的 JS 围栏、HTML 围栏内的 CSS、空围栏、未知标签和未闭合围栏均匹配。保留 Markdown 根及围栏 scope。 |
| 数学行内、块和代码围栏的 `injectTo`、`injectionSelector`、`embeddedLanguages` | 同一夹具含三类数学注入及行内代码中的字面美元符号 | 注入顺序取固定声明序号，引擎应用 selector 及优先级。匹配区间携带 `latex` 标识，未命中的字面量和闭合后的正文沿用 Markdown。 |
| 增量失效与缺失目标 | 同一夹具顺序重放起始标签变更、数学闭合符变更、移除和恢复样式闭合符。分别省略 `source.css`、`text.html.markdown.math` 重放 | 每个编辑后的完整词元与冷启动的固定引擎输出逐项一致。两处显式检查解析在规则栈收敛后复用尾部。缺失 include 跳过其模式，外层规则、边界和按贡献确定的语言 ID 仍与固定引擎一致。 |

对拍比较绝对 UTF-16 的起止位置、从外到内的 scope 栈、编码词元的语言 ID 与标准类型。输入含 BOM、CRLF、Emoji、普通文本和嵌套区域。ABI 64 的 Rust 与 Dart 握手同步，检查器读取 FFI 的 `language_id` 与 `token_type`，主题继续使用完整 scope 栈。已识别的 HTML、Markdown 文件后缀进入现有工作台语法刷新路径。

[固定版 HTML](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/html) · [Markdown](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/markdown-basics) · [数学注入](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/markdown-math) · [注册与分派](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/textMate/common/TMGrammarFactory.ts)

## 复测

```sh
node tools/vscode-parity/parity-lng-02-inject.mjs <fixed-checkout> > inject.json
git diff --no-index -- crates/editor-lang/tests/fixtures/parity-lng-02-inject.json inject.json
cargo test -p editor-lang injection_scopes_and_metadata_match_fixed_code_oss
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_thm_09_token_scope_inspector_test.dart test/parity_thm_05_editor_textmate_customizations_test.dart test/core_sync_test.dart
```

使用仓库根目录及已安装锁定依赖的固定版检出。11 个固定版快照的 622 个词元逐项匹配。Windows 工作台专项 34 项通过，读取 HTML 中的 JavaScript、CSS、外层 HTML 和属性 token 类型，并核对包含外层和内层 scope 的自定义主题选择器。编辑脚本起始标签后，原脚本内容的语言标识更新为 HTML。

## N.2 回填

- 第 1–3 条。上表登记贡献、夹具和逐词元比对。两端词元使用同一输入和 UTF-16 口径。Windows widget 验证检查器与主题。Linux、macOS 原生桌面、系统 IME、三平台像素差分及原生设备待实测。
- 第 4 条。Windows x64 完整 `bash init.sh` 通过，含 Rust 全量、Clippy、核心库构建和 Flutter 3,047 项通过、9 项跳过。`cargo fmt --check`、Flutter 静态检查、Windows 专项和 Harness 100/100 同时通过。CI 回读见关联 PR。Windows 基线首次因 ICU 下载 TLS 失败，使用前一工作树同版本且经钩子校验哈希的缓存补齐依赖。Windows 基线全量并发在 Git 通知、快捷键录入和行编辑、Profile 导出、文件 I/O 与搜索上限用例失败。停止该轮后，在独立的规范临时目录串行运行这六个测试文件，33 项通过，1 项因 Windows ACL 环境条件跳过。
- 第 5–7 条。HTML、Markdown 根按需各编译一次，进程最多保留两份新增编译语法。原有单文档快照、版本复核、取消及行数、深度和词元预算继续生效。原生端无服务进程或轮询。Windows x64 对 120 个 JS 围栏的 Markdown 和 150 行脚本的 HTML 运行 `mem-probe watch`，每秒采样。基线和候选进程树峰值 Private Bytes 分别为 13.9 MiB 和 50.5 MiB，候选首次 Markdown / HTML 分词含 FFI 读回为 349 / 240 ms，重新打开 Markdown 为 31 ms。基线只有旧词法回退，两次实际输出量不同。这是同输入的 DLL 驱动样本，完整内存矩阵与交互延时验收仍待完成。
- 第 8 条。阶段、矩阵、功能清单、进度和交接同步登记。
