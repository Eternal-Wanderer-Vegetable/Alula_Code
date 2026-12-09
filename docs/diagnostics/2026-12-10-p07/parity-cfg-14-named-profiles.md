# parity-cfg-14 空白命名档案（Issue #218）

固定 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 将命名档案的显示名称与资源 ID 分开。默认档案的名称、图标与删除受保护。删除通过确认，并先更新档案列表。[默认与命名档案服务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/userDataProfile/common/userDataProfile.ts) · [编辑器模型](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/userDataProfile/browser/userDataProfilesEditorModel.ts)

## 运行路径

- 「文件 → 首选项 → 配置档案」和命令面板打开同一编辑器。`off` 打开标签，`some` 与 `all` 使用模态编辑器。移回标签会保留选中的档案。保存和删除后焦点返回列表，关闭可返回此前的工作台焦点。
- 用户可以创建空白档案，为命名档案编辑名称和图标，或确认删除。图标以稳定 ID 保存。当前选择包括默认、代码、终端、书本、实验、云、数据库和星标。
- 档案目录由 ID 解析为 `~/.alula/profiles/<id>`，按需创建资源。默认档案继续使用已有用户目录。登记表位于 `~/.alula/profiles.json`，写入时在锁内读取当前记录，完整写入同目录临时文件，再原子替换。移除档案提交登记表更新，旧资源目录可留待恢复或清理。

## 复测

1. 在首选项入口创建两份空白档案，修改第一份名称和图标，重新打开后核对 ID、图标和列表。依次验证空名、重复名称、取消创建和取消删除。
2. 确认删除第一份，重新打开后核对第二份仍可见，并验证模态移回标签后选中的档案。切换 `off` 后通过原资源路径打开设置和键位。
3. 模拟临时文件写入失败以及登记表损坏，核对登记表和已存在的档案资源字节，移除故障条件后重试。验证两个独立存储实例并发写入时两份档案均保留。
4. 构建 Rust 核心后，在 `app/` 执行 `flutter test test/parity_cfg_14_named_profiles_test.dart test/parity_cfg_14_default_profile_test.dart`。固定版的 `UserDataProfileService (Common)` 30 项通过。

Windows 本地专项 6 项通过。全量 bash init.sh 通过，Flutter 2,815 项通过、8 项跳过，静态分析无问题。Harness 登记 100/100 通过。
