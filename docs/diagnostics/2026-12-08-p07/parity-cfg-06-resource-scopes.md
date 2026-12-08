# CFG-06 资源归属与设置作用域

Issue #182 对照 Code - OSS 1.145.0，固定提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。参考脚本使用该提交的 `Workspace.getFolder`、配置解析器、工作区作用域白名单和 `Configuration.getValue`。 [根归属](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/workspace/common/workspace.ts) · [作用域规则](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/configuration/common/configuration.ts) · [工作区层装配](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/configuration/browser/configurationService.ts)

多根工作区先按本地文件 URI 选出当前最深匹配根，再读取该根的目录层。根外或无资源查询只使用默认、用户和工作区层。直接打开文件夹时，该目录设置作为工作区层参与窗口内所有查询。固定版会在根内查询时同时公开同一配置模型的工作区和目录检查值，Alula 将该文件的来源记为工作区层。

应用、应用机器和机器作用域允许用户层。窗口作用域可以来自工作区层。资源、语言可覆盖和机器可覆盖设置还可以来自目录层。本地配置读取与 JSONC 诊断共用固定版设置元数据。检查结果的层值只列出参与求值的层。固定版的原始检查字段会显示被解析器排除的值，因此参考脚本从各层解析后的模型确认有效值来源。实际语言覆盖留给 #183。

| 用例 | 验证 |
| --- | --- |
| `parity-cfg-06-same-name-left`、`same-name-right` | 同名根以路径身份区分。带空格、`#`、`%` 和 Emoji 的 URI 在两根中分别得到 `editor.tabSize` 8 和 10。 |
| `parity-cfg-06-nested`、`root-uri`、`prefix-boundary` | 最深归属、根自身命中，及文件夹名前缀需要路径段边界。 |
| `parity-cfg-06-outside`、`no-resource`、`empty` | 多根的全局回退、空窗的用户回退，以及非本地和无效 URI 的处理。 |
| `parity-cfg-06-removed-nested`、`removed-peer` | 保留被移除根的文件和配置快照。嵌套根移除后回退到父根，同名根移除后回退到工作区。 |
| `parity-cfg-06-single-folder`、`single-folder-outside`、`single-folder-no-resource` | 直接打开一个文件夹时，根内外和无资源查询都保留工作区值与来源。 |
| 作用域和编辑器切换 | 在同一个根文件中设置资源项、窗口项和用户专属项。核对来源与回退，同时验证开启左、右、左三个编辑器后各根的 Explorer 排除规则仍各自生效。 |

## 复测

```bash
node tools/vscode-parity/parity-cfg-06.mjs /path/to/built-code-oss
node tools/vscode-parity/cfg-04-settings-schema.mjs --check /path/to/cfg-04-registry.ndjson
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_cfg_06_configuration_scopes_test.dart
```

## 实测

- 固定版 Code - OSS 共享夹具 13 项通过。CFG-04 固定版 Windows 注册表的 1,767 个设置元数据投影逐字节对账通过。
- Windows `bash init.sh --fast` 原始基线全绿，Flutter 2,506 项通过、6 项跳过。改动后专项及相邻回归 98 项通过，含 Explorer 筛选排序、自动定位、同名根操作、搜索路径筛选、真实 Rust 核心同步及 UTF-16 diff。Flutter 静态检查零问题。
- GitNexus 前置分析使用独立工作树基线 `2988a24f`。工作台设置读取为 HIGH，7 个直接调用方关联初始化和命令注册，覆盖 Explorer 刷新与搜索。Explorer 根查找为 MEDIUM，8 个直接调用方。四层配置检查为 LOW，图谱确认 `getValue` 直接调用，测试调用另以源码核对。
- 路径比较沿用项目已有的本地文件身份规则。此处在 Windows 实测 Windows 路径大小写折叠，在 macOS 未进行设备验收。
- Windows 完整门禁通过。Flutter 2522 项通过、6 项跳过。Rust 工作区测试、Clippy、核心库构建、格式检查和 Harness 100/100 均通过。
- 提交前 GitNexus 全范围变更分析覆盖 16 个文件、19 个符号与 6 条候选流程，风险为 HIGH，没有 partial 或 truncated 标记。候选流程包含新增归属函数附近的会话状态符号。
