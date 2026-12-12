# parity-cfg-11 键盘快捷方式表和首选项路由（Issue #208）

## 固定参考

使用 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。默认列表把已绑定行排在未绑定行之前，再按命令的显示名和 ID 排序。同命令的用户条目排在系统条目之前。表格提供命令、键位、When 和来源。重复的命令、键位、条件及来源合为一行。[固定版列表模型](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/preferences/browser/keybindingsEditorModel.ts)

固定版图形入口请求模态组。Alula 通过「文件 → 首选项 → 键盘快捷方式」或命令面板的「打开键盘快捷方式」进入。同一页面在 `off` 进入标签，在 `some` 与 `all` 使用模态宿主。表格展示实际可用的规则和命令，系统与用户来源直接读取键位表。移除某命令全部默认键后，该未绑定行显示为用户来源。[固定版首选项路由](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/preferences/browser/preferencesService.ts#L342-L368)

## 复测

| 操作 | 核对项 |
|---|---|
| 上下、Page Up、Page Down、Home、End | 焦点停留在表格。End 将当前行移到最后一条未绑定命令。 |
| Escape 关闭模态 | 恢复打开前的编辑器焦点。 |
| 移回标签 | 保留选中行，滚动量适应标签可用高度。 |
| 从图形页打开键位 JSON | 使用现有活动用户文件。模态中的图形表作为标签保留，编辑完成后可返回。 |
| 保存用户键位 | 已打开的表格应用最后一次保存，显示新键位、When 和用户来源。 |

1. 执行 `node tools/vscode-parity/parity-cfg-11-keybindings-table.mjs <已构建的固定版源码目录>`。以 [共享行输入](../../../app/test/fixtures/parity-cfg-11-keybindings-table.json) 驱动固定版列表模型，五行的排序、键位、条件和来源对拍通过。
2. 构建 Rust 核心，在 `app/` 运行 `flutter test test/parity_cfg_11_keybindings_table_test.dart test/workbench_preference_modal_routes_test.dart test/modal_editor_test.dart test/parity_cfg_10_keybindings_reload_test.dart test/parity_cfg_02_settings_editor_test.dart`。覆盖菜单、命令面板、三种打开模式、键盘表尾、回焦、移回、从图形页打开 JSON 与磁盘保存后的有效表，42 项通过。

## 本地门禁

Windows `bash init.sh` 通过。Flutter 2,781 项通过、8 项跳过。Rust 格式、Flutter 静态分析及 harness 均通过，harness 100/100。

Windows Release 使用独立用户目录，在 1320×840 窗口内以键消息打开表格、按 End 到达未绑定行，再按 Escape 返回原文本页。已有 `native-table-top.png`、`native-table-end.png`、`native-table-closed.png` 三张原生窗口截图，视觉核对四列、表尾高亮和关闭后的编辑器。进程退出码为 0，`app.so` SHA-256 为 `bdad2d61104290dacb6a4faa5f3a364ec8ae00fa0e9f16e0213f58800cde1505`。构建日志包含 Cargokit 访问 AppData 的既有警告。

原始 Windows 截图随 #370 归档。[表头](../2026-12-12-p07/windows-native-evidence/native-table-top.png) · [表尾](../2026-12-12-p07/windows-native-evidence/native-table-end.png) · [关闭后编辑器](../2026-12-12-p07/windows-native-evidence/native-table-closed.png)

在独立配置目录启动空工作台，以 `mem-probe` 每秒采样进程树 Private Bytes，共 30 秒。每条样本含一个应用进程，稳态取尾部 40% 的中位数。

| 构建 | 峰值 MiB | 稳态 MiB |
|---|---:|---:|
| [存档 W2](../../baselines/2026-10-26/alula-w2-empty.md) | 204.7 | 189.9 |
| #207 合入后的基线 | 230.1 | 211.6 |
| 本切片 | 229.0 | 210.8 |

近两次独立空工作台启动的单次读数相差 0.8 MiB 稳态。表格在打开时生成当前行，并用固定高度的懒构建列表绘制可见范围。
