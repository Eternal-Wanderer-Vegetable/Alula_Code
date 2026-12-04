# FS-01 · Explorer 创建文件与文件夹

Issue #82 对应 feat-576，基线 `8c375f96`，依赖 #73 的本地文件服务。基线工作台已有 Explorer 选择、目录展开以及打开文件行为。工具栏、资源右键菜单和命令服务新增 `explorer.newFile` 与 `explorer.newFolder`。

| 场景 | 夹具检查 |
| --- | --- |
| 创建目标 | 从默认根落盘。选中目录时在该目录创建，选中文件时在父目录创建。同一窗口使用两根，按行所属根定位。 |
| 文件与目录 | Unicode 嵌套名称写入真实磁盘。新文件为空并在固定标签打开。新目录选中后可继续用工具栏在其下创建。New File 尾随 `/` 创建目录。 |
| 冲突、非法名称与取消 | 同名资源保留字节。拒绝绝对路径与 `..`。Escape 关闭输入，资源不落盘，Explorer 可继续接收键盘操作。 |
| 权限与目标消失 | Windows 临时目录 ACL 和 WSL2 Linux 非 root 的目录权限都拒绝写入。已有文件与目录条目保留。确认后若父目录消失，Rust 返回 `NotFound`。 |

固定版夹具核对 SHA `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。它运行编译产物里的 Explorer 创建处理器与校验器，通过测试适配器记录窗口、编辑器与树的事件，并使用固定版 FileService 和磁盘提供程序实际创建。Alula 组件测试使用同一 JSON 夹具、真实 Flutter 焦点和 Rust 文件服务。Windows 另外覆盖以不同大小写复用已有父目录。[固定版创建处理器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/fileActions.ts#L907-L997)

Rust 逐段复用或创建中间目录，最终文件和最终目录均用排他创建。FFI ABI 56 增加创建入口，错误使用 `AlreadyExists`、`NotFound`、`NotADirectory`、`PermissionDenied` 等现有类型口径。已有 stat、目录枚举和文本读取的错误映射沿用原路径。

## 复测

```bash
node tools/vscode-parity/parity-fs-01.mjs /path/to/compiled-code-oss
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_fs_01_test.dart test/parity_fs_14_test.dart test/workbench_explorer_header_test.dart test/workbench_explorer_compare_test.dart test/parity_fs_10_test.dart
```

## 验证记录

- 固定版夹具在 Windows 与 WSL2 Ubuntu 24.04 通过，两端均使用实际拒绝创建权限。
- Windows 完整 `init.sh` 通过，Flutter 2,323 项通过、5 项跳过。Rust 格式、Flutter 静态分析和仓库 harness 通过。
- Windows 与 WSL2 专项各 27 项通过、1 项跳过。跳过项为另一平台的 FS-14 权限测试，各平台的 FS-01 权限测试均执行。

## 覆盖边界

- Windows 11 与 WSL2 Ubuntu 24.04 覆盖固定版夹具、真实磁盘和 Flutter 工作台。macOS、网络卷与原生窗口键鼠复测待覆盖。
- Alula 复用工作台 Quick Input，固定版在 Explorer 树行内输入。夹具比较目标、文件系统结果、成功分流与取消后的可操作性。显示位置、失焦提交、固定版 Retry 和创建撤销保留为差异。FS-01 的资源重命名属于独立切片。
