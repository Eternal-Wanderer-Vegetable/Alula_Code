# Issue #116 全局替换提交与撤销

确认替换时，工作台核对计划所用的缓冲版本、文件路径身份和保存选项。P02 文档事务生成更改，编码、BOM 和行尾由 Rust 保存函数处理。每个文件先写到暂存目录，再由核心的校验式原子替换在发布前比较预览时捕获的磁盘字节。打开的脏缓冲与选中替换一同保存，失败时仍可编辑原缓冲。结果面板列出已保存路径和失败原因。重试只处理尚未成功的文件，仍使用已确认的版本和字节校验。

实际六文件夹具在 Windows 和 WSL2 覆盖正常文件、已有未保存文本的打开文件、只读文件、确认时磁盘变化、确认时缓冲版本变化、提交后发生的外部写入。解除只读后重试能完成该文件。撤销恢复成功路径的原始 BOM、CRLF 和 Unicode 字节以及原先未保存的编辑，发生新外部写入的路径保留外部内容。既有 #115 取消回归继续核对磁盘和缓冲。

固定版 `ReplaceService` 在 Windows 和 WSL2 以临时真实文件和注入批量编辑、保存服务复验先批量编辑再逐文件保存、脏缓冲落盘、部分失败、重试及 `UndoRedoService` 的模型撤销。固定版模型撤销后磁盘需要保存确认，Alula 搜索栏的显式撤销同时校验并恢复磁盘字节。 [固定版替换路径](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/search/browser/replaceService.ts)

## 复测

```powershell
node tools/vscode-parity/parity-src-10-commit.mjs E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub -j 1 test/parity_src_10_commit_test.dart test/parity_src_09_replace_test.dart test/workspace_edit_transaction_test.dart test/workspace_edit_test.dart test/parity_src_04_test.dart
```

Windows `bash init.sh` 全绿，Flutter 2463 项通过、6 项跳过。WSL2 专项 11 项通过。当前工作台保留最近一次确认的替换记录。源字节和已发布字节各受 16 MiB 总预算约束。多文件是逐文件发布，跨文件故障会留下可核对的部分结果。字节校验位于原子重命名前，覆盖确认后和准备阶段的外部写入。操作系统尚无跨进程比较并重命名的统一接口，校验到重命名间的极短窗口仍存在。原生 macOS 待采证。

Windows 用 `mem-probe watch --duration 12 --interval 1` 在同一 600 KiB 夹具比较 P02 普通文档保存和带字节校验的替换及撤销。AOT 进程 Private Bytes 峰值 / 稳态分别为 33.0 / 13.6 MiB 和 37.6 / 17.0 MiB。该测量覆盖 Rust 动态库及暂存路径。 [原生空工作区基线](../../baselines/2026-10-26/alula-w2-empty.md)
