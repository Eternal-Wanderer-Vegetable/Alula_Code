# parity-lng-04-detect · 本地自动语言检测

关联 [#392](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/392)、P08 / feat-030、LNG-04。参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，锁定模型 `@vscode/vscode-languagedetection@1.0.23`。

| 固定版贡献 | Alula 入口与 Windows x64 实测 |
|---|---|
| `TextFileEditorModel` 的扩展名、显式语言和本地文件条件，以及 `BaseTextEditorModel` 的 600 ms 延迟与语言级设置 | 活动无标题编辑器及无扩展名且无明确类型的本地文件进入检测。扩展名、首行关联、显式文件关联（含 Plain Text）及手动模式优先。测试覆盖普通文件、已知扩展名、显式关联、手动选择、无标题编辑和禁用。 |
| `LanguageDetectionWorker` 的 10,000 UTF-16 前缀、分数修正和拒绝规则，以及客户端的语言 ID 映射 | Rust 按发行图计算量化权重，Dart 使用随附语言目录映射候选。13 个夹具同时验证原始最高分、worker 候选序列和最终语言。较短的 JavaScript 和 Python 样本被拒绝，提供足量上下文后识别；Rust、HTML、JSON 命中，短文本、空白、普通说明与歧义样本保持纯文本。 |
| 工作台模式设置及文本模型生命周期 | 以窗口活动文档、版本、路径和当前设置判定有效性。切换文件、编辑、更改设置、手动设置或关闭窗口会使旧请求失效。每窗口最多一个原生推断，排队位置只保留当前目标。资源缺失保持现有模式。关闭设置时取消定时器和排队推断；已进入原生的有界调用完成后丢弃结果。 |

[文本模型触发](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/common/editor/textEditorModel.ts) · [固定版 worker](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/languageDetection/browser/languageDetectionWebWorker.ts) · [模型项目](https://github.com/microsoft/vscode-languagedetection)

## 资源与复测

| 文件 | SHA-256 | 用途 |
|---|---|---|
| `model.json` | `100ce176367e7311e37ced0695057452991a8692029a79340a25e622893e7983` | 固定 GraphModel 和权重布局，保留以供来源审计 |
| `group1-shard1of1.bin` | `fab6442698f64d5b1d2df052061d12bafd570330556819d29f48c7bcbb5889f7` | 715,908 字节原始权重随桌面包分发 |
| `LICENSE` | `c2cfccb812fe482101a8f04597dfc5a9991a6b2748266c47ac91b6a5aae15383` | 上游 MIT 许可随同分发 |

模型项目标注基于 Guesslang。Rust 按固定图中用到的操作计算，桌面端使用 Flutter 二进制资源加载。权重只在通过至少 20 UTF-16 的预检且存在当前目标时读取，完成后释放 isolate、权重副本及中间结果。应用无模型下载、后台轮询或检测遥测。历史偏置的可选 regexp 模型在固定 Code-OSS 本地发行依赖中没有可用资源，本轮对拍使用 neural 路径。

```sh
node tools/vscode-parity/parity-lng-04-detect.mjs <built-fixed-checkout> --check
cargo test -p editor-lang --lib language_detection
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_lng_04_detect_test.dart test/parity_lng_03_lang_test.dart test/core_sync_test.dart
```

[可复现输入、原始分数和预期结果](../../../tools/vscode-parity/fixtures/lng-04/detection.json) · [资源和许可](../../../app/assets/language_detection/)

## N.2 回填

- 第 1–3 条。固定版 worker 实际运行 13 个输入；Rust 原始最高分容差为 0.0001，候选和最终语言精确一致。覆盖 CRLF、BOM、多字节 UTF-8、Emoji、截断边界及截断后的不同语言续文。Windows x64 工作台还对照设置、路径和手动选择。Linux/macOS 实机互动、商业包的额外资源和历史预测待验证。
- 第 4 条。双端 ABI 69。Dart 保留资源字节偏移，Rust 校验长度和 UTF-8。共享 FFI 桥、模式读取与语法刷新有关键风险。Rust、Flutter、静态分析、GitNexus 和 CI 记录见 PR。
- 第 5–7 条。每次仅前缀和一份权重进入后台，Rust 只解量化使用的条目。相同 Python/DLL 子进程使用 10,000 UTF-16，35 次按需磁盘读取加推断，首项 0.904 ms，后续中位 0.921 ms，最大 1.413 ms。禁用路径与检测路径的进程树 Private Bytes 峰值为 11.5 和 11.3 MiB，间隔 1 秒各 4 个样本，采样粒度不足以估算单次瞬时峰值。检测调用按期释放，本数据用于检查持续占用。同进程对照与[完整编辑器历史基线](../../baselines/2026-10-26/README.md)场景不同。
- 第 8 条。里程碑、矩阵、功能清单、进度和交接已回填。
