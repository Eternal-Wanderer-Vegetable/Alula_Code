# CFG-01 固定版设置清单

Issue #176 的参考为 [Code - OSS 1.145.0，commit 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e)，Git tree 为 `1eda2e0b7d26792acb7ded9945676df13e36c18b`。清单汇合 [P00 原子贡献索引](../2026-10-27-p00/atomic-contributions.md) 与 Windows 和 Linux X11 的桌面注册表。两端各加载 93 份随附 manifest，其中 90 份来自固定 Git tree，3 份来自 `product.json` 声明并校验 SHA-256 的 VSIX。采集目录只包含 manifest 和可用的本地化清单。

## 清单与范围

[逐键清单](cfg-01-inventory.ndjson) 首行记录参考版本和统计，每个后续行由 `kind + key` 唯一标识。设置行保留源码声明、各平台实际注册和可见状态、类型或上游联合模式、声明及有效默认值、作用域、标签、弃用信息、工作区限制和策略。覆盖行保留作用于语言或普通键的默认值和来源。每个平台证据包含快照文件和行号。源码声明包含固定路径、行号、Git blob 和 P00 注册 ID。来自外部 VSIX 的设置还带有包版本、摘要及包内 manifest 路径。

| 判定 | 行数 | 依据 |
| --- | ---: | --- |
| 纳入 | 1,823 | 1,785 个桌面可见设置、10 个经源码确认的系统专用设置、28 个生效的默认覆盖 |
| 排除 | 539 | 524 行外接 AI、14 行构建排除的测试扩展配置、1 行 Web 专用 Issue Reporter |
| 未决 | 5 | Sync store、扩展市场产品配置和隐藏 diff 实验的条件尚未取证 |
| 总计 | 2,367 | 2,333 个设置行和 34 个覆盖行 |

