# parity-lng-13-css · CSS、SCSS、LESS 补全与规则诊断

关联 #441、P08 / feat-030 和 LNG-13。以 Code-OSS 固定提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 为参考。复用随附的 `vscode-css-languageservice 7.0.0-next.2` 及 Node 24.22.1。ABI 103 为样式服务增加独立的工作区生命周期和资源配置入口。

| 能力 | 固定版贡献与工作台入口 |
|---|---|
| 方言补全与悬浮 | 使用 CSS、SCSS 和 LESS 对应的原生服务处理属性、值和变量。建议保留 UTF-16 编辑范围和原生文档，悬浮读取当前资源的文档与引用开关 |
| 规则诊断 | `css`、`scss`、`less` 的验证开关和 lint 严重性逐文档解析。按版本发布诊断，规则关闭、切换方言或关闭文件时清理旧结果 |
| 自定义数据 | `css.customData` 合并各工作区根、工作区清单与用户来源。各文件相对配置目录解析，无效来源在 Problems 中显示警告，其余来源和内置数据继续生效。配置变更后刷新，文件内容在下一次语言服务请求时重新核对 |
| 工作区生命周期 | 同根的三种方言复用一个样式服务进程，可与 HTML 服务同时运行。另一根按需启动独立进程。关闭根时清理进程和文档状态，解析模型缓存最多保留十份 |

[固定版样式服务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/css-language-features/server/src/cssServer.ts) · [固定版锁文件](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/css-language-features/server/package-lock.json) · [固定版自定义数据收集](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/css-language-features/client/src/customData.ts)

| N.2 夹具 | 预期与 Windows x64 实测 |
|---|---|
| CSS | `rebeccapurple` 和 `--accent` 从真实服务返回，Emoji 后的替换位置及悬浮范围与固定版一致。未知属性按配置报告警告，`--custom` 无误报，空属性值产生语法错误 |
| SCSS | 同位置含 `$accent` 建议及颜色值。未知属性设为错误，关闭 SCSS 验证时清除其错误，CSS 与 LESS 的设置独立生效 |
| LESS | 同位置含 `@accent` 建议及颜色值。忽略未知属性时保留语法错误。将已打开文档切换到 LESS 时，重新在原进程注册并收到 LESS 源诊断 |
| 数据与工作台 | 两根同时贡献属性值和悬浮说明。损坏右根文件后右根的候选消失，左根候选仍然可用，修正后候选与 Problems 刷新。采用 BOM 和 CRLF 的文件在测试中保持原字节 |
| 进程与资源 | 同根 CSS、SCSS 共用进程，HTML 另起进程，第二根独立启动。关闭工作台后两根的样式服务均退出。原生样式夹具按 0.25 秒采样，Private Bytes 峰值 76.5 MiB，结束时观测零进程。#439 原生 HTML 编辑为 70.3 MiB。[Windows 空工作台 Release 基线](../../baselines/2026-10-26/alula-w2-empty.md)为 204.7 MiB，采样负载不同 |

## 复测

```sh
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
cargo test -p editor-core --test p08_stylesheet_service --test p08_html_service -- --ignored --nocapture
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_13_css_workbench_test.dart)
bash init.sh
```

[原生多方言夹具](../../../crates/editor-core/tests/p08_stylesheet_service.rs) · [工作台双根夹具](../../../app/test/parity_lng_13_css_workbench_test.dart)

固定版与本地服务的 12 条补全和悬浮响应逐项对账，记录见 `E:/temp/alula-441-pinned-probe.log`、`E:/temp/alula-441-service-probe.log`。Windows 原生、工作台及内存记录在 `E:/temp/alula-441-native-second.log`、`E:/temp/alula-441-flutter-fourth.log`、`E:/temp/alula-441-memory.json`。Linux 原生和工作台夹具随主 CI 执行。macOS 桌面、ARM64 实机、同负载 Release 内存及所有 lint 规则的组合尚待复验。
