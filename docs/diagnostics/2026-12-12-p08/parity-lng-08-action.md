# parity-lng-08-action · 快速修复、重构与源代码操作

关联 #418、P08 / feat-030、LNG-08。代码操作沿用固定版的 quickfix、refactor 与 source 分类。快速修复使用 Ctrl+.（macOS 为 Cmd+.），重构使用 Ctrl+Shift+R，源代码操作可从命令面板发起。当前诊断范围可从编辑器灯泡打开菜单。菜单为首选项添加标记并显示禁用原因，支持按需解析。用户确认 WorkspaceEdit 后，根据提交后的版本和原提供程序代次向服务端发出已声明的命令。[固定版命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/codeAction/browser/codeActionCommands.ts) · [固定版灯泡](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/codeAction/browser/lightBulbWidget.ts) · [LSP Code Action](https://raw.githubusercontent.com/microsoft/language-server-protocol/gh-pages/_specifications/lsp/3.17/language/codeAction.md)

| 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 灯泡、选区与诊断 | 通过光标位置旁的灯泡打开菜单。UTF-8 子进程收到 emoji 之后的正确字节位置，以及对应诊断的区间、来源、编号和服务端 data。首选项显示标记，禁用项说明原因且无法调用解析 |
| 快捷键及种类 | Ctrl+. 只列快速修复，Ctrl+Shift+R 只列重构。通过主命令面板选择源代码操作，核对请求的 source kind，以及只有命令的结果可执行一次 |
| 预览与执行顺序 | 拒绝预览保留缓冲原文，服务端没有收到后续命令。确认预览后，协议记录先出现 didChange，再出现命令，并且命令读取到修改后的文档。原磁盘字节保留 |
| 异常与取消 | 解析拒绝时没有编辑或命令。后续命令拒绝时保留已提交的编辑、显示具体原因。延迟列表期间改动文档会发送取消，迟到结果没有打开菜单或覆盖草稿 |

Windows x64 实际 rust-analyzer 1.97.1 为 emoji 后选中的 Rust 表达式返回延迟解析的重构。通过 ABI 81 解析出版本化编辑并在独立夹具应用后，`cargo check --offline` 通过。本地协议夹具负责复测首选、禁用及后续命令失败等确定性分支。

## 复跑

```sh
bash scripts/build_core.sh
cargo build -p editor-core --bin async_completion_fake_lsp
(cd app && flutter test --no-pub test/parity_lng_08_code_action_workbench_test.dart test/parity_lng_08_workspace_edit_test.dart test/parity_lng_08_workspace_files_test.dart test/parity_lng_05_request_cancel_workbench_test.dart)
bash init.sh
```

[工作台夹具](../../../app/test/parity_lng_08_code_action_workbench_test.dart) · [协议子进程](../../../crates/editor-core/src/bin/async_completion_fake_lsp.rs) · [文本工作区编辑](parity-lng-08-workspace.md) · [混合工作区编辑](parity-lng-08-files.md)

Windows 集成夹具的 mem-probe 进程树 Private Bytes 峰值为 1,260.3 MiB，包括 Flutter 编译器和测试宿主。空工作台 Release 基线为 204.7 MiB，两者运行场景不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) · 本地原始采样 E:/temp/alula-418-memory.json

## N.2 回填

- 第 1–3 条。Windows x64 核对固定版入口、kind、首选项、禁用说明和工作区预览。自动灯泡取当前诊断及语言作用域设置，无诊断的操作仍可通过快捷键或命令面板调用。macOS 实机和其他真实语言服务待各自验证。
- 第 4 条。ABI 81 双侧握手。原生服务协商位置编码，FFI 的编辑范围使用 UTF-16。UTF-8 夹具复测 emoji 和诊断 data，实际 rust-analyzer 复测版本化编辑。
- 第 5–7 条。复用已有并发槽、超时、版本和代次隔离。单次列表最多 128 个动作及 1 MiB 序列化动作，单项最多 256 KiB；诊断 data 缓存与诊断版本共同更新。命令只在成功确认编辑后发送一次。独立的服务端反向 `workspace/applyEdit` 请求尚待接入。
- 第 8 条。技术设计、里程碑、对照矩阵、功能证据、进度和交接已登记。
