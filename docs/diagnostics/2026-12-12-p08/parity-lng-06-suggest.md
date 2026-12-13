# parity-lng-06-suggest · 建议列表触发、聚合与排序

关联 [#406](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/406)、P08 / feat-030、LNG-06。参考固定 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的触发分流、建议模型词匹配、可见候选排序和最高分组内的预选。

[固定版触发逻辑](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/suggest/browser/suggestModel.ts#L720-L790) · [过滤与排序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/suggest/browser/completionModel.ts#L124-L281) · [预选行为](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/suggest/browser/suggestMemory.ts) · [LSP 3.17 补全协议](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/language/completion.md)

手动、普通输入和服务注册的触发字符进入同一建议会话。普通输入自动启动前检查当前服务是否声明补全能力。LSP 按 `Invoked`、`TriggerCharacter` 和 `TriggerForIncompleteCompletions` 接收上下文。继续输入时，完整批次在本地重筛，不完整批次请求同一 provider 并复用片段候选。可见列表聚合关联语言服务、用户、工作区、随附及已启用的本地扩展片段。列表保留同名候选及来源，可按前缀、模糊分值、排序键和默认次序排列。预选在最高分组内生效。上下方向键移动选中行，焦点保留在编辑器。

工作台读取资源和语言作用域内的快速建议、触发字符、片段位置、类型过滤和自动选中设置。在已有建议中输入或退格时按新的前缀重筛。无候选时收起由建议打开的面板，Escape 清除建议会话。IME 组合期间取消请求和列表，正文按现有输入协议处理。应用在读取结果和选择条目时校验活动编辑器、文档版本、工作区代次、请求序号及输入快照。

Rust 通过 ABI 71 同步暴露触发字符和补全上下文，传递候选字段、原始 provider 数据及不完整标记。候选的 LSP 文本编辑范围在 FFI 边界换算成 UTF-16。单次附加元数据受 512 项及每项 16 KiB 的限制，工作台最多显示 100 行。当前接入的外部 provider 为 Rust 语言服务器。完整的编辑应用、提交字符、解析和文档交互按 LNG-06 的对应交付项验收。

| 夹具 | Windows x64 实测 |
|---|---|
| 前缀、模糊文本和替代筛选文本 | 排序键决定等分匹配的顺序。替代筛选文本可命中显示名不匹配的候选。最高分之外的预选不改变首选 |
| 同名来源及禁用设置 | LSP 和工作区的同名片段并存，显示各自来源。禁用的方法候选和自动建议按配置过滤，空列表无选中项 |
| 类型触发和继续输入 | 捕获手动调用、继续输入后的不完整重查、注册字符 `.` 触发。完整批次退格和继续输入沿用已有数据；无结果时保留编辑焦点 |
| 失序响应、Escape 与 IME | 旧回复在新结果之后到达时列表保持最新状态。Escape 关闭列表且正文不变。IME 组合内容没有进入 Rust 权威全文 |
| UTF-16 边界 | 使用 BOM、CRLF 和代理对。UTF-8 连接的行列与 UTF-16 FFI 请求对应，文本编辑及附加编辑范围回写为 UTF-16 |

## 复跑

```sh
cargo test -p editor-core --test p08_suggest_completion
cargo build -p editor-core --bin async_completion_fake_lsp
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/editor_suggest_test.dart test/parity_lng_06_suggest_workbench_test.dart test/parity_lng_05_request_cancel_workbench_test.dart)
```

[原生协议夹具](../../../crates/editor-core/tests/p08_suggest_completion.rs) · [建议模型夹具](../../../app/test/editor_suggest_test.dart) · [工作台夹具](../../../app/test/parity_lng_06_suggest_workbench_test.dart) · [内存基线](../../baselines/2026-10-26/README.md)

协议夹具用 `mem-probe watch` 按 0.10 秒采集 Windows Private Bytes。11 个样本中最多 2 个进程，峰值与尾部中位均为 2.71 MiB。仓库 Release 空工作台基线 `alula-w2-empty` 为峰值 204.7 MiB、尾部中位 189.9 MiB。当前是调试协议夹具的进程树数据，真实服务器与 Release 工作台的同场景测量待复验。采样明细为 `E:/temp/alula-406-suggest-memory.json`。

## N.2 回填

- 第 1–3 条。上游参考、合成候选、协议输入和实际工作台事件均有复测入口。Windows x64 为本地实测，Linux 托管 CI 见 PR。macOS 实机、其他语言服务器和实际输入法面板交互待复验。
- 第 4 条。Rust 和 Dart 同步更新 ABI 71，UTF-8 协商下的完成编辑范围通过 UTF-16 夹具。
- 第 5–7 条。候选与行数受限，建议请求复用现有取消和退避路径。计时器在新输入、失效、组合输入或关闭时清理。
- 第 8 条。技术设计、里程碑、对照矩阵、功能证据、进度与交接已回填。
