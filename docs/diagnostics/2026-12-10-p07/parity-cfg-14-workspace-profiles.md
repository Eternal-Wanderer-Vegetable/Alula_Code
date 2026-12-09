# parity-cfg-14 工作区关联及新窗档案（Issue #220）

固定 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 根据 URI 区分文件夹与已保存工作区，用备份身份区分空窗。显式选择的新窗口档案优先。普通工作区打开时优先用已有的工作区档案，其次沿用来源档案或默认档案。固定版通用档案服务 30 项通过，Electron 主进程档案服务 9 项通过，覆盖文件夹、多根工作区和空窗关联。[窗口选择顺序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/windows/electron-main/windowsMainService.ts#L1730) · [工作区关联](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/userDataProfile/common/userDataProfile.ts#L518) · [新窗选择](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/userDataProfile/browser/userDataProfile.ts#L247)

## 实现

- 文件夹使用规范化目录路径，已保存的多根工作区使用规范化的 `.code-workspace` 文件路径。切换当前工作区的档案，会在原子登记表保存此关联。另存工作区时，将当前命名档案登记到新文件路径。
- 目录和工作区文件能从关联读回活动档案。再用工作台的正常路径打开时，已有关联优先于来源档案。如果在同窗打开，工作台用已有的关闭编辑器确认和重载路径。
- 选择默认档案或「解除当前工作区与配置档案的关联」会让该工作区回到默认档案。删除命名档案时，在同一次登记表更新中把相关工作区设为默认。此记录使工作区从命名档案窗口再次打开时仍能正确回退。
- 「使用配置档案打开新窗口」显示档案选择器，打开具有独立会话路径的空窗。所选档案跟随该空窗的会话，取消选择保留来源窗口。无磁盘身份的未命名多根工作区沿用空窗规则。
- 启动时先从现有会话确定路径，再载入档案资源。工作台消费同一份已校验的会话正文，避免为档案选择重复读取脏文本。重启发生时，首选项、键位和窗口样式按目标档案加载。

## 复测

1. 建立两个成员目录及一份 `.code-workspace`。给单文件夹和多根工作区分别切换命名档案，关闭后用「打开最近的项目」重开。核对各自的活动档案和键位，在同一台机器同时打开二者。
2. 将当前文件夹另存为工作区，核对新文件关联和原目录关联。取消后再确认解除当前关联，回到默认档案。删除另一份关闭窗口所用的档案，从仍使用命名档案的来源窗口重开并核对默认键位。
3. 从命名档案窗口执行「使用配置档案打开新窗口」，取消一次再选择其他档案。核对来源和新窗的资源配置、会话路径，使用新空窗已有会话路径恢复活动档案。
4. 先构建核心库，在 `app/` 执行 `flutter test test/parity_cfg_14_workspace_profiles_test.dart test/parity_cfg_14_active_profile_test.dart test/parity_cfg_14_default_profile_test.dart test/parity_cfg_14_named_profiles_test.dart test/parity_fs_11_test.dart`。

## 实际结果

- Windows Release 两次从实际「打开最近的项目」路由打开文件夹和 `.code-workspace`，同时用两个窗口的原生热键核对各自档案。解除关联和删除后的重开都使用默认键位。取消新窗口未创建会话目录，显式选择的新空窗能在独立重开后沿用档案，来源窗口的档案 ID 和登记表字节保持原值。
- Windows Release 的同窗打开路径也完成原生重载，旧进程正常退出，工作区关联生效并沿用原窗口会话。另存、关联写入回滚和启动会话单次消费由本地专项覆盖。
- Windows 本地针对档案和 FS-11 的专项共 20 项通过。全量 bash init.sh 通过，Flutter 2,820 项通过、8 项跳过，静态分析无问题，Harness 100/100。
- 空窗 Release 用 `mem-probe` 每秒采集一次，共 30 秒。Private Bytes 峰值 233.7 MiB、尾部中位数 214.5 MiB。#219 同口径为 234.1 / 213.8 MiB，W2 空窗基线为 204.7 / 189.9 MiB。[#219 采样](parity-cfg-14-switch-active-profile.md) · [W2 基线](../../baselines/2026-10-26/alula-w2-empty.md)
