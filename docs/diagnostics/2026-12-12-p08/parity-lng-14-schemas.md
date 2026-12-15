# parity-lng-14-schemas · tasks、launch 与包清单架构

关联 #447、P08 / feat-030 和 LNG-14。固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。随附 JavaScript 调试贡献来自产品清单锁定的 `ms-vscode.js-debug 1.140.0`，归档 SHA-256 与固定版一致。导出程序使用固定版架构注册例程，产物包含任务 v1/v2 定义、19 个调试变体、平台覆盖及文件匹配。

| 固定版贡献 | Alula 入口 |
|---|---|
| 任务与调试 | 工作区根的 `.vscode/tasks.json`、`.vscode/launch.json` 和活动档案的用户任务文件接入原生 JSONC。工作区文档的 `tasks` 和 `launch` 复用同一架构。显示嵌套参数、输入、平台字段、任务与调试配置的文档和候选 |
| 动态配置贡献 | 按活动 Profile 读取启用且版本相符的 `taskDefinitions` 与 `debuggers.configurationAttributes`。调整档案目录后重新注册。已有随附类型保留注册优先级 |
| npm 与 Bower | 沿用固定版的 `package.json`、`bower.json` 基名和 SchemaStore 地址。远程读取遵循下载开关、信任与缓存重验，显式关联可为指定 URI 提供本地或内联架构 |
| 编辑与生命周期 | 原生 JSON 服务提供校验、补全、悬浮和格式化。任务及调试执行由 P11 承接，动态命令由 LNG-20 承接 |

[固定版路径匹配和用户任务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/configuration-editing/package.json#L113-L137) · [任务架构与刷新](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/tasks/browser/task.contribution.ts#L411-L462) · [调试架构组合](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/debug/browser/debugAdapterManager.ts#L164-L222) · [固定版包清单关联](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/npm/package.json#L340-L350)

| N.2 试例 | 预期与 Windows x64 实测 |
|---|---|
| 工作区与用户任务 | 有效的 shell 和平台覆盖通过，非法 Windows command 定位到值。档案启用本地任务贡献后补全 `"ready"`、`"done"`，停用后撤回；任务文档悬浮定位 Windows 覆盖说明 |
| 调试配置 | 固定版随附 Node 调试变体与平台字段通过。动态调试贡献为 `programPath` 提供文档与枚举，报告无效路径值和 Windows `cwd` 的类型错误。档案停用会撤回候选 |
| 工作区兄弟段与同名文件 | `.code-workspace` 两个兄弟段使用与独立配置文件一致的架构。项目其他目录的同名 `tasks.json` 与 `launch.json` 沿用普通 JSONC |
| 包清单 | 控制夹具用固定 URI 的内联内容验证匹配、脚本文档与无效脚本值。实际原生 JSON 服务从 SchemaStore 按包清单文件名匹配，报告数字包名及布尔脚本值，分别定位第 2 与第 4 行。下载实测 npm 48,180 字节、Bower 4,598 字节。[npm 架构](https://www.schemastore.org/package) · [Bower 架构](https://www.schemastore.org/bower) |
| 编辑、内存和进程 | 修正后诊断清除，格式化在缓冲区生效，显式保存保留 UTF-8 BOM、CRLF 和 Emoji。六个工作台场景中原生工作进程有 36 次采样，Private Bytes 峰值 106.5 MiB，结束时观察到零进程。Windows 空工作台 Release 基线峰值 204.7 MiB，采样范围与负载不同。[基线](../../baselines/2026-10-26/alula-w2-empty.md) |

## 复测

```sh
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
node --test scripts/html-language-server/configuration_schemas.test.mjs scripts/html-language-server/json_remote_schema.test.mjs
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_14_config_schemas_workbench_test.dart test/parity_lng_14_settings_workbench_test.dart)
bash init.sh
```

架构重建使用 [导出程序](../../../tools/vscode-parity/export-lng-14-config-schemas.mjs)、编译过的固定版 Code-OSS 工作树和发布的 VSIX。重建字节相等，SHA-256 为 `7c776a57f018005663f9f9814e1cdbea25bc1cefaae025f09e0ed8723efaf3fe`。[架构产物](../../../scripts/html-language-server/configuration_schema_data.json) · [调试扩展发布](https://github.com/microsoft/vscode-js-debug/releases/tag/v1.140.0)

Windows 工作台和原生采样见 `E:/temp/alula-447-config-fixture.log` 与 `E:/temp/alula-447-memory.json`，原生架构和公开地址证据见 `E:/temp/alula-447-node-first.log`、`E:/temp/alula-447-public-package.log` 与 `E:/temp/alula-447-public-package-lsp.log`。CI 使用受控内容。macOS 原生桌面、ARM64 实机、同负载 Release 内存与跨根复合调试配置名称的运行验证待复验。[工作台夹具](../../../app/test/parity_lng_14_config_schemas_workbench_test.dart) · [架构夹具](../../../scripts/html-language-server/configuration_schemas.test.mjs)
