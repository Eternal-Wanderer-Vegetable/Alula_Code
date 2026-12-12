# parity-lng-02-paint · 真实语法词元着色与检查

关联 #386、P08 / feat-030、LNG-02。固定参考为 Code-OSS 开发快照 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。

| 固定版贡献 | Alula 入口与夹具 | 预期与实测 |
|---|---|---|
| JSON with Comments 的语言 ID 与 `source.json.comments` 语法，Rust、HTML 和 Markdown 的已启用根语法 | [语言关联](../../../app/lib/editor/bundled_language_associations.dart)、[请求调度](../../../app/lib/editor/editor_highlight_tokens.dart)、[Rust 视图入口](../../../crates/editor-core/src/lib.rs) | 手选语言决定语法。无语法的模式使用基础文本样式。两个视图共享 Rust 文档、版本与语言选择，各自使用当前输入窗口。.txt 夹具可手选 JSON with Comments，切回自动识别并重新手选。 |
| 固定版 TextMate 规则栈、主题优先级、自定义规则和检查器中的匹配选择器 | [#253 主题夹具](../../../app/test/fixtures/editor_textmate_customizations.json) 与 [#386 工作台专项](../../../app/test/parity_thm_09_token_scope_inspector_test.dart) | 同一 BOM／CRLF 文件分屏，按每种配置的 8 个参考位置比较两个视图逐 UTF-16 单元的颜色、字体样式和完整 scope 栈。检查器在两视图显示实际命中的选择器与前景。移除块注释关闭符后，两视图同时更新。移除自定义规则后回到 Monokai 默认值。Rust 全文、版本和保存字节已核对。 |
| TextMate 入行规则栈与语义覆盖 | [固定版采集器](../../../tools/vscode-parity/parity-lng-02-paint.mjs)、[UTF-16 词元夹具](../../../crates/editor-core/tests/fixtures/parity-lng-02-paint.json) 与 #385 注入、THM-06 语义回归 | 160,052 UTF-16 的 JSONC 文件在 80,016–80,052 范围内有 10 个固定版词元，范围和完整 scope 栈逐一相等。跨 2,500 行的注释状态延续到视图，结束后恢复字典和键名词元。工作台验证跳转到远端后返回时，旧视图范围的词元随窗口替换。活动语义词元按 THM-06 规则覆盖词法层。嵌入语言和标准词元类型沿用 #385。 |

[固定版 JSON 贡献](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/json) · [固定版语法注册](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/textMate/common/TMGrammarFactory.ts) · [固定版检查器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/codeEditor/browser/inspectEditorTokens/inspectEditorTokens.ts)

## 请求、上限和释放

- ABI 65 显式发送文档 ID、版本、语言 ID 和绝对 UTF-16 范围。Flutter 后台 isolate 负责 FFI 调用和 JSON 解码。编辑视图与检查器使用同一份有效词元。待提交输入、视图换窗、文档版本或语言变更会使旧结果失效。Rust 复核文档版本和关闭、重开状态。
- 工作台最多保留 8 个排队视图与一个在途读取。同一视图只保存最近一份完成结果，关闭时释放。同一工作台的相同请求共享在途结果。Rust 串行访问单文档分词缓存，编辑和保存使用独立的文档注册表锁。
- 64 Ki UTF-16 以内优先复用原有增量全文缓存。大文档只返回有界输入窗口相交的词元，离屏行只推进规则栈。单次扫描限于开头 256 Ki UTF-16、16,384 行、每行 20,000 UTF-8 字节、8,192 个返回词元、65,536 个返回 scope 条目和深度 64。超出可验证前缀的区域使用普通文字样式。大文档的离屏行与规则栈随请求释放。

## 复测

在仓库根目录执行。固定版检出需安装锁定的 Node 依赖。

```sh
node tools/vscode-parity/parity-lng-02-paint.mjs <fixed-checkout> > paint.json
git diff --no-index -- crates/editor-core/tests/fixtures/parity-lng-02-paint.json paint.json
cargo test -p editor-core --lib syntax_view_matches
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_thm_09_token_scope_inspector_test.dart test/parity_thm_05_editor_textmate_customizations_test.dart test/parity_thm_06_semantic_token_themes_test.dart test/core_sync_test.dart
flutter test -d windows integration_test/token_scope_inspector_desktop_test.dart --plain-name parity-lng-02-paint
```

Windows x64 用 Python 驱动同一 UTF-16 内容和 36 个相邻的 8,192 单元视图请求。`mem-probe watch` 每秒采集进程树 Private Bytes，持续 6 秒。基线为 main `0b6579ab` 的 ABI 64，候选为 ABI 65。耗时包括 DLL 调用、词元 JSON 和 Python 解析。

| 样本 | 每次返回词元 | 首次请求 | 后续中位数 | 峰值 Private Bytes | 稳态 Private Bytes |
|---|---:|---:|---:|---:|---:|
| 基线全文入口 | 0 | 0.025 ms | 0.087 ms | 15.3 MiB | 15.3 MiB |
| 候选视图入口 | 263–265 | 4.207 ms | 2.046 ms | 15.8 MiB | 15.6 MiB |

[采样驱动](../../../tools/vscode-parity/sample-lng-02-paint.py) 接受 DLL 路径和输出 JSON 路径。历史 [产品内存基线](../../baselines/2026-10-26/README.md) 记录完整应用进程树。

## N.2 回填

- 第 1–3 条。上表登记固定版贡献、夹具、预期和实测。Windows x64 的 FFI 与 widget 验证语言切换、两个视图、UTF-16、Emoji／ZWJ、组合字符、BOM／CRLF 和保存。同一组分屏和大文件用例在 Windows x64 Debug 桌面应用中通过 2 项。三平台像素差分、原生 IME、Linux 与 macOS 实机待复测。
- 第 4 条。Windows x64 专项 83 项通过，含主题、检查器、语义层、核心同步、括号自动配对和剪贴板。完整 bash init.sh 通过，含 Rust 工作区测试、Clippy、核心库构建和 Flutter 3,049 项通过、9 项跳过。Rust 格式检查和 Flutter 静态检查通过。对应提交的 hosted CI 见关联 PR。基线 main CI 为 [49036860094](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49036860094)。
- 第 5–7 条。请求上限、释放和同输入采样见上。界面帧耗时、断网、磁盘满、系统压力和设备验证待补。
- 第 8 条。阶段、矩阵、功能清单、进度和交接已回填。GitNexus 标记共享 FFI 绑定为 CRITICAL。工作台主文件体积超出图谱默认范围，调用路径经源码核对。预提交图谱结果见 PR。
