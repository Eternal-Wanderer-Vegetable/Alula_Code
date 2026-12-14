# parity-lng-10-tsdiag · JS-TS 项目诊断

关联 #429、P08 / feat-030 和 LNG-10。固定 Code-OSS 提交为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。语法、语义与建议诊断默认覆盖打开的 JS、JSX、TS 和 TSX 文件，关联配置的错误也进入 Problems。启用 `js/ts.tsserver.experimental.enableProjectDiagnostics` 后，结果扩展到当前根内关联项目的未打开源文件。验证与建议各自可配置并支持固定版的旧设置名称。建议显示为信息，保留不必要和弃用标签，固定版列出的样式错误默认降为警告。[设置贡献](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/package.json#L1445) · [缓冲区与项目诊断](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/tsServer/bufferSyncSupport.ts#L281) · [诊断严重度](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/typeScriptServiceClientHost.ts#L229) · [样式代码](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/tsServer/protocol/errorCodes.ts#L4)

ABI 92 在后台以原生请求序号关联每份报告。每根在变更后合并发起一次收集，按服务代次、失效计数和当前打开文档版本发布。输入、配置重载、关闭根、替换 SDK 或退出时失效。工作区诊断缓存沿用 Problems 的所有者、分页、工作区汇总和导航。每根同时处理一批，最多 128 个源文件、64 次项目归属探测、4096 行和 1 MiB 的 URI 与消息预算。单批截止 8 秒，空闲时没有新增轮询。已打开的诊断使用 UTF-16 和对应文档版本，配置错误来自保存后的配置文件。

## 夹具与验收

| 夹具 | 预期与 Windows x64 实测 |
|---|---|
| JS 属性访问、带 BOM/CRLF 和 Emoji 的 TS 语法错误 | 随附 6.0.3 返回 TS2339 与 TS1109，来源 `ts`。连续输入后 Problems 仅保留最后提交版本对应的 JS 错误 |
| 打开文件、未打开项目文件及建议 | 默认不显示跨文件 TS2322。启用项目诊断后显示未打开 `cross.ts` 的 TS2322，并报告建议 TS6133。真实返回的 TS2322 起点为零基第 1 行第 13 个 UTF-16 单元。关闭建议后 TS2322 保留。点击 Problems 结果打开相应源文件 |
| 配置与修复 | TS5023 进入 Problems。修复配置和跨文件类型，重载后相应错误与已删除的建议清空 |
| 关闭验证、关闭根及过期工作 | 关闭 JS 验证时，JS 结果移除，TS 仍可诊断和导航。移除另一根时只清理其结果。原生夹具验证输入、卸载和重载使旧票据失效，禁用全部验证后原生定义请求仍有结果。SDK 切换的回归夹具在同一门禁执行 |
| 资源 | Windows 原生诊断夹具按 0.25 秒采样，Private Bytes 峰值 238.4 MiB，结束快照无进程。空工作台 Release 基线为 204.7 MiB，负载不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) |

## 复测

```sh
python scripts/install_tsserver.py
python scripts/install_tsserver_test_sdk.py
cargo test -p editor-core --test p08_tsserver -- --ignored --nocapture
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_10_tsdiag_workbench_test.dart test/parity_lng_10_project_workbench_test.dart test/parity_lng_10_tsserver_workbench_test.dart test/parity_lng_10_tsversion_workbench_test.dart test/workbench_paged_problems_test.dart test/core_sync_test.dart test/text_diff_test.dart)
bash init.sh
```

[真实协议与失效夹具](../../../crates/editor-core/tests/p08_tsserver.rs) · [工作台 Problems 双根夹具](../../../app/test/parity_lng_10_tsdiag_workbench_test.dart) · [工作台设置与调度](../../../app/lib/workbench/workbench_typescript_diagnostics.dart)

本地记录位于 `E:/temp/alula-429-native-final.log`、`E:/temp/alula-429-flutter-regression.log`、`E:/temp/alula-429-memory-final.json`。Linux 原生和工作台夹具随 CI 执行。macOS 桌面、ARM64 实机、同场景 Release 内存对拍和视觉像素比较待验证。
