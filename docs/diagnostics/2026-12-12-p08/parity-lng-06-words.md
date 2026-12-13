# parity-lng-06-words · 文档单词与片段建议

关联 [#407](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/407)、P08 / feat-030、LNG-06。参考固定 Code-OSS 版本的作用域读取、当前文档优先、跨文档去重、跳过当前位置完整词及数字，以及同一建议列表中的片段排序。[单词 provider](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/browser/services/editorWorkerService.ts#L277-L345) · [单词提取](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/common/services/editorWebWorker.ts#L425-L450) · [建议排序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/suggest/browser/suggest.ts)

工作台按活动文档的资源、语言和 `editor.wordBasedSuggestions` 选择当前文档、相同语言或全部已打开文档。关闭设置后片段仍可独立使用。当前接入路径没有内联补全 provider，因此 `offWithInlineSuggestions` 按相同语言的文档范围处理。词边界复用活动语言的 `wordPattern` 与现有默认词规则。重复的文档单词合并为一行。同名片段仍保留独立条目，按 `editor.snippetSuggestions` 调整优先级。

索引在 Suggest 会话内复用，最多保留 12 个文档各 512 个词，合并最多 512 个不同单词。每个来源需在 32 Ki UTF-16 单元内，每行最多扫描 2,048 单元，每词最多 64 单元。索引只保留词和已读版本。来源版本变化时重新读取，关闭来源后移除它的词，会话失效后释放整份索引。写入正文前校验活动文档、范围及来源版本，词条按 UTF-16 前缀替换。手动命令和普通输入可独立于语言服务器运行。

| 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 无语言进程的工作台 | 输入触发、命令及 Ctrl+Space 都能看到本地候选，已关闭的单词设置仍允许片段 |
| 文档和语言范围 | Rust 同词在两份文档出现时仅显示一次。不同语言只在全部文档设置下可见。切换到当前文档设置后排除同语言的其他文档。当前位置已完整输入的词被排除 |
| 并行来源变化 | 编辑并保存来源后新词进入建议。活动窗口中的来源文件从磁盘重新载入时，建议自动撤掉旧行。关闭来源后剩余单词与片段继续可用 |
| 同名片段及接受 | 片段可在单词之前或之后。接受单词保留 emoji 及邻接文本。接受片段后 Tab 从第一个占位符跳到第二个并在末尾退出，Rust 全文与编辑器相同 |
| 有界索引与 UTF-16 | Rust 夹具文档覆盖 BOM、CRLF、emoji、数字、长词、超大文档和跨代理对的无效位置。文档数量、候选数量、版本更新及移除边界均通过断言 |

## 复跑

```sh
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_06_words_workbench_test.dart test/parity_lng_06_suggest_workbench_test.dart test/parity_lng_05_request_cancel_workbench_test.dart)
bash init.sh
```

[工作台与 Rust 读回夹具](../../../app/test/parity_lng_06_words_workbench_test.dart) · [索引实现](../../../app/lib/workbench/editor_suggest_words.dart) · [Release 空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md)

Windows 的 `mem-probe watch` 以 0.10 秒间隔采样同一 Dart/Rust 夹具，使用 12 份文档和 320 次修改。跳过索引的峰值为 253.8 MiB、尾部中位为 205.8 MiB。运行索引的峰值为 227.6 MiB、尾部中位为 207.9 MiB。单次峰值有 JIT 波动，尾部中位差为 2.1 MiB。收集耗时的中位为 1.36 ms，P95 为 1.95 ms，最大值为 35.46 ms。仓库 Release 空工作台基线为峰值 204.7 MiB、尾部中位 189.9 MiB，运行环境和场景与本次 Dart/Rust 夹具不同。原始样本为 `E:/temp/alula-407-words-off.json` 与 `E:/temp/alula-407-words-final.json`，脚本为 `E:/temp/alula-407-word-probe.dart`。

## N.2 回填

- 第 1–3 条。固定上游、Rust 权威文档及工作台复测入口已登记。Windows x64 本地验证，Linux 托管结果见 PR。macOS 实机与 Release 大工作区采样待复验。
- 第 4 条。现有 ABI 71 范围读取继续以 UTF-16 为单位，按代码单元校验替换起点及源版本。
- 第 5–7 条。文档数量、扫描量、词数和词长有上限。来源打开状态和版本参与当前性检查，索引随 Suggest 会话清理。
- 第 8 条。技术设计、里程碑、对照矩阵、功能证据、进度与交接已回填。
