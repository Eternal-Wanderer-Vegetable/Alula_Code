# parity-lng-08-rename · 校验符号改名并预览跨文件变更

关联 #417、P08 / feat-030、LNG-08。固定版 `editor.action.rename` 以 F2 在可编辑且有提供程序的编辑器内启动，依据准备范围和占位名称打开输入。Alula 复用 QuickInput 选中初始名称，并将 `textDocument/rename` 返回的 WorkspaceEdit 交给 P04 预览。一个已确认的跨文件文本改名批次对应一组关联撤销记录。[固定版 RenameAction](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/rename/browser/rename.ts) · [LSP Rename](https://raw.githubusercontent.com/microsoft/language-server-protocol/gh-pages/_specifications/lsp/3.17/language/rename.md)

| 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 准备与输入 | F2 打开输入，核对 Range、带占位文本的 Range 和默认标识符三种准备结果。预填名称获得完整选区。服务拒绝和非法输入分别显示原因，非法值和 Esc 均未发出改名请求 |
| 别名与遮蔽 | UTF-8 协议夹具在 emoji 后定位 `alias`，预览只包含对应绑定。局部遮蔽两处只改当前文件，跨文件别名批次包含导入和两处调用，替换为 Unicode 名称 |
| 文本、磁盘和撤销 | 冷目标文件带 UTF-8 BOM 与 CRLF。预览确认后更改缓冲区并保留未保存的草稿。切到第二个标签按 Ctrl+Z 一次，恢复两个缓冲区。磁盘保留原始字节 |
| 过期、空结果与坐标失败 | 改名请求阻塞期间编辑原文档，验证 cancelRequest 和迟到响应无写入。空结果、服务端拒绝和资源操作后无法确定的 UTF-8 文本范围均保留原文，原编辑器恢复焦点 |

真实 rust-analyzer 1.97.1 的 UTF-16 协议探测确认改名返回两个文件的版本化 WorkspaceEdit，遮蔽绑定只返回所在行的两处范围，注释位置返回拒绝原因。该版本明确拒绝改名导入别名。支持别名的正向用例由 UTF-8 协议夹具复测。

## 复跑

```sh
bash scripts/build_core.sh
cargo build -p editor-core --bin async_completion_fake_lsp
(cd app && flutter test --no-pub test/parity_lng_08_rename_workbench_test.dart test/parity_lng_08_workspace_edit_test.dart test/parity_lng_08_workspace_files_test.dart)
bash init.sh
```

[工作台夹具](../../../app/test/parity_lng_08_rename_workbench_test.dart) · [本地协议子进程](../../../crates/editor-core/src/bin/async_completion_fake_lsp.rs) · [P04 文本预览接入](parity-lng-08-workspace.md) · [文件操作](parity-lng-08-files.md)

Windows 集成夹具的 mem-probe 进程树 Private Bytes 峰值为 1,229.0 MiB，包含 Flutter 编译器和测试宿主。空工作台 Release 基线为 204.7 MiB，两者运行场景不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) · 本地原始采样 E:/temp/alula-417-rename-memory.json

## N.2 回填

- 第 1–3 条。复核固定版 F2、服务端准备、名称选区和工作区改名。真实服务探测覆盖 Windows x64 的 Rust 协议返回；原生窗口、macOS 实机和其他语言服务仍待各自验证。
- 第 4 条。ABI 80 双侧握手。协议夹具核对 UTF-8 至 UTF-16 的严格范围转换、emoji、BOM、CRLF 和未保存内容。UTF-16 混合变更沿用 #416。其他编码下，资源变更后的文本范围与同一快照上的多轮文本变更在无法可靠转换时整批拒绝。
- 第 5–7 条。沿用有界请求槽、超时、版本和代次取消。非 UTF-16 转换复用有界文件读取。跨文件撤销事先校验共享预算，确保同批撤销能力。
- 第 8 条。技术设计、里程碑、对照矩阵、功能证据、进度和交接已登记。
