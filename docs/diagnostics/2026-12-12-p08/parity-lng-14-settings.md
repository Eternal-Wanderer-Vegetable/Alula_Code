# parity-lng-14-settings · 动态 Settings 与工作区 JSONC 架构

关联 #446、P08 / feat-030 和 LNG-14。固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，延续 #180 的设置清单和平台证据。原生校验使用锁定的 `vscode-json-languageservice 6.0.0-next.4`。

| 固定版贡献 | Alula 入口 |
|---|---|
| 用户、工作区与文件夹架构 | 使用当前平台的设置默认值和已采集元数据生成作用域架构。工作台将架构交给 JSONC 服务，按来源和扩展注册版本隔离。设置语言覆盖只纳入允许按语言配置的属性 |
| 配置贡献与 Profile | 读取当前 Profile 中已启用且版本匹配的本地扩展 `contributes.configuration`。已有设置注册优先，配置档案目录发生变更后刷新打开的设置架构。活动 Profile 切换后根据新档案重新注册 |
| 多根工作区文档 | 为 `settings` 使用工作区作用域，并注册 `folders`、`extensions`、`tasks`、`launch` 等兄弟段的基础结构。各段的属性适用各自的架构，任务、调试和包文件的专属子架构由 #447 承接 |
| 诊断与编辑 | 原生服务校验结构、类型、范围和枚举，工作台提供作用域、弃用、档案共有设置与未知设置信息。同一文档版本和 UTF-16 范围的重复诊断使用当前设置编辑器的行。局部补全沿用 Quick Input，原生服务提供嵌套位置的候选 |

[设置架构注册](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/configuration/browser/configurationService.ts#L1180-L1323) · [配置贡献与工作区各段](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/api/common/configurationExtensionPoint.ts#L379-L482) · [语言覆盖](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/configuration/common/configurationRegistry.ts#L977-L1010)

| N.2 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 用户、配置贡献及诊断去重 | 启用夹具扩展后，原生服务给出两个枚举值，报告数值上限和无效枚举。Problems 只保留一条上限诊断。停用扩展后，该架构的诊断清除。弃用和未知配置提示沿用设置编辑器证据 |
| 工作区及兄弟段 | `settings.editor.tabSize`、建议扩展数组、任务版本、调试配置数组各产生独立类型诊断。任务中的同名 editor 键保持自己的语义。文件夹对象给出 `"name"` 候选 |
| 双根、语言覆盖与 Profile | 第一根的窗口级键有作用域信息，语言覆盖中的无效枚举有原生诊断。切换到第二根后显示该根自己的错误，合法的语言覆盖清洁。切换 Profile 后，原档案工作区服务关闭，新档案缺少原扩展的枚举与范围 |
| 保存、内存与生命周期 | 编辑保存使用 UTF-16 位置，磁盘回读确认 Emoji、BOM、CRLF、注释和未知键保持。Windows 工作进程使用模块目录作为当前目录，通过初始化 URI 访问工作区，档案切换后旧目录可清理。扩展动态配置上限为 256 键及 128 KiB，JSON 配置传输上限 2 MiB。两根工作台夹具期间用 `mem-probe tree` 采样 18 次，原生 JSON 工作进程合计 Private Bytes 峰值 187.3 MiB，结束时观察到零进程。Windows 空工作台 Release 基线峰值 204.7 MiB，采样范围与负载不同。[基线](../../baselines/2026-10-26/alula-w2-empty.md) |

## 复测

```sh
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_14_settings_workbench_test.dart test/parity_cfg_04_settings_json_test.dart test/parity_cfg_04_settings_schema_test.dart test/parity_cfg_15_shared_profile_setting_test.dart test/parity_lng_14_json_workbench_test.dart test/parity_lng_14_remote_workbench_test.dart)
bash init.sh
```

Windows 原生工作台夹具、档案目录清理回归和资源采样见 `E:/temp/alula-446-settings-fixture.log`、`E:/temp/alula-446-cwd-targeted.log` 和 `E:/temp/alula-446-memory.json`，P07 和普通 JSON 回归见 `E:/temp/alula-446-targeted-third.log`。平台键集沿用 CFG-01，额外架构元数据主要来自 Windows 运行时注册表，部分 Linux 专有键采用固定版来源；macOS 额外运行时元数据、原生桌面和同负载 Release 采样待复验。[#180 证据](../2026-12-08-p07/parity-cfg-04-settings-schema.md) · [原生工作台夹具](../../../app/test/parity_lng_14_settings_workbench_test.dart)
