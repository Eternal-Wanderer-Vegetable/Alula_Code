# parity-lng-16-php · PHP 内建补全、悬浮与参数提示

2026-12-15，Issue #452。固定版 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的 PHP 扩展在 `php` 文档注册补全、悬浮和参数提示。补全字符为 `>` 与 `$`，签名触发字符为 `(` 与 `,`。三个提供者受 `php.suggest.basic` 控制。PHP 可执行文件属于独立的语法验证路径。[上游注册](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/php-language-features/src/phpMain.ts) · [固定版设置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/php-language-features/package.json)

Alula 对可信本地工作区内的 PHP 文件按根启动随附 Node worker，经 ABI 108 接入既有 LSP 编辑、悬浮和参数面板。符号表保留固定上游顺序及重名条目，含 1518 个函数、35 个常量、15 个变量和 68 个关键字。文档内命名的函数和以 `$` 查询时扫描到的变量提供文本级候选。语义定义跳转、引用、类型推断、项目分析、调试及第三方 PHP LSP 属于不同能力。

| N.2 试例 | 预期与实测 |
|---|---|
| 函数、常量和变量 | `strlen`、`__FILE__`、`$_SERVER` 保留上游种类、描述与签名。补全替换 Emoji 后的 UTF-16 范围，撤销恢复缓冲区。验证本地函数、本地变量、`<?php` 特例以及 `->` 和 HTML 标签闭合的触发差异 |
| 字符串、注释、混合 HTML | 固定版对 PHP 文档使用词范围查表，三个上下文的已知名称均能显示文档。未知名称没有悬浮信息。工作台实测 PHP 文件内的 HTML 文本显示 `strlen` 文档 |
| 参数高亮 | 内外层分别解析，字符串中的逗号和已闭合子调用保持原参数索引。工作台高亮外层 `substr` 第三个参数，协议测试还验证内层 `strpos` 及未知调用 |
| 设置、可执行文件与生命周期 | 移除 worker 子进程的 PATH 依然通过协议测试。工作区为 PHP 验证设置指定不存在的可执行文件，补全、悬浮和签名仍可用。关闭和恢复 `php.suggest.basic` 后复用同一进程，关闭工作台后进程退出 |
| 对照 | 单独执行固定版注册所使用的三个提供者。7 个补全场景的数量及选定候选、7 个悬浮结果和 4 个签名结果逐项相同。重新从固定提交导出两份源表的 JSON 与提交资产哈希一致 |

文档内扫描最多 512 Ki UTF-16 code units 和 256 个本地候选，参数回溯最多 64 Ki UTF-16 code units。GitNexus 编辑前将工作区根和启动、设置重载标为 HIGH，将 Dart FFI 标为 CRITICAL。代码复用已有请求和配置消息。Windows 测试中 PHP worker 采样 18 次，Private Bytes 峰值 31.9 MiB，关窗后无 worker。历史空工作台基线包含整个 Release 应用，负载范围不同。[Windows 基线](../../baselines/2026-10-26/alula-w2-empty.md)

## 复测

~~~sh
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
node tools/vscode-parity/import-php-symbols.mjs /path/to/pinned/code-oss /tmp/php-symbols.json
node --test scripts/html-language-server/php_server.test.mjs
node scripts/html-language-server/php_server.mjs --verify
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_16_php_workbench_test.dart)
bash init.sh
~~~

Windows x64 原生协议、上游函数对照和工作台见 `E:/temp/alula-452-node-final.log`、`E:/temp/alula-452-upstream-parity.log` 及 `E:/temp/alula-452-widget-final.log`。内存样本见 `E:/temp/alula-452-memory.json`。macOS 原生应用、ARM64 实机、同负载 Release 内存与控件像素待复验。[协议测试](../../../scripts/html-language-server/php_server.test.mjs) · [工作台测试](../../../app/test/parity_lng_16_php_workbench_test.dart)
