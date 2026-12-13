# parity-lng-08-workspace · 多文档文本编辑预览、应用和撤销

关联 #415、P08 / feat-030、LNG-08。复用 P04 的批量编辑选择页、Multi Diff 和 Rust 原子事务。固定版在提供程序要求确认时打开预览，并将需确认编辑初始设为未选中。LSP 版本化 `documentChanges` 优先，`changes` 可表示无版本的文本编辑。[固定版批量编辑入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/bulkEdit/browser/bulkEditService.ts#L170-L206) · [固定版预览选择](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/bulkEdit/browser/preview/bulkEditPreview.ts#L153-L188) · [LSP WorkspaceEdit](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/types/workspaceEdit.md) · [P04 事务入口](../2026-11-05-p04/p04.127-workbench-bulk-edit-review-transaction-implementation.md)

工作台冻结参与编辑的打开缓冲区版本，未打开文件以磁盘快照供预览。应用时复核源版本、文件状态、内容和编码选项。只为已选且仍有效的未打开文件暂建 Rust 缓冲，提交成功后加入选项卡。失败清理暂存缓冲。变更注解的说明在预览中可见，需确认的编辑由用户选中。选择性应用保留各文档的撤销栈，用同一事务 ID 关联。应用和撤销只修改缓冲区，显式保存时写回各文件。

| 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 多根、dirty 和同文档双视图 | 左根现有的未保存草稿及左右两组同一文档均保留。右根的未打开文件可预览，确认后和左根文档一起进入原子提交，另一个未确认文件未打开 |
| 变更注解和选择 | 保留注解标识、标签、说明和确认标记。需确认编辑初始未选；手动选择后 Multi Diff 可预览。取消和直接未经确认应用不改变缓冲区 |
| 版本、重叠和只读 | 重叠范围、不匹配的打开版本、指定版本的未打开文件、只读和预览期间改写的磁盘文件都拒绝提交。左根草稿以及未被外部修改的原始字节保持一致 |
| 撤销、重做和磁盘 | 左根每次撤销或重做在两组同步显现，右根可独立撤销和重做。左根 UTF-8 BOM 和右根 UTF-16LE BOM 均保留。右根显式保存保留 CRLF 与 emoji，左根磁盘不变 |

| SHA-256 | 初始及应用后 | 显式保存后 |
|---|---|---|
| 左根 dirty.rs | `cb4b90f2fcf0d4d72665ef21c0b467b3527e07999719c6d9d3f76218dde0813e` | 同初始 |
| 右根 unopened.rs | `65e9f12b95c10846b8b331e17187f4c1b81fda982162d0cbbf89e27bcb25628f` | `e846d7cb5c307a7505fd7eb3a4293b05d8ad6142b6ee083781efcc843273a9f7` |

## 复跑

```sh
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_08_workspace_edit_test.dart test/workspace_edit_test.dart test/workspace_edit_transaction_test.dart test/workbench_bulk_edit_review_test.dart test/bulk_edit_preview_test.dart test/bulk_edit_preview_surface_test.dart test/bulk_edit_multidiff_projection_test.dart test/bulk_edit_multidiff_preview_test.dart)
bash init.sh
```

[跨根、双视图和磁盘夹具](../../../app/test/parity_lng_08_workspace_edit_test.dart) · [Rust 事务前期验收](../2026-10-30-p02/p02.7-workspace-edit-transaction.md) · [Release 内存基线](../../baselines/2026-10-26/alula-w2-empty.md)

`mem-probe` 在 Windows 对上述集成夹具采集 63 个样本，最多 9 个编译和测试进程，Private Bytes 峰值 1,113.0 MiB，采样结束后无进程。Release 空工作台基线峰值为 204.7 MiB，运行场景不同。采样及哈希记录在 `E:/temp/alula-415-workspace-edit-memory.json` 和 `E:/temp/alula-415-disk-hashes.json`。

## N.2 回填

- 第 1–3 条。核对固定版的确认默认值、版本约定及 P04 的原子文本编辑路径。Windows 工作台使用构造的 LSP 文本编辑批次复测。实际语言服务主动请求与 macOS 实机待验证。
- 第 4 条。ABI 78 沿用现有原子事务，WorkspaceEdit 入口接收 UTF-16，Emoji、CRLF 和 BOM 由夹具覆盖。
- 第 5–7 条。只冻结目标缓冲区，对未打开文件读取单文件 2 MiB、合计 8 MiB 的快照。预览取消不会暂建文档。文件创建、改名和删除由 #416 实现。
- 第 8 条。技术设计、里程碑、对照矩阵、功能证据、进度及交接已回填。
