# FS-10 工作区根排序、显示名称与同名消歧

Issue #78 对应 feat-572，基线为 `70678f3c`。已有实现按本地路径身份存储有序根列表，选择器显示完整路径，Explorer 悬停可查看路径。本次在这套状态上增加根行重排、自定义显示名称和同名时可见的路径区分。

| 场景 | Alula 行为 | 固定版 Code-OSS 对照 |
| --- | --- | --- |
| 调整根顺序 | 将根行拖到另一根行上半部或下半部。右键菜单也可逐项上移或下移。展开的子树随根移动。 | Explorer 根拖放按目标区段插入，保留工作区文件夹 URI 和名称。 |
| 修改显示名 | 通过根行右键菜单或选中根后按 F2。留空恢复目录名，Escape 取消。重启后恢复根顺序和自定义名。 | 在工作区配置的 `folders[].name` 设置别名。Explorer 模型按 URI 保留文件夹身份，读取该名称作为显示标签。 |
| 两个根显示同名 | Explorer 显示去除共同前缀的路径，并在悬停时显示完整路径。移除工作区文件夹的选择器显示当前名称、完整路径和同名时的短路径。 | 工作区文件夹选择器显示名称和父路径，按选中条目返回原文件夹 URI。 |

[固定版 Explorer 拖放](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/views/explorerViewer.ts#L1830-L1878) · [固定版 Explorer 模型](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/common/explorerModel.ts) · [固定版工作区选择器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/actions/workspaceCommands.ts#L106-L150)

## 复测命令

```bash
# 固定版 checkout 必须含编译后的 out/。
node tools/vscode-parity/parity-fs-10.mjs "/path/to/pinned-code-oss"
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_fs_10_test.dart test/parity_fs_09_test.dart test/workspace_watcher_test.dart
```

## 验证记录

- 固定版 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 夹具在 Windows 和 WSL2 Ubuntu 24.04 各通过 24 次根状态转换。夹具调用编译后的根拖放、工作区更新、Explorer 模型和文件夹选择器，覆盖大小写敏感和不敏感的提供程序配置。
- Windows 和 WSL2 Ubuntu 24.04 本地文件系统各通过 17 项 Alula 专项。Flutter 夹具通过真实目录、Rust 文件服务和工作台入口，验证拖放前后及重启后的 URI、同名标签与短路径、准确移除、取消与恢复默认名，以及未保存缓冲。
- 最终代码通过 WSL2 Ubuntu 24.04 完整 `bash init.sh`，Flutter 2,310 项通过、4 项跳过。Windows `flutter analyze --no-pub`、Rust 格式检查和仓库 harness 通过。GitNexus 核对 9 个改动文件和 50 个符号，工作台入口通过源码和回归夹具复核。

## 待验收

- 原生窗口键鼠和视觉对照、macOS 实机、网络卷、一次拖动多个根、拖到空白区域。
- FS-11 追踪 `.code-workspace` 读写。全工作区文件搜索及语言服务的多根范围由各自切片追踪。本次重排后，现有首根服务随新首根切换。
