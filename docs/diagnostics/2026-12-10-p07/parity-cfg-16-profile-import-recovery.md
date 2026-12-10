# CFG-16 档案导入失败、恢复与重试（#234）

固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。固定版在本地导入中确认目标档案，并分步骤报告设置、键位、片段、任务、界面状态和扩展的应用。Alula 保留 [#233 的固定版导入格式及双向复测](./parity-cfg-16-profile-import.md)，在本地登记锁内增加写入记录和重启恢复。[固定版导入与资源应用](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/userDataProfile/browser/userDataProfileImportExportService.ts#L146-L220)

选择名称和资源并确认后，导入先在档案存储旁写入待发布副本和原文件备份，再发布恢复记录。记录包含目标档案、逐文件路径、原文件是否存在和新建目录。设置、键位、任务、界面状态及片段逐项发布，扩展清单随登记提交。登记和提交标识一起替换。对话框报出确认、准备、资源写入或登记提交阶段及相关资源。失败后可保持名字和勾选并重试。

重开时，未登记提交的导入恢复已替换的文件，并移除事务新建的资源和空目录。恢复期间保留原文件备份，允许恢复再次被打断。已登记提交的导入保留新资源并清理备份。若磁盘错误也阻止恢复，保留记录和备份供下次重试。测试覆盖进程终止时的恢复。记录发布之前中断可能留下隐藏的准备目录，此时尚未写入档案资源或发布登记。

既有档案登记和读取在没有恢复记录时直接沿用普通路径。Windows 首轮及第二轮全量门禁各有 2,855 项通过、8 项跳过，同一个工作区档案用例在清理目录时收到 errno 32。相同基线的定向用例 3 项通过。系统探针在失败用例尾部观察到 `profiles.json.lock` 仍被占用。移除普通路径上的异步恢复检查后，该用例的定向复跑通过。最终暂存代码的补丁哈希在两个工作树一致。全量 `bash init.sh` 通过，Flutter 2,856 项通过、8 项跳过。`cargo fmt --check`、`flutter analyze --no-pub` 和 harness 校验均通过。

## 复测

- 在 `app/` 运行 `flutter test --no-pub test/parity_cfg_16_profile_import_recovery_test.dart`。子进程分别在同名更新第二项写入前、新建档案第二项写入前、登记提交后且清理前被终止。重开校验登记及相关文件的 FNV-1a 哈希、原活动档案 ID、未选任务原字节和恢复记录的清理。同名更新重试的选中资源与独立的一次成功导入一致。
- 现场将第二个资源设为只读，确认前一个资源已经替换。回滚恢复原哈希并保留活动选择，解除只读后按同一资源选择重试。另有覆盖 256 个长 Unicode 片段名的恢复记录，验证大小上限可容纳有效记录。
- 在 `app/` 运行 `flutter test --no-pub -d windows --reporter expanded integration_test/profile_import_recovery_desktop_test.dart`。Windows 桌面运行器注入对话框操作，验证错误阶段及路径、勾选状态、名称和同一次预览的再次提交。桌面 1 项通过，Windows Release 构建通过。最终档案导入、导出、复制与扩展相关定向测试共 16 项通过。
- 空工作台每秒采样一次，持续 30 秒。最终 Windows Release 在全量测试结束后复采，默认档案启动峰值/稳态为 234.0/213.2 MiB，命名档案为 232.9/212.7 MiB。#233 的对应数据为 234.0/212.7 MiB、231.8/211.5 MiB。[W2 基线](../../baselines/2026-10-26/alula-w2-empty.md) 为 204.7/189.9 MiB。
