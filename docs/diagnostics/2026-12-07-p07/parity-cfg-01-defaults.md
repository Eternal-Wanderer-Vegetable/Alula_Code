# CFG-01 产品配置默认值

Issue #177 使用 [#176 核定清单](parity-cfg-01.md)与固定版 Code - OSS 1.145.0，commit `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。产品按完整注册键查询。点号分隔的键保留原样，语言覆盖用 `[markdown]` 等原始键查询，也可用 `getValue('editor.wordWrap', languageId: 'markdown')` 取应用覆盖后的值。缺失键在 `lookup` 返回空结果，显式 JSON `null` 仍有记录和类型。取值接口用 Dart `null` 表示上游的缺失结果。 [固定版默认配置模型](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/configuration/common/configurations.ts)

生成器从纳入范围的 1,795 个设置行生成配置表，包含 28 个随附语言覆盖。Windows 的配置模型有 1,782 个适用键，Linux 有 1,779 个。macOS 生成 1,785 个候选键，源自两端一致的快照项、固定源码的注册门控和平台差异。macOS 原生注册表尚未采集。终端 profile 的系统后缀表示应用目标，三组键同时注册。外部终端的默认命令使用固定 Windows/Linux 参考环境的快照或 macOS 源码回退值。 [终端 profile 注册](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/common/terminalPlatformConfiguration.ts) · [外部终端默认值](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/externalTerminal/node/externalTerminalService.ts)

Explorer 的文件排除、自动定位排除和文件嵌套模式通过此接口读取。现有的覆盖顺序由调用方继续负责。配置表使用编译期常量，共用跨平台相同的记录。对象和数组递归只读。查询对象型语言覆盖时只合并该设置的对象，数组整体替换。进程持有固定目录，无按查询键累积的缓存。

## 用例与实测

| 用例 | 实际证据 |
| --- | --- |
| `parity-cfg-01-registry` | Flutter 实际调用产品接口，对 Windows、Linux 的 2,333 个设置行逐项核对键、类型、默认值或缺失状态。两端分别对账 28 个随附覆盖。固定 Windows 开发桌面载入 93 个随附 manifest 后，调用固定版的 `DefaultConfiguration`，1,795 个纳入范围的键与 1 个未知键全部和快照预期一致 |
| `parity-cfg-01-values` | 布尔默认值 `explorer.compactFolders`，枚举 `explorer.sortOrder` 与随附 JS Debug 的 `debug.javascript.autoAttachFilter`，数组 `editor.rulers`，对象 `files.exclude`，以及显式空值 `git.path` |
| `parity-cfg-01-platform-defaults` | 核对三平台字体和终端 profiles，Windows/Linux 的 `editor.selectionClipboard` 门控，以及源码推导的 macOS menu、native tabs 和终端鼠标默认值。macOS 用例运行在 Dart 平台参数层 |
| `parity-cfg-01-contributions` | 固定 Windows 配置模型和 Flutter 均得到 Markdown 换行 `on`、Git Commit 标尺 `[50, 72]`、JSON 对象合并、Go 布尔 `false`、Shell Script 的 LF。Flutter 另外断言重复查询一致，调用者无法更改返回的嵌套对象、数组或联合类型 |
| `parity-cfg-01-explorer` | Git 目录和 node_modules 使用默认排除设置，对应的 `false` 覆盖可取消规则，其他排除继续生效。启用文件嵌套后，默认 TS 规则将同名 JS 文件归组 |

Windows 专项加相邻 Explorer/Search 回归 25 项通过。Windows 完整 `init.sh` 通过，Flutter 2,473 项通过、6 项跳过。`flutter analyze --no-pub`、`cargo fmt --check` 和仓库 Harness 通过。

Windows AOT 目录探针使用 `tools/mem-probe` 每秒采样，共 15 秒。相同探针程序两次运行，无读取和枚举 1,782 个键并读取首项的稳态 Private Bytes 均约 7.5 MiB。最近的 [W2 空工作台基线](../../baselines/2026-10-26/README.md)为 189.9 MiB，场景为完整应用。目录探针用于观察数据层，整机工作台增量需同场景对照。

GitNexus 提前将三个 Explorer 规则构造点判为 MEDIUM。刷新索引后的全差异判为 CRITICAL，覆盖 12 个文件和 55 条符号记录，报告包含将新增测试入口 `main` 连到不相关流程的同名关联。目录类精确影响查询为 UNKNOWN。源码回查确认三个生产读取点都从工作台的设置读取进入，专项和完整门禁覆盖此次接入。

## 复测

在仓库根目录使用 Node.js 24。CI 检查从清单到提交的 Dart 配置表是否一致。更新固定证据后可用第二条命令的 `--write` 重新生成。

```bash
node tools/vscode-parity/cfg-01-inventory.mjs --check
node tools/vscode-parity/cfg-01-defaults.mjs --check
bash scripts/build_core.sh
cd app
flutter test --reporter expanded test/parity_cfg_01_defaults_test.dart
```

参考端按 [#176 桌面采集步骤](parity-cfg-01.md#复测)运行相同 commit 和随附 manifest。复采注册表后执行上面的对账和 Flutter 用例。需要直接检查有效值时，在参考工作台的开发者工具中运行下列代码。逐键读取时沿用同一模型。

```js
const load = relative => import(new URL('../../../' + relative, location.href).href);
const { DefaultConfiguration } = await load('platform/configuration/common/configurations.js');
const { NullLogService } = await load('platform/log/common/log.js');
const defaults = new DefaultConfiguration(new NullLogService());
const model = await defaults.initialize();
console.log({
  defaultWrap: model.getValue('editor.wordWrap'),
  markdownWrap: model.override('markdown').getValue('editor.wordWrap'),
  gitPath: model.getValue('git.path'),
  missing: model.getValue('alula.parity.missing'),
});
defaults.dispose();
```
