# FS-06 Explorer 紧凑目录逐段交互

Issue #90 对应 P06 FS-06 / feat-584，基线为 `cea692c3`。`explorer.compactFolders` 默认启用。目录展开时沿单子目录链加载，文件和分支保持普通树行，工作区根保留独立入口。设置保存在用户 `settings.json`，工作台保存后立即更新。通过外部编辑器修改时可使用「刷新资源管理器」重新加载。

| 场景 | 固定版与 Alula 的共同验收条件 |
| --- | --- |
| 首次展开及折叠 | 首次打开后形成三段紧凑行并定位末段。再次点击可以折叠和展开该行。 |
| 键盘导航与菜单 | 左右键逐段移动，Home 和 End 可定位首尾。逐段右键及 Shift+F10 的重命名输入应显示所针对的目录名。 |
| 关闭及开启设置 | 关闭后各段成为独立行，已展开的文件可见。重新开启后还原紧凑显示和展开状态。 |
| 监听插入及移除同级目录 | 插入后拆出的上层目录先折叠。打开后能看到新同级目录，剩余链段的展开和菜单目标正确。删除同级目录后重新合并，并在手动刷新后复验。 |

固定版行为对应 [目录压缩和链段控制器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/views/explorerViewer.ts#L715)、[键位](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/fileCommands.ts#L621)及[菜单目标](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/views/explorerView.ts#L696)。

## 复测

```bash
python tools/vscode-parity/parity-fs-06.py /path/to/compiled-code-oss
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_fs_06_test.dart test/parity_fs_05_test.dart test/parity_fs_01_test.dart test/parity_fs_01_rename_test.dart test/parity_fs_02_test.dart test/parity_fs_15_test.dart test/workbench_directional_split_test.dart test/workbench_explorer_header_test.dart
```

共享输入为 [`compact-folders.json`](../../../tools/vscode-parity/fixtures/fs-06/compact-folders.json)。固定版使用 Python Playwright 驱动 Windows 11 桌面进程并检查实际链段、展开态和菜单输入。Alula 夹具通过工作台的键鼠入口和真实文件系统监听完成相同检查，并把关闭压缩的配置通过设置编辑器保存到磁盘。夹具等待待修改目录的原生监听完成注册，覆盖 Linux 异步逐目录注册和 Windows 递归订阅两条路径。既有重命名和文件监听回归显式选择其原有的普通目录显示。

Windows 11 上固定版通过 25 个检查点，Alula 的发布构建确认 `one\two\three` 显示为单行，首次展开高亮末段，`leaf.txt` 位于该行下方。Windows 全量通过 2,371 项、跳过 6 项，另有一项跨根复制测试读取 `.alula-copy-*` 临时文件时遇到文件锁。串行复跑该测试文件的 17 项全部通过。FS-02 并发复跑时遇到的临时目录清理锁也在串行复跑通过，FS-02 和最终 FS-06 合计 6 项通过。

WSL2 Ubuntu 24.04 的 `bash init.sh` 全部通过，Flutter 2,374 项通过、4 项跳过。Windows 和 WSL2 的 Flutter 静态分析无问题，Rust 格式检查通过，仓库 harness 为 100/100。

GitNexus 上游分析提示保存入口为 HIGH，改动限于保存用户设置后的 Explorer 状态更新。变更分析完成，`partial` 与 `truncated` 均未出现。键鼠、刷新与保存行为由实际测试入口确认。

## Windows 发布进程内存

用 `mem-probe tree --pid <pid>` 约每秒读取进程树 Private Bytes。新构建的空工作台记录 45 次，峰值 223.7 MiB，后 10 次中位数 219.0 MiB。展开三段紧凑目录记录 12 次，峰值 229.1 MiB，后 10 次中位数 207.6 MiB。历史空工作台稳态为 179.2 MiB，经由不同版本和启动采样过程获取。[历史基线](../../baselines/2026-10-26/README.md)

## 覆盖边界

夹具覆盖单根工作区、三段目录、现有文件及同级目录变化。Linux 和 macOS 的 Code-OSS 桌面、macOS 实机、屏幕阅读器和紧凑行拖放的逐段落点保留复验。文件嵌套、排除规则和相关设置归其他 P06 切片。
