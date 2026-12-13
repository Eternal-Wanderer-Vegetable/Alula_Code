# parity-lng-06-apply · 应用补全和附加编辑

关联 [#408](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/408)、P08 / feat-030、LNG-06。固定 Code-OSS 参考覆盖插入和替换模式、接受前后的撤销边界、附加编辑、片段插入及接受后命令。[补全应用](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/suggest/browser/suggestController.ts#L308-L475) · [插入与替换范围](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/suggest/browser/suggestController.ts#L573-L589) · [提交字符](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/suggest/browser/suggestCommitCharacters.ts) · [LSP Completion](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/language/completion.md)

工作台验证建议会话、写入前文档版本和 UTF-16 范围，将主编辑、附加编辑和提交字符一次写入 Rust，登记一条撤销记录。普通范围直接使用，插入与替换范围按当前语言设置选择。源文档修改后，带协议范围的候选重新请求或拒绝应用旧版本。片段占位符按附加编辑的偏移重新定位。提交字符可由键盘事件或普通单字符文本输入触发。存在同一字符时沿用已有字符，事务被拒绝时按普通输入保留一个字符。当前补全接受入口适用于单光标，可编辑、当前版本且无输入法组合的文档。

ABI 72 同步传回提供候选的语言会话代次，接受后才把命令送回该语言服务。服务须在握手中声明相应命令。旧代次、旧文档版本和未声明的命令在发送前拒绝。主编辑和附加编辑需无交叠，全文不跨 FFI 读取。单候选最多接受 64 个附加编辑，事务的插入和删除合计最多 64 Ki UTF-16 单元，接受后命令复用有界补全请求队列。

| 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 普通范围、插入和替换 | 插入保留后缀，替换覆盖后缀。UTF-8 假服务的双范围和附加范围正确转换到 UTF-16 |
| 自动导入和嵌套片段 | 正文与导入一起写入，Tab 依次选择外层、内层与后续占位符，最后定位到提交字符之后。一条撤销恢复全文和光标 |
| 提交字符和冲突 | 普通键盘和 Flutter 文本输入各触发一次，原有分号不重复。范围交叠时未写入导入或主文本；直接输入的分号只出现一次 |
| 过期、只读与多光标 | 旧回调、多光标下之前的候选和只读文档写入均拒绝，原文与命令计数符合预期。代理对中间的范围拒绝 |
| 命令与保存 | 真实子进程先收到 `didChange` 再收到一次已声明的命令与参数。Rust 原生夹具拒绝旧版本、旧代次与未声明命令。保存字节保留 UTF-8 BOM、CRLF 和 emoji |

## 复跑

```sh
cargo test -p editor-core --test p08_completion_apply --test p08_suggest_completion
cargo build -p editor-core --bin async_completion_fake_lsp
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_06_apply_workbench_test.dart test/parity_lng_06_words_workbench_test.dart test/parity_lng_06_suggest_workbench_test.dart)
bash init.sh
```

[原生协议夹具](../../../crates/editor-core/tests/p08_completion_apply.rs) · [工作台夹具](../../../app/test/parity_lng_06_apply_workbench_test.dart) · [Release 内存基线](../../baselines/2026-10-26/alula-w2-empty.md)

Windows 原生夹具按 0.10 秒采样，共 12 个样本，最多 2 个进程，Private Bytes 峰值与尾部中位均为 2.75 MiB。仓库 Release 空工作台基线为峰值 204.7 MiB、尾部中位 189.9 MiB，采样对象和场景不同。原始样本位于 `E:/temp/alula-408-apply-memory.json`。

## N.2 回填

- 第 1–3 条。固定上游、真实子进程协议和 Flutter 工作台复测入口已登记。Windows x64 本地实测，Linux 托管 CI 见 PR，macOS 实机和真实语言服务端的组合命令待复验。
- 第 4 条。Rust 和 Dart 同步切换 ABI 72，固定 UTF-8 服务下的 UTF-16 范围及 BOM、CRLF、emoji 读写均有断言。
- 第 5–7 条。附加编辑、事务负载和命令队列有上限。重叠、过期版本与代次变更均有拒绝路径。
- 第 8 条。技术设计、里程碑、对照矩阵、功能证据、进度和交接已回填。
