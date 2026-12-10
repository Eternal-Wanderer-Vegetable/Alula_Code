# CFG-15 档案界面状态（#229）

固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。固定版以 `PROFILE / USER` 作为可迁移界面状态的口径，档案的 `globalState` 标记可将存储指向默认档案。[GlobalStateResource](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/userDataProfile/browser/globalStateResource.ts#L60-L88) · [档案资源路径](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/userDataProfile/common/userDataProfile.ts#L195-L200)

| 存储键 | Alula 行为 | 固定参考 |
| --- | --- | --- |
| `workbench.panel.alignment` | 保存面板水平对齐方式。 | [layout.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/layout.ts#L2898-L2901) |
| `workbench.activity.showAccounts` | 保存活动栏 Accounts 按钮可见性。 | [globalCompositeBar.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/globalCompositeBar.ts#L862-L867) |
| `workbench.activity.pinnedViewlets2` | 保存内置活动栏入口的顺序和固定选项。 | [activitybarPart.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/activitybar/activitybarPart.ts#L93) · [paneCompositeBar.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/paneCompositeBar.ts#L696-L702) |
| `views.customizations` | 保存内置视图的容器、组内位置和徽标开关。 | [viewDescriptorService.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/views/browser/viewDescriptorService.ts#L659-L723) |

Profiles 的「使用默认档案的界面状态」控制独立 `ui-state.json` 的生效路径。文件只接收上表的状态，通过带锁的小文件更新合并同一路径的不同键。默认档案首次读取已有布局时迁移对应字段。命名档案的原界面状态文件在共享期间保留，关闭共享时恢复。

面板和主侧栏的位置、工作区可见性、分割几何、对话框临时状态和视图组尺寸继续由窗口与工作区管理。已打开文件、UTF-16 选区、脏缓冲区及工作区身份留在原会话恢复路径。固定版面板位置、视图尺寸和部分可见性对应 `WORKSPACE / MACHINE` 或 `PROFILE / MACHINE`。整个状态栏的可见性继续保存为布局偏好。固定版的状态栏条目隐藏另有独立的 `workbench.statusbar.hidden` 键。[layout.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/layout.ts#L2878-L2909) · [viewContainerModel.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/views/common/viewContainerModel.ts#L105) · [statusbarModel.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/statusbar/statusbarModel.ts#L247-L250)

## 复测

1. 用旧版布局的面板左对齐和 Accounts 隐藏启动默认档案，核对新资源迁移。A 和 B 各用独立工作区，在设置不同对齐方式的同时保留各自的面板停靠位置。
2. B 启用默认界面状态，实时读取默认对齐和 Accounts 状态。修改默认资源，核对 B 同窗口更新。在 B 修改对齐，核对写入默认文件和 B 自己文件中保存的对齐值。关闭共享，恢复 B 的原对齐。
3. 在 B 的工作区切到 A 后重开，再回 A 自己的工作区复查。两个工作区均恢复各自的文件、脏文本、UTF-16 选区和物理面板位置，同用 A 的对齐。
4. 用单元测试注入并发更新、未知键、损坏文件，核对不同键合并、窗口数据过滤与原文件保留。

固定参考的档案服务通过 30 项，视图描述符套件通过 15 项。Alula 专项测试 38 项通过。Windows 桌面集成复测 2 项通过，在 app/ 执行 `flutter test --no-pub -d windows --reporter expanded integration_test/profile_ui_state_desktop_test.dart`。测试运行器用实际桌面工作台、保存文件和档案切换命令完成迁移、共享和两工作区恢复。

Windows Release 构建通过。以每秒 1 个样本采集 30 秒，Private 启动峰值/稳态为空工作台默认档案 235.5/215.3 MiB、共享界面状态的命名档案 232.3/211.6 MiB。[W2 空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md) 为 204.7/189.9 MiB。#228 同口径默认档案采样为 235.7/214.7 MiB。

全量门禁通过，Flutter 2,840 通过、8 跳过。Rust 格式、Flutter 静态分析和 harness 校验通过。
