# FS-06 Explorer 文件嵌套

Issue #91 对应 P06 FS-06 / feat-585，基线为 `cac328e7`。文件嵌套在 Explorer 显示层计算，文件操作仍按原路径路由。每个目录从自己的文件列表生成分组，现有目录和紧凑目录显示继续使用原树。

| 场景 | 对照结果 |
| --- | --- |
| 缺省设置 | `explorer.fileNesting.enabled` 缺省关闭。`explorer.fileNesting.expand` 缺省开启。运行中启用时，已显示的文件保留原折叠态，新加载的分组使用展开默认值。 |
| 通配符和替换变量 | 夹具覆盖 TypeScript 到 JavaScript、声明文件和映射文件的两层归并，包配置和锁文件，以及自定义 `${capture}`、`${basename}`、`${extname}`、`${dirname}`。匹配名称的目录仍是独立目录行。 |
| 展开和资源操作 | 收起时隐藏子项，展开后显示同级物理资源。点击父项与子项分别打开并读回各自内容。右键重命名显示正确源名，两次重命名后子项先脱组再归入另一个父项，并核对实际磁盘路径及原字节。Alula 专项也验证左右键展开与折叠。 |
| 设置变更 | 关闭设置、恢复默认组、设置默认折叠和替换自定义规则均复验。非字符串值、空规则和相互引用形成的环保留可用的文件行。Alula 单测另覆盖多个星号的非法模式与 Windows 大小写匹配。 |

固定版 Code-OSS 由编译后的桌面进程读取相同的[夹具](../../../tools/vscode-parity/fixtures/fs-06/file-nesting.json)。规则及替换变量来自[设置定义](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/files.contribution.ts#L618)，文件关系和初始展开来自[资源模型](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/common/explorerModel.ts#L312)及[树视图](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/views/explorerView.ts#L553)。

## 复测

```bash
python tools/vscode-parity/parity-fs-06.py /path/to/compiled-code-oss --file-nesting
python tools/vscode-parity/parity-fs-06.py /path/to/compiled-code-oss
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub -j 1 test/parity_fs_06_file_nesting_test.dart test/parity_fs_06_test.dart test/parity_fs_05_test.dart test/parity_fs_01_rename_test.dart
```

Windows 11 固定版文件嵌套通过 17 个检查点，原紧凑目录夹具通过 25 个检查点。Windows 工作台专项共 9 项通过，验证了真实文件和 Rust 文档读回、用户设置保存、重命名与刷新。静态分析无问题。


Windows 11 的 `bash init.sh` 完整通过，Flutter 共 2,374 项通过、6 项跳过。Rust 格式门、Flutter 静态分析和仓库 harness（100/100）通过。基线首次并发运行有一项 SCM 焦点测试失败，单项重跑及变更后的全量运行均通过。GitNexus 对工作区内的 10 个变更文件完成分析，返回 31 个符号和 0 个已索引受影响流程。

## Windows 发布进程内存

用同一台机器和同一个包含 1,500 个文件的工作区（500 组 `.ts`、`.js`、`.js.map`）启动发布构建，无 LSP。窗口就绪后以 `mem-probe tree --pid <pid>` 每秒采集 Private Bytes，各取 15 个样本，稳态为后 9 个样本的中位数。

| 构建与设置 | 峰值 MiB | 稳态 MiB |
| --- | ---: | ---: |
| 基线 `cac328e7` | 215.9 | 214.4 |
| 新构建，嵌套关闭 | 219.9 | 219.9 |
| 新构建，嵌套开启，默认折叠 | 224.7 | 216.9 |

开启场景的稳态比同夹具基线高 2.5 MiB，峰值高 8.8 MiB。仓库历史空工作台基线的稳态为 179.2 MiB，采样使用空工作台、较早版本与不同长度的采样窗口。[历史基线](../../baselines/2026-10-26/README.md)

## 覆盖边界

本次夹具使用单根工作区与用户 `settings.json`。工作区和目录设置的优先级、macOS 实机以及 Linux 原生窗口交互待覆测。Explorer 隐藏与排序和活动编辑器自动定位分别由 #92、#93 跟踪。
