# parity-cfg-09 when 表达式（Issue #202）

## 固定参考

使用 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的 `ContextKeyExpr.deserialize`、`evaluate` 和 `validateWhenClauses`，按用户键位读取采用的严格解析模式复验。 [上下文解析与求值](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/contextkey/common/contextkey.ts) · [用户键位入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/keybinding/common/keybindingIO.ts)

| 用例 | 复测结果 |
|---|---|
| 正则 | 转义的斜线、字符类中的斜线和右方括号、大小写、多行、dotAll、Unicode 一致。忽略 `g` 和 `y`，损坏的、引号包裹的以及分隔符未转义的正则拒绝。 |
| 比较 | 四种数值关系读取数字前缀，含小数、负数和字符串。布尔值、缺值和无数字前缀的比较为假。对数值关系取反使用反向关系，缺值仍为假。 |
| 相等、类型与缺值 | 对拍 `==`、`===`、`!=` 和 `!==`。裸布尔字面量用于真值检测，单引号内保留字符串，普通右值作为字面量。正则分别看到缺值 `undefined` 与显式 `null`。 |
| 集合 | 数组保留元素类型，映射检验自有键（false 值仍算存在）。Windows 文件 URI 忽略大小写。集合缺失时 `in` 为假，`not in` 为真。 |
| 优先级与无效项 | `&&` 先于 `||`，括号改变结合顺序。未闭合括号、悬空逻辑运算、错误的 `not in` 和正则报告解析失败。 |

Alula 保留无条件条目的空白 `when` 和既有双引号字符串写法。编译结果按命令服务保留至多 256 项，每次求值读取当前上下文。括号嵌套超过 128 层时报语法错误。用户配置出现非法语法或非字符串条件时整项跳过，键位载入仍应用其余规则。通知中心显示文件路径、JSON 数组序号、命令和条件内列号（类型错误仅定位到条目）。

## 复测

1. 执行 `node tools/vscode-parity/parity-cfg-09-context-keys.mjs <已构建的固定版源码目录>`。脚本核对参考提交和 [56 条共享输入](../../../app/test/fixtures/parity-cfg-09-context-keys.json)。Windows 上固定版 56/56 一致。
2. 从根目录构建 Rust 核心，然后在 `app/` 执行 `flutter test test/parity_cfg_09_context_keys_test.dart test/commands_test.dart test/keybindings_test.dart test/keybindings_context_collision_test.dart`。专项使用同一批输入，另验证双引号兼容及工作台调用。后者打开真实的帮助菜单，修改上下文值使菜单项隐藏、显示、再隐藏，点击可见菜单项，并发送 F9 验证命令和后备规则各自的调用。通知中心能定位第 3、4 项无效规则。按键由 Flutter 测试注入。

## 本地验证与内存采样

Windows 的 `cargo fmt --check`、完整 `bash init.sh`、`flutter analyze --no-pub` 和 harness 通过。Flutter 全量 2,720 项通过、8 项跳过，harness 100/100。Windows Release 构建成功，构建日志保留了 Cargokit 枚举 AppData 的既有警告。

`tools/mem-probe` 对 Windows Release 空工作台采样 30 秒，每秒一次，进程树 Private Bytes，稳态取尾部 40% 中位数。

| 构建 | 峰值 MiB | 稳态 MiB |
|---|---:|---:|
| [存档 W2](../../baselines/2026-10-26/alula-w2-empty.md) | 204.7 | 189.9 |
| #201 合入后的基线 | 222.4 | 212.1 |
| 本切片 | 221.5 | 206.5 |

同工作区构建的两份样本各含一个应用进程，使用独立会话文件。两个当前数值均来自一次启动级观测，存档 W2 的产品范围更小。
