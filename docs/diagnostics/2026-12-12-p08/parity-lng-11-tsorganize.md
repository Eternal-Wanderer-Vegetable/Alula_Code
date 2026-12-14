# parity-lng-11-tsorganize · JS 和 TS 整理、排序及移除未使用的导入

关联 #433、P08 / feat-030 和 LNG-11。固定 Code-OSS 提交为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。组织导入命令对应 `source.organizeImports` 和 `All`。JS 和 TS 排序命令对应 `source.sortImports` 和 `SortAndCombine`，最低 SDK 4.3。移除未使用的导入对应 `source.removeUnusedImports` 和 `RemoveUnused`，最低 SDK 4.9。三种操作均出现在源代码操作选择器，并可用 `editor.codeActionsOnSave` 调用。ABI 96 在同一原生请求流配置文件格式与整理偏好，再按当前 Rust 文档位置发出 `organizeImports`。[固定版操作和 SDK 门槛](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/organizeImports.ts) · [文件配置与排序偏好](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/fileConfigurationManager.ts) · [保存参与者](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/codeEditor/browser/saveParticipants.ts)

原生编辑仅限当前文档。工作台校验版本、服务和项目代次，将一基 UTF-16 范围映射到现有编辑事务。文本等价的编辑组不会触碰文档版本或撤销历史。保存动作使用原有 2 秒共享期限、文件写入和撤销组。配置同时启用完整整理和排序时，成功的完整整理涵盖本次保存中的后续排序或移除请求。

| 夹具 | 预期与 Windows x64 实测 |
|---|---|
| JS、TS 三个动作逐字对照 | 原生 6.0.3 夹具对比六组完整字符串，包括副作用导入、类型导入、注释和重复声明。排序合并同一模块并保留未使用项，移除保留剩余原顺序，完整整理同时完成两者 |
| 手动动作与选择器 | JS、TS 工作台分别执行三种命令。移动导入后表达式选区仍覆盖 `a + zebra`，每个动作只需一次撤销。源代码操作选择器包含三种动作 |
| 无变化和只读 | 原生已整理文本可能仍返回成组编辑。重复整理保持文本、版本、撤销记录。只读文件保持 Rust 缓冲与磁盘字节 |
| 三种保存设置及禁用 | 显式保存复验完整整理、仅排序和仅移除。完整整理与排序同时启用只发一次请求。禁用时不发请求。保存保留 BOM、CRLF 和 Emoji，自动编辑可一次撤销 |
| 保存超时 | 受控 SDK 返回延迟编辑，工作台仍保存草稿并提示参与者超时。超时响应不改变 Rust 内容、磁盘或请求次数 |
| 资源 | Windows 原生夹具按 0.25 秒采样，Private Bytes 峰值 273.5 MiB，结束时无进程。#432 补全夹具为 272.2 MiB，空工作台 Release 基线为 204.7 MiB，负载不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) |

## 复测

```sh
python scripts/install_tsserver.py
python scripts/install_tsserver_test_sdk.py
cargo test -p editor-core --test p08_tsserver -- --ignored --nocapture
bash scripts/build_core.sh
(cd app && npm_config_offline=true flutter test --no-pub test/parity_lng_11_tsorganize_workbench_test.dart test/parity_lng_11_tsimport_workbench_test.dart test/parity_lng_09_save_workbench_test.dart test/parity_lng_08_code_action_workbench_test.dart)
npm_config_offline=true bash init.sh
```

[原生六组逐字对照](../../../crates/editor-core/tests/fixtures/p08_tsserver_organize_imports.rs) · [工作台和延迟 SDK 夹具](../../../app/test/parity_lng_11_tsorganize_workbench_test.dart) · [导入操作及设置映射](../../../app/lib/workbench/workbench_typescript_organize_imports.dart)

原生集成八项通过。本地证据包括 `E:/temp/alula-433-native-final.log`、`E:/temp/alula-433-flutter-regression.log` 和 `E:/temp/alula-433-memory.json`。Linux 夹具随 CI 运行。macOS、ARM64 实机、所有自定义 Unicode 排序设置组合及同负载 Release 内存待复验。
