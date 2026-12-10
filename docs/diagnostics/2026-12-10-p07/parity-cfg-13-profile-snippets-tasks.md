# CFG-13 / CFG-15 档案片段与用户任务（#228）

固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。

| 对账项 | 固定参考 | Alula |
| --- | --- | --- |
| 生效资源 | [userDataProfile.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/userDataProfile/common/userDataProfile.ts#L195-L200) | Profiles 详情分别保存 `useDefaultFlags.snippets` 和 `useDefaultFlags.tasks`。活动档案的片段目录与任务路径分别按各自的标记定位。 |
| 片段发现和编辑 | [snippetsService.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/snippets/browser/snippetsService.ts#L461-L501) · [configureSnippets.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/snippets/browser/commands/configureSnippets.ts#L112) | 配置命令定位语言文件，选择器按当前片段目录和工作区根重新读盘。旧选择器失效后，回调无法创建文件、插入片段或更新排序。使用记录仍属于当前档案。 |
| 用户任务编辑 | [tasksResource.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/userDataProfile/browser/tasksResource.ts) · [abstractTaskService.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/tasks/browser/abstractTaskService.ts#L1842-L1848) | 固定版的档案模型提供独立的 `tasksResource`，任务命令从设置目录推导用户文件。按 #228 的独立开关验收，Alula 的命令使用档案的 `tasksPath`，已有文件保持原字节，首次创建仍提供模板。 |
| 监听与路径切换 | [snippetsService.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/snippets/browser/snippetsService.ts#L470-L501) | 复用工作台文件监听和编辑器磁盘检查。重指向后，只对生效的任务和片段路径处理档案事件。已开的旧文件保留原路径和草稿。工作区资源继续按工作区根定位。 |

## 复测

1. 创建 A、B 和默认档案，分别放置同前缀的 Rust 片段与同一标签的任务。A/B 的候选、用户任务入口、文件读写分别落到自己的资源。
2. 打开 A 的片段选择器，在选择前启用默认片段。旧候选无法插入，再次打开选择器可选默认片段与原有项目片段。配置语言片段打开默认 JSON，保存与外部热更新反映到生效文件。
3. 在 Profiles 详情启用任务共享，并核对用户任务入口、写入和热更新。旧任务缓冲保持原文件身份。关闭片段共享并启用设置共享，核对片段回到 A，任务仍共享。关闭任务共享时重新读取 A 文件。
4. 切到 B 并修改用户任务和 Rust 片段，复查默认及 A 的文件内容，并逐字节核对项目任务与项目片段。

固定参考的档案服务 30 项通过。片段浏览器测试 32 项通过、1 项待测。

Windows 桌面集成复测 2 项通过。构建核心后在 app/ 中运行 flutter test --no-pub -d windows --reporter expanded integration_test/profile_snippets_tasks_desktop_test.dart。测试运行器注入输入事件，使用桌面工作台的文件写入及监听，覆盖旧选择器、A/B、独立组合、恢复和项目文件。

44 项专项测试通过，覆盖语言片段、项目片段、随附片段、用户任务、档案资源与片段插入。

Windows Release 在独立的 Alpha、Beta 进程中通过真实 Windows 按键选择片段、打开任务及保存。Alpha 复验了片段与任务分别启用和取消共享、默认文件的真实写入及项目片段。Beta 复验了同前缀片段和同标签任务的本档案来源，核对 Alpha、默认和项目任务文件原字节。

Windows Release 采样 30 秒，每秒 1 个样本。Private 启动峰值/稳态为空工作台默认档案 235.7/214.7 MiB、共享片段和任务的命名档案 233.0/213.5 MiB。[W2 空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md) 为 204.7/189.9 MiB，#227 同口径默认档案采样为 234.2/223.7 MiB。

全量门禁通过，Flutter 2,838 通过、8 跳过。Rust 格式、Flutter 静态分析及 harness 校验通过。
