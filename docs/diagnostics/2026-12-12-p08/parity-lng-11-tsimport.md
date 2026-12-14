# parity-lng-11-tsimport · JS 和 TS 自动导入与路径补全

关联 #432、P08 / feat-030 和 LNG-11。固定 Code-OSS 版本为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。ABI 95 按文件把导入与格式偏好交给 tsserver，再发出 `completionInfo` 和 `completionEntryDetails`。原生候选携带名称、来源和解析数据。通用建议列表保留同名候选，按服务排序字段及现有筛选规则排名。路径候选处理相对路径、别名和包导出子路径。偏好通过 `js/ts.*` 或对应语言的旧键读取，包括自动导入、路径、模块说明符及后缀、引号、类型导入、package.json 自动导入和排除项。[固定版候选、解析与接受](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/completions.ts) · [文件配置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/fileConfigurationManager.ts) · [函数调用片段](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/util/snippetForFunctionCall.ts)

接受自动导入时，主编辑和当前文件的导入编辑进入同一 Rust 事务。该事务校验统一的 UTF-16 范围、文档、工作区和项目代次，支持一次撤销。tsserver 有时用上一行末尾加换行长度表示下一行开头。接收端仅在 Rust 文档确认位置等价且版本一致时转换此位置。原生导入编辑、函数调用片段和提交字符复用建议事务。若详情要求其他文件或额外服务端命令，当前事务拒绝部分应用。

| 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 重名导出与说明 | 原生 6.0.3 返回两个 `duplicate` 候选，各有独立来源和解析标识。列表保留两个结果和来源排序。TS 工作台选中 alpha 时显示 alpha 的文档 |
| 已有 import 与类型导入 | TS 和 JS 工作台将 alpha 的重名导出加进已有 import，调用点同时补全。TS 夹具将 `type PublicShape` 加入原有值导入 |
| 包导出与路径 | 原生与工作台均验证 `./src/beta`、`@lib/alpha`、`sample-pkg/feature`。值候选添加引用包子路径的新 import，保存保留 BOM、CRLF 和非 BMP 字符 |
| 关闭自动导入、失效和撤销 | 关闭自动导入后重名导出不再出现，路径仍可接受。解析过程中继续输入保留新文本，未应用任何导入。包括函数片段的导入和调用点均可一次撤销 |
| 内存及退出 | Windows 原生补全夹具每 0.25 秒采样，Private Bytes 峰值 272.2 MiB，结束观察窗口内无进程。相邻原生导航夹具为 317.1 MiB，空工作台 Release 基线为 204.7 MiB，三者负载不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) |

## 复测

```sh
python scripts/install_tsserver.py
python scripts/install_tsserver_test_sdk.py
cargo test -p editor-core --test p08_tsserver -- --ignored --nocapture
bash scripts/build_core.sh
(cd app && npm_config_offline=true flutter test --no-pub test/parity_lng_11_tsimport_workbench_test.dart test/parity_lng_06_apply_workbench_test.dart test/parity_lng_06_resolve_workbench_test.dart test/parity_lng_11_tsnav_workbench_test.dart test/editor_suggest_test.dart test/core_sync_test.dart)
npm_config_offline=true bash init.sh
```

[真实原生协议夹具](../../../crates/editor-core/tests/fixtures/p08_tsserver_completion.rs) · [TS 和 JS 工作台夹具](../../../app/test/parity_lng_11_tsimport_workbench_test.dart) · [候选、详情和位置转换](../../../app/lib/bridge/alula_tsserver_completion.dart)

原生协议 7 项通过。本地路径包括 `E:/temp/alula-432-native-final.log`、`E:/temp/alula-432-flutter-regression.log` 和 `E:/temp/alula-432-memory.json`。Linux 真实原生和工作台通过 CI 运行。macOS 桌面、ARM64 实机、旧工作区 SDK 的完整补全偏好矩阵及同负载 Release 内存待复验。
