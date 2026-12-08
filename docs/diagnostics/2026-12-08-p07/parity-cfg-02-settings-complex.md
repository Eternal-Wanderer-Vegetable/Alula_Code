# CFG-02 Settings 列表、对象和复杂值

Issue #187 对照 Windows 桌面 Code - OSS 1.145.0，固定提交 4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e。固定版为受支持的数组元素和对象属性提供列表控件，不能直接编辑的结构通过当前设置键打开当前目标的设置 JSON。选中目标缺少该键时，固定版将默认值放入编辑器草稿。 [固定版控件分类](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/settingsTreeModels.ts#L243-L269) · [固定版列表控件](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/settingsTree.ts#L1328-L1570) · [固定版属性定位](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/preferences/browser/preferencesService.ts#L591-L664)

Alula 在当前设置行显示集合内容。新增与修改打开单项编辑对话框，按注册类型提供输入框、复选框或选择器。确定时校验输入并写入当前目标，取消会放弃单项草稿。对象编辑从所选作用域的属性开始，保留该作用域中的其他属性。删除默认排除模式写入 false，重新添加默认模式时移除覆盖。复杂值通过「在 settings.json 中编辑」打开 JSON，已有键的光标落在值内，缺失键以注册默认值填入未保存的编辑器。关闭模态或切回 Settings 恢复原目标、目录及选中行。

| 用例 | 固定版设置键 | Alula 复测 |
| --- | --- | --- |
| parity-cfg-02-list | files.watcherInclude | 在左侧同名根上新增、修改和删除。每步回读目标 JSONC 并比较原始字节，核对右根和用户文件。 |
| parity-cfg-02-list-enum | files.candidateGuessEncodings | 未选枚举点击确定时显示错误，用户文件字节不变。选择 utf8 后回读数组。 |
| parity-cfg-02-object | files.associations | 在保存的多根工作区新增、改名、改值及删除。重复键显示错误，读盘检查工作区的 settings 段以及原注释、BOM、CRLF 和相邻属性。 |
| parity-cfg-02-complex-folder | editor.rulers | 在左根打开模态，验证 UTF-16 光标处于原数组内，插入列宽并保存。逐字节检查注释、邻近属性和右根，关闭后恢复选中行。 |
| parity-cfg-02-complex-workspace | editor.rulers | 关闭模态模式，进入多根清单的 settings 内对应属性，切回 Settings 后恢复所选工作区及设置行。回读打开前的清单字节。 |
| parity-cfg-02-complex-draft | editor.rulers | 用户 JSONC 中缺少该键时，验证默认数组只进入草稿。关闭提示中取消会保留草稿，再退出时选择不保存，返回原设置行并回读原始字节。 |

在固定版 Windows 工作台用隔离用户配置验证列表依次读回 ["seed/**","extra/**"]、["replaced/**","extra/**"]、["replaced/**"]。对象新增 *.beta 后改动 *.alpha 的语言，再删掉 *.beta，最终读回 {"*.alpha":"jsonc"}。从 editor.rulers 行打开设置 JSON 模态后，编辑器显示该数组和邻近属性，磁盘字节与打开前一致。

## 复测

创建两个不同父目录中的同名根和一个保存的多根工作区。在左根配置 files.watcherInclude 和 editor.rulers，在工作区的 settings 段配置 files.associations 和 editor.rulers。设置文件可在相关键前保留含 Emoji 的注释，并使用 UTF-8 BOM、CRLF 和尾逗号。打开 Settings，选择对应目标，按表执行编辑、读盘、跳转和返回。

```bash
bash scripts/build_core.sh
cd app
flutter test --no-pub --reporter expanded test/parity_cfg_02_settings_complex_test.dart test/parity_cfg_02_settings_controls_test.dart test/parity_cfg_02_settings_editor_test.dart test/parity_cfg_04_settings_json_test.dart test/parity_cfg_04_jsonc_edit_test.dart test/modal_editor_test.dart test/text_diff_test.dart
```

Alula 用例驱动 Windows 测试工作台和真实 Rust 核心，断言界面、光标、磁盘字节和作用域。单项编辑使用 Alula 对话框，固定版使用行内编辑。Linux、macOS 原生交互及同尺寸像素对照仍待验收。

## 门禁

- Windows 完整 bash init.sh 退出码为 0。Rust workspace tests、Clippy 和核心库构建通过。351 个 Flutter 测试文件分七批复测，2,560 项通过、8 项跳过。另跑 cargo fmt --check、flutter analyze --no-pub、CFG-01 清单与默认值对账和仓库 Harness，均通过。
- 未修改的 main 也复现了 FS-07 三个徽标时序失败。在独立 Windows 临时目录关闭 Git 可选锁后，FS-07 与 SRC-06 串行通过。FS-02 遇到临时文件占用，原用例独立重跑 5 项通过。
- GitNexus 绑定本工作树和 344bef7b 基线。共享设置写入入口的前置风险为 HIGH，涉及 GUI、命令注册与启动流程。变更检查覆盖 9 个文件、71 个符号、6 条已索引流程，未报告 partial 或 truncated。
