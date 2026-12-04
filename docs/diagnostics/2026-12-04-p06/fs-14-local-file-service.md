# FS-14 本地文件服务读写与错误契约

Issue #73 对应 feat-567。Alula 基线为 `cd863f5d`。参考夹具调用固定版 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的编译产物 `FileService` 和 `DiskFileSystemProvider`。[固定版文件服务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/files/common/fileService.ts) · [固定版磁盘提供程序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/files/node/diskFileSystemProvider.ts)

| 场景 | 固定版参考 | Alula ABI 55 |
| --- | --- | --- |
| stat、枚举、读取、原子写入 | 校验文件类型、字节大小、修改时间、目录条目和写入回读。 | `AlulaWorkspace.stat` 返回类型、大小、修改时间、只读属性和符号链接标记。沿用工作区枚举和编码检测。含 BOM、Emoji、CRLF 的中文路径文件保存后逐字节回读。 |
| 缺失或路径类型不符 | 缺失的 stat、枚举和读取返回 `EntryNotFound`。 | 缺失返回 `NotFound`，文件被当作目录时返回 `NotADirectory`，目录被当作文本时返回 `IsADirectory`。保存允许在已有父目录中新建文件。 |
| 只读文件 | 磁盘 stat 标记为 `Locked`。Windows 原子替换失败，Linux 非 root 直接写入返回 `FILE_WRITE_LOCKED`。在 Linux 上，底层 `FileService` 通过可写父目录仍能原子替换该文件。 | Windows 只读属性和 Unix 无写入位的文件都可读。普通保存及原子替换前拒绝写入，返回 `ReadOnlyFile` 并保留原字节。 |
| 权限拒绝 | WSL2 非 root 使用不可遍历目录，Windows 使用本地文件 ACL。读取和对应写入失败并保留原内容。 | 元数据、枚举、读取和保存保留可识别的 `PermissionDenied`。Windows ACL 拒绝文件 I/O 时，即使父目录可写也会阻止替换。Linux 父目录可读且不可写时，创建暂存文件失败并保留目标。 |
| 原子保存失败 | 用目录占住暂存文件路径，原文件及目录条目完整。 | Windows 持有允许共享读写、禁止共享删除的文件句柄，替换返回 `SaveFailed`。检查原字节和暂存清理，释放后重试成功。Windows 在此场景返回 `ACCESS_DENIED`，因此替换阶段保留原系统详情并报告 `SaveFailed`。 |
| 监听 | 监听到真实文件变更，释放订阅后忽略新改动。 | 既有 `WorkspaceWatcher` 观察真实原子保存，并可释放监听。专项回归也覆盖防抖、递归、停止和重新启动。 |

GitNexus 在基线查到工作区错误分类、读取和原子保存为 HIGH，涉及目录枚举、两种读取和两种保存入口。共享 `AlulaWorkspace` 和 `AlulaFfi` 类为 CRITICAL，各涉及 74 条索引流程。桥接层同步升级了 ABI 和加载握手。

## 复测

```bash
# 仓库根目录。从匹配提交的 Code-OSS checkout 加载 out/ 编译产物。
node tools/vscode-parity/parity-fs-14.mjs "/path/to/pinned-code-oss"
cargo test -p editor-workspace -p editor-doc
# Windows 文件占用专项
cargo test -p editor-core --lib atomic_save_failure_keeps_bytes_when_replacement_is_blocked
cargo fmt --check
bash init.sh
cd app
flutter analyze
flutter test test/parity_fs_14_test.dart test/parity_fs_13_test.dart \
  test/workspace_watcher_test.dart test/core_sync_test.dart test/text_diff_test.dart
```

Windows 使用本地文件系统与当前用户 ACL。Linux 使用 WSL2 Ubuntu 24.04 的 Linux 文件系统和普通用户。macOS 实机、网络卷和 watcher 溢出恢复留待对应平台和后续用例。Linux 验证权限拒绝导致的暂存失败。强制替换阶段失败后的清理和重试由 Windows 实测覆盖。

## 本次验证

- Windows 完整门禁通过。Flutter 2,289 项通过、5 项跳过。格式检查、Dart 静态分析和 Windows 占用回归通过。
- WSL2 Linux 的 Rust 工作区测试、Clippy、Dart 静态分析和 Flutter 专项通过。Flutter 专项 57 项通过、1 项跳过。
- 固定版夹具在 Windows 输出 6 个通过场景，在 WSL2 Linux 输出 7 个。仓库 harness 100/100。
