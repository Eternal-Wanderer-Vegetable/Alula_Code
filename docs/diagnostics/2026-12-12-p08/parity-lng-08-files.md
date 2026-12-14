# parity-lng-08-files · WorkspaceEdit 文件操作及失败回滚

关联 #416、P08 / feat-030、LNG-08。固定版工作区编辑按 `documentChanges` 顺序消费文本编辑与资源操作。资源操作接受覆盖或跳过选项，回滚依赖各个文件操作的逆操作。Alula 在混合批次的确认界面按同样的顺序列出资源及注解，复用现有文本编辑规划器和 Rust 原子缓冲区事务。[LSP WorkspaceEdit](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/types/workspaceEdit.md) · [固定版文件编辑](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/bulkEdit/browser/bulkFileEdits.ts) · [P08 文本编辑前置](parity-lng-08-workspace.md)

ABI 79 接入 Rust 文件操作日志。创建、覆盖、改名和删除都记录可逆的文件移动，等待文本事务完成后再发布标签路径和编辑结果。用户确认期间核对工作区、文件状态和相关文档版本。失败说明原始步骤，逆操作按反序执行，回滚受阻时保留暂存文件并给出路径。最近四次文件批次可通过命令面板撤销或重做，编辑器中的相关历史帧也支持 Ctrl+Z。已打开的已修改文档可带着草稿改名；需要删除或覆盖其内容的情况会被拒绝。

| 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 创建、编辑、改名、再编辑 | 两根工作区中先创建深层文件并写入缓冲区，再将 dirty 文件从左根移动到右根并编辑。文件树更新，打开标签与 Rust 文档 ID 保持对应。改名后的磁盘保留原有字节，文本编辑留在缓冲区 |
| 覆盖与跳过 | 独立核对已存在目标的创建和改名跳过、显式覆盖、删除及不存在时跳过。原生夹具还验证递归删除和非递归拒绝 |
| 拒绝、工作区变化与失败定位 | 确认界面提供注解和顺序。拒绝后无文件变动；确认期间外部创建目标使批次失效。第三步非法文本范围触发回滚，恢复前两步的路径与字节。尝试删除 dirty 文件也会回滚 |
| 撤销和重做 | Ctrl+Z 恢复文件树、被覆盖和删除的字节以及原文档的未保存草稿。重做复现文件和文本变化。原生测试验证外部编辑后的撤销拒绝，并检查越界资源和失败后的文件内容 |

## 复跑

```sh
cargo test -p editor-workspace --test resource_edit
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_08_workspace_files_test.dart test/parity_lng_08_workspace_edit_test.dart test/workspace_edit_transaction_test.dart test/workbench_bulk_edit_review_test.dart)
bash init.sh
```

[文件、草稿、标签与历史夹具](../../../app/test/parity_lng_08_workspace_files_test.dart) · [原生顺序与回滚夹具](../../../crates/editor-workspace/tests/resource_edit.rs) · [Release 内存基线](../../baselines/2026-10-26/alula-w2-empty.md)

Windows `mem-probe` 采样的集成夹具进程树 Private Bytes 峰值为 1,211.2 MiB，包含 Flutter 编译器与测试宿主。空工作台 Release 基线为 204.7 MiB，运行场景不同。原始采样在 `E:/temp/alula-416-resource-workbench-memory.json`。

## N.2 回填

- 第 1–3 条。核对固定版的混合顺序、覆盖和跳过约定。当前使用实际本地文件系统及内部构造的 LSP 批次，未复测实际语言服务发起的混合请求和 macOS 实机。
- 第 4 条。ABI 79 双侧握手；沿用 UTF-16 文本规划，文件路径走工作区边界校验。覆盖 emoji、未保存内容和原始字节。
- 第 5–7 条。日志采用同卷移动，复用有界缓冲区与撤销预算。临时日志由工作台保留并在历史淘汰时释放。跨卷移动、进程崩溃后的恢复需要独立验收。
- 第 8 条。技术设计、里程碑、对照矩阵、功能证据、进度和交接已回填。