排除依据见 [docs/10 §1.2](../../10-VSCode无插件全功能复刻总计划.md#12-不需要插件的准确口径) 与 [固定版扩展打包规则](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/build/lib/extensions.ts#L318-L326)。Chat、Copilot 及其专用语言覆盖适用 EX-01。普通搜索、源代码管理、联机账户设置和通用宿主按实际贡献纳入。显式的工作区信任限制只描述上游元数据。

| 未决键 | 条件与证据 |
| --- | --- |
| `settingsSync.ignoredExtensions`、`settingsSync.ignoredSettings` | P00 有源码声明。Code - OSS 参考产品未配置 Sync store，两端快照均无注册 |
| `extensions.gallery.authProvider`、`extensions.gallery.serviceUrl` | 两端快照的隐藏注册表均有记录。需要结合具体产品的 Gallery 配置取证 |
| `diffEditor.experimental.verifyDiffSampleRate` | 两端快照均为隐藏实验设置。公开可用性尚未确认 |

Windows 快照包含 2,130 个设置和 32 个生效覆盖。Linux 快照包含 2,128 个设置和 32 个生效覆盖。合并后 34 行存在平台差异或固定源码平台门控，135 个设置带工作区限制，165 个带弃用信息。这些诊断计数包含各判定类别。macOS 快照缺席，所有该主机的运行时状态保留 `unobserved`。已确认的源码适用平台在 `platform.applicablePlatforms` 记录。该字段为空时，可按各主机实测状态判断，未测主机仍待验证。终端配置键的系统后缀描述应用目标，注册表可在一个系统上同时声明多个系统的键。

## parity-cfg-01 用例

运行 `node tools/vscode-parity/cfg-01-inventory.mjs --check`。断言在 [用例文件](cfg-01-cases.json)，CI 执行同一命令。

| 用例 | 实际证据 |
| --- | --- |
| `parity-cfg-01-duplicate` | 六个 `scm.diffDecorations*` 在源码中各有两个声明，桌面注册表每个平台每键只有一条。基准断言 `scm.diffDecorations = "all"` |
| `parity-cfg-01-language` | `[markdown]` 的 `editor.wordWrap` 为 `on`，来源为 `vscode.markdown-language-features`。普通 `editor.wordWrap` 为 `off`。对账同时核对每个已观察语言覆盖与同名注册设置的有效默认值 |
| `parity-cfg-01-platform` | Windows 的 `editor.fontFamily` 为 Consolas 组合，Linux 为 Droid Sans Mono 组合。`editor.selectionClipboard` 仅在 Linux 可见，`window.nativeTabs` 的 macOS 门控由固定源码确认 |
| `parity-cfg-01-restricted` | `terminal.integrated.shellIntegration.enabled` 带受限标志，`security.workspace.trust.enabled` 带 `workspaceTrust` 标签 |
| `parity-cfg-01-metadata` | `git.path` 的作用域为 machine。上游 `git.githubAuthentication` 的弃用信息存在，类型缺失与默认值 `null` 均保留。两端各八个无根类型声明由具体键的记录解释 |
| `parity-cfg-01-source` | `debug.javascript.autoAttachFilter` 来自固定的 `ms-vscode.js-debug@1.140.0`，双方观察到该包贡献的全部 13 个设置 |
| `parity-cfg-01-scope` | 普通 `search.smartCase` 纳入。Copilot 的 `github.copilot.chat.backgroundAgent.enabled` 和 API 测试扩展的 `[abcLang]` 覆盖排除 |

## 复测

在 Alula 根目录使用 Node.js 24。离线对账读取 P00 索引与两份快照。CI 对比每个键及元数据，新增、删除、重复和漂移给出具体键。若证据有意更新，先复查对应来源，再用 `--write` 更新清单并执行 `--check`。

复采使用 [P00 固定版开发桌面构建步骤](../2026-10-27-p00/reference-acquisition.md)。将三个 VSIX 下载到独立目录，再用 Python 3.11+ 校验并复制 manifest。

```bash
gh release download v1.1.3 -R microsoft/vscode-js-debug-companion -p '*.vsix' -D ./vsix
gh release download v1.140.0 -R microsoft/vscode-js-debug -p '*.vsix' -D ./vsix
gh release download v1.0.11 -R microsoft/vscode-js-profile-visualizer -p '*.vsix' -D ./vsix
python tools/vscode-parity/prepare-cfg-01.py /path/to/code-oss ./vsix ./cfg-01-manifests
```

用固定版开发桌面启动器运行，附加 `--builtin-extensions-dir=<独立 manifest 目录>`、`--user-data-dir=<临时配置目录>`、`--extensions-dir=<空目录>`、`--skip-welcome` 和 `--remote-debugging-port=9280`。Linux 采集在 WSL Ubuntu 24.04 的 Xvfb 上进行。保持端口在回环地址。主机准备后执行以下命令，输出名按采集平台选择。

```bash
node tools/vscode-parity/capture-cfg-01.mjs --source /path/to/code-oss --port 9280 \
  --output docs/diagnostics/2026-12-07-p07/cfg-01-win32.ndjson
node tools/vscode-parity/cfg-01-inventory.mjs --write
node tools/vscode-parity/cfg-01-inventory.mjs --check
```

设置读取接口由 #177 接续。P07 的阶段状态以 docs/03 为准。

## 门禁结果

- Windows 完成 `cargo fmt --check`、Rust workspace tests、Clippy、核心库构建和 `flutter analyze`。`bash init.sh --fast` 的 Flutter 全量为 2,466 通过、6 跳过、1 失败。失败为既有 `Git changes list opens resources without staging on Space`，专项复跑同样在 `widget_test.dart:3456` 报 `Bad state: No element`。
- Windows 快照重采与提交快照的 SHA-256 完全相同。逐键检查使用临时副本验证默认值漂移、类型缺失、重复注册和语言覆盖不一致分别报出 `editor.fontFamily`、`security.workspace.trust.enabled`、`git.path` 和 `[markdown]`。恢复原证据后核对退出 0。
- GitNexus 全差异报告为 critical。按文件查询时，独立脚本局部 `git` 被关联到 Rust 和 Dart 流程。回查声明、引用和暂存路径，三支新增脚本由验收命令或 CI 直接启动，暂存范围无 `app/` 和 `crates/`。
