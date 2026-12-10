# CFG-15 档案扩展（#230）

固定版 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 在工作台扩展菜单提供「将扩展应用于所有配置档案」。操作面向已安装的用户扩展，排除内置、默认全应用和工作区范围扩展。切回档案范围后，默认档案和操作档案保有该扩展。编辑器的禁用状态按档案保存。[菜单条件](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/extensions/browser/extensions.contribution.ts#L1814-L1829) · [范围切换](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/extensionManagement/common/abstractExtensionManagementService.ts#L222-L247) · [禁用状态](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/extensionManagement/common/extensionEnablementService.ts#L51-L91)

Alula 在 Profiles 的所选档案下显示固定版的内置标识及版本，实际可用项使用随发行包交付的片段清单识别。可从用户配置目录的 `extensions/<包目录>/package.json` 读取本机已有扩展及其声明式片段。读入的片段文件必须位于该包目录内。选择器按当前档案读取，磁盘读取和条目数量有上限。A 禁用随附 JavaScript 扩展时，A 的片段选择器隐藏其贡献，B 继续显示。对本机扩展启用共享后，各档案仍可独立禁用贡献。

Profiles 的「复制清单」和「导入清单」使用固定版条目结构，包含 `identifier.id`、可选 UUID、显示名称、固定版本、预发行、全应用范围及禁用状态。清单记录使用现有档案登记表的原子更新路径。缺失包保留版本要求并标为待安装，版本不符显示本机版本与要求版本。P13 负责下载、安装、认证和扩展主机，这里的可用性对应当前可读取的声明式片段。[固定版扩展资源](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/userDataProfile/browser/extensionsResource.ts#L31-L37) · [固定版导出](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/userDataProfile/browser/extensionsResource.ts#L114-L140)

## 复测

1. 打开档案 A 的 JavaScript 文件，通过「插入片段」寻找内置 Method Definition。到 Profiles 的「扩展」中禁用 `vscode.javascript`，核对同一文件的候选消失。
2. 使用含 `contributes.snippets` 的本机包 `demo.notes`。A 启用后选择 `labnote`，核对 Rust 编辑缓冲区内的片段正文和磁盘文件。将扩展应用于所有档案，切到 B 并重新加载窗口，核对 B 同时显示两种贡献。
3. 在 A 取消共享，重新打开 B 并核对本机贡献消失。默认档案和 A 的选择仍可独立读取。
4. 向 A 导入缺失扩展要求，在界面核对版本、缺失及禁用状态，读回可移植清单核对 UUID 和版本。损坏清单集中验证失败后原记录保留。

固定版档案和扩展启用套件通过 174 项，93 个内置标识及版本与锁定清单逐项一致。使用 `parity-cfg-15` 前缀在 `app/test/parity_cfg_15_profile_extensions_test.dart` 登记磁盘与实际工作台用例。定向测试 5 项通过。Windows 桌面集成测试 2 项通过，在 `app/` 执行 `flutter test --no-pub -d windows --reporter expanded integration_test/profile_extensions_desktop_test.dart`。测试使用实际 Windows 工作台和 Rust 缓冲区，输入由 Flutter 测试运行器注入。

全量门禁通过，Flutter 2,842 通过、8 跳过。Rust 格式、Flutter 静态分析和 harness 校验通过。

Windows Release 构建通过。用隔离的用户目录启动五个独立进程，按 A 独立、B 独立、B 共享、B 取消共享、A 保留的顺序复验。每次在实际工作台用键盘打开片段选择器，通过会话日志核对插入和未命中，在 A 独立与 B 共享时保存正文并核对磁盘字节。本机包清单保持原字节。

以每秒 1 个样本采集 30 秒，Private 启动峰值/稳态为空工作台默认档案 235.6/214.9 MiB、命名档案 234.2/213.5 MiB。[W2 空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md) 为 204.7/189.9 MiB。#229 同口径的默认档案采样为 235.5/215.3 MiB。
