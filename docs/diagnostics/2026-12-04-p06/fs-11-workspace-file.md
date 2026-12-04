# FS-11 读取和打开 JSONC 工作区文件

Issue #79 对应 feat-573，基线为 PR #126 合入后的 `f0af49bf`。

| 场景 | 行为 |
| --- | --- |
| 打开工作区 | 从“文件 → 从文件打开工作区…”或命令面板选择 `.code-workspace`。相对根以配置文件所在目录为基准。绝对路径、本地文件 URI、有序去重、空根列表以及自定义显示名均经过复验。 |
| 识别配置 | 允许注释和尾逗号。识别 `settings`、`tasks`、`launch` 对象和默认工作区 schema `vscode://schemas/workspaceConfig`，保留显式 `$schema`。 |
| 打开失败 | 在关闭编辑器或启动新窗之前完成解析。语法错误提示行列号，字段类型错误提示字段位置。可在原窗口继续编辑和保存。 |
| 再次打开 | 最近项目和会话记录保存配置文件路径。重启重新读取磁盘上的配置，3 个根和 0 个根的工作区都可以恢复。 |

固定版运行时对部分语法和文件夹项采用容错解析。Alula 在 JSONC 语法或上述字段结构出错时提示并停止切换，避免用不完整的根配置替换当前会话。本地读取上限为 4 MiB。

[固定版工作区路径解析](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/workspaces/common/workspaces.ts#L198-L235) · [固定版工作区配置模型](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/configuration/common/configurationModels.ts#L18-L79) · [固定版 schema](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/api/common/configurationExtensionPoint.ts#L379-L464)

## 复测命令

```bash
# 固定版 checkout 必须含编译后的 out/。
node tools/vscode-parity/parity-fs-11.mjs "/path/to/pinned-code-oss"
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_fs_11_test.dart test/parity_fs_09_test.dart test/parity_fs_10_test.dart test/recent_history_store_test.dart test/welcome_page_test.dart
```

## 验证记录

- 固定版 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的编译产物在 Windows 与 WSL2 Ubuntu 24.04 均通过共享配置夹具。夹具调用 JSONC 解析器、根转换、工作区配置模型和 schema 注册表。
- Windows 专项 30 项通过，包含 6 项 FS-11 用例。Flutter 静态分析及 Rust 格式检查通过。
- WSL2 Ubuntu 24.04 完整门禁通过，包含 Rust 测试、Clippy、动态库构建和 Flutter 2,316 项通过、4 项跳过。基线全量偶发的正则替换失败在同一基线独立复跑 14 项通过。
- 图谱以 2048 KiB 文件阈值包含主工作台。打开路由有 3 个直接调用方和 2 条关联流程，风险为 LOW。最近项目模型影响为 MEDIUM。命令回调与工厂构造的未解析边通过源码和专项复核。

## 待验收

- macOS 实机、原生窗口交互及视觉对照、网络卷、远程工作区 URI 和自定义 schema 在线解析。
- Issue #80 跟踪写入、Save Workspace As 和路径 roundtrip。工作区设置应用、任务运行与调试启动由各自服务切片覆盖。
