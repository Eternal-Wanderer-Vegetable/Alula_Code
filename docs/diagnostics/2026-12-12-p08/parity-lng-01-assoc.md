# parity-lng-01-assoc · 随附语言与文件关联

关联 [#382](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/382)、P08 / feat-030、LNG-01。参考为 Code‑OSS 1.145.0 开发快照 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，随附声明沿用仓库已收录的 [Code‑OSS MIT 许可证](../../../app/assets/bundled_grammars/VSCode-LICENSE.txt)。

## 上游贡献与入口

| 上游入口 | Alula 入口 | 夹具 |
|---|---|---|
| 90 个 manifest 的 `contributes.languages`，81 条声明，74 个 ID | [生成脚本](../../../tools/vscode-parity/parity-lng-01-assoc.mjs)由固定索引生成随包 Dart 数据，CI 检查漂移。四个无显示名的 ID 保留注册。 | [每个 ID 的识别样本](../../../tools/vscode-parity/fixtures/lng-01/recognition.json)及[来源账本](parity-lng-01-catalog.md) |
| `LanguagesRegistry`、`languagesAssociations.ts`、文本模型的首行上限 | [关联解析](../../../app/lib/editor/bundled_language_associations.dart)先匹配完整文件名，再比较最长路径模式和最长字面量后缀。同等级同长度时，最后登记获胜。首行匹配在文件关联之后，最多读取 1,000 个 UTF-16 单元并略过 BOM。 | [21 个优先级样本](../../../tools/vscode-parity/fixtures/lng-01/associations.json) |
| `ChangeLanguageAction` | “更改语言模式”使用同一清单的名称、ID 和可搜索别名。“自动识别语言”清除手选结果并重新读取当前文档。 | 在工作台以 `zsh` 选中 Shell Script，窗口标题读回 `shellscript` |
| `TextFileService.doSaveAsTextFile`、`TextFileEditorModelManager` | [工作台](../../../app/lib/workbench/workbench_page.dart)在共享文档上保存模式。另存为采用目标关联和当前正文首行，目标为纯文本时沿用已有具体模式。重命名保留手选模式。关闭后重开重新识别。 | [工作台生命周期测试](../../../app/test/parity_lng_01_assoc_test.dart) |

[注册器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/common/services/languagesRegistry.ts) · [关联顺序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/common/services/languagesAssociations.ts) · [另存为](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/textfile/browser/textFileService.ts) · [重命名恢复](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/textfile/common/textFileEditorModelManager.ts)

## 复跑

在仓库根目录执行。将 `<built-fixed-checkout>` 替换为构建过的固定版源码目录。只检查离线生成物时可省略 `--reference`。

```sh
node tools/vscode-parity/parity-lng-01-catalog.mjs --check --source=<built-fixed-checkout> --replay
node tools/vscode-parity/parity-lng-01-assoc.mjs --check --reference=<built-fixed-checkout>
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_lng_01_assoc_test.dart test/parity_fs_01_rename_test.dart test/p02_savepoint_test.dart test/parity_cfg_07_window_title_templates_test.dart test/parity_cfg_07_document_indentation_test.dart
```

## 预期与实测

| 检查 | 预期 | Windows x64 实测 |
|---|---|---|
| 逐 ID 识别 | 固定版及工作台解析器都能处理同一套输入 | 74/74。70 个路径或首行样本、4 个仅注册 ID。 |
| 路径与首行对拍 | 同名 `style.md` 和 `setup.json` 随目录改变关联；大写与小写同规则；`brief.AGENT.MD` 优先于 `.md`；无扩展名脚本读 shebang | 固定版 21/21。Alula 用 POSIX 与 Windows 两种路径格式分别通过 21/21。BOM、CRLF 后续行、1000 单元边界及未知文件回退均通过。 |
| 文件生命周期 | 打开带 BOM 的无扩展名 Python 脚本，另存为复合后缀文件，再改回无扩展名。按别名手选 Shell Script，改名为 JSON 后保留选择，关闭重开得到 JSON。 | 修复前同一用例将无扩展名脚本判为 `plaintext`。修复后实际模式依次为 `python → chatagent → python → shellscript → shellscript → json`。 |
| 文本与状态 | 另存为及重命名保留 Rust ID、修订、BOM、CRLF、编码和正文。撤销与重做可用，原文件和邻居文档独立。 | 完整字节比较、Rust 全文比较、撤销/重做、邻居修订与文件字节通过。重开创建新 ID，正文与磁盘一致。 |
| 专项与回归 | 语言关联、文件改名、另存为、窗口标题和资源缩进均通过 | Flutter 106 项通过，其中本切片 97 项。 |

## N.2 回填

- 第 1 条。固定版 manifest、声明原值、来源及仅注册项由 #381 登记。此切片补齐内置匹配、工作台入口与别名样本。
- 第 2、3 条。验证使用 Windows x64 上的 Flutter 工作台 widget、真实文件字节及 Rust FFI。固定版对拍使用进程内注册器。Windows、Linux 和 macOS 独立桌面进程的像素与原生键鼠交互、固定版另存为和重命名的端到端对照仍待验证。
- 第 4 条。Windows x64 的 cargo fmt --check、bash init.sh 和 flutter analyze --no-pub 通过。完整门禁含 Rust 工作区测试、Clippy 和核心动态库构建，Flutter 3,042 项通过、9 项跳过，静态分析 0 问题。
- 第 5–7 条。随包匹配表为固定 81 条贡献和纯文本规则，含 72 个文件名、343 个字面量后缀、25 个路径模式和 14 个首行规则，懒加载一次。共享文档只保存已判定的 ID，只有路径规则缺失时才经现有只读 FFI 获取有上限的首行前缀。关联处理无轮询、额外文件读取或子进程。
- 第 8 条。更新 docs/03、docs/11、feature_list、progress 和交接。GitNexus 全量变更映射覆盖 14 个文件、44 个符号，结果无 partial/truncated。预编辑分析显示打开、保存及共享模式是高风险入口，涉及资源设置、片段和窗口标题，以上述回归实测为准。P08 父项仍等待阶段前置。