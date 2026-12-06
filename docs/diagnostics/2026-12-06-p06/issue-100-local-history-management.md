# Issue #100 管理和恢复现有文件的历史版本

P06 FS-17、FS-18 与 DOC-17。本切片接在 #99 的保存快照和 Explorer Timeline 之后。打开现有文本文件后，单击条目可比较历史快照与 Rust 工作缓冲区，右键和条目菜单提供查看内容、比较当前或其他历史版本、行内重命名、确认删除及恢复。

比较当前文件时，已有比较宿主将历史侧标为快照，将带有未保存修改的当前侧标为「当前文件（未保存）」。重命名保留条目 ID、时间和原始字节。删除只移除选中条目，索引提交后清理快照。操作通过资源、条目 ID 和快照版本核对目标，即使保存合并复用了条目 ID，旧菜单也无法操作替换后的快照。

恢复前确认覆盖和未保存修改的处置。确认后复核文档身份、版本、编码选项及磁盘字节。ABI 61 复用 Rust 的同目录临时文件、权限检查、写入同步和原子替换，保留快照的编码、BOM 与行尾字节。磁盘写入成功后从同一快照更新共享文档和保存点，并记录「文件已恢复」。应用在替换前校验现有文件的字节，持有该快照的历史存储锁直至操作返回。磁盘冲突、缺少快照及写入失败保留已有内容。恢复读取限制为每侧 16 MiB，文本查看与比较沿用 2,000,000 UTF-16 单元预算。

## 复测

共享夹具位于 [history-management.json](../../../tools/vscode-parity/fixtures/fs-17/history-management.json)，固定参考为 [Code-OSS Local History](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/localHistory/browser/localHistoryCommands.ts)。

~~~powershell
python tools/vscode-parity/parity-fs-17.py E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e --management
cargo test -p editor-doc --test local_history_restore
cargo fmt --check
bash init.sh
cd app
flutter analyze --no-pub
flutter test --no-pub test/workbench_local_history_management_test.dart test/workbench_local_history_test.dart test/local_history_store_test.dart test/timeline_view_test.dart test/p02_savepoint_test.dart test/core_sync_test.dart
~~~

- Windows 固定版 Code-OSS 桌面通过历史与脏文本比较、内容预览与行内重命名、取消与确认恢复、取消与确认删除、重启后列表五组流程。恢复以磁盘原字节和编辑器内容核对。参考夹具使用自绘确认框供自动化点选。
- Windows Alula 工作台专项通过真实 Rust 桥接，覆盖历史预览、与脏文档和上一条历史比较、取消重命名和删除、恢复后 BOM/CRLF/Emoji 字节与缓冲区同步、重新打开存储时的回读、等长外部写入、快照缺失及旧条目拒绝。
- Windows Rust 专项核对混合行尾和 BOM 原字节恢复、同长度冲突、只读拒绝，以及目标缺失时的保全。
- Windows 完整 `bash init.sh` 门禁通过，包括 Rust 工作区测试、Clippy、核心库构建和 Flutter 2,396 项通过、6 项跳过。另跑 `cargo fmt --check`、`flutter analyze --no-pub` 和仓库 harness 校验，均通过。修改前基线为 2,392 项通过、6 项跳过。原 FS-17 快照生成夹具的 Windows 7 步及 3 项重启检查也复跑通过。

## 覆盖边界

- Alula 以 Flutter 工作台和真实 Rust 核心验证。产品级原生窗口交互、macOS 实机和像素对照没有在本切片执行。
- 已删除文件的搜索和恢复由 [#101](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/101) 跟进。Git Timeline 来源继续由后续切片验收。
