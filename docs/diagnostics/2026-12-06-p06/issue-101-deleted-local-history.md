# Issue #101 从本地历史恢复已删除文件

P06 FS-18、DOC-17。命令面板的「本地历史记录：查找要恢复的条目」和 Explorer 时间线的历史按钮进入同一个两步选择器。按文件名或原路径查找，再选择已保存的版本。选择器按需读取个人配置中的本地历史索引，兼容已有快照。它逐个读取目录桶，每次查询最多展示 200 个文件。

原路径已有文件时，选择条目会打开快照与当前编辑器内容的比较。原路径为空时，先打开只读快照，可与上一条历史比较。有多个同名文件时，使用原目录区分。

确认恢复后，工作台重新核对目录、快照版本及有关编辑器的状态。ABI 62 用空指针和零长度表示目标必须缺失，非空指针继续用于校验已有文件的期望字节。Rust 在原目录暂存并同步快照，通过排他发布防止覆盖同名文件、目录或链接。成功后打开或同步文档和保存点，刷新 Explorer，并记录「文件已恢复」。取消或写入失败时保留历史预览、原有磁盘内容和编辑器缓冲区。

## 复测

固定版 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。Windows 参考夹具验证重启后按原目录区分同名文件、取消、同名重建后的比较、同名目录占用时的失败保全，以及成功恢复后的磁盘原字节和编辑器内容。Alula 使用同一组文件数据验证这些入口与独立的同名重建竞争。[固定版命令源码](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/localHistory/browser/localHistoryCommands.ts) · [共享夹具](../../../tools/vscode-parity/fixtures/fs-18/deleted-history.json)

~~~powershell
python tools/vscode-parity/parity-fs-17.py E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e --deleted
cargo test -p editor-doc --test local_history_restore
cargo fmt --check
bash init.sh
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_fs_18_deleted_history_test.dart test/workbench_local_history_management_test.dart test/workbench_local_history_test.dart test/local_history_store_test.dart test/timeline_view_test.dart test/core_sync_test.dart
~~~

- Windows Alula Flutter 专项 48 项通过。测试用真实 Rust 动态库，覆盖旧格式索引读取、同名路径区分、BOM/CRLF/Emoji 恢复、取消恢复、上一版本比较、已有同名文件比较、确认后重建冲突和快照丢失。
- Windows Rust 专项 3 项通过。覆盖已有文件原子覆盖、空文件和目录冲突、独占发布、并发只能成功一次，以及暂存文件清理。Windows 并发用例连续 25 次复跑全通过。
- Windows 完整 `bash init.sh` 通过，Flutter 2,400 项通过、6 项跳过。额外执行的 `cargo fmt --check`、`flutter analyze --no-pub` 和仓库 harness 校验也通过。

## 覆盖边界

- Code-OSS 用原生 Windows 窗口复测。Alula 使用 Flutter 工作台夹具和实际 Rust 核心。Alula 原生窗口交互、macOS 实机和像素对照留待复测。
- 缺失文件恢复要求原目录存在并支持同目录硬链接发布。原目录丢失或文件系统拒绝发布时显示错误。
