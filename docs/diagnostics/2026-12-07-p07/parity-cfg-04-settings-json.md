# CFG-04 设置 JSON 入口

Issue #178 对照 Code - OSS 1.145.0，固定 commit 为
`4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。命令面板以相同的命令 ID
解析设置范围。 [命令注册](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/preferences.contribution.ts#L271-L445) · [设置资源与缺失文件处理](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/preferences/browser/preferencesService.ts#L519-L569) · [工作区选根](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/actions/workspaceCommands.ts#L105-L146)

| 用例 | 命令 | Alula 行为及证据 |
| --- | --- | --- |
| `parity-cfg-04-defaults` | `workbench.action.openRawDefaultSettings` | 从 F1 打开，复用 URI 为 `vscode://defaultsettings/defaultSettings.jsonc` 的只读预览标签。内容取自 CFG-01 平台目录。查找选中 `"editor.tabSize": 4`，输入、插行和保存后全文不变，无用户设置文件被创建 |
| `parity-cfg-04-user` | `workbench.action.openSettingsJson` | 打开用户键位文件同级的 `settings.json`。验证模态打开、移回标签、关闭模态模式时直接打开标签，以及实际保存和复用文档 |
| `parity-cfg-04-workspace` | `workbench.action.openWorkspaceSettingsFile` | 单根打开该根的 `.vscode/settings.json`。已保存的工作区打开原 `.code-workspace`，仅在顶层缺少 `settings` 时补空对象。验证工作区文件身份、注释、BOM、CRLF、尾逗号与重开后保留未保存编辑。单根测试实际保存带注释和尾逗号的值 |
| `parity-cfg-04-roots` | `workbench.action.openFolderSettingsFile` | 两个同名根显示各自可区分的路径后缀。第二根独立建档并保存，重开复用缓冲区。Escape 取消时保持原编辑器。首根的 `.vscode` 被普通文件占用时，创建失败保持活动编辑器、两处未保存正文及磁盘文件 |
| `parity-cfg-04-dirty` | `workbench.action.openWorkspaceSettingsFile` | 已打开的工作区缓冲区有草稿且磁盘文件缺少 `settings` 时，要求先保存，文档身份、草稿和磁盘字节分别保持原样 |
| `parity-cfg-04-insertion` | 工作区设置的 JSONC 插入 | 嵌套同名属性不影响顶层判断。验证注释、同一行尾注释、尾逗号、内联输入、重复执行和无效 JSONC |

默认设置虚拟文档随编辑器生命周期释放，重新打开时按平台生成。未保存的多根工作区可先使用「将工作区另存为」取得 `.code-workspace` 路径，再打开工作区设置。单值 JSONC 编辑由 #179 跟踪。

## 复测

1. 在空窗口用 F1 依次打开默认和用户设置。默认标签用 Ctrl+F 查找 `editor.tabSize`，尝试输入。用户文件分别用模态模式 `some` 和 `off` 打开，修改并保存。
2. 单独打开一个根，运行「打开工作区设置 (JSON)」，检查写入该根的 `.vscode/settings.json`。关闭后新建工作区文件，内容用 `{"folders":[{"path":"left/same"},{"path":"right/same"}]}`，放在两个同名根的共同祖目录。打开它，再执行工作区设置命令。比较路径、设置段和值的实际保存内容。
3. 在其中一个根打开文本文件并输入不保存。执行「打开文件夹设置 (JSON)」，先 Escape 取消。再选第二根，编辑后重开同一命令，确认缓冲仍在，然后保存。在第一个根放一个名为 `.vscode` 的普通文件，再选第一个根，核对失败后的活动编辑器、草稿及磁盘内容。固定版参考使用英文的对应 `Preferences` 命令。
4. 用 UTF-8 BOM 和 CRLF 写入第 2 步的工作区文件，保留注释及尾逗号，重新打开并补入设置段。逐字节回读文件。

## 验证

Windows 固定版桌面在隔离配置中实际打开默认预览标签、用户 `settings.json`、单根 `.vscode/settings.json` 和多根 `multi.code-workspace`。单根新文件为 `{\n}`，多根保留 CRLF 并新增顶层 `settings`。两个同名根的选择项按父路径区分，Escape 保留活动 `source.txt`。第二根创建配置后重开仍只有一个该配置标签。第一根的 `.vscode` 被占用时，无配置文件产生，原标签仍处于活动状态。

Windows 基线 `bash init.sh --fast` 通过，Flutter 2,473 项通过、6 项跳过。最终本地 `bash init.sh` 通过，Flutter 2,481 项通过、6 项跳过。初轮专项及相邻回归共 40 项通过。同名根缩短路径后，8 项 CFG-04 和 7 项原有首选项模态回归通过。`flutter analyze --no-pub`、`cargo fmt --check` 与 Harness 验证通过。

Alula Windows Release 中打开了带锁标识的默认预览，实际查找 `clojure` 得到 1/1。选择第二个同名根并从文件菜单保存后，第二根回读字节为 `0A 7B 0A 7D`，第一根没有生成设置文件。窄窗初查两个绝对路径显示成相同前缀，回归改为验证选择器内可见的 `left/same` 和 `right/same` 路径后缀。

### Windows 命令面板稳定性缺陷

在隔离 Windows Release 进程打开 `defaultSettings.jsonc`，查找 `clojure`，点下一匹配确认 `1/1`，关闭查找栏，再按 F1。只用截图回放，在 20 次进程轮询中观察到 13 次未响应。窗口随后恢复并显示命令面板。在同一进程打开相同正文的普通可编辑 JSONC 文件，20 次轮询均正常。

四份符号化原生栈均在 Flutter Windows 平台线程，重叠路径为 `AccessibilityBridge::CommitUpdates`、`AXTree::Unserialize`、`NotifySubtreeWillBeReparentedOrDeleted`、`TextRangeEndpoints::AdjustEndpointForSubtreeDeletion` 和 `AXNodePosition::MaxTextOffset`，热点在 `Utf8ToUtf16`。复测把默认预览输入窗口从 16,384 缩到 2,048 个 UTF-16 单元，以及单独移除外层重复的文本语义。两次隔离 Release 回放各有 20/20 次未响应，随后恢复。试验改动已撤回。

追加的 Windows Release 对照显示，保留后台语义节点时打开面板的两轮共 220 次探测均有响应，点击遮罩关闭时仍有约 11 秒未响应。试验改动均已撤回。Windows 原生复现、调用栈和后续验收由 [#272](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/272) 单独跟踪，CFG-04 的设置 JSON 入口进入评审。Linux 与 macOS 原生桌面交互仍待补充。

GitNexus 已完成工作树差异分析。上游影响查询将共享编辑器输入与保存入口标记为 HIGH，将共享文档类型和命令上下文标记为 CRITICAL。共享调用路径另由工作台集成测试和完整门禁覆盖。

```bash
bash scripts/build_core.sh
cd app
flutter test --no-pub --reporter expanded test/parity_cfg_04_settings_json_test.dart test/modal_editor_test.dart test/parity_fs_06_test.dart test/parity_fs_06_file_nesting_test.dart test/parity_fs_10_test.dart test/parity_fs_11_test.dart
```
