# parity-cfg-12 键盘快捷方式故障排查（Issue #212）

## 固定参考

Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 注册 `workbench.action.toggleKeybindingsLog`，开启时显示窗口输出。键盘服务先记录原始与转换后的事件，再由解析器记录候选、条件、等待下一段或命中的命令及来源。[固定版命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/keybindings/browser/keybindings.contribution.ts) · [固定版键盘服务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/keybinding/browser/keybindingService.ts) · [固定版解析器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/keybinding/common/keybindingResolver.ts)

Alula 在诊断面板显示日志，开启时保持原控件焦点。每条记录包含物理位置、逻辑键、修饰键、分派与布局转换、焦点、序列、候选总数和每条可见候选的 When 判断。命中取自通过执行检查的实际命令，前缀等待取自多段键位的现有状态。只记录按键标识和分派信息，日志保留在当前工作台窗口内。

停止后可查看最后一次记录，重新开启继续追加。日志最多保留最近 128 条，每条最多展示 12 个候选，超出的候选显示数量。关闭工作台会解除键盘监听并清空缓冲。

## 复测

1. 执行 `node tools/vscode-parity/parity-cfg-12-keybinding-troubleshooting.mjs <已构建的固定版源码目录>`。固定版原始及转换字段从键盘服务核对，命中、无候选、When 拒绝、共享前缀、完成组合键与焦点条件由实际解析器对拍，6/6 通过。
2. 构建 Rust 核心，在 `app/` 运行 `flutter test test/parity_cfg_12_keybinding_troubleshooting_test.dart`。工作台专项验证开启后焦点保留、实际命令回调、无匹配、条件、前缀、焦点迁移、停用、重新开启、返回问题视图与工作台释放。缓冲压力用例连续写入 4,096 条，最终保留第 3,968 至 4,095 条共 128 条，长字段会截断。
3. 打开文本文件，从 F1 命令面板选择「开发人员：切换键盘快捷方式故障排查」。配置一条 `editorTextFocus` 规则、一条未满足条件的规则和一条组合键。依次按命中键、无绑定键、条件未满足的键、组合键第一段和第二段。把焦点切到资源管理器后重复首个键，核对 When 改为不成立。
4. 点击「停止记录」，继续触发快捷键，核对命令正常执行和记录数量保持原值。重新开始后按一个键，核对新增记录。用「查看问题」返回问题视图。关闭工作台后再次打开，初始不采样。
5. 在 Platform Availability 的隔离 X11 会话运行原生集成测试。候选先切换两套 XKB 布局，再以德语布局下的物理 KeyY 和其他真实 XTest 键验证命中、无候选、条件、组合键、焦点与开关。[原生 Linux 测试](../../../app/integration_test/keybinding_recording_linux_test.dart)

## 本地门禁

Windows `bash init.sh` 通过，Flutter 2,801 项通过、8 项跳过。键位回归组 200 项通过，`cargo fmt --check`、`flutter analyze --no-pub` 和 harness 100/100 通过。停用时注销早期和晚期键盘观察者，关闭工作台时释放日志控制器。

Windows Release 用独立配置启动，`mem-probe` 对一个进程采样 30 秒，记录关闭时 Private Bytes 峰值 231.4 MiB、尾部稳态 212.7 MiB。仓库已登记的 W2 空窗基线分别为 204.7 / 189.9 MiB，#209 的本机采样为 229.1 / 209.9 MiB。这些数字对应不同版本的冷启动，开启日志时的内存占用以缓冲上限与压力用例核对。[W2 基线](../../baselines/2026-10-26/alula-w2-empty.md) · [#209 同机采样](parity-cfg-11-keybindings-search.md)
