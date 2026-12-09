# parity-cfg-17 受限工作区的设置求值

Issue #197。配置层在合并前依据 Code OSS 1.145.0 的设置作用域和 restricted 元数据，筛除受限模式下的工作区与目录贡献。用户、默认值和组织策略沿用现有优先级。直接打开文件夹时，该文件夹的设置作为窗口的工作区层。保存的多根工作区按资源归属叠加各目录层，信任由清单和当前全部根共同决定。

工作台启动和重新获得窗口焦点时异步加载授权。信任页提交授权后立即重算当前窗口。工作区根或清单路径改变时，以当前路径重新判定。重算复用内存中的原始设置快照，可以恢复先前被过滤的值。JSONC 仍能打开、读取和修改原始值。

## 用例与证据

| 用例 | 输入与观测 |
| --- | --- |
| parity-cfg-17-restricted-root-falls-back-to-user / trusted-root-takes-priority | 在用户、清单和左根分别将 markdown.styles 设为 user.css、workspace.css、left.css。在受限状态查询左根资源，只有用户层贡献。授予信任后，检查左根、右根和无资源查询分别取左根、清单和清单来源。 |
| parity-cfg-17-restricted-single-folder / trusted-single-folder-is-workspace | 单独打开左根。受限时返回 user.css。可信时返回 left.css，来源为工作区层。 |
| parity-cfg-17-restricted-language-overrides-fall-back-to-user / trusted-language-overrides-merge | 将普通的 editor.tabSize 和受限的 editor.unicodeHighlight.allowedCharacters 同时放入单语言与组合语言覆盖。Markdown 的普通值始终取目录层。受限时 Markdown 使用用户的字符规则，纯文本使用默认值。可信时按既有语言覆盖优先级合并。 |
| parity-cfg-17-restricted-window-setting-falls-back-to-default / trusted-window-setting-excludes-folder | 将窗口级受限设置 terminal.integrated.allowInUntrustedWorkspace 同时写入清单和左根。受限时回到默认值。可信时只接受清单层。终端功能消费此值由相应阶段验收。 |
| parity-cfg-17-trust-controls-stay-application-scoped | 在清单及左根写入 security.workspace.trust.enabled，并放入语言覆盖。可信与受限状态下都继续读取应用级默认值。 |
| parity-cfg-17 refreshes an open Settings editor on grant and revocation | 通过实际工作台命令打开 Settings 和信任页。确认授权时检查原 Settings 实例立即变更。独立存储操作撤销右根授权，窗口重新获得焦点后恢复用户层，清单和根设置内容保持原样。 |

Windows 快速基线通过，Flutter 2,628 项通过、8 项跳过。新增工作台回归在基线复现了受限时读取目录层的缺陷。修复后 Windows 专项及相邻回归 164 项通过、2 项跳过，包含 16 个共享配置场景、已配置键查询和已打开 Settings 的授权与撤销回归。

固定版为 Code OSS 1.145.0，提交 4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e。参考探针从固定版 Windows 注册表采集的库存读取测试键的默认值、作用域和 restricted 标记，再调用该提交编译后的 ConfigurationModelParser 和 Configuration，16 个共享场景通过。探针用相同原始输入按受限、授权、撤销顺序重新解析。产品的元数据生成检查从固定库存核对 135 个受限键。 [固定版配置过滤](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/configuration/common/configurationModels.ts#L430-L526) · [固定版信任切换](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/configuration/browser/configurationService.ts#L459-L495) · [固定版设置注册表证据](../2026-12-07-p07/parity-cfg-01.md)

## 复测

~~~text
node tools/vscode-parity/cfg-17-restricted-metadata.mjs --check
node tools/vscode-parity/parity-cfg-17-restricted-settings.mjs <已构建的固定 Code OSS 工作树>
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_cfg_17_restricted_settings_test.dart test/parity_cfg_17_restricted_settings_workbench_test.dart
~~~

使用共享夹具的 user、workspace 和 folders 内容分别填入用户设置、双根工作区清单的 settings 属性和各根的 .vscode/settings.json。打开 Settings，从命令面板运行「管理工作区信任」并切换授权。按用例表核对各资源和语言的值来源。 [共享夹具](../../../tools/vscode-parity/fixtures/cfg-17/restricted-settings.json)

## 完整门禁

Windows 完整门禁 Flutter 2,646 项通过、8 项跳过。Rust 工作区测试、Clippy、核心库构建及 Flutter 分析通过。 cargo fmt --check、Harness 100/100 和配置元数据对账通过。

GitNexus 全范围扫描覆盖 15 个文件和 60 个变更符号，涉及 6 条流程，风险为 HIGH。 前置分析中，作用域判断、语言覆盖合并和工作台配置快照为 HIGH。工作台启动和信任命令的回调经源码核对，覆盖由新增工作台回归和相邻回归补足。

## 资源与平台

每个窗口保留一份应用级授权快照，存储上限沿用 1 MiB、4,096 条记录。加载由启动、窗口焦点和授权提交触发。Windows 的 mem-probe 以 1 秒间隔采样 10 秒，隔离 Dart 进程树空授权和 4,096 条授权的稳态 Private Bytes 分别为 191.0 MiB 和 192.3 MiB，差值 1.3 MiB。授权文件为 216,012 字节。历史桌面 MVP 空窗口为 179.2 MiB，基线包含 Flutter 桌面运行时，隔离探针用于估计授权载入的成本。 [Windows 桌面内存基线](../../baselines/2026-10-26/README.md)

P14 ACC-08 跟踪任务、预览等消费链路。macOS 实机复验仍待执行。
