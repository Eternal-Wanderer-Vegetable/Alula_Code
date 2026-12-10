# CFG-15 将单项设置应用于所有档案（#227）

固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。

| 对账项 | 固定参考 | Alula |
| --- | --- | --- |
| 设置行操作 | [settingsTree.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/settingsTree.ts#L2296-L2306) | 用户设置的行菜单显示「将此设置应用于所有配置档案」及勾选状态。应用程序范围的设置和工作区目标不显示此操作。 |
| 启用与取消 | [ApplySettingToAllProfilesAction](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/settingsTree.ts#L2858-L2898) | 启用时在默认档案的 `settings.json` 一次发布键列表和当前用户值。取消时移除列表项，默认文件中的该设置保留共享期间的值。命名档案按原文件恢复自己的值。 |
| 有效值和写入 | [ApplicationConfiguration](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/configuration/browser/configuration.ts#L130-L159) · [ConfigurationEditing](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/configuration/common/configurationEditing.ts#L630-L640) | 共享键的用户值取自默认档案。行内修改、重置和行内打开 JSON 都定位到默认文件。两个档案各自的语言覆盖顺序、工作区与策略优先级保持原有规则。 |
| JSON 提示 | [preferencesRenderers.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/preferencesRenderers.ts#L633-L646) | 命名档案 JSON 仍可编辑。属于共享键的条目在 Problems 标记为信息，并说明当前使用默认档案中的值。 |

## 复测

1. 在 A、B 和默认档案分别为 `editor.fontSize` 写 21、27 和 15，为 `editor.tabSize` 写 3、6 和 9。A 用户设置行启用字体大小共享，检查默认 JSON 中的共享列表、值 21、BOM、CRLF 和注释。
2. 在 B 使用设置行把字体大小改为 31。核对默认 JSON 的写入和 B 文件字节，再从该行打开默认 JSON。外部保存值 33 后，同窗口热更新。
3. 重新挂载默认、A 和 B 工作台。默认和 A 读到 33，来源指向默认档案。A 取消共享后分别读到 A 的 21、B 的 27，默认仍为 33。三个档案的 Tab 大小各自生效。
4. 对账共享键的对象覆盖、相同语言组合在两个文件中的不同顺序、默认值缺失后的工作区优先级、异常列表和 JSON 命名档案提示。

固定参考的 Profiles 配置服务套件通过 20 项。Alula 的档案、设置行菜单、配置层、过滤和实时读取专项测试通过 61 项。

Windows 桌面集成复测 2 项通过。构建核心后在 `app/` 执行 `flutter test --no-pub -d windows --reporter expanded integration_test/profile_settings_desktop_test.dart`，复测调用工作台实际 Settings 组件和文件系统监听，并用独立的临时档案文件。测试运行器注入输入事件。

Windows Release 使用真实窗口与系统快捷键保存，验证七个独立进程。以 workbench.localHistory.enabled 为共享键，初始 A 不生成历史，A/B 共享启用后生成快照。默认文件热更新后，已打开的 B、重新启动的 B 和默认档案都停止生成快照。取消共享后 A 保持关闭、B 恢复创建快照，两份命名档案的设置文件保留原字节。

Windows Release 以每秒 1 个样本采集 30 秒。Private 启动峰值/稳态分别为空工作台默认档案 234.2/223.7 MiB、含一个共享键的命名档案 232.6/217.6 MiB。[W2 空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md) 为 204.7/189.9 MiB，#226 同口径为空工作台默认档案 234.7/213.9 MiB。

全量门禁 `bash init.sh` 通过，Flutter 2,836 通过、8 跳过。Rust 格式、Flutter 静态分析及 harness 校验通过。
