# CFG-15 档案设置与键位资源（#226）

固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。

| 对账项 | 固定参考 | Alula |
| --- | --- | --- |
| 资源路径 | [userDataProfile.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/userDataProfile/common/userDataProfile.ts#L195-L200) | 默认档案沿用 `~/.alula/`。命名档案持有自己的目录，设置和键位分别按 `useDefaultFlags` 解析路径。 |
| 编辑共享标记 | [userDataProfilesEditorModel.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/userDataProfile/browser/userDataProfilesEditorModel.ts#L383-L400) | Profiles 的 Details 提供两个独立开关。沿用目录清单版本，旧记录缺省为独立资源。保存只写此次修改的标记，原有文件保留原字节。 |
| 活动档案更新 | [userDataProfileManagement.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/userDataProfile/browser/userDataProfileManagement.ts#L177-L205) | 当前窗和辅助窗口重新读取有效资源，设置监听、快捷键监听及系统注册跟随生效路径。切回独立资源后重新读取档案原文件。 |

用户任务按有效设置文件目录定位。片段仍从档案自己的片段目录读取。工作区资源沿用原有路径和层级。

## 复测

- 准备 Alpha 和 Beta 档案。在各自的设置中分别设置 `window.openFilesInNewWindow` 为 `off` 和 `on`，给同一个 F10 键配置两个不同命令。Windows Release 实测三次启动及 Alpha → Beta → Alpha，分别通过真实打开资源、文件打开路径造成的窗口变化和编辑命令确认档案来源。
- 在 Profiles 的 Details 中先启用 Settings，再独立启用 Keyboard Shortcuts。在一个已打开的窗口分别核对两个 JSON 入口。修改默认文件，等待监听刷新后用同一窗口再次验证设置和按键。禁用共享后确认原 JSON 字节和行为恢复。产品组件测试覆盖 Details 保存、Explorer 设置热更新和真实 Flutter F8 事件，Windows Release 通过活动清单原子更新复验同一窗口、重新启动及原文件恢复。
- 在打开的 Windows 辅助窗口中，通过互斥系统注册测得独立 F6 → 默认 F7 → 独立 F6。三个阶段的辅助窗口 HWND 和进程保持一致，关窗后释放注册。
- 固定参考的档案服务测试 30 项通过。档案、设置刷新和键位的 18 项专项测试通过，包含旧清单和两个独立标记并发保存。
- Windows Release 启动，空工作台采样 30 秒，每秒 1 个样本，Private 启动峰值 234.7 MiB，稳态 213.9 MiB。[W2 空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md) 为 204.7 / 189.9 MiB。#224 同口径采样为 235.3 / 214.6 MiB。
- 提交前全量门禁 `bash init.sh` 通过，Flutter 2,834 通过，8 跳过。Rust 格式、Flutter 静态分析和 harness 校验通过。
