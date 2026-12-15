# parity-lng-13-cssedit · 样式格式化和颜色编辑

关联 #443、P08 / feat-030 和 LNG-13。固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 与 `vscode-css-languageservice 7.0.0-next.2`。沿用 ABI 103 的样式服务、格式化事务与文档颜色通道。

| 上游贡献 | Alula 入口与设置 |
|---|---|
| CSS、SCSS、LESS 格式化 | `textDocument/formatting` 和 `textDocument/rangeFormatting` 调用当前方言的原生 `format`。格式器 ID 对应 `vscode.css-language-features`，支持默认格式器和现有显式格式化入口 |
| 格式器配置 | `<language>.format.enable` 控制可用性。当前资源的 `newlineBetweenSelectors`、`newlineBetweenRules`、`spaceAroundSelectorSeparator`、`braceStyle`、`preserveNewLines`、`maxPreserveNewLines` 随现有样式设置通知同步。请求沿用编辑器缩进及 `files` 格式化选项 |
| 颜色发现和表示 | `textDocument/documentColor` 使用当前样式树查找颜色。`textDocument/colorPresentation` 返回原生表示与原文位置。工作台复用已有色块、拾色器、取消与原子编辑 |

[固定参考配置与格式请求](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/css-language-features/client/src/cssClient.ts#L137) · [固定参考格式和颜色协议](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/css-language-features/server/src/cssServer.ts#L270)

| N.2 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 格式化文档及选区 | 三方言保持注释和 Unicode，根据资源设置应用 `collapse` 或 `expand`，按两空格缩进。SCSS、LESS 格式化嵌套。选区格式化更改目标原文，保留两侧内容及映射后的选区。一次撤销恢复原文 |
| 色块和表示 | 三方言均通过原生范围显示半透明色。固定版每种方言返回八项表示。CSS、LESS 的半透明 `rgba` 可替换为 `#22334480`，SCSS 的 `#1234` 可替换为 `#11223344`。取消拾色保留原文，应用更新该单个颜色范围，一次撤销恢复 |
| 设置和过期结果 | 资源设置禁用和启用后，文档格式器的命令上下文随之更新。格式化期间输入的文本与光标得到保留。明确保存后比较字节，包括 UTF-8 BOM 和 CRLF |
| 原生进程与采样 | 原生夹具关闭会话后返回无活动服务。每 0.25 秒采样 Private Bytes 峰值 86.1 MiB，结束时观测零进程。对照 #442 样式导航夹具峰值 85.5 MiB 与 [Windows 空工作台 Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) 204.7 MiB，工作负载不同 |

## 复测

```sh
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
cargo test -p editor-core --test p08_stylesheet_service --test p08_html_service -- --ignored --nocapture
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_13_cssedit_workbench_test.dart)
bash init.sh
```

[原生协议夹具](../../../crates/editor-core/tests/p08_stylesheet_service.rs) · [工作台夹具](../../../app/test/parity_lng_13_cssedit_workbench_test.dart)

固定版与 Alula 逐方言比较 15 项响应。格式化比较实际应用文本，颜色比较范围、通道、候选和替换文本。记录见 `E:/temp/alula-443-pinned-probe.log`、`E:/temp/alula-443-native-probe.log`、`E:/temp/alula-443-parity.log`。原生、工作台和采样结果见 `E:/temp/alula-443-native-tests.log`、`E:/temp/alula-443-targeted-second.log` 与 `E:/temp/alula-443-memory.json`。Linux 同夹具由主 CI 执行。macOS 桌面、ARM64 实机、同负载 Release 内存和拾色器视觉对拍待复验。
