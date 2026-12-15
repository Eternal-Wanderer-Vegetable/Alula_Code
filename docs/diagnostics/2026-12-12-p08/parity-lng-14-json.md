# parity-lng-14-json · JSON、JSONC 和本地 schema

关联 #444、P08 / feat-030 和 LNG-14。固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 与随附的 `vscode-json-languageservice 6.0.0-next.4`。ABI 104 为 JSON 和 JSONC 提供按工作区根复用的原生服务，沿用版本化补全、悬浮、诊断和格式化通道。

| 固定版贡献 | Alula 入口 |
|---|---|
| 文件匹配与语言模式 | 沿用文件关联、语言状态栏和手动切换。JSON 与 JSONC 共用进程，模式变化重新打开语言文档，使诊断立即使用新方言 |
| schema 来源 | 文档内 `$schema`、用户及工作区的 `json.schemas`、文件夹匹配、内联 schema 与相对 `$ref`。多个匹配的 schema 由原生服务组合。读取当前工作区和配置明确关联的本地 schema 路径 |
| 诊断、补全和悬浮 | 原生 JSON/JSONC 语法及 schema 诊断通过 Problems 映射到原文 UTF-16 范围，并提供枚举项和属性说明。P07 的配置文档继续由现有设置能力提供专属补全和诊断 |
| 格式化 | `vscode.json-language-features` 支持文档和选区，读取 `json.format.enable` 与 `json.format.keepLines`，沿用编辑器缩进、选区和保存事务 |
| 本地变更与生命周期 | 监听已读取的 schema 文件所在目录，合并变更事件并按顺序重解析显式及组合 schema。配置、版本或会话变化时丢弃旧结果。模型缓存上限 10，配置关联上限 32，文件上限 64，资源缓存满 128 项时清空原生 schema 句柄。关闭工作区回收监听和进程 |

[固定版 JSON 客户端](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/json-language-features/client/src/jsonClient.ts#L954) · [固定版 JSON 服务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/json-language-features/server/src/jsonServer.ts#L358)

| N.2 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 相同输入、两种方言 | 同一含 Emoji 和 CRLF 的输入在 JSON 报注释与尾逗号错误，JSONC 允许注释并报告尾逗号警告。必填属性、枚举、悬浮与格式化位置逐项匹配固定版。工作台切换模式后更新现有文档诊断 |
| 本地引用与刷新 | `./modes.json` 提供枚举与说明。多个文件匹配规则组合并尊重排除项。引用环返回可用结果，缺失文件标记 `$schema` 值，文件创建后更新诊断。修改依赖文件可刷新显式和组合 schema 及后台文档 |
| 双根、格式和磁盘 | 两根的同名 schema 独立解析，文件关联使 `.localdata` 按 JSONC 打开。文档和选区格式化由原生服务返回。显式保存的字节保留 BOM 与 CRLF，关根后两进程均停止 |
| 缓存和资源 | 132 个不同组合资源及首个资源在缓存轮换后仍有完整补全。原生进程树每 0.25 秒采样，Private Bytes 峰值 72.1 MiB，结束时观测零进程。[Windows 空工作台 Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) 为 204.7 MiB，负载不同 |

## 复测

```sh
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
cargo test -p editor-core --test p08_json_service -- --ignored --nocapture
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_14_json_workbench_test.dart test/parity_cfg_04_settings_json_test.dart test/parity_cfg_04_settings_schema_test.dart test/core_sync_test.dart)
bash init.sh
```

[原生协议夹具](../../../crates/editor-core/tests/p08_json_service.rs) · [双根工作台夹具](../../../app/test/parity_lng_14_json_workbench_test.dart) · [P07 设置交接](../2026-12-12-p07/p07-stage-exit.md)

固定版和 Windows 解包布局各通过 13 项同输入协议对拍，记录见 `E:/temp/alula-444-pinned-probe.log`、`E:/temp/alula-444-bundle.log` 和 `E:/temp/alula-444-parity.log`。原生回归、工作台、缓存及进程记录见 `E:/temp/alula-444-native-final.log`、`E:/temp/alula-444-targeted-third.log`、`E:/temp/alula-444-schema-cache.log` 和 `E:/temp/alula-444-memory-final.json`。Linux 夹具由主 CI 运行。macOS 桌面、ARM64 实机和同负载 Release 内存待复验。远程 schema 下载与缓存在下一独立切片验收。
