# parity-lng-21-accept · 内联建议完整、逐词与逐行接受

2026-12-16，P08 / feat-030，[#469](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/469)。沿用 #468 的行末插入宿主。无默认提供方，无外部 AI。

## 固定版贡献

[Code-OSS 4bda721](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/inlineCompletions) 的 browser/controller/commands.ts、browser/model/inlineCompletionsModel.ts 与 app/assets/default_keybindings 三平台快照。命令前缀均为 `editor.action.inlineSuggest.`。

| 入口 | 固定版行为 | Alula 实测 |
| --- | --- | --- |
| commit | 接受整条。InlineSuggestionToolbar / primary 与 InlineEditsActions / primary。Tab 在预览可见、缩进小于 Tab 时有效，排除选区、悬浮焦点、Tab 移焦和普通建议 | 按 Tab 完成剩余文本。4 空格缩进和开启 editor.tabFocusMode 时无接受通知。逐个覆盖 editor.hasSelection、editorHoverFocused、editorTabMovesFocus、suggestWidgetVisible 后匹配均为假 |
| acceptNextWord | InlineSuggestionToolbar / primary。Windows、Linux Ctrl+Right，macOS Cmd+Right。可写、预览可见、cursorBeforeGhostText 且未开启辅助模式 | 实际 Ctrl+Right 插入下一词或词前分隔符。读取语言 wordPattern，默认与 wordHelper 的词定义相同。editor.accessibilitySupport 为 on 时键位不匹配，显式命令仍可用 |
| acceptNextLine | InlineSuggestionToolbar / secondary，无预设键。插入至首个 LF，包含 LF | 命令触发，空行只插入 LF，下一行保留缩进。末段走完整接受 |
| provider | 部分接受按 LF 返回累计长度，末段交给完整接受 | onInlineSuggestionAccepted 在事务成功后每步一次。携带原候选、URI、请求版本、类型、本步半开区间和累计 UTF-16 长度。仅保留与已接受前缀相同且仍有后缀的候选 |

这里映射了命令、上下文和键位。未实现上游悬浮工具条、Inline Edits 替换预览、扩展宿主回调协议或多光标接受。普通建议、活动片段、非空选区及 IME 组合不接受内联文字。

## 同一夹具的预期与实测

使用 `tools/vscode-parity/fixtures/lng-21-accept.json`，CRLF 转成内部 LF 后按以下顺序核对。每一步比较全文、选择和光标、回调次数和范围、剩余文本、dirty。再逐次撤销至初始内容和光标。

| 初始值 | 接受顺序 | 累计 UTF-16 长度 |
| --- | --- | --- |
| 😀 | 👩‍💻á、空格、名字和 LF、Tab 加 work(); 和 LF、end | 7、8、11、20、23 |
| 空 | 两空格、alpha、点号、beta、括号与换行缩进、next | 2、7、8、12、17、21 |
| start | LF、Tab、foo、空格、加号与空格、3.14px、空格、感叹号 | 1、2、5、6、8、14、15、16 |

两侧 19 次正文增量一致。固定版 16 次部分通知中，首次 ZWJ 组合的长度为 5，其余 15 次与上表一致。固定版 TextLength.ofText 用 for-of 计数，再用所得列读取 UTF-16 文档，遇两个补充平面字符少算 2。保留该差异，Alula 的偏移与长度统一为 UTF-16，语言正则只匹配半个字符时扩到字素边界。另 3 步验证固定版转交完整接受，参考脚本没有驱动原生完整接受 UI。

- 接受 foo 后从 foo old 切到 foo new，排除 else。Tab 提交后端到端核验光标、撤销、重做与 UTF-8 BOM、CRLF 磁盘字节。
- 局部接受后取消，复制和保存只有 xok。旧请求在新版本返回没有覆盖剩余候选。输入法重入不把余文或组合串写入 Rust。立即撤销清除预览并禁用接受。分屏同步只传播已接受增量。
- 版本化补全事务创建独立撤销点。仅在 #468 的单会话内保存累计长度、请求版本和受限候选。取消、完成、切换、失焦或失效释放预览。无新增常驻进程或轮询。

## 复测与证据

1. Node 24 执行 `node tools/vscode-parity/lng-21-accept.mjs <已编译固定版路径>`。加载 out/ 的原版模型、分词器和文本模型。用编辑器替身实调 acceptNextWord、acceptNextLine 和 _acceptNext，记录报告及完整接受分派。Windows 本机日志 `E:/temp/alula469/upstream.log`。
2. 运行 `bash scripts/build_core.sh`，在 app 运行 `flutter test test/parity_lng_21_accept_workbench_test.dart`。Windows x64 工作台，1440×1000、DPR 1、测试字体。新增 12/12 通过，联合预览、普通补全、撤销、键位、FFI 与 text_diff 等共 232/232 通过。见同目录 regressions.log、memory-unique.json。mem-probe 采样 264 次，按 PID 去重的 flutter_tester 峰值 356.5 MiB，退出后 0。与 docs/baselines/2026-10-26/alula-w2-empty.md 负载不同，不推断产品内存变化。
3. GitNexus 上游分析见 accept.jsonl、accept2.jsonl、applyimpact.jsonl。输入刷新、上下文、焦点、跨视图刷新和撤销为 CRITICAL。工作台入口、语言规则、候选有效性与键表为 HIGH。扩展方法和测试入口的未解析结果以调用点和真实事件补证。
4. 三平台键表用 Flutter TargetPlatform 检查，原生 Linux/macOS 键盘、输入法窗口、真实读屏软件、同字体逐像素视觉与故障注入未验。未进行阶段审查。

Windows x64 完整门禁通过。cargo fmt --check、cargo test --workspace、Clippy、build_core、Flutter analyze 和 bash init.sh 见 build.log、analyze-final.log、final.log。四个独立 TypeScript 用例加 505 个测试文件，合计 3274 通过，10 跳过，四组首轮均通过。另见 remaining0.log 至 remaining3.log、harness.log（100/100）和 GitNexus graph.json。
