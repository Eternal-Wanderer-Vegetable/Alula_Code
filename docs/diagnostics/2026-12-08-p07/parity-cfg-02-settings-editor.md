# CFG-02 Settings 编辑器入口、目录与作用域

Issue #185 对照 Windows 桌面 Code - OSS 1.145.0，固定提交为 4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e。设置入口为 Manage 菜单、Open Settings (UI) 命令和 Ctrl/Cmd+,。初次打开选择 User 和 Commonly Used。上游目录按作用域筛选，使用文件夹目标菜单选择根。 [固定入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/preferences.contribution.ts#L225-L269) · [固定目录](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/settingsLayout.ts#L27-L71) · [固定作用域切换](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/preferencesWidgets.ts#L349-L369)

Alula Code 使用设置标签页，作用域位于顶部，目录和设置列表位于下方。宽窗并排显示，窄窗纵向排列。分类从已随附的注册表和固定版目录组织导出。行显示注册键、所选目标下的有效值和来源。工作区与文件夹的继承由既有配置求值器处理，受管理策略也参与有效值求值。文件夹菜单使用路径区分重名根。类型控件、复杂值编辑、重置与复制及文本搜索分别由 #186、#187、#188 和 #189 交付。

| 用例 | 固定版 Windows 桌面观察 | Alula 验收点 |
| --- | --- | --- |
| `parity-cfg-02` 空窗口 | User 默认选中，Commonly Used 位于目录首项。Workspace 与 Folder 不可操作。 | 从管理菜单进入。只列用户目标。空配置下 `editor.fontSize` 为默认值 14，读取未创建 `settings.json`。 |
| `parity-cfg-02` 直接打开单根 | User 的字号为 16，Workspace 的字号为 22。文件夹配置属于 Workspace。 | Ctrl/Cmd+, 打开设置标签。单根只提供用户和工作区。鼠标进入文本编辑器 → 字体，在切换到用户前后核对 22（工作区）和 16（用户）。 |
| `parity-cfg-02` 多根 | Workspace 为 19。鼠标打开根菜单后确认第一个根为 22，从菜单用键盘确认第二个根为 26。返回 User 为 16。 | 命令面板打开。用 Tab、方向键和 Enter 进入字体和设置行，Shift+Tab 返回目录与文件夹菜单。独立核对 19（工作区）、22/26（各文件夹）和文件夹中继承的字体来源（工作区）。鼠标返回第一个根时保留字体分类。 |

## 复测

在隔离用户目录写入 `settings.json`，把 `editor.fontSize` 设为 16。创建两个根，分别把各自的 `.vscode/settings.json` 中的字号设为 22 和 26。用包含两根的 `.code-workspace` 将工作区字号设置为 19。依次打开空窗口、直接打开一个根、再打开清单。检查入口、初始目标与分类，以及切换时的字号和来源。用两个同名根重复最后一步，并核对目标菜单中的区别路径。

键盘路径从设置入口开始。Tab 移到作用域和目录，方向键选择目录项，右方向键展开，Tab 进入设置列表，Shift+Tab 返回目录和文件夹按钮。在文件夹按钮按 Enter，方向键选根再按 Enter，复查目录选中态及有效值。固定版同时采集鼠标选择 Text Editor 后用键盘选中 Find 的目录焦点。

```bash
bash scripts/build_core.sh
cd app
flutter test --no-pub --reporter expanded test/parity_cfg_02_settings_editor_test.dart
flutter analyze --no-pub
```

## Windows 桌面对照

固定版使用隔离用户目录和内置桌面设置页。Alula 使用隔离用户目录及 Windows x64 Release 构建，在 120 DPI 用 Win32 窗口输入执行目录导航和根切换。两端复核了用户 16、工作区 19、第一根 22、第二根 26。Alula 返回工作区后仍选中字体分类和当前设置行，有效值回到 19，来源为工作区。固定版把选中目标的值放在输入控件，Alula 此切片把有效值和来源放在同一行组。Linux 与 macOS 的原生桌面对照待验。

| 采样状态 | Code - OSS | Alula Code |
| --- | --- | --- |
| 多根工作区打开 Settings，默认用户和常用 | [固定版截图](parity-cfg-02-settings/reference-user-common.png) | [产品截图](parity-cfg-02-settings/alula-user-common.png) |
| 第二个根选中，字号为 26 | [固定版根菜单与选中值](parity-cfg-02-settings/reference-second-root.png) | [产品目录和选中行](parity-cfg-02-settings/alula-second-root.png) |

## 门禁

- Windows 基线 353032ae 的 `bash init.sh --fast` 通过，Flutter 2,548 项通过、8 项跳过。
- 完整 `bash init.sh` 重跑通过，涵盖 Rust 测试、Clippy、核心动态库与 Flutter 2,551 项通过、8 项跳过。初跑的现有 FS-04 跨根复制用例因 Windows 临时文件共享冲突失败，重跑通过。
- `cargo fmt --check`、`flutter analyze --no-pub` 和仓库 Harness 100/100 通过。
- GitNexus 对工作台注册、标签区域、会话序列化和 Manage 入口的编辑前检查为 LOW。逗号键名表的初始上游结果为 UNKNOWN，经源码确认由 `parseChord` 使用。重新索引后，变更扫描因公共键位表的传递调用将风险标为 CRITICAL。完整门禁覆盖现有命令及键位回归，Windows 发布包另验证设置路径。
