# CFG-16 导出本地 .code-profile（#232）

固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。本地档案包含名称、图标和已选择的资源。资源字段为 JSON 字符串，由对应的固定版资源读取器解析。键位包含来源平台编号，界面状态的 `storage` 值为字符串。选择取消时固定版跳过本地保存。[档案结构](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/userDataProfile/browser/userDataProfileImportExportService.ts#L43-L64) · [本地读取与保存](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/userDataProfile/browser/userDataProfileImportExportService.ts#L495-L529) · [档案界面状态](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/userDataProfile/browser/globalStateResource.ts#L19-L81)

在 Profiles 选中档案，打开「导出配置档案」，勾选资源并生成 JSON 预览。保存使用预览时生成的内容和现有 Rust 原子写入。取消路径选择保留预览，保存失败显示错误，可更改路径重试。源设置、键位、片段和任务均使用磁盘上的有效档案资源。设置按固定版范围过滤机器专用项，保留其余 JSONC 内容和换行。扩展沿用档案清单的标识、版本、预发行和禁用状态。工作区文件、窗口会话、未保存缓冲区和机器状态文件均不读取。

界面状态把面板对齐、Accounts 可见性及具有对应容器的活动栏固定与徽标写入固定版的 `PROFILE / USER` 键。默认、面板和辅助侧栏位置使用固定版的容器编号。Outline 的独立入口、Alula 的组内放置和 Problems 徽标随 `alula.profile.uiState` 保存，Code-OSS 可读该键，界面解释这些值仍由 Alula 负责。

## 复测

1. 在 `app/` 执行 `flutter test --no-pub test/parity_cfg_16_profile_export_test.dart`。若要保留供固定版读取的全选和部分样本，将 `ALULA_CFG16_PROFILE_FIXTURES` 设为已存在的空目录。用例通过工作台先取消文件选择，再尝试只读文件，最后在有效路径重试并核对预览与写入字节。部分导出仅选择设置和扩展。
2. 将 `tools/vscode-parity/parity-cfg-16-profile-reader.mjs` 复制到固定版 checkout 的 `out/vs/workbench/services/userDataProfile/test/browser/parity-cfg-16-alula-export.test.js`，沿用样本目录变量。运行 `scripts\test.bat --run src/vs/workbench/services/userDataProfile/test/browser/parity-cfg-16-alula-export.test.ts`，完成后移除临时测试文件。
3. 固定版的本地文件处理器读取两个真实文件。全选用例在内存目标应用设置、键位、片段、任务和界面状态，使用固定版扩展读取器核对扩展记录。部分用例核对其余字段完全缺省。探针通过 2 项，固定版 runner 的注册表校验另通过 1 项。

Alula 定向及复制档案回归通过 5 项。Windows 桌面集成通过 2 项，在 `app/` 执行 `flutter test --no-pub -d windows --reporter expanded integration_test/profile_export_desktop_test.dart`。Flutter 测试运行器注入输入，文件、只读属性、原子保存与重试使用本机真实路径。Windows Release 构建通过。

Windows Release 空工作台每秒采样 1 次，持续 30 秒。进程树 Private Bytes 的启动峰值/稳态为默认档案 235.8/214.0 MiB、命名档案 231.2/211.0 MiB。[W2 基线](../../baselines/2026-10-26/alula-w2-empty.md) 为 204.7/189.9 MiB，#231 同口径默认档案为 234.1/213.3 MiB。

全量门禁通过，Flutter 2,847 通过、8 跳过。Rust 格式、Flutter 静态分析和 harness 校验通过。
