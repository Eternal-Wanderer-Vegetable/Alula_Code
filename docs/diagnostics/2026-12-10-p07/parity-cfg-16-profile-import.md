# CFG-16 导入本地 .code-profile（#233）

固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。本地处理器先读取文件，解析模板名称与资源。遇到同名档案时确认替换或取消，更新保留原档案 ID、资源继承与工作区关联。资源应用跳过沿用默认档案的项。 [模板读取](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/userDataProfile/browser/userDataProfileImportExportService.ts#L319-L370) · [同名确认与更新](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/userDataProfile/browser/userDataProfileImportExportService.ts#L461-L479) · [继承与资源应用](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/userDataProfile/browser/userDataProfileImportExportService.ts#L180-L220)

在 Profiles 打开「导入配置档案」，从文件列表或路径选择本地 `.code-profile`。文件打开后显示名称、可用类别和每类内容，通过勾选决定应用的资源。未知字段会提示并忽略。缺名称、资源正文类型不符、无效 JSON 及不安全的片段名称会在写入前报告。固定版和 Alula 导出的设置、键位、片段、任务、界面状态和扩展清单使用相同入口。Code-OSS 的通用界面状态映射到现有档案键，Alula 专属键可保留导出时的布局。

新名称创建命名档案，同名更新仍需确认。原档案沿用默认资源时保留该继承关系。默认档案受保护，导入文件可以换名创建命名档案。设置保留目标的机器专用值，片段按文件名合并。扩展应用清单中的引用及选项，保留其他本机选择。缺失扩展继续作为要求保存，安装和扩展执行归 P13。

导入在档案登记锁内准备副本与备份，再发布选中资源并原子更新登记。登记失败会恢复已发布资源。回滚若也遇文件系统错误，界面保留备份路径以便恢复。源档案文件、未选资源、工作区关联和活动档案选择保持可用。

## 双向复测

1. 将 `tools/vscode-parity/parity-cfg-16-pinned-profile-export.mjs` 放到固定版 checkout 的 `out/vs/workbench/services/userDataProfile/test/browser/parity-cfg-16-pinned-export.test.js`。将 `ALULA_CFG16_PINNED_EXPORT` 设为隔离目录中的输出文件。运行 `scripts\test.bat --run src/vs/workbench/services/userDataProfile/test/browser/parity-cfg-16-pinned-export.test.ts`。探针用固定版导出服务、六个资源写入器和本地文件处理器产生实际文件。
2. 沿用上述文件路径环境变量，在 Alula 的 `app/` 执行 `flutter test --no-pub test/parity_cfg_16_profile_import_test.dart`。验证无效来源、未知字段、缺名称、取消同名确认、部分更新、目录登记失败回滚，以及切换后由导入设置控制的工作区文件可见性。
3. 按 [#232 复测](./parity-cfg-16-profile-export.md) 生成 Alula 输出，并用固定版读回探针检查全选和部分文件。

默认情况下，测试使用同构合成档案。当前复测使用固定版实际生成的档案。固定版导出验证通过 1 项，反向读回通过 2 项，两个 runner 各通过注册表校验。Alula 定向与相关回归 11 项通过。

Windows 桌面集成通过 4 项，在 `app/` 带固定版样本变量执行 `flutter test --no-pub -d windows --reporter expanded integration_test/profile_import_desktop_test.dart`。Flutter 测试运行器注入界面输入，文件、登记回滚和重新打开使用 Windows 实际路径。Windows Release 构建通过。

空工作台每秒采样 1 次，持续 30 秒。进程树 Private Bytes 的启动峰值/稳态为默认档案 234.0/212.7 MiB、命名档案 231.8/211.5 MiB。[W2 基线](../../baselines/2026-10-26/alula-w2-empty.md) 为 204.7/189.9 MiB，#232 同口径的默认档案为 235.8/214.0 MiB。

本地首轮门禁在 FS-02 测试清理空工作区时遇到 Windows 文件占用（errno 32）。定向重试仍遇清理问题。随机顺序复跑通过 FS-02，现有 Outline 用例出现 8 个失败。使用逐字节对照过的相同暂存变更，在新的工作树按常规顺序运行全量门禁，Flutter 2,851 通过、8 跳过。Rust 格式、Flutter 静态分析和 harness 校验通过。
