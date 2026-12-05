# FS-06 Explorer 隐藏规则与排序

Issue #92 对应 P06 FS-06 / feat-586，基线为 `edc65087`，依赖 #89。工作树保留原文件节点和路径。Explorer 在生成可见行时套用根范围的规则和排序，文件操作继续使用树节点的原资源路径。

| 场景 | 结果 |
| --- | --- |
| 设置作用域 | 夹具以反字母顺序登记两根目录。默认、用户、工作区和目录设置依次合并 `files.exclude` 键。验证顶层相对路径、默认隐藏项、`false` 覆盖、花括号分支和 `$(basename)` 同级条件。一个根的规则更新后，另一根的结果保持独立。 |
| Git 忽略规则 | 验证每根单独启用、锚定路径、目录规则、子目录否定和已排除父目录的阻断。Alula 的文件监听覆盖嵌套规则改写、删除和新建。固定参考运行时改写未在本机触发树更新，参考夹具切换该根的开关后核对同一最终状态。 |
| 排序 | 验证 `default`、`mixed`、`filesFirst`、`type`、`modified`、`foldersNestsFiles`，以及大小写分组、Unicode 顺序、反向排序、数字文件名和工作区根顺序。夹具用固定修改时间核对文件顺序。 |
| 隐藏祖先与还原 | 可见编辑器保留自身文件和祖先路径，排除目录中的同级文件仍隐藏。切换编辑器后隐藏原路径。撤回规则后 Alula 恢复原展开状态和已存在的选择。固定参考会丢弃被隐藏行的选择，并在目录重新出现后需要手工展开。 |

[共享夹具](../../../tools/vscode-parity/fixtures/fs-06/filter-sort.json)使用固定版 Code‑OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的 Windows 桌面进程与 Alula 工作台。规则和排序来自固定版的[设置定义](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/files.contribution.ts#L154)、[FilesFilter 与 FileSorter](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/views/explorerViewer.ts#L1170)和 [IgnoreFile](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/search/common/ignoreFile.ts)。

## 复测

```bash
python tools/vscode-parity/parity-fs-06.py /path/to/compiled-code-oss --filter-sort
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub -j 1 test/parity_fs_06_filter_sort_test.dart test/parity_fs_06_file_nesting_test.dart test/parity_fs_06_test.dart test/parity_fs_05_test.dart
```

Windows 固定参考通过 26 个检查点，原文件嵌套和紧凑目录夹具分别通过 17 和 25 个检查点。新夹具在基线失败，因为默认隐藏的 `.git` 仍可见。专项工作台测试读取真实文件和 Rust 文档，使用文件监听检查规则文件变更。外部用户设置由 Explorer 的刷新入口加载，工作台内保存用户设置沿用现有保存通知。

Windows 完整门禁通过，Flutter 2,375 项通过、6 项跳过。Rust 格式检查、Flutter 静态分析和仓库 harness（100/100）通过。WSL2 Ubuntu 24.04 的 FS-05/06 专项共 8 项通过。WSL2 使用离线 Pub 缓存并将本机测试连接排除在代理之外。

## Windows 发布进程内存

在 Windows 11 使用同一个包含 1,500 个文件的本地工作区，分别启动基线和新发布构建。进程写出会话文件后，用 `mem-probe tree --pid <pid>` 约每秒读取一次 Private Bytes，每次启动取 15 个样本。稳态为后 9 个样本的中位数。配置组排除 `**/*.js.map` 并按修改时间排序。

| 构建与设置 | 峰值 MiB | 稳态 MiB |
| --- | ---: | ---: |
| 基线 `edc65087` | 224.9 | 219.8 |
| 新构建，默认规则 | 236.9 | 223.4 |
| 新构建，排除并按修改时间排序 | 235.8 | 223.7 |

配置组比同一夹具基线的峰值高 10.9 MiB，稳态高 3.9 MiB。历史空工作台稳态为 179.2 MiB，采样的版本、工作区和窗口不同。[历史基线](../../baselines/2026-10-26/README.md)

## 覆盖边界

本次夹具覆盖本地多根工作区。Linux 与 macOS 原生窗口操作、远程或网络文件系统、紧凑链中间段的排除、复杂转义的 ignore 模式和各系统区域下的 Unicode 排序留待复测。全文搜索的 ignore 行为归 SRC-02，编辑器自动定位归 #93。
