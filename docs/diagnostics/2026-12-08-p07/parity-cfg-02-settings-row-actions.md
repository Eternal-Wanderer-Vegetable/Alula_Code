# CFG-02 Settings 行重置与复制

Issue #188 对照 Windows 桌面 Code OSS 1.145.0，固定提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。行菜单可以通过省略号、右键或选中行后的 Shift+F9 打开。Escape 关闭菜单并恢复列表焦点和原行选中状态。设置行同时显示有效值、来源和当前目标的已修改、继承、默认值或锁定状态。

重置调用现有的局部 JSONC 移除操作。已配置的键从当前目标移除，随后重新求值。默认项可触发重置，目标文件中的键缺失时操作无写入。受管理项的菜单保留重置操作，策略服务拒绝写入并显示原因。未保存的多根工作区没有可写的工作区配置文件，该目标的重置不可用。 [固定版重置动作](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/settingsTree.ts#L2238-L2255) · [固定版策略写入检查](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/configuration/common/configurationEditing.ts#L510-L514)

复制 ID 写入设置键。复制 JSON 写入可粘贴到设置文件中的属性片段，嵌套值使用两空格缩进。有策略时复制受管理值，其他设置复制当前目标中的值或注册默认值。以 `editor.fontSize` 为例，用户值为 17、目录值为 22。重置目录值后，Alula 的有效值显示从用户继承 17，固定版和 Alula 的目录目标均复制注册默认值 14。 [固定版行模型](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/settingsTreeModels.ts#L312-L333) · [固定版复制动作](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/settingsTree.ts#L2752-L2786)

| 用例 | 复测步骤与断言 |
| --- | --- |
| `parity-cfg-02-row-reset` | 多根工作区的左根、右根和用户分别设置 `editor.fontSize` 为 22、31、17。选择左根并从行右键重置。逐字节回读左根的 BOM、CRLF、注释和相邻属性，核对用户文件、右根和工作区清单的内容，以及左根行的继承状态。再重置用户值并对缺少该键的用户文件重复重置。 |
| `parity-cfg-02-row-copy-focus` | 左根的复制操作从系统剪贴板分别回读 `editor.fontSize` 和 `"editor.fontSize": 22`。重置后读取 `"editor.fontSize": 14`。Shift+F9 打开菜单，Escape 关闭，检查选中行和设置列表键盘焦点。 |
| `parity-cfg-02-row-policy` | 注入 `AllowedExtensions` 策略。在扩展目录打开 `extensions.allowed` 行，检查锁定状态、嵌套 JSON 剪贴板内容及拒绝原因，原样回读用户文件。用 `editor.fontFamily` 对拍 Unicode 文本。 |

## 复测命令

```bash
bash scripts/build_core.sh
cd app
flutter test --no-pub --reporter expanded test/parity_cfg_02_settings_row_actions_test.dart
flutter test --no-pub --reporter expanded integration_test/settings_row_actions_desktop_test.dart -d windows
```

固定版 Windows 桌面使用隔离配置目录。已读取 ID、标量 JSON、包含对象的 `editor.rulers` 数组 JSON，以及目录重置后的默认 JSON。默认项可触发重置，测试文件字节保持原样。目录重置后仅目标根键消失。Shift+F9 打开菜单，Escape 后焦点返回设置行的覆盖指示。固定版锁定行为依据菜单实现和配置服务写入检查。Alula Windows 桌面运行两项工作台用例，使用真实 Rust 核心和系统剪贴板，策略读取使用独立夹具。Linux、macOS 原生交互和逐像素对照待验收。

GitNexus 绑定独立工作树和基线 `f3e1c8b2`。设置列表的直接调用方为 Settings 页面构建，前后检查均为 LOW。共享 JSONC 写入入口的前置风险为 HIGH，涉及工作台构建、命令注册和初始化。刷新图谱后的全量差异检查覆盖 8 个文件，报 CRITICAL，复查分别报告 339 和 391 条关联流程，包含新增桌面测试 `main` 与其他同名入口的关联。检查未报告 partial 或 truncated。

Windows 启动基线通过，Flutter 2,560 项通过、8 项跳过。提交前完整 `bash init.sh` 退出码为 0，Rust workspace 测试、Clippy 和核心库构建通过，Flutter 2,562 项通过、8 项跳过。另跑 `cargo fmt --check`、`flutter analyze --no-pub`、CFG-01 清单和默认值对账及仓库 Harness，均通过。
