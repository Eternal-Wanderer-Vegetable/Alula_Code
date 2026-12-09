# parity-cfg-10 用户键位 JSONC 和运行时重载（Issue #205）

## 固定参考

Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 从活动用户键位文件宽容解析 JSONC。损坏条目之前可恢复的记录仍参与分发。文件不存在、不可读或根无法解析为数组时使用默认键位。文件修改在 50 毫秒后合并读取。[固定版文件监听与读取](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/keybinding/browser/keybindingService.ts) · [固定版条目读取](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/keybinding/common/keybindingIO.ts)

Alula 复用现有配置监听处理工作台保存和外部文件事件。表更新一次后，菜单和分发共同使用新表，正在等待的多段快捷键结束。辅助窗独立订阅同一用户文件。新变更作废旧读入结果，关闭窗口取消事件订阅和等待中的计时器。损坏的 `when` 沿用 #202 的规则诊断与跳过行为。

## 复测

| 输入或操作 | 核对项 |
|---|---|
| BOM、CRLF、注释、尾逗号、包含 URL 的参数 | 有效条目能分发，字符串里的斜线保留。 |
| 部分记录非法、数组缺右括号、末条目截断、成员缺逗号 | 可恢复条目生效，坏记录跳过。截断的 `when` 有条目诊断。 |
| 根损坏、文件删除和重建 | 损坏根和缺失文件回退默认键位，重建后读入新键位。 |
| 编辑 Keys JSON 并按 Ctrl+S | 保存前菜单仍为 Ctrl+J。磁盘保存 JSONC 原文本，菜单与分发随后都变为 F9。 |
| 同目录原子替换，接着连续写入 F11 和 F12 | 替换后只分发 F10，连续写入后菜单和按键反映 F12。 |
| 辅助窗就地改键、主窗关闭期间再次写盘 | 辅助窗接收新键位，旧键停止调用原命令。主窗关闭后挂起回调不会应用到已销毁的窗口。 |

1. 执行 `node tools/vscode-parity/parity-cfg-10-keybindings-jsonc.mjs <已构建的固定版源码目录>`。用 [共享 JSONC 输入](../../../app/test/fixtures/parity-cfg-10-keybindings-jsonc.json) 比较固定版实际解析器和键位条目读取后的有效表与命令参数，11/11 通过。
2. 构建 Rust 核心。在 `app/` 运行 `flutter test test/parity_cfg_10_keybindings_reload_test.dart test/auxiliary_scroll_hold_test.dart test/parity_cfg_07_configuration_reload_test.dart test/parity_cfg_08_keyboard_layout_test.dart test/workbench_preference_modal_routes_test.dart`。专项从 Flutter 键事件进入真实工作台分发，用磁盘文件和菜单标签核对运行结果。
3. Windows Release 使用独立用户目录打开临时文本文件。修改独立目录下的 `.alula/keybindings.json`，用 Windows 键盘事件发送 F9、F10、F11、F12、F7 和 Ctrl+J，再读取同一会话的面板布局。九次按键结果符合预期，文件更新后立即发出 Windows 关闭事件，进程退出码为 0。该构建的 `app.so` SHA-256 为 `c0b2e8be76b5931992fc1c6ffa4f4d04ba5af2d3beed32b5d250b78525b9d635`。

## 本地门禁

Windows `bash init.sh` 通过。Flutter 2,757 项通过、8 项跳过。`cargo fmt --check`、`flutter analyze --no-pub` 及 harness 通过，harness 100/100。包含文件监听释放在内的 Windows 关联回归通过 352 项。

Windows Release 构建通过，日志包含 Cargokit 访问 AppData 的既有警告。独立配置下启动空工作台，以 `mem-probe` 每秒采一次进程树 Private Bytes，共 30 秒。每个样本为一个应用进程，稳态取尾部 40% 的中位数。

| 构建 | 峰值 MiB | 稳态 MiB |
|---|---:|---:|
| [存档 W2](../../baselines/2026-10-26/alula-w2-empty.md) | 204.7 | 189.9 |
| #204 合入后的基线 | 224.3 | 209.3 |
| 本切片 | 230.0 | 216.0 |

与 #204 的单次读数相比，稳态增加 6.7 MiB。两次读取来自不同配置目录的独立启动。
