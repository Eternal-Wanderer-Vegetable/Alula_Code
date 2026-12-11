# CFG-07 路径与符号面包屑设置（#264）

## 固定参考

固定 Code OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 注册三个窗口设置。默认 `breadcrumbs.enabled=true`，`breadcrumbs.filePath` 和 `breadcrumbs.symbolPath` 均为 `on`。用 `src/deep/main.rs`、`outer/section/inner` 和无符号提供程序的 `notes/brief.txt` 运行固定源码中的 `getElements` 分支。路径与符号各自裁剪，文件段在前。运行固定文件选择器的 `_setInput`，确认选中的文件段以其父目录为输入，以段对应的文件为初始焦点；符号选择器的初始目标取当前选中的符号段。[设置定义](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/editor/breadcrumbs.ts#L126-L154) · [路径与符号投影](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/editor/breadcrumbsModel.ts#L102-L129) · [选择器目标](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/editor/breadcrumbsPicker.ts#L397-L422)

| 设置值 | 文件路径 | 符号路径 |
| --- | --- | --- |
| `on` | `src` → `deep` → `main.rs` | `outer` → `section` → `inner` |
| `off` | 无文件段 | 无符号段 |
| `last` | `main.rs` | `inner` |

九种组合均与表中两个独立投影拼接一致。启用时若没有可选项，显示空面包屑提示；关闭后整个区域隐藏。菜单项与开启并选择快捷键使用同一个设置。若当前值来自工作区，命令写入工作区，否则写入用户目标。旧会话中已保存的可见性在没有显式值时继续生效，采用正式设置后从会话移除旧键。[固定版菜单与焦点命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/editor/breadcrumbsControl.ts#L835-L943)

## 实测与复测

通过正常工作台打开深层 Rust 文件和另一个编辑组的纯文本文件。移动 UTF-16 光标到嵌套符号，核对全路径、末段与独立关闭效果。目录选择器初选 `deep/`，文件选择器初选 `main.rs`，在末段模式使用聚焦并选择命令时符号选择器初选 `inner`。热改配置后，打开的失效选择器关闭并返回到其编辑器。点击另一组的纯文本路径，Escape 将焦点送回该组，其路径选择不依赖符号提供程序。

在 Settings 界面关闭可见性，再调用开启并选择命令，验证磁盘读回和两组显示。重新挂载同一磁盘会话后保留设置及光标，两个源文件逐字节一致。原有用例复验按键打开和关闭、覆盖对话框、菜单重定向、侧开、键盘导航和选择器定位。

- 运行 `bash scripts/build_core.sh` 后，从 `app/` 执行 `flutter test test/parity_cfg_07_breadcrumb_settings_test.dart test/breadcrumb_keyboard_test.dart test/breadcrumb_picker_test.dart test/breadcrumb_overflow_test.dart test/breadcrumb_reveal_test.dart`。
- 执行 `bash init.sh`、`cargo fmt --check`、`flutter analyze` 和 `node scripts/validate_harness.mjs`。

Windows Debug 桌面进程使用临时集成入口运行同一个工作台场景，确认原生窗口中的选择器初始焦点、Esc 回焦和配置读回，1 项通过。

隔离候选通过 bash init.sh，Flutter 426 个测试文件共 2927 项通过、9 项跳过。Rust Workspace、Clippy、核心库构建、cargo fmt --check、Flutter analyze 和 harness 100/100 均通过。45 项定向用例通过。隔离复测使用规范的临时目录，三项已有不稳定测试单独执行，其余文件分批执行。
