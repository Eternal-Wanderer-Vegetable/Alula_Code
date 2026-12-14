# parity-lng-11-tsnav · JS-TS 跨文件导航、悬浮和签名

关联 #431、P08 / feat-030 和 LNG-11。固定 Code-OSS 提交为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。定义、实现、类型定义、引用、文档符号和工作区符号进入工作台的通用导航入口。源定义和文件引用沿用上游命令 ID。普通定义支持默认关闭的 `js/ts.preferGoToSourceDefinition`，只在 SDK 返回源位置时使用它。显式源定义命令在空结果时报告找不到位置。[定义和源位置偏好](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/definitions.ts#L23) · [源定义命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/sourceDefinition.ts#L12) · [文件引用命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/fileReferences.ts#L12)

工作台将 tsserver 的一基位置投影为通用的零基 UTF-16 位置，保留标识符选区和上下文范围。Peek 与直接跳转复用文件版本、返回历史和焦点逻辑。请求、悬浮、签名、大纲及符号列表核对根、服务代次和项目版本。ABI 94 的工作区符号请求支持全部打开项目和当前工程，默认排除库符号。大纲在后台投影有界的符号树。Quick Info 使用原生签名和文档，签名框使用原生重载与活动参数，保留用户选择的重载。[引用语义](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/references.ts#L23) · [工作区符号与范围](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/workspaceSymbols.ts#L37) · [文档符号](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/documentSymbol.ts#L43) · [悬浮](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/hover.ts) · [签名与重载](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/signatureHelp.ts#L32)

| 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 路径别名、重导出及未保存调用方 | 真正的 TypeScript 6.0.3 将 Emoji 之后的未保存调用定位到重载的 API 定义。引用结果包含未保存调用，排除同名局部变量。同名局部变量的 Quick Info 返回自己的布尔参数类型 |
| 悬浮和签名 | 字符串调用显示原生的重载文档，活动参数为第二项 `style`。工作台可切换到另一个重载。原生夹具另核对 CRLF、BOM 和 UTF-16 原始范围 |
| 声明及无源映射 | 仅有声明的包在显式源定义请求中返回空，普通定义继续打开 `.d.ts`。同时提供声明与 JS 的包可返回真实 JS 源位置 |
| Peek、焦点和返回历史 | 工作台复验定义 Peek、引用列表、文件引用、普通定义、源定义和返回导航。返回恢复未保存的调用方与编辑器焦点 |
| 符号与项目切换 | 文档符号包含未保存的草稿项，工作区选择器显示两个根的同名函数。原生夹具核对当前工程与全部打开工程的范围及库符号开关。切换到第二个根后，JS 调用方解析到该根的实现。旧文档版本的原生请求返回过期 |
| 资源 | 原生导航夹具按 0.25 秒采样，Private Bytes 峰值 317.1 MiB，结束快照无进程。空工作台 Release 基线为 204.7 MiB，其负载与构建模式不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) |

## 复测

```sh
python scripts/install_tsserver.py
python scripts/install_tsserver_test_sdk.py
cargo test -p editor-core --test p08_tsserver -- --ignored --nocapture
bash scripts/build_core.sh
(cd app && npm_config_offline=true flutter test --no-pub test/parity_lng_11_tsnav_workbench_test.dart test/parity_lng_07_signature_workbench_test.dart test/parity_lng_07_hover_workbench_test.dart test/parity_lng_08_nav_workbench_test.dart test/parity_lng_08_symbols_workbench_test.dart)
npm_config_offline=true bash init.sh
```

[原生位置、签名和符号夹具](../../../crates/editor-core/tests/fixtures/p08_tsserver_navigation.rs) · [工作台双根导航夹具](../../../app/test/parity_lng_11_tsnav_workbench_test.dart) · [位置映射](../../../app/lib/bridge/alula_tsserver_navigation.dart)

本地记录位于 `E:/temp/alula-431-native-first.log`、`E:/temp/alula-431-flutter-regression.log` 和 `E:/temp/alula-431-memory-final.json`。启动基线的并行测试中，既有建议详情面板用例曾失败，三次独立复跑均通过。完整本地门禁将该用例纳入单独测试批次。Linux 原生和工作台夹具随 CI 执行。macOS 桌面、ARM64 实机、视觉像素比较及同负载 Release 内存待验证。
