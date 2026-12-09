# parity-cfg-09 同键优先级与焦点上下文（Issue #203）

## 固定参考和适配

参考 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的 `KeybindingResolver` 和 Windows US 默认键位。默认规则按贡献权重排列，用户规则随后追加，同一个键从后往前选择第一个 `when` 成立的候选。使用固定版实际的解析器、求值器和分发器复验。 [固定版分发](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/keybinding/common/keybindingResolver.ts) · [贡献排序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/keybinding/common/keybindingsRegistry.ts)

| 场景 | 两端结果 |
|---|---|
| Ctrl+Enter | 正文可编辑时插入行。Merge 生效时选 Complete Merge。用户的树规则覆盖默认，较晚的输入框规则覆盖两条相交规则。 |
| F4 | Peek 单独可用时导航引用。Peek 和工作区搜索结果都可用时，搜索结果绑定胜出。 |
| 无条件规则及互斥规则 | 当前输入仅满足某一分支时执行该分支。无条件规则在没有较晚匹配时命中。 |
| 100 条同键用户规则 | 最新的匹配规则命中。都不匹配时，回到无条件用户规则或默认候选。 |

Alula 每个单键保留至多 64 条候选。溢出时优先淘汰最早的用户条件规则，保留默认贡献及最近的无条件用户回退。边界之外，已淘汰的用户规则失去分发资格。绑定到另一个键位时，Alula 的用户配置按命令替换原键位。该切片涵盖单次按键的候选选择。

键位求值使用正文、资源树和输入框各自的键盘焦点。菜单提示使用同一候选选择，执行仍通过命令启用检查。命令面板和直接执行命令使用保留的活动编辑器上下文，链接打开、大小写转换及缩进操作可从面板调用。

## 复测

1. 在仓库根执行 `node tools/vscode-parity/parity-cfg-09-keybinding-precedence.mjs <已构建的固定版源码目录>`。脚本核对提交，从项目固定 Windows 键位目录按权重读取参测命令，加入 [共享输入](../../../app/test/fixtures/parity-cfg-09-priority.json) 的用户规则，再调用固定版分发器。实测 11/11。
2. 执行 `scripts/build_core.ps1` 或 `bash scripts/build_core.sh`，在 `app/` 运行 `flutter test test/parity_cfg_09_keybinding_precedence_test.dart test/auxiliary_scroll_hold_test.dart test/keybindings_test.dart test/keybindings_context_collision_test.dart test/parity_cfg_08_keyboard_layout_test.dart test/title_bar_test.dart`。工作台测试切换正文、树和搜索输入，观察 Ctrl+C、F9、Ctrl+A 及命令调用次数。帮助菜单禁用时 F9 不执行，匹配的快捷键提示随焦点更新。切换键盘布局后，被物理键或逻辑键规则覆盖的提示按实际胜者显示。
3. 辅助窗回归通过窗口消息通道注入失焦及回焦，核对 Ctrl+S 改绑仅在正文有焦点时向所属主窗请求首个组、每次一次，并读取原文。工作台测试注入 Flutter 键盘事件，辅助窗窗口消息及 macOS 菜单使用测试通道和平台模拟。

## 本地门禁和内存

Windows 上修正首轮全量暴露的命令面板与焦点回归后，19 个测试文件定向复跑通过 235 项。重新运行完整 `bash init.sh` 后 Flutter 2,734 项通过、8 项跳过。Rust 格式、Flutter 静态分析和仓库 harness 均通过，harness 100/100。

Windows Release 空工作台使用 `tools/mem-probe` 每秒采集一次进程树 Private Bytes，共采集 30 秒。稳态为尾部 40% 中位数。每次只有一个应用进程，使用独立会话文件。

| 构建 | 峰值 MiB | 稳态 MiB |
|---|---:|---:|
| [存档 W2](../../baselines/2026-10-26/alula-w2-empty.md) | 204.7 | 189.9 |
| #202 合入后的基线 | 221.5 | 206.5 |
| 本切片 | 223.0 | 208.1 |

当前两份均为单次启动采样，稳定读数相差 1.6 MiB。存档 W2 的产品范围更小。Windows Release 编译通过，构建日志保留了 Cargokit 访问 AppData 的既有警告。
