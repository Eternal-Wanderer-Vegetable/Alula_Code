# parity-lng-21-ghost · 非 AI 内联建议预览与切换

2026-12-16，P08 / feat-030，[#468](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/468)。只覆盖插入型预览，不在此项提交编辑。默认应用不安装提供方，不访问外部模型、服务或网络。

## 参考与实测

[固定版 4bda721](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/inlineCompletions) 的 browser/inlineCompletions.contribution.ts、controller/commands.ts、controller/inlineCompletionContextKeys.ts、model/inlineCompletionsModel.ts 和三平台默认键表提供以下契约。命令前缀均为 `editor.action.inlineSuggest.`。

| 贡献或情形 | 预期 | Windows x64 实测 |
| --- | --- | --- |
| trigger | 可写编辑器，显式调用，无预设键 | 命令可调用。默认无提供方，无预览、无 dirty。注入后记录 URI、版本、绝对 UTF-16 偏移及 explicit |
| showNext / showPrevious | 可见且可写，Alt+] / Alt+[ 循环 | 真实键事件，单行 → 三行 → 换行开头 → 单行，向前回到换行候选。重复和空候选不占位置 |
| hide | 聚焦时 Esc 取消，复位上下文 | 预览和请求中两种状态均可取消，过期结果不显示。操作可通过命令和键绑定访问，未实现上游 hintsWidget 悬浮工具条或 InlineEditsActions 的 Reject 菜单 |
| 单行、换行与缩进 | 虚拟文字起于光标，续行从正文左边界缩进 | UTF-16 9 处首行 tail。切换后换行区位于首行左下方，Tab 显示为四个空格。LF 开头的候选保留空首行。正文最后空行偏移 15 处分别验证 4 空格、2 空格、Tab |
| 上下文 | inlineSuggestionVisible、cursorBeforeGhostText 反映可见性，inlineSuggestionHasIndentation 和 inlineSuggestionHasIndentationLessThanTabSize 区分缩进 | 缩进区 4 格、Tab 达阈值，2 格未达。非空选区、行内有后缀、多光标、只读、组合输入不参与预览 |
| 竞态与配置 | 不在失效的锚点显示，普通建议列表优先 | 测试编辑、失焦、切换文件、过期响应、IME 组合、初始禁用和运行中禁用 editor.inlineSuggest.enabled。普通补全打开后 suggestWidgetVisible 为真，清除预览。Esc 关闭普通补全后可重新请求 |
| 文档不变 | 选择、版本、文本、dirty、原文件保持一致 | 原文含代理对、组合字符、ZWJ、UTF-8 BOM 和 CRLF。逐字符比对 Rust LF 全文和 Flutter 编辑值，版本不变，dirty 为 false，磁盘逐字节相同 |

## 复测

1. 以编译出 out/ 的固定版为参数执行 `node tools/vscode-parity/lng-21-ghost.mjs <Code-OSS 路径>`。实调 createTextModel 和 computeGhostText，对同一份 `tools/vscode-parity/fixtures/lng-21-ghost.json` 的六项非空唯一插入按 prefix / subword 逐项核验。12/12 通过，参考模型全文不变。
2. 构建 `bash scripts/build_core.sh`，进入 app 执行 `flutter test test/parity_lng_21_ghost_workbench_test.dart`。通过 helpers/inline_suggestion_host.dart 打开真实磁盘文件，注入进程内异步响应。1440×1000、DPR 1、Flutter 测试字体。8/8 通过。联合原有普通建议、行内留白、诊断、text_diff、core_sync 共 95/95 通过。
3. 本机证据目录 `E:/temp/alula468/` 中的 upstream.log、focus3.log、regressions.log、memory-unique.json、ghost.jsonl、settings.jsonl 和 dismiss.jsonl 分别记录对照输出、工作台测试、联合回归、进程采样及 GitNexus 上游影响。共享命令上下文、输入、焦点和关闭列表风险为 CRITICAL，工作台入口、键表和设置重载为 HIGH。

## 生命周期与边界

- 工作台最多一个会话，保存当前编辑窗口快照。只检查前 32 项，保留至多 16 条，每条至多 4096 个 UTF-16 单元、12 次换行。按输入防抖，自动触发延迟在 80 到 10000 毫秒内，读取 editor.inlineSuggest.minShowDelay。请求 5 秒超时，发送取消信号，校验会话身份、文档版本、URI、焦点和选区。无常驻轮询。
- mem-probe 在联合测试采样 119 次，按 PID 去重的 flutter_tester 峰值 314.5 MiB，结束后匹配进程 0。与 docs/baselines/2026-10-26/alula-w2-empty.md 的空工作台负载不同，不能推断产品内存变化。
- 实测范围为行末纯插入，首行按实际光标矩形定位，续行复用行间留白。行内替换、非连续片段、折叠区、复杂软换行和超宽预览没有做等价验证。普通建议优先，未复刻联合显示、editor.inlineSuggest.suppressSuggestions 或外接 AI。这里对比了参考模型和工作台相对几何，未完成同字体逐像素 golden、原生输入法窗口、Linux/macOS 桌面或故障注入验收。

Windows x64 完整门禁通过。cargo fmt --check、cargo test --workspace、Clippy、build_core、Flutter analyze 和 bash init.sh 见 build.log、analyze-final.log、final.log。Flutter 四个独立 TypeScript 用例加 504 个测试文件，合计 3262 通过，10 跳过。remaining1-first-pass.log 记录既有远程 JSON 验证第 192 行首次观察到一个缓存文件而预期两个，原断言降低并发整组复跑 852 通过。另见 remaining0.log 至 remaining3.log、harness.log（100/100）与 GitNexus graph.json。
