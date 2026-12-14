# parity-lng-09-save · 输入时格式化与保存参与者

关联 #420、P08 / feat-030、LNG-09。ABI 83 支持 LSP 公布的输入触发字符、输入后位置和自动代码操作上下文。保存复用文档的原子写入入口。顺序为行尾空白处理、源代码操作及其已公布命令、格式化、末尾换行和落盘。一次保存产生的编辑共享一个撤销边界，用户原始键入独立保留。[固定版输入格式化](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/format/browser/formatActions.ts) · [固定版保存参与者](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/codeEditor/browser/saveParticipants.ts) · [LSP onTypeFormatting](https://raw.githubusercontent.com/microsoft/language-server-protocol/gh-pages/_specifications/lsp/3.17/language/onTypeFormatting.md)

| 夹具 | Windows x64 预期与实测 |
|---|---|
| 输入后位置和撤销 | 通过输入通道键入分号。UTF-8 服务收到 emoji 后的字节位置，文档以 UTF-16 应用编辑。第一次撤销恢复格式化之前的文本，第二次撤销分号。磁盘保持原文 |
| 显式保存 | 自动代码操作按当时版本查询。日志记录代码操作、文档更新、命令、格式化、再次更新和一次 didSave。命令看到已整理内容，磁盘哈希变化且与缓冲区一致。一次撤销恢复保存参与者之前的草稿，dirty 重新置位 |
| 延时保存 | 配置格式化和 always 操作。到期一次写入原始草稿，清理 dirty，跳过两个语言参与者。继续等待也只收到一次 didSave |
| 编辑器失焦和窗口失焦 | 前者运行 always 源操作再格式化，后者跳过配置为 explicit 的操作并运行格式化。两种保存都写入最新文本并清理 dirty |
| 清理恢复同一哈希 | 失焦保存时清掉刚输入的行尾空白。磁盘哈希与原始哈希相同，编辑器 clean。撤销清理后恢复空白与 dirty |
| 按改动行保存 | 临时 Git HEAD 与草稿做行 diff，只有改动行通过范围格式化，其他行保持。非 Git 文件在 modificationsIfAvailable 下回退为整篇格式化 |
| 同时输入、重复保存与超时 | 人为延迟响应，继续输入使旧保存失效，再次保存只提交最新草稿。超时保留草稿并提示。格式器失败和命令失败均有反馈，已经生效的安全编辑仍可保存及撤销 |

输入格式化等待上限为 550 ms，保存参与者共享 2 秒截止时间。使用按文档共享的单次定时器与挂起保存，关闭最后一个视图撤销相关等待。程序化编辑按服务代次、当前文档版本及未提交输入校验，延迟结果被丢弃。会操作其他资源或要求确认的保存时代码操作交给手动预览。Git 仅对可读的 UTF-8 HEAD 文本求改动行。

## 复跑

```sh
bash scripts/build_core.sh
cargo build -p editor-core --bin async_completion_fake_lsp
(cd app && flutter test --no-pub test/parity_lng_09_save_workbench_test.dart)
bash init.sh
```

[工作台夹具与调用轨迹断言](../../../app/test/parity_lng_09_save_workbench_test.dart) · [UTF-8 协议子进程](../../../crates/editor-core/src/bin/async_completion_fake_lsp.rs) · [显式格式化的 BOM/CRLF 证据](parity-lng-09-format.md)

Windows 集成夹具进程树的 Private Bytes 峰值 1,248.9 MiB，采样包括 Flutter 编译器和测试宿主。空工作台 Release 基线为 204.7 MiB，运行场景不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) · 本地原始采样 E:/temp/alula-420-memory.json

## N.2 回填

- 第 1–3 条。上述表格记录配置、操作及版本轨迹、文本、哈希、dirty、光标编码及撤销。测试通过工作台输入、编辑焦点和窗口失焦回调。显式格式化的 BOM/CRLF 保留见 #419。Linux 和 macOS 实机、真实语言服务的自动参与者与输入格式化仍待实测。
- 第 4 条。ABI 双侧和原生协议与 Flutter 集成夹具同测。PR 检查留存完整仓库门禁的结果。
- 第 5–7 条。输入、保存请求及单次定时器有生命周期边界。记录慢请求、同时键入、再次保存和失败后落盘。指定保留字符串和正则中的尾空白时保守跳过自带行尾清理，尚未按 token 局部清理。保存模式按配置运行，额外的延时保存模式下失焦触发操作设置尚未接入。
- 第 8 条。技术设计、里程碑、功能对照、功能状态证据、进度和交接已登记。
