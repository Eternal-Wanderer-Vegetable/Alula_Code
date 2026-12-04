# FS-10 在当前窗口添加和移除工作区根

Issue #77 对应 feat-571，基线为 `cad4b7be`。工作区会话保存按加入顺序排列的本地根列表。添加或移除改变 Explorer 和监听范围，已打开的文档、分组和未保存文本保留。旧的单文件夹会话字段继续可读。[固定版工作区编辑服务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/workspaces/browser/abstractWorkspaceEditingService.ts#L189-L258) · [固定版配置服务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/configuration/browser/configurationService.ts#L243-L308)

| 场景 | 观察 |
| --- | --- |
| 从单根窗口添加 | 通过文件菜单或命令面板打开路径对话框。第二个不同路径进入无标题工作区。取消、重复路径和目录读取失败保留已有根。 |
| 同名根与嵌套根 | 根按完整路径区分。移除选择器和根的悬停提示显示完整路径。嵌套文件可以从父根展开，也可以从独立根展开，两处展开状态各自保留。 |
| 移除 | 命令面板打开根选择器，Explorer 根右键菜单直接操作所选根。移除父根保留单独加入的嵌套根。仍可访问已打开的文档及未保存内容。 |
| 重启 | 恢复根列表和顺序。无标题工作区移除到一根或零根后仍保留其会话类型。 |

## 复测

```bash
# 参考 checkout 需要处于固定 Git HEAD 并有编译好的 out/。
node tools/vscode-parity/parity-fs-10.mjs "/path/to/pinned-code-oss"
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_fs_10_test.dart test/parity_fs_09_test.dart \
  test/workspace_watcher_test.dart
```

固定版夹具执行实际的根增删、去重和配置更新方法。用本地文件提供程序的大小写能力覆盖 18 次根状态转换。Alula 工作台夹具走命令、路径对话框、Explorer 右键和根选择器，使用真实临时目录及 Rust 文件读取，并验证重启后读回的根列表。

## 验证记录

- Windows 完整 `bash init.sh` 通过。Flutter 2,307 项通过、5 项跳过。Rust 格式、Flutter 静态分析及仓库 harness 通过。Windows 专项复跑 25 项通过，包含首轮因隔离工作树缺少本地 LSP 测试程序而失败的用例。
- WSL2 Ubuntu 24.04 本地 Linux 文件系统通过 15 项 Flutter 专项。固定版 Code-OSS 夹具在 Windows 和 WSL2 Linux 各通过 18 项。
- GitNexus 对 9 个提交文件执行变更分析，映射 113 个符号。可从命令注册、会话恢复和 Explorer 键盘入口复核调用关系，相关行为由工作台夹具验证。

## 覆盖边界

- 各根目录接入现有文件监听。旧有 Search、Quick Open、Explorer 查找、SCM 和 LSP 路由仍使用首根。全工作区检索与语言服务的多根范围分别由后续切片验收。
- 根排序和自定义名称由 #78 验收。`.code-workspace` 的解析和持久化由相应后续切片验收。
- macOS 实机、Windows 每目录大小写敏感配置与网络卷未覆盖。根身份沿用 FS-13 的本地路径规则。
- 固定版夹具覆盖根状态转换。两端桌面原生路径选择器、键鼠及窗口画面对照保留复测。
