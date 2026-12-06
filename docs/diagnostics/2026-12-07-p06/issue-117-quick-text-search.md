# Issue #117 Quick Text Search 选择器

通过 Quick Access 的 `%` 或命令面板打开快速搜索。用同一文件范围和忽略配置调起真实搜索，未保存缓冲优先于该文件的磁盘版本。每个选择器最多显示 30 个文件，每个文件最多 10 个具体匹配。键盘移动临时预览匹配，接受打开目标，Escape 恢复先前编辑器。转完整 Search 会按原字面查询、大小写和默认排除设置重新执行。

共享文件夹具在固定版 Windows 桌面验证前缀、Unicode 预览、键盘接受、改词、Escape 和 Search 转入。Alula 通过真实 ripgrep 和 workbench 验证 UTF-16 选区，并用真实挂起的 Node 子进程验证改词及 Escape 时退出。修正临时文档换出时 minimap 的延迟读取，复验及时丢弃旧文档采样。WSL2 相关专项 25 项通过。

## 复测

```powershell
python tools/vscode-parity/parity-src-11-quick-text.py E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub -j 1 test/parity_src_11_quick_text_test.dart test/quick_input_async_test.dart test/parity_src_07_test.dart test/operation_notifications_test.dart
```

Windows Dart AOT 夹具使用 40 个文件及实际 ripgrep，通过 `mem-probe watch --duration 12 --interval 1` 采样。全量搜索 500 个命中的进程树 Private Bytes 峰值 / 稳态为 16.3 / 15.3 MiB。快速选择的 30 文件及单个 Rust 文档预览工作量为 17.1 / 15.7 MiB。该夹具覆盖搜索进程、文件分组和文档采样，Windows 完整工作台使用单独基线。 [空工作区基线](../../baselines/2026-10-26/alula-w2-empty.md)

Windows `bash init.sh` 全绿，Flutter 2464 项通过、6 项跳过。固定版原生对照在 Windows，Alula 专项还在 WSL2 运行。选择器轻量预览受现有全文搜索预算约束。原生 macOS、更多配置组合和交互外观待采证。 [固定版提供程序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/search/browser/quickTextSearch/textSearchQuickAccess.ts)
