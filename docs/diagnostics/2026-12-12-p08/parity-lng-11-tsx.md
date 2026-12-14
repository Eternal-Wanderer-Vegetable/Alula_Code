# parity-lng-11-tsx · JSX、TSX 和 JSDoc 编辑

关联 #436、P08 / feat-030 和 LNG-11。固定 Code-OSS 提交为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。标签名、组件属性和属性悬浮信息复用 `completionInfo`、片段展开与 `quickinfo`。属性补全读取 `js/ts.preferences.jsxAttributeCompletionStyle` 及语言旧键，保留原生 `auto`、`braces` 和 `none` 返回的编辑。闭合标签在单光标输入后使用该脚本的 `jsxClosingTag`，输入、选择、焦点、语言、配置、工程版本或保存状态变化都会丢弃过期响应。插入在原光标后保留内容输入位置，并与触发按键使用同一撤销记录。[固定版标签闭合](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/tagClosing.ts) · [固定版格式与偏好](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/fileConfigurationManager.ts)

JSDoc 模板通过 ABI 99 的带配置补全请求调用 `docCommentTemplate`。在原生注释起止范围内呈现补全，尊重模板和返回值开关，保留文档缩进和原生参数。JS 的通用类型、每个参数说明和可选的返回说明使用有序跳位，最后回到摘要行。设置支持 `js/ts.suggest.jsdoc.enabled`、`js/ts.suggest.jsdoc.generateReturns`、`js/ts.autoClosingTags.enabled` 及对应语言旧键。[固定版 JSDoc 提供程序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/jsDocCompletions.ts)

| N.2 夹具 | Windows x64 预期与实测 |
|---|---|
| 标签和属性补全 | TSX 组件名完成为 `Card`，属性 `title` 在默认偏好下带引号，在 `braces` 下带花括号。光标进入属性值；原生 `none` 仅给出属性名。悬浮显示 `(property) title: string` |
| 标签闭合与语法路由 | TSX 元素和 JSX 片段分别插入 `</Card>` 和 `</>`，泛型歧义、未闭引号及纯文本模式不会补出标签。关闭自动标签开关只保留触发输入。一次撤销恢复 JSX，重开 TSX 文件逐字核对 UTF-8 BOM、CRLF 与 Emoji |
| 模板与选区 | JS 注释开头触发有缩进的模板。逐个验证类型、参数说明、返回说明及摘要的 Tab 跳位；关闭 `generateReturns` 跳过返回说明，关闭模板开关时原文保持。一次撤销回到新输入的注释起始 |
| 资源 | Windows 原生夹具按 0.25 秒采样，Private Bytes 峰值 150.0 MiB，观察结束时零进程。空工作台 Release 基线为 204.7 MiB，负载不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) |

## 复测

```sh
python scripts/install_tsserver.py
python scripts/install_tsserver_test_sdk.py
cargo test -p editor-core --test p08_tsserver -- --ignored --nocapture
bash scripts/build_core.sh
(cd app && npm_config_offline=true flutter test --no-pub test/parity_lng_11_tsx_workbench_test.dart test/parity_lng_11_tsnav_workbench_test.dart test/parity_lng_11_tsimport_workbench_test.dart test/parity_lng_11_tsfix_workbench_test.dart test/parity_lng_03_lang_test.dart)
npm_config_offline=true bash init.sh
```

[原生 JSX 和模板夹具](../../../crates/editor-core/tests/fixtures/p08_tsserver_jsx_jsdoc.rs) · [工作台编辑夹具](../../../app/test/parity_lng_11_tsx_workbench_test.dart)

本地记录位于 `E:/temp/alula-436-native-exact.log`、`E:/temp/alula-436-flutter-exact.log` 和 `E:/temp/alula-436-memory.json`。自动闭合覆盖单光标输入。多光标自动闭合、macOS 桌面、ARM64 实机及同负载 Release 内存待复验。Linux 夹具随 CI 运行。
