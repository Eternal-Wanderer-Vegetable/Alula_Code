# Issue #115 全局搜索替换预览

从全局搜索展开替换文本。匹配行、文件行和搜索栏分别预览单条、单文件和全部可见结果。编辑选择、预览差异和确认共用 `WorkspaceEdit` 与原有编辑计划。分页结果仍支持单条预览，完整文件或全部预览需要先缩小搜索范围。确认方案对应本切片的预览结束，实际保存及撤销由 #116 交付。

使用相同夹具对照固定版的全局搜索替换器，在 Windows 和 WSL2 验证捕获组重排、跨行、Emoji 后的 UTF-16 位置、字面和正则保留大小写。实际 ripgrep 的输出经 Alula 计划器验证单条和全部替换文本。工作台测试包含带 BOM 的磁盘文件和未保存缓冲，分别取消三种预览后逐字节检查磁盘、逐字符检查缓冲。确认会显示所选计划的替换数。

## 复测

```powershell
node tools/vscode-parity/parity-src-09-replace.mjs E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub -j 1 test/parity_src_09_replace_test.dart test/find_replace_undo_test.dart test/bulk_edit_preview_surface_test.dart test/workspace_edit_test.dart test/parity_src_07_test.dart test/parity_src_06_test.dart
```

Windows `bash init.sh` 全绿，Flutter 2462 项通过、6 项跳过。Windows 专项 4 项通过，WSL2 专项 78 项通过。文件内容和生成的替换文本均有 8 Mi UTF-16 单元预算，替换计划由可取消的限时隔离线程生成。不能复验精确位置的结果会提示重查。仅有匹配行的 Git grep 回退和 Dart 正则无法验证的 PCRE2 特性需要改用可复验的查询。macOS 原生窗口待采证。 [固定版替换文本生成](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/search/common/replace.ts)

Windows 用 `mem-probe watch --duration 12 --interval 1` 比较持有 100 条命中的 Dart AOT 基线与反复计划 100 个文件的候选流程。进程树 Private Bytes 峰值 / 稳态分别为 7.5 / 7.5 MiB 和 46.9 / 46.9 MiB。测量涵盖快照和隔离线程，有别于原生窗口负载。 [原生空工作区基线](../../baselines/2026-10-26/alula-w2-empty.md)
