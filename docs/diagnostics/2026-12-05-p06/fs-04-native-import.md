# FS-04 · Explorer 系统文件导入与跨窗资源拖放

Issue #88 对应 P06 FS-04 / feat-582，基线为 `4d685667`。固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。落点遵循 Explorer 的资源行，文件落到父目录，目录落到自身，空白区落到最后一个根。导入复用 Rust 文件复制和排他移动。在目标目录暂存完整副本，提交前重新核对覆盖目标。单个普通文件导入后打开副本并交还编辑器焦点。 [固定版落点](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/views/explorerViewer.ts#L1578) · [固定版导入](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/fileImportExport.ts#L395)

| 场景 | 可查结果 |
| --- | --- |
| 外部文件落在 Explorer 文件行或空白区 | 副本路径、原始 BOM 和 CRLF 字节、目标文档输入焦点。拖到编辑区则打开原路径。 |
| 外部目录落在子目录或根 | 子目录递归复制二进制和空目录。根落点可以选择复制或添加为工作区根。Escape 关闭目录选择时源和目标都保留。 |
| 同名目标 | 替换成功后逐字节回读。Escape 退出确认并回到 Explorer，确认期间没有磁盘写入。目标已变更或被打开时停止替换。 |
| 辅助窗资源 | 跨窗复制已保存字节。源标签继续持有同一个 Rust 文档，未保存文本和源磁盘字节可分别回读。 |

## 复测

```bash
node tools/vscode-parity/parity-fs-04-native-import.mjs /path/to/compiled-code-oss
node tools/vscode-parity/parity-fs-04.mjs /path/to/compiled-code-oss
cargo fmt --all -- --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_fs_04_native_import_test.dart test/parity_fs_04_test.dart test/workbench_native_resource_drop_test.dart
```

```powershell
# 构建 Rust 核心后，从 app 目录构建 Release 夹具。
flutter build windows --release --target=tool/issue88_native_probe.dart
# 回到仓库根，在 Windows 桌面使用带 pywin32 的 Python 运行。
python tools/vscode-parity/windows-fs-04-native-import.py app/build/windows/x64/runner/Release/alula_app.exe native-import-result.json
```

固定版共享夹具在 Windows 11 和 WSL2 Ubuntu 24.04 各通过 9 个场景。夹具运行固定版编译后的 Explorer 落点和 ExternalFileImport，并以真实 FileService 验证磁盘。拖放数据、对话框选择、工作区添加和编辑器焦点由夹具适配。Flutter 专项用相同 JSON 驱动原生 DropRegion 回调、真实工作台确认框和 Rust 文件服务。

Windows 11 26200 的 Release 探针通过 9 个原生检查点。独立 WinForms 窗口以 OLE FileDrop 发送真实文件和目录，键鼠驱动确认、Escape、原路径打开和回焦。跨窗场景从 Alula 辅助窗拖动标签。记录包含构建 SHA-256、源文件和目标副本的 SHA-256、焦点文档以及辅助窗保留的未保存文本。 [桌面检查记录](fs-04-native-import-windows.json)

Windows 完整 `init.sh` 通过，Flutter 2,367 项通过、6 项跳过。Rust 格式检查和 Flutter 静态检查通过。仓库 harness 为 100/100。

## 覆盖边界

导入遇到打开的同名目标会保留其工作副本并报告错误。Escape 在覆盖提示中终止这批尚未写入的导入。真实跨窗样本使用辅助编辑器标签作为源。两个独立工作台之间从 Explorer 资源行发起的拖放、Linux 和 macOS 系统指针、网络卷、拖入符号链接和超大文件取消保留复验。复制完成后的撤销超出本切片。
