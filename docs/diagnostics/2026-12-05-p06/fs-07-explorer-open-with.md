# P06 FS-07 Explorer Open With 与重新打开

Issue #95，基于 `origin/main` `1b34901b`。本切片增加 Explorer 与编辑器标签的 `Open With`、`Open to Side` 和 `Reopen With Default Editor` 操作，并提供命令入口。

## 实现

- `Open With` 提供已有的 Text Editor；`settings.json` 和 `keybindings.json` 还可选已有的 Modal Editor。选择器取消时不继续打开文件。
- `Open to Side` 复用既有第二编辑器组路由；同一 `OpenDoc` 支持两个组显示，保留未保存文本。
- 显式选择 Modal Editor 时，已打开文档以共享文档视图呈现；从模态窗移回标签会激活原视图，避免重复标签和磁盘重读。
- `Reopen With Default Editor` 依照当前默认打开规则（含配置文件的 modal 偏好）重新路由，不替换已有 dirty buffer。

## 复测

- `flutter test --no-pub test/parity_fs_07_open_with_test.dart test/workbench_preference_modal_routes_test.dart`：8 项通过，覆盖 Open With 选择与取消、side open、default reopen、modal 切换、焦点、dirty buffer 保留及 `off/some/all` 原有设置路由。
- `cargo fmt --check` 与 `flutter analyze --no-pub`：通过，analyzer 0 issues。
- `bash init.sh`：通过；Rust workspace tests、Clippy、核心 DLL 发布构建、Flutter 全量 2,379 项通过、6 项条件跳过。
- GitNexus 对当前 worktree 成功完成索引；`detect-changes --scope all` 报告 4 个文件、17 个符号、低风险、0 条受影响流程。图谱报告自身有大规模 callable-flow 和 process truncation 提示，调用图不是完整证明；结论同时以源码检索和上述测试确认。
- 共享 fixture `tools/vscode-parity/fixtures/fs-07/open-with.json` 固定 Code-OSS 1.145.0 commit `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。

## 覆盖边界

当前 picker 只呈现 Alula 已有的内置编辑器宿主；没有引入扩展编辑器贡献点或持久化的按文件关联表。默认路由使用当前工作台规则。固定 Code-OSS UI 的本机交互采样未在本切片执行；行为期望和 pinned revision 由共享 fixture 登记，本地 Flutter 专项验证 Alula 实际行为。macOS 原生窗口未在本机验证。
