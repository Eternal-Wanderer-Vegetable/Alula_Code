# FS-03 · Explorer 剪切粘贴与移动撤销

Issue #86 对应 P06 FS-03 / feat-580，基线为 `ad536816`。剪切、粘贴和撤销共用 #83 的文档路径迁移。ABI 60 增加排他移动入口，使用目标平台的重命名原语。

| 场景 | 观察结果 |
| --- | --- |
| 剪切与取消 | 菜单和 Ctrl/Cmd+X 标记所选资源。Escape 或移动尝试结束后清除标记。剪切时磁盘内容保持在源位置。 |
| 跨目录移动 | 目录保留后代、空子目录和二进制字节。打开的文件和后代沿用 Rust 文档 ID，保留 BOM、CRLF、未保存文本和文本撤销。保存使用新路径。 |
| 冲突与失败 | 默认同名拒绝覆盖。通知列出源、目标和已完成数量，并在 Explorer 定位可见源。权限拒绝时源文件和未保存文本仍可编辑和保存。 |
| 文件操作撤销 | Explorer 内 Ctrl/Cmd+Z 或「撤销移动」执行逆向移动。原路径被占用时保留两侧，清理冲突后可重试。编辑器内的文本撤销继续使用原文档的撤销栈。 |

## 复测

```bash
node tools/vscode-parity/parity-fs-03.mjs /path/to/compiled-code-oss
cargo fmt --all -- --check
cargo test -p editor-workspace --test move_entry
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_fs_01_rename_test.dart test/parity_fs_03_test.dart
```

- Windows 11 和 WSL2 Ubuntu 24.04 通过固定版 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的共享夹具。夹具运行编译后的剪切、粘贴处理器、磁盘 FileService、工作副本回调和逆向移动操作。Explorer 选择、标记和编辑器宿主由适配器驱动。
- 工作台专项在 Windows 通过 13 项，权限用例在该平台跳过。WSL2 非 root 用户通过全部 14 项，使用 `chmod 555` 验证目标权限拒绝。Rust 专项在 Windows 另外持有拒绝共享删除的源文件句柄，验证原生移动失败后能重试。
- WSL2 `init.sh` 完整通过，Flutter 2,343 项通过、4 项跳过。Windows 和 WSL2 的 `flutter analyze --no-pub` 均无问题，harness 为 100/100。Windows 首轮全量的会话恢复用例因 PATH 缺少 Dart 失败，另一项 Git 面板用例未找到控件。两项在补齐 PATH 的专项复跑中通过。

Windows `mem-probe` 以 50 毫秒间隔采样加载 ABI 60 的 Python 进程。对照组和移动组均创建并读取 256 MiB 文件，移动组通过 FFI 跨目录重命名后读取。两组 SHA-256 相同，私有内存尾部中位数分别为 10.7 MiB 和 10.8 MiB。仓库 W2 基线的 189.9 MiB 来自完整空闲 Release 工作台，采样对象与本次 FFI 进程不同。[仓库内存基线](../../baselines/2026-10-26/alula-w2-empty.md)

## 覆盖边界

移动撤销保留当前工作区最近一批至多 256 个已完成的移动。磁盘执行到一半失败时，已成功的条目迁移文档并进入撤销范围，失败条目保留源路径。跨卷移动直接返回系统错误。固定版还支持非默认覆盖设置和更完整的文件操作撤销历史，这两项留在后续验收。桌面原生键鼠、macOS 实机、符号链接和网络卷未复验。
