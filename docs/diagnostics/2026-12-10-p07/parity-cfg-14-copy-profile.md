# CFG-14 / CFG-15 从已有档案创建副本（#231）

固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。Profiles 的 Copy from 接受本地档案，默认使用来源名称和图标来准备副本，再由资源选择决定复制或沿用默认档案。应用副本时按资源处理，失败会删除已建立的档案。片段复制处理档案目录下的 `.json` 与 `.code-snippets`。 [来源与预览](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/userDataProfile/browser/userDataProfilesEditorModel.ts#L660-L706) · [创建与失败处理](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/userDataProfile/browser/userDataProfileImportExportService.ts#L105-L144) · [资源应用](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/userDataProfile/browser/userDataProfileImportExportService.ts#L180-L220) · [片段范围](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/userDataProfile/browser/snippetsResource.ts#L101-L122)

Alula 的「复制配置档案」以当前选中的档案为初始来源，可选择其他本地档案。设置、键位、片段、任务、界面状态和扩展均提供三种选择。

| 选择 | 结果 |
| --- | --- |
| 复制 | 将来源档案实际使用的文件复制到新档案。扩展清单包含来源的本地选择和启用状态。 |
| 使用默认档案 | 保存默认档案继承标记，后续读取与写入使用默认档案的资源。 |
| 留空 | 新档案不创建该项的个性化文件或扩展选择，应用默认能力和全档案共享扩展照常生效。 |

文件复制保留字节，包括 UTF-8 BOM 和 CRLF。界面状态使用 `ui-state.json`，对应上一项已单独定义的可迁移状态。窗口日志、工作区内容及档案关联不参与复制。用户安装的扩展包沿用本机已有文件，安装与扩展主机归 P13。

预览取消不创建资源。确认后，在现有档案登记锁内验证来源、名称和重名，把所选文件写入同目录的临时目录，再发布资源与档案登记。某项复制失败时移除本次产生的目录并保留原登记。并发创建同名副本只有一个成功。

## 复测

1. 以 A 的设置、键位、片段、任务、界面状态、扩展组合创建 B 和 C。逐项检查磁盘、有效路径和扩展要求，再改动来源及默认档案。复制的内容保留原始版本，继承项读取默认档案的更新值。
2. 在 Profiles 中更换复制来源并取消预览。重开后输入已有名称，观察错误与旧登记，改名后创建副本。在当前窗口使用新档案并重新加载，确认从副本设置应用 Explorer 排除项，原工作区文件保留原字节。
3. 让设置已经成功写入复制目录，随后将任务路径设为目录以触发复制失败。核对目录、源文件和档案登记都恢复到操作前状态。并发提交两个同名副本，检查只有一次创建成功。

固定版档案服务 30 项、片段资源 8 项通过。Alula 专项与相关回归 8 项通过。新增测试登记在 `app/test/parity_cfg_14_profile_copy_test.dart`。

Windows 桌面集成通过 3 项，在 `app/` 执行 `flutter test --no-pub -d windows --reporter expanded integration_test/profile_copy_desktop_test.dart`。工作台交互使用 Flutter 测试运行器注入输入，文件复制、登记写入和工作区重新打开使用 Windows 实际路径。Windows Release 构建通过。

空工作台每秒采样 1 次，持续 30 秒。进程树 Private Bytes 的启动峰值/稳态为默认档案 234.1/213.3 MiB、命名档案 233.8/213.6 MiB。[W2 基线](../../baselines/2026-10-26/alula-w2-empty.md) 为 204.7/189.9 MiB，#230 同口径默认档案为 235.6/214.9 MiB。

全量门禁通过，Flutter 2,845 通过、8 跳过。Rust 格式、Flutter 静态分析和 harness 校验通过。
