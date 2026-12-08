# CFG-02 Settings 标量与枚举控件

Issue #186。固定参考为 Windows 桌面 Code - OSS 1.145.0，提交 4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e。参考的设置列表用复选框、文本输入、数值输入和枚举选择器编辑注册项。数值校验失败时在当前行显示错误，维持输入焦点和原磁盘值。写入选择当前用户、工作区或文件夹目标。用户值恢复为注册默认值时删除用户覆盖。[固定版控件与校验](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/settingsTree.ts) · [固定版写入路由](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/settingsEditor2.ts)

Alula 按随附注册表的类型和枚举生成控件，与设置 JSONC 诊断共用类型、区间和选项校验。输入停顿 500 毫秒提交字符串和数值，也可按 Enter 提交。复选框和枚举在选择后立即提交。行内错误包含校验信息和结构化写入失败原因。切换目标时重新读取所选目标的有效值，并释放上一目标尚未提交的输入。受管理策略控制的项显示锁定原因，未保存多根工作区的工作区目标提示先保存清单。

## 复测与证据

| 用例 | 固定版注册键和操作 | Alula Windows 工作台回归 |
| --- | --- | --- |
| parity-cfg-02-boolean | 切换 `editor.formatOnSave` 为 `true` | 用户 JSONC 写入布尔值，关闭并重开工作台后复选框仍选中 |
| parity-cfg-02-string | 编辑 `editor.fontFamily` 为 `Example Mono` | 输入 `Example Mono 🎨`，从当前文本框、磁盘和重开后的文本框分别回读 |
| parity-cfg-02-number | 将 `editor.fontSize` 从 16 改为 24.5 | Enter 提交后，界面、目标 JSONC 和重开值均为数值 24.5 |
| parity-cfg-02-enum | 将 `files.autoSave` 从 `off` 改为 `afterDelay` | 用户文件和重开状态同步，改回 `off` 后移除用户覆盖 |
| parity-cfg-02-validation | 在字号输入 `101`，检查上限 100 的提示和输入焦点 | 左根保留字号 22 和原始字节。从磁盘加载的非法枚举 `typo` 带行内错误，菜单只列注册值，Escape 返回下拉框焦点。改选 `onFocusChange` 后回读磁盘和重开值 |
| parity-cfg-02-targets | 两个根各有 `.vscode/settings.json`，以目标菜单切换 | 两个同名根分别写到 30 和 27。工作区清单独立写到 21，用户值为 16。关闭并重开后两个根仍分别为 30 和 27 |
| parity-cfg-02-write-refusal | 让目标 JSONC 结构解析失败，再提交合法字号 | 错误显示在当前行，输入保留焦点，目标文件内容逐字节一致 |

Windows 上在固定版中通过设置 UI 实际改动了用户文件的四个键，并独立读盘得到 `true`、`Example Mono`、`24.5`、`afterDelay`。数值 `101` 显示上限 100 的错误，焦点仍在输入框，磁盘保留 16。固定版多根夹具从目录各自的 22 和 26 写至 30 和 27，重开设置页后分别读回 30 和 27，用户文件保留 16，工作区清单保留 19。Alula 自动化使用真实工作台与核心库，单独核对 UI 的有效值和来源、文件字节，以及重开工作台的读回。四键用户夹具保留 UTF-8 BOM、CRLF、注释和尾逗号。

手动复测可在隔离用户目录写入 16、`false`、`Original Mono`、`off` 这四个初值。在常用设置下按表编辑并用文本工具读取用户 JSONC。再建立两个不同父路径下的同名根，各放置字号为 22 和 26 的 JSONC，工作区的 `settings` 内放入 19。选择每个根后编辑再独立读回三个文件。可在其中一个根预置非法枚举，验证提示、允许值和 Esc 后的焦点。

```bash
bash scripts/build_core.sh
cd app
flutter test --no-pub --reporter expanded test/parity_cfg_02_settings_controls_test.dart test/parity_cfg_02_settings_editor_test.dart
```

Linux 与 macOS 的原生设置控件交互及同尺寸像素对照尚未验收。

## 门禁

- Windows 配置相关专项 87 项通过、2 项跳过。桌面复测调整输入步骤后，CFG-02 的 6 项组件与工作台回归全部通过。
- Windows x64 Debug 桌面引擎使用 `IntegrationTestWidgetsFlutterBinding` 运行新增的 3 个工作台用例，全部通过。输入由 Flutter 测试驱动。
- Windows 快速基线的 FS-02 测试遇到临时目录文件占用，在相同源码树单独复跑 5 项全部通过。

- Windows 完整 `bash init.sh` 退出码为 0。Rust 测试、Clippy、核心库构建通过。Flutter 2,554 项通过、8 项跳过。
- `cargo fmt --check` 通过，`flutter analyze --no-pub` 无问题，仓库 Harness 为 100/100。
- GitNexus 完整重建后，变更扫描标记 MEDIUM，报告 2 条受影响流程。扫描未标记 partial 或 truncated。
