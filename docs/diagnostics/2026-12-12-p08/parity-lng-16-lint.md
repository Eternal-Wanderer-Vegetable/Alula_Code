# parity-lng-16-lint · PHP CLI 语法验证

2026-12-15，Issue #453，固定版 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。上游 PHP 验证在文档打开、配置改变后启动。默认保存时校验磁盘文件，或在 `onType` 模式下防抖 250 毫秒并通过标准输入校验 UTF-8 缓冲区。需要可信工作区，以工作区首根作为工作目录及相对可执行文件的解析基准。使用工作区级、用户级可执行路径，均未设置时从 PATH 选择 PHP。工作区信任限制和设置定义来自固定版扩展。[上游验证入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/php-language-features/src/features/validationProvider.ts) · [上游设置与信任声明](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/php-language-features/package.json)

ABI 109 委托已有 Rust 进程监督器运行 `php -l -n -d display_errors=On -d log_errors=Off`。保存模式追加 `-f` 和绝对文件名。Problems 使用 PHP 窗口所有者、文件 URI、缓冲区版本和行范围。PHP 报告的一基行号转换为零基整行 UTF-16 范围。可执行文件路径、验证模式及启用设置热更新。

| N.2 试例 | 预期与实测 |
|---|---|
| 磁盘打开、导航与保存 | Windows 的 PHP 8.6.0 CLI 校验带中文、空格、Emoji、BOM 和 CRLF 的路径及文件。打开时 Problems 显示第 3 行错误。选择该行时保留 UTF-16 列，修复保存后清空。连续保存最终以最新结果为准 |
| 缓冲区验证 | 切换 `onType` 后，未保存错误进入 Problems，磁盘字节保持原样。修复缓冲区或禁用验证都移除 PHP 标记。Rust 测试跨 64 Ki UTF-16 边界读取 Emoji 与 CRLF |
| 受限工作区、无环境、无效路径 | 受限工作区跳过外部验证。PATH 查找要求绝对目录。无 PHP 或指定不存在的可执行文件后进入设置的动作指向 `php.validate.executablePath` |
| 长请求、替换和关窗 | 慢速夹具让派生进程持有管道。新编辑可以取消并替换请求，超时后清理进程树及显示重试动作，关闭工作台再次清理。Rust 测试覆盖票据失效、窗口所有者失效和子进程管道回收 |

每窗口串行运行，重复请求按文档合并。子进程超时为 5 秒，输入上限为 1 Mi UTF-16 code units，单管道输出最多 64 KiB，单次解析最多 64 个诊断。工作台原生 PHP 验证覆盖已命名的本地文件。Windows 可执行路径使用原生 `.exe` 或 `.com`。GitNexus 将保存和语法刷新入口评为 CRITICAL，工作区生命周期与设置重载评为 HIGH。验证在保存或编辑完成后调度，通过 Dart 后台 isolate 调用 Rust。

## 复测

~~~sh
php -n -v
cargo test -p editor-core --lib php
rustc --edition 2021 tools/vscode-parity/fixtures/php-lint-slow-cli.rs -o /tmp/alula-slow-php
bash scripts/build_core.sh
(
  cd app
  ALULA_TEST_PHP="$(command -v php)" ALULA_TEST_PHP_LINT_FIXTURE=/tmp/alula-slow-php \
    flutter test --no-pub test/parity_lng_16_php_lint_workbench_test.dart
)
bash init.sh
~~~

Windows 使用 `build_core.ps1`，将上述两变量设置为实际 `php.exe` 与夹具 `.exe` 路径。实测解释器为 PHP 8.6.0 CLI NTS Visual C++ 2026 x64。官方 ZIP 的 SHA-256 为 `d4783fffe1f4ab072600daff1622a7a2df936957a787a338c59e3dbd4d846d98`。[PHP CLI 选项](https://www.php.net/manual/en/features.commandline.options.php)

原始版本与 Rust 试验记录见 `E:/temp/alula-453-php-version.log` 和 `E:/temp/alula-453-php-native.log`。Windows 工作台及进程采样证据见 `E:/temp/alula-453-widget-final.log` 和 `E:/temp/alula-453-memory.json`。Linux/macOS 原生桌面的真实 PHP CLI、ARM64 实机和同负载 Release 内存待复验。Windows 进程树共采样 78 次。真实 PHP 7 个样本的 Private Bytes 峰值 6.1 MiB，慢速夹具 71 个样本的峰值 2.6 MiB。测试结束后未观察到相应进程。历史空工作台数据记录的是整个 Release 应用。[工作台试例](../../../app/test/parity_lng_16_php_lint_workbench_test.dart) · [慢进程夹具](../../../tools/vscode-parity/fixtures/php-lint-slow-cli.rs) · [历史 Windows 基线](../../baselines/2026-10-26/alula-w2-empty.md)
