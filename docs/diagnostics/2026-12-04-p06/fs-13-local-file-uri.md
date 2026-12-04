# FS-13 本地文件 URI 与平台路径身份

关联 Issue #72。基线为 Alula `08fe752f`，参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。夹具读取固定版编译产物的 `URI.file`、`URI.parse`、`fsPath` 与资源比较，Linux 另调用实际 `DiskFileSystemProvider`。[URI 实现](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/base/common/uri.ts) · [文件提供程序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/files/node/diskFileSystemProvider.ts)

| 用例 | 验证条件 | 结果 |
| --- | --- | --- |
| Windows 盘符、UNC、大小写 | Windows 本机 Node 运行参考，Dart 往返生产转换，Rust 验证编码输出 | 盘符大小写及标准 UNC 主机、共享名和文件名大小写均保持同一比较键。不同服务器保留独立身份。固定版会将盘符冒号编码为 `%3A`，Alula 接受该形式并沿用 LSP 的 `:` 输出。 |
| Unix 路径、编码和大小写 | WSL2 Ubuntu 24.04，非 root，Linux 文件系统 | POSIX 的反斜杠属于文件名。大小写不同的路径保持独立。空格、中文、`%`、字面 `%25`、`#` 与 `?` 往返。路径经过目录链接时保留 `..` 给文件系统解析。 |
| 无效 URI | Dart 夹具和真实 Workbench 文件链接命令 | 不完整 authority、损坏的百分号转义、无效 UTF-8、NUL 或作为路径段编码的分隔符抛出 `FormatException`。命令报告 `文件 URI 格式无效`。位置片段由编辑器链接入口单独处理。 |
| Unix 权限与符号链接 | 同一组参考与 Alula 文件系统场景 | 枚举目录链接为目录。读取跟随文件链接，权限拒绝保留 I/O 错误。Alula 将原子替换落在链接目标的目录，保留链接节点与目标的读写权限位；只读目标和悬空链接保留原状。参考提供程序对链接采用直接写入。 |
| 文件监听与 LSP | Windows 和 WSL2 原生文件系统，真实 rust-analyzer | watcher 使用从 URI 解码出的工作区路径收到真实文件变更。rust-analyzer 在名字含中文、空格、`%25` 和 `#` 的工作区索引出未打开文件的符号，返回的 URI 与生产转换一致，退出后源文件字节校验一致。 |

固定版通用 URI 解析器允许保留部分损坏的百分号转义。Alula 按 Issue #72 的本地文件边界返回可识别错误。文档索引与保存后仍使用调用方所选的路径拼写，链接和目标可作为两个不同的资源地址。

## 复测

```bash
# 仓库根目录。参考 checkout 已编译，out/vs/base/common/uri.js 可加载。
node tools/vscode-parity/parity-fs-13.mjs "/path/to/pinned-code-oss"
cargo test -p editor-workspace -p editor-doc -p editor-lsp
cargo build -p editor-core --bin async_completion_fake_lsp
bash scripts/build_core.sh
cd app
flutter test test/parity_fs_13_test.dart test/file_link_command_test.dart \
  test/relative_file_link_integration_test.dart test/file_link_pointer_test.dart \
  test/problems_resource_identity_test.dart test/workbench_paged_problems_test.dart \
  test/workbench_merge_editor_open_test.dart test/workspace_watcher_test.dart
```

GitNexus 基线绑定 `E:\Alula_Code-issue-72` 和 `08fe752f`。工作台路径键与 URI、原子保存及 LSP 握手的上游风险为 HIGH。LSP URI 归一化为 CRITICAL，影响打开、诊断与多个请求入口。测试覆盖这些入口的现有回归。

## 验证记录

- Windows 快速基线通过，Flutter 2,276 项通过、3 项跳过。改动后首轮全量出现四个临时目录清理失败，错误为 Windows 文件占用。含这四项的 Windows 专项复跑 94 项通过、1 项跳过。
- Windows 完整复跑通过。`bash init.sh` 使用 4 个 Flutter 并发工作进程，Flutter 2,285 项通过、4 项跳过。`cargo fmt --check` 和 Flutter analyze 通过。
- Linux 专项 Flutter 39 项通过。全量 Flutter 2,286 项通过、3 项跳过。初次 Rust 全量暴露了旧夹具假设。引用、符号位置、类型和调用层级、未打开文件诊断的夹具按各平台盘符规则断言后，Rust 工作区测试通过。Clippy 的 Unix 权限字面量更正后单独全量通过，Dart analyze 零问题。
- 真实 rust-analyzer 分别使用 Windows `1.97.1` 和 Linux `1.99.1`。两端在索引过程中各有上游 `notify` 告警，未打开文件的符号查询和 URI 校对均通过。工作区 watcher 事件与停止由独立测试验证。
- GitNexus `detect_changes` 使用本工作树的暂存改动，返回 20 个改动文件、44 个符号和 7 条涉及流程，风险 HIGH，未报告 `partial` 或 `truncated`。仓库 harness 验证 100/100。

## 覆盖边界

- Windows UNC 覆盖字符串、主机与共享名身份。实际 SMB 连接、认证和断线行为未实测。Windows 每目录大小写敏感配置未覆盖。
- Unix 权限和链接基于非 root 的 WSL2 Linux 本地文件系统。macOS 设备和实际卷的权限、大小写策略未实测。Alula 的 Unix 比较保留大小写，固定版 macOS 默认磁盘提供程序按大小写不敏感处理。
- 本项记录 FS-13 的交付。P06 阶段入口仍由 #28 的 P05 出口与总 Issue #71 管理。
