# parity-cfg-09 多段 chord 的等待、超时与取消（Issue #204）

## 固定参考和分发规则

使用 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的 `KeybindingResolver` 与 `AbstractKeybindingService`。每一键对已按下的完整前缀重新读取上下文，选择最后一个匹配的候选。较晚的单键规则可以截断共享前缀，较短的完整键位也可以在下一段等待之前胜出。 [固定版候选查找](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/keybinding/common/keybindingResolver.ts) · [固定版等待状态](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/keybinding/common/abstractKeybindingService.ts)

| 场景 | 复测 |
|---|---|
| F7 F8、F7 F8 F9、F7 F8 F10 | 两段和三段均能完成。共享前缀跟随当前 when，完全相同的序列按用户顺序消歧。菜单显示当前能分发的完整序列。 |
| 等待及超时 | 第一键显示等待第二键，后续键显示等待下一键。每次继续等待时重置五秒期限，超时清除提示和前缀。 |
| 错误键和 Escape | 错误后继键只结束本次序列并显示未绑定提示。Escape 结束等待，已绑定的 Escape Escape 仍按有效序列分发。 |
| 焦点和窗口生命周期 | 主窗和辅助窗分开保存等待状态。在工作台焦点转移或原生失焦时清除前缀，窗口关闭释放计时器。恢复后正文输入和 Ctrl+S 可用。 |

固定版以 500 毫秒轮询检查失焦和五秒期限。Alula 采用一次性五秒计时器，并由窗口立即处理失焦。普通错误提示另有十秒期限，复用当前窗口的计时器。前缀只持有已按下的键，长度受已配置序列约束。相同序列沿用每键候选数上限。

## 复测

1. 执行 `node tools/vscode-parity/parity-cfg-09-chord-sequences.mjs <已构建的固定版源码目录>`。脚本核对参考提交，重放 [共享输入](../../../app/test/fixtures/parity-cfg-09-chord-sequences.json) 的八组候选，并用模拟时钟驱动固定版等待和取消路径。八组结果，以及等待提示、错误键、Escape、失焦和超时的观测均通过。
2. 从项目根构建 Rust 核心。在 `app/` 运行 `flutter test test/parity_cfg_09_chord_sequences_test.dart test/keybindings_test.dart test/parity_cfg_08_keyboard_layout_test.dart test/parity_cfg_09_keybinding_precedence_test.dart test/zen_mode_test.dart test/auxiliary_scroll_hold_test.dart test/open_editors_view_test.dart`。专项 163 项通过，实际键位事件由 Flutter 测试注入。主窗检测命令调用、状态、菜单内容及保存后的磁盘文本，辅助窗涵盖三段后进入按住状态，并检查松键与失焦退出。

## 本地门禁和内存

Windows 完整 `bash init.sh` 通过，Flutter 2,744 项通过、8 项跳过。Rust 格式、Flutter 静态分析、harness 和固定版脚本均通过，harness 100/100。

Windows Release 空工作台用 `tools/mem-probe` 采集 30 秒，每秒一次，口径为进程树 Private Bytes。各样本只有一个应用进程，稳态取尾部 40% 的中位数。

| 构建 | 峰值 MiB | 稳态 MiB |
|---|---:|---:|
| [存档 W2](../../baselines/2026-10-26/alula-w2-empty.md) | 204.7 | 189.9 |
| #203 合入后的基线 | 223.0 | 208.1 |
| 本切片 | 224.3 | 209.3 |

两份当前读数均为单次独立会话的启动采样，稳态相差 1.2 MiB。存档 W2 的产品范围更小。Windows Release 编译通过，日志保留了 Cargokit 访问 AppData 的既有警告。
