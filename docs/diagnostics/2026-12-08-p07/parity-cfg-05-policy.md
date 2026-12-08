# CFG-05 受管理的配置策略

Issue #184 对照 Code - OSS 1.145.0，固定提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。策略名称取自该版 Windows、Linux 桌面注册表快照与 CFG-01 纳入清单的交集，共 10 个键。固定版先求普通和语言配置，再用策略整体替换受管理键。结构化配置编辑在写入前检查该键是否受策略管理。 [固定版配置求值](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/configuration/common/configurationModels.ts#L949-L962) · [固定版写入检查](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/configuration/common/configurationEditing.ts#L510-L514)

| 平台 | Alula Code 的输入与查询来源 |
| --- | --- |
| Windows | `HKLM\Software\Policies\AlulaCode` 优先，随后是 `HKCU\Software\Policies\AlulaCode`。以策略名读取注册表值，返回实际命中的分支。布尔值使用 DWORD，数值使用 DWORD 或 QWORD，文本使用字符串或多字符串。 |
| Linux | `/etc/alula-code/policy.json`。文件是以策略名为键的 UTF-8 JSON 对象，查询返回文件路径。对象型设置可直接给对象，也可给含 JSON 对象的字符串。 |
| macOS | 使用 `com.alula.alula-app` 管理域，读取 CoreFoundation 标为 forced 的受管理偏好设置，查询返回管理域。普通用户偏好不会产生锁定。 |

上表使用 Alula Code 自己的注册表名称、系统文件路径和 bundle ID。输入机制对照固定版的 Windows 注册表、Linux 系统策略文件和 macOS managed preferences。已删除策略或无效输入在下次读取时回到适用的低层值。策略值和层级检查不会修改源设置；受管理的结构化写入在落盘前返回策略名和来源。配置查询按需读取，没有后台轮询。 [固定版原生输入选择](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/code/electron-main/main.ts#L221-L231)

| 用例 | 复测内容 |
| --- | --- |
| `parity-cfg-05-policy` 固定版共享夹具 | `dictation.model` 同时有用户、工作区、目录、语言块和策略输入。该键固定版作用域为窗口，语言块和多根目录值按作用域排除。另为语言键 `editor.tabSize` 注入模型层策略，单独核对策略高于有效语言覆盖，以及撤销后回到目录语言值。 |
| `parity-cfg-05-policy` 写入命令 | 受管理键的普通写入和单键语言路径写入均返回锁定原因，文件字节保持原样。普通键可保存，撤销策略后受管理键恢复可编辑。 |
| `parity-cfg-05-policy` Windows | 在隔离 HKCU 路径使用真实注册表 API。覆盖 Unicode 文本、多字符串、显式 false、改值、类型错误和撤销。 |
| `parity-cfg-05-policy` Linux | 在独立临时路径使用真实文件，覆盖对象、原子替换、类型错误、无效 JSON、删除和未注册键。 |
| `parity-cfg-05-policy` macOS | 用独立偏好域写入普通值，断言无策略来源和锁定。正向验收需要由配置描述文件在测试管理域下部署 `DictationModel`，随后撤销并复查有效值、管理域和锁定原因。 |

## 复测

```bash
node tools/vscode-parity/parity-cfg-05-policy.mjs /path/to/built-code-oss
bash scripts/build_core.sh
cd app
flutter test --no-pub --reporter expanded test/parity_cfg_05_policy_test.dart test/parity_cfg_05_configuration_layers_test.dart test/parity_cfg_06_configuration_scopes_test.dart test/parity_cfg_06_language_overrides_test.dart
flutter analyze --no-pub
```

Windows 可为第一条命令追加 `--windows-registry`，用固定版编译的 `@vscode/policy-watcher` 读取隔离的 HKCU 夹具。每次变更后重新启动读取器采集初始快照。

## 实测

- Windows 基线 `47c3305a` 的 `bash init.sh --fast` 通过，Flutter 2,544 项通过、6 项跳过。
- 固定版对拍覆盖十个策略注册名、策略更新、撤销和语言覆盖顺序。CFG-05 四层读取与 CFG-06 的 13 项资源作用域、21 项语言覆盖共享夹具复跑通过。
- 固定版 Windows 注册表五份快照与 Alula 读取一致。初值、改值、错误类型、恢复和删值均已验证。Alula 专项与相邻回归 106 项通过、2 项跨平台跳过，包含写入锁定、实际 Rust FFI 和 UTF-16 diff。Flutter 静态检查零问题。
- Windows 完整 `bash init.sh` 通过，Flutter 2,548 项通过、8 项跳过。Rust 测试、Clippy、核心库构建、`cargo fmt --check` 以及仓库 Harness 100/100 均通过。
- GitNexus 绑定 `alula-issue-184` 独立工作树。工作区配置入口为 MEDIUM，设置结构化写入入口为 LOW。检查结果类型的 UNKNOWN 已补查调用点。Explorer 设置采集为 HIGH，其函数体保留，沿用被调用的工作区求值器。
