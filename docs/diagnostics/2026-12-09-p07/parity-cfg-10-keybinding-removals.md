# parity-cfg-10 移除规则、空命令与多条绑定（Issue #206）

## 固定参考

Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 先收集 `-command`，再过滤匹配的默认规则，最后按文件顺序求值用户规则。同命令可以拥有多个键位。例外规则保留自己的条件和参数。[固定版规则解析器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/keybinding/common/keybindingResolver.ts)

移除可指定单键、序列前缀或整个命令。有 `when` 的移除规则只覆盖能证明落在其条件内的默认规则。例如默认条件 `!accessibilityHelpIsShown && !accessibleViewIsShown` 落在 `!accessibilityHelpIsShown` 内。Alula 复用条件解析器，并把移除比较的布尔展开限制为 128 个分支。超出上限的条件仍可在分发时求值。无效条件沿用 #202 的跳过和诊断行为。

显式 `"command": ""` 占据匹配的候选位置。单键让出事件，不触发命令。序列完成后结束等待并显示未绑定提示。[固定版事件分发](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/keybinding/common/abstractKeybindingService.ts)

## 复测

| 场景 | 结果 |
|---|---|
| 同命令增加两组键位，同键使用两个条件 | 新增键和默认键可用。两条件同时匹配时，后写条目胜出，并带自己的原始参数。 |
| 按键和条件移除，移除整个命令 | 精确移除相应默认规则。命令默认的其他键、相同键上的其他命令、同命令的用户绑定均可独立保留。 |
| 移除共同前缀 | `Ctrl+K` 可移除对应命令的 `Ctrl+K Ctrl+X`。同前缀的 Save All 仍能分发。 |
| 空单键、空序列、运行时删掉空命令 | 空单键与空序列不调用命令。删掉空命令后，默认 Ctrl+J 与另外两组用户键位同窗可用。 |

1. 执行 `node tools/vscode-parity/parity-cfg-10-removal-rules.mjs <已构建的固定版源码目录>`。用 [共享事件与规则](../../../app/test/fixtures/parity-cfg-10-removal-rules.json) 比较有效规则、参数和实际分发，25/25 通过。固定版脚本使用 Windows 默认目录中本切片涉及的命令。Save All 使用 Alula 的规范 ID 比较。
2. 构建 Rust 核心，在 `app/` 运行 `flutter test test/parity_cfg_10_removal_rules_test.dart test/keybindings_test.dart test/keybindings_context_collision_test.dart test/parity_cfg_09_context_keys_test.dart test/parity_cfg_09_chord_sequences_test.dart test/parity_cfg_10_keybindings_reload_test.dart test/notification_keyboard_test.dart`。工作台用实际 Flutter 键事件检查参数、编辑器条件、空序列提示和文件重载。

## 本地门禁

Windows `bash init.sh` 通过。Flutter 2,767 项通过、8 项跳过，最终关联回归 72 项通过。Rust 格式、Flutter 静态分析及 harness 均通过，harness 100/100。

Windows Release 构建通过，日志包含 Cargokit 访问 AppData 的既有警告。用独立用户目录启动工作台，向该进程的 Flutter 视图发送 Windows 键消息。F9、F10、条件空键、空序列和热重载后的面板状态共 7 项通过，退出码为 0。Ctrl+J 默认绑定恢复由工作台测试覆盖。Release 的 `app.so` SHA-256 为 `021048f1e9179669784135a0ceed2e4b902c9cd59eb7b0c80873c1ce615c2e26`。

以空工作台在独立配置目录启动，用 `mem-probe` 每秒采一次进程树 Private Bytes，共 30 秒。各样本为一个应用进程，稳态取尾部 40% 的中位数。

| 构建 | 峰值 MiB | 稳态 MiB |
|---|---:|---:|
| [存档 W2](../../baselines/2026-10-26/alula-w2-empty.md) | 204.7 | 189.9 |
| #205 合入后的基线 | 230.0 | 216.0 |
| 本切片 | 229.1 | 210.4 |

本切片的单次稳态比 #205 降低 5.6 MiB。两次采样均使用各自的空配置目录启动应用。
