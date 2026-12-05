# FS-01 · Explorer 重命名与文档身份迁移

Issue #83 对应 feat-577，基线为 main 的 5f3e5004。依赖 #73 的本地文件服务。Explorer 资源菜单、F2 和 renameFile 命令共用一个入口。

Rust 文件服务在原目录内执行排他重命名。目标已存在时，由操作系统拒绝替换。ABI 57 同步增加 Rust 导出和 Dart 绑定。磁盘操作成功后，工作台按源文件或目录前缀更新已打开文档的路径、URI 和名称。相同的 Rust 文档 ID、保存点、共享视图和撤销栈继续使用。Explorer 刷新沿用已有目录展开状态。

| 场景 | 复测结果 |
| --- | --- |
| Unicode 文件名与仅大小写变化 | 磁盘目录项、Explorer 和打开的标签显示新路径。 |
| 目录改名与打开的后代 | 两个已打开后代使用同一文档 ID 跟随目录改名。共享前缀的相邻目录及已打开文档独立保留。 |
| 冲突、非法名称、取消、提交前源消失 | 现有目标字节和文档路径保留。恢复原资源后可继续在 Explorer 操作。 |
| 脏缓冲、撤销与保存 | 改名后撤销与重做可用。保存仅写入新路径，保留 UTF-8 BOM、Emoji 和 CRLF。 |

固定版夹具运行 SHA 4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e 的编译产物。它通过适配器调用 Explorer 重命名处理器和编辑器服务的移动路径映射，并以固定版 FileService 和本地磁盘提供程序执行真实改名。它覆盖八个共享场景。Alula 的 Flutter 测试使用同一 JSON，在真实磁盘和 Rust FFI 上额外检查文档身份、脏缓冲、撤销、重做与保存字节。[Explorer 处理器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/fileActions.ts#L996-L1035) · [编辑器路径迁移](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/editor/browser/editorService.ts#L259-L318)

## 复测命令

```bash
node tools/vscode-parity/parity-fs-01-rename.mjs /path/to/compiled-code-oss
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_fs_01_rename_test.dart test/parity_fs_01_test.dart test/core_sync_test.dart test/text_diff_test.dart
```

固定版八个场景在 Windows 11 和 WSL2 Ubuntu 24.04 通过。两端初次 Flutter 专项各 42 项通过。最终 WSL2 专项含 FS-14，共 46 项通过、1 项按平台跳过。

WSL2 完整 `init.sh` 通过，Flutter 2,326 项通过、4 项跳过。Windows 的 Rust 工作区测试、核心构建、Clippy 与 Flutter 静态分析通过。Windows 全量 Flutter 记录 2,323 项通过、5 项跳过，FS-12 根目录恢复与列选择测试分别遇到临时目录占用，两个用例均在独立复跑中通过。仓库 harness 验证为 100/100。

## 覆盖边界

- Alula 使用预填现有名称的 Quick Input。固定版在 Explorer 行内输入。此切片覆盖同目录改名，文件移动和文件操作撤销留给各自的验收项。
- macOS、网络卷、原生窗口键鼠、辅助窗口同步和实际语言服务器 URI 迁移待实机复测。专项覆盖普通编辑文档。涉及活跃模态编辑器、合并结果或进行中保存时，工作台会保留原资源并提示。
