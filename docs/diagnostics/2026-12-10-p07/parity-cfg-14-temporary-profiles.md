# parity-cfg-14 临时配置档案（Issue #221）

固定 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 从 `New Window with Temporary Profile` 创建空白临时档案。活跃档案使用 `Temp N` 命名。普通改名保留临时状态，显式保留沿用原 ID。窗口解除最后一个关联后清理临时档案。固定版通用档案服务 30 项通过，其中包含临时创建、编号、改名与保留。[临时新窗命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/userDataProfile/browser/userDataProfileActions.ts#L14) · [档案服务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/userDataProfile/common/userDataProfile.ts#L357) · [关闭处理](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/userDataProfile/electron-main/userDataProfilesHandler.ts)

## 运行行为

- 在命令面板运行「使用临时档案打开新窗口」会生成一个空白档案、独立的会话路径和窗口使用记录。设置和键位沿用既有资源路径规则，首次打开时在自身目录创建。
- 临时窗口可从 Profiles 编辑名称和图标。点「保留配置档案」并保存名称后，现有 ID、文件和目录成为命名档案，使用该档案的窗口关闭时保留资源。
- 普通新窗口继承同一临时档案时，启动前先登记它的会话路径。已有关联档案的目标工作区优先使用该关联。所有者的记录在正常关闭或离开临时档案时释放，最后一个所有者释放后清理其资源目录。清理失败的已释放档案在后续启动可重试，默认窗的档案列表隐藏这些条目。
- 文件夹清理限于规范化路径下登记 ID 对应的档案资源目录。工作区和会话文本沿用已有恢复路径。强制终止没有正常关闭回调，临时档案的使用记录继续跟随其会话。恢复该会话并正常关闭后完成清理。

## 复测

1. 从已有设置和键位的命名档案打开两份临时窗。确认初始没有设置和键位文件，分别改写用户设置、配置不同的键位。核对来源档案原字节与两个临时窗的键位行为。
2. 从其中一个临时窗在新窗口打开未关联目录，核对两个窗口共用该临时档案。先关闭一个窗口确认文件仍在，再关闭最后一个窗口检查该资源目录已清理。核对另一份临时档案仍可用。
3. 在 Profiles 中修改另一份临时档案名称，再使用「保留配置档案」。关闭后检查保留档案的 ID、设置与键位字节，重新打开默认窗核对释放的临时档案已从列表移除。
4. 先构建核心库，在 `app/` 执行 `flutter test test/parity_cfg_14_temporary_profiles_test.dart test/parity_cfg_14_workspace_profiles_test.dart test/parity_cfg_14_active_profile_test.dart test/parity_cfg_14_default_profile_test.dart test/parity_cfg_14_named_profiles_test.dart`。

## 实际结果

- Windows Release 从命名档案实际启动两个独立临时窗，用原生热键验证各自的键位。共享窗口依次正常关闭，最后一窗清理其目录，第二份档案的设置保留。记录原命名和默认档案的设置、键位原字节。
- Flutter 专项通过 Profiles 实际编辑设置、临时改名和保留。Windows Release 复验保留路径写入后正常关闭及默认窗独立重开。
- Windows 全量 bash init.sh 通过，Flutter 2,822 项通过、8 项跳过，Flutter 静态分析无问题，Harness 100/100。
- Windows Release 空窗用 `mem-probe` 每秒采集一次，共 30 秒。进程树 Private Bytes 峰值 232.8 MiB，尾部中位数 211.6 MiB。#220 同口径为 233.7 / 214.5 MiB，W2 空窗基线为 204.7 / 189.9 MiB。[#220 采样](parity-cfg-14-workspace-profiles.md) · [空窗基线](../../baselines/2026-10-26/alula-w2-empty.md)
