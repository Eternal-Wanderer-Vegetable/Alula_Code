# parity-lng-11-tsdecor · JS 和 TS 格式化与语义装饰

关联 #437、P08 / feat-030 和 LNG-11。固定 Code-OSS 提交为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。下表列出随附 tsserver 在 JS、JSX、TS 和 TSX 中的注册条件。宿主沿用现有格式器选择、保存参与者、语义主题和编辑器视口组件。ABI 100 允许格式化和行内提示在同一服务流中配置资源选项再发送请求。资源、项目代次、文档版本或输入窗口变化会使旧结果失效。

| 能力 | 注册与空态 | 原生请求 |
|---|---|---|
| 文档、选区、键入和保存格式化 | 语法支持要求，`js/ts.format.enabled` 或旧格式开关允许。选区和保存遵循编辑器配置，输入触发为分号、右花括号与换行 | `format`、`formatonkey` |
| 语义词元 | 语义服务可用且资源与主题启用，原生仅注册范围提供程序，关闭后回到词法着色 | `encodedSemanticClassifications-full`，`format=2020` |
| 引用 CodeLens | 语义服务和资源的引用开关允许，显示导出符号及固定版允许的类型成员，是否覆盖所有命名函数由设置决定 | `navtree`、`references` |
| 实现 CodeLens | 语义服务和资源的实现开关允许。接口、抽象成员可用，普通类及接口方法需打开对应选项。没有适用声明的文件保留空态 | `navtree`、`implementation` |
| 行内提示 | 语义服务及 TS 4.4 或后续版本，编辑器开关与至少一个资源提示类别启用。原生返回即包含可用的标签及点击范围 | `provideInlayHints` |

[固定版格式器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/formatting.ts) · [固定版语义分类](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/semanticTokens.ts) · [固定版引用 CodeLens](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/codeLens/referencesCodeLens.ts) · [固定版实现 CodeLens](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/codeLens/implementationsCodeLens.ts) · [固定版行内提示](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/inlayHints.ts)

| N.2 夹具 | Windows x64 预期与实测 |
|---|---|
| 格式化 | 原生响应在同一 UTF-16 位置返回分号、空格两个插入，按顺序合并。调节逗号空格及分号设置后，逐字核对文档与选区格式化、右花括号输入时格式化、一键撤销与保存后的 UTF-8 BOM 和 CRLF 字节 |
| 语义分类和提示 | `distance` 调用在 Emoji 后的分类码为 2816。原生 `radius` 提示处于第 4 行偏移 39，标签部件关联第 3 行偏移 26 的参数。工作台核对着色区间、推断类型与参数提示，并点击参数标签选中声明 |
| 引用和实现 | 导出函数显示一项非声明引用；接口 `Shape` 的实现指向第二行的 `Circle`。工作台从 CodeLens 打开 Peek 并核对目标位置 |
| 项目与设置 | 在 TS 文档中插入一个 Emoji 后验证分类和提示刷新，切到嵌套项目的 JS 文档验证按语言设置关闭各提供程序，再切回 TS。运行中关闭语义、引用、实现和提示设置后，装饰消失且缓冲区文本一致 |
| 关闭工作区 | 启动和恢复真实 tsserver，退出工作台时立即移除语义请求的轮询定时器。已有退出夹具检查进程回收，Flutter 检查组件销毁后无待执行定时器 |
| 资源 | Windows 原生夹具按 0.25 秒采样，Private Bytes 峰值 149.6 MiB，观察结束时零进程。空工作台 Release 基线为 204.7 MiB，两者负载不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) |

## 复测

```sh
python scripts/install_tsserver.py
python scripts/install_tsserver_test_sdk.py
cargo test -p editor-core --test p08_tsserver -- --ignored --nocapture
bash scripts/build_core.sh
(cd app && npm_config_offline=true flutter test --no-pub test/parity_lng_10_tsserver_workbench_test.dart test/parity_lng_11_tsdecor_workbench_test.dart test/parity_lng_09_format_workbench_test.dart test/parity_lng_09_save_workbench_test.dart test/parity_lng_09_lens_workbench_test.dart test/parity_lng_09_inlay_workbench_test.dart test/parity_lng_09_semantic_workbench_test.dart)
npm_config_offline=true bash init.sh
```

[原生协议夹具](../../../crates/editor-core/tests/fixtures/p08_tsserver_decorations.rs) · [工作台配置、点击及恢复夹具](../../../app/test/parity_lng_11_tsdecor_workbench_test.dart)

本地记录位于 `E:/temp/alula-437-native-exact.log`、`E:/temp/alula-437-flutter-exact.log` 和 `E:/temp/alula-437-memory.json`。Linux 夹具随 CI 运行。旧 SDK 的完整设置矩阵、macOS 桌面、ARM64 实机及同负载 Release 内存待复验。
