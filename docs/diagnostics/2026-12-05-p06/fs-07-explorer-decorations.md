# P06 FS-07 Explorer 文件状态装饰

Issue #94，基于 `origin/main` `97020f9d`。范围是 dirty、现有 SCM 状态、只读和符号链接元数据的树行显示、更新与清除；不增加 P09 的 Git 操作能力，也不实现 Open With。

## 实现

- `TreeNode` 持有只读和符号链接快照。节点创建和刷新时复用 `AlulaWorkspace.stat`；刷新中路径消失时保留行并清除旧元数据。
- Explorer 从当前文档集合投影 dirty 状态；目录在任一后代文档未保存时显示标记。保存后使用同一文档状态恢复。
- SCM 徽标只投影当前工作区已有 `GitCli` 状态，按文件绝对路径匹配并为目录汇总后代状态。Git 刷新、工作区切换以及服务重置沿用原有生命周期。
- 行标记包含未保存圆点、只读锁、链接图标和 `U`/Git porcelain 状态码；没有增加轮询或常驻缓存。

## 复测

- Windows：`flutter test --no-pub test/parity_fs_07_test.dart test/parity_fs_14_test.dart test/parity_fs_06_filter_sort_test.dart` —— 通过。
- Windows：`flutter analyze --no-pub` —— 0 issues。
- Rust：`cargo fmt --check`、`cargo clippy --workspace --all-targets -- -D warnings`、`cargo test --workspace` —— 通过；`cargo build -p editor-core --release` 成功并部署到 `app/native/`。
- Flutter 全量：`flutter test --no-pub --reporter json`，以 `E:\flutter\bin\cache\dart-sdk\bin` 加入 `PATH` 后运行 —— JSON done `success: true`，2,756 tests，6 个条件 skip，无失败。
- 固定版 Code-OSS：`python tools/vscode-parity/parity-fs-07.py E:\_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。脚本先核对 pinned commit `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，再在相同临时 workspace 行状态下采集 Explorer 行。符号链接行读回 `Symbolic Link` 注释；该无障碍桌面夹具未暴露 Git/dirty 徽标 DOM，Git/dirty 的更新及清除由 Alula 专项真实 Git fixture 覆盖。

## Fixture 与覆盖边界

共享用例位于 `tools/vscode-parity/fixtures/fs-07/decorations.json`，覆盖保存前后 dirty、Git `U`/`M` 出现与清除、只读权限变更、符号链接及工作区服务重置后的清理预期。Alula 专项通过真实 Git 仓库检查 dirty 保存、`U` 与 `M` 状态、Git 清除和 Explorer 刷新后的权限更新。关闭或移除工作区根的专门桌面交互没有在本机单独运行；该状态不写入新持久化存储，根切换继续调用既有 primary workspace service reset（清空 `_gitEntries` 并置空当前 Git 服务）。固定版 Windows 夹具观察到符号链接注释；其 Git/dirty 徽标未出现在该 CDP 行 HTML 中，Alula 侧由真实 Git 集成测试覆盖。macOS 原生窗口未在本机验证。
