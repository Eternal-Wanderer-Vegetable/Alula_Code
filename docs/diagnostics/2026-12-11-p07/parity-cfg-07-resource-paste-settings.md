# CFG-07 当前文档的粘贴配置（#259）

## 固定参考

在 Code OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的编译产物中执行 `PasteOperation` 和格式种类匹配。插入模式及禁用覆写粘贴的覆写模式选择 `ReplaceCommand`，启用覆写粘贴的覆写模式选择 `ReplaceOvertypeCommand`。三种情况均保留前后撤销边界。自动候选对空首选项、缺失种类后接相对路径、父种类 `uri`、仅请求 HTML 分别选择绝对、相对、绝对、绝对路径。HTML 为显式命令候选。相对路径按剪贴板 URI 所属的根生成。[普通与覆写粘贴](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/common/cursor/cursorTypeOperations.ts) · [格式选择](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/dropOrPasteInto/browser/copyPasteController.ts) · [默认格式提供者](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/dropOrPasteInto/browser/defaultProviders.ts)

## 实际用例

`parity-cfg-07-resource-paste-settings` 在两个工作区根使用相同的纯文本、HTML 和文件 URI 样本。Rust 文档按各根设置选相对路径或在首选候选缺失时回退到绝对路径。选择器在 `afterPaste` 下出现，外部写入 `never` 后隐藏，改回后恢复。选用另一格式后一次撤销恢复原文。Python 在插入模式插入普通文本，切至覆写模式后替换光标后的两个字符。`plaintext` 覆盖使同一模式继续插入。Rust 文档的路径提供者在覆写模式保持选区替换行为。

Windows 桌面集成用例向现有剪贴板读取入口注入同一份多格式样本。分屏的两个视图同步修改，活动视图光标按 UTF-16 code unit 定位在插入末端，文件按原 UTF-8 BOM 和 CRLF 写回。验证读取编辑器及磁盘内容。样本不写入用户系统剪贴板。

## 复测

- `bash scripts/build_core.sh`，然后在 `app/` 运行 `flutter test test/parity_cfg_07_resource_paste_settings_test.dart`。
- 在 Windows 上从 `app/` 运行 `flutter test integration_test/resource_paste_settings_desktop_test.dart -d windows`。
- 运行 `bash init.sh`、`cargo fmt --check` 和 `node scripts/validate_harness.mjs`。

隔离候选通过 bash init.sh，Flutter 421 个测试文件共 2917 项通过、9 项跳过。Rust Workspace、Clippy、核心库构建、cargo fmt --check、Flutter analyze 和 harness 100/100 均通过。21 项定向用例及 Windows 桌面集成通过。测试门禁分别运行此前偶发失败的字体别名与搜索上限测试，其余文件分批执行。

GitNexus 预编辑将工作台入口评为 CRITICAL（78 个受影响符号和 11 条流程）。本地 FTS 扩展缺少 DLL，已用符号分析和源码核对未解析的调用点。预提交执行全量图谱变更分析。
