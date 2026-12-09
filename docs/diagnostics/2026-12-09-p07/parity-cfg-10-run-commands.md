# parity-cfg-10 用户键位参数与 runCommands（Issue #207）

## 固定参考

Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 把普通用户键位的 `args` 整体交给命令。其中的数组和对象保留原有层级。内置 `runCommands` 接收包含 `commands` 列表的对象，验证列表后依次等待每项完成。[固定版键位分发](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/keybinding/common/abstractKeybindingService.ts) · [固定版 runCommands](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/commands/common/commands.contribution.ts)

| 子命令写法 | 参数位置 |
|---|---|
| 命令 ID 或省略 `args` 的对象 | 零个参数 |
| `"args":{"name":"value"}` 或 `"args":null` | 一个参数 |
| `"args":[1,{"name":"value"}]` | 两个参数，第二个为对象 |
| `"args":[[1,2]]` | 一个数组参数 |

空列表发出警告，错误的列表整体拒绝。未知、不可用或抛出错误的命令结束当前序列，并在通知中心标出序号与命令。已完成的命令保留结果。嵌套的 `runCommands` 自行结束并报告错误，外层继续执行。该命令通过键位或命令服务调用，遵循固定版的命令面板可见性。

## 复测

1. 执行 `node tools/vscode-parity/parity-cfg-10-run-commands.mjs <已构建的固定版源码目录>`。脚本以 [共享参数用例](../../../app/test/fixtures/parity-cfg-10-run-commands.json) 驱动固定版键位分发和注册的 `runCommands`，比较调用参数、次序及通知。9/9 通过。
2. 构建 Rust 核心，在 `app/` 运行 `flutter test test/parity_cfg_10_run_commands_test.dart test/commands_test.dart test/workbench_snippet_test.dart test/parity_cfg_10_removal_rules_test.dart test/parity_cfg_10_keybindings_reload_test.dart test/auxiliary_scroll_hold_test.dart`。工作台从真实用户文件加载 F7、F9 至 F12。F7 直接传入对象并用片段命令写入编辑器。F9 等待测试异步命令释放，再追加片段、转发嵌套数组及调用无参命令。最后检查未知命令、失败命令和空列表通知以及实际执行次数。

## 本地门禁

Windows `bash init.sh` 通过。Flutter 2,777 项通过、8 项跳过，专项 78 项通过。Rust 格式、Flutter 静态分析及 harness 均通过，harness 100/100。

Windows Release 以独立用户目录打开临时文件，向该进程的 Flutter 视图发送键消息。F7 插入 `A😀`，F8 保存。F9 用对象和数组位置参数依次追加 `BC` 并调用无参保存。F10 追加 `D` 后遇到未知命令，磁盘保持 `A😀BC`。再次按 F8 后读到 `A😀BCD`。四项磁盘读回通过，窗口退出码为 0。该 Release 的 `app.so` SHA-256 为 `827b33592b068d55289d88837ebdbfdb212ec7f5d4d59c6a3b0aad4047359dee`。构建日志包含 Cargokit 访问 AppData 的既有警告。

在独立配置下启动空工作台，`mem-probe` 每秒记录一次进程树 Private Bytes，共 30 秒。一条样本含一个应用进程，稳态取尾部 40% 的中位数。

| 构建 | 峰值 MiB | 稳态 MiB |
|---|---:|---:|
| [存档 W2](../../baselines/2026-10-26/alula-w2-empty.md) | 204.7 | 189.9 |
| #206 合入后的基线 | 229.1 | 210.4 |
| 本切片 | 230.1 | 211.6 |

近两次独立启动的单次采样相差 1.2 MiB 稳态。
