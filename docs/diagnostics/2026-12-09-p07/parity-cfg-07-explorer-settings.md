# parity-cfg-07 Explorer 有效设置

Issue #194，前置 #191。Explorer 从工作台当前的配置快照求值。单独打开的文件夹以自身设置作为工作区层，多根工作区使用清单设置作为工作区层，并按每棵树所属的根叠加资源设置。自动定位在目标所属的根展开嵌套，切换活动编辑器时按完整路径区别同名资源。

| 注册作用域 | 设置 | 生效时机 |
| --- | --- | --- |
| 窗口 | explorer.sortOrder、explorer.sortOrderLexicographicOptions、explorer.sortOrderReverse、explorer.compactFolders | 设置写盘并热重载后更新整个 Explorer。 |
| 窗口 | explorer.fileNesting.expand | 决定新出现的文件嵌套组的默认展开状态，保留已有行的展开状态。 |
| 窗口 | explorer.autoReveal、explorer.autoRevealExclude | 用于后续活动文件切换。排除模式按目标根的相对路径匹配，绝对模式也受支持。 |
| 资源 | files.exclude、explorer.excludeGitIgnore、explorer.fileNesting.enabled、explorer.fileNesting.patterns | 热重载后按各根刷新过滤和嵌套，排序使用窗口有效值。 |

窗口设置忽略多根文件夹层的同名键。对象设置由共享求值器叠加，保留继承的成员，并允许用 false 取消继承的排除项。同一根的配置和用户、工作区两层未变时复用该根已编译的过滤和嵌套规则。

## 固定参考

Code OSS 1.145.0，提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。固定参考探针对照 11 个键的注册作用域，通过编译后的配置模型核对两个根的有效值，并通过上游嵌套 trie 核对不同的子项归属。Windows Code OSS 桌面夹具通过 25 个紧凑目录、17 个文件嵌套、26 个过滤与排序、16 个自动定位检查点。过滤与排序探针首轮在展开后获取行索引时遇到瞬时空结果，独立复跑通过。 [注册](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/files.contribution.ts) · [根级嵌套求值](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/common/explorerModel.ts) · [变更与定位](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/views/explorerView.ts)

## 复测与结果

在两个根放置同名文件，在用户设置、工作区清单和根设置写入冲突的值。用独立 Dart 进程替换根设置与工作区清单，删除清单后再修改用户设置。通过正常 Open File 命令在两根之间切换，比较树行顺序、紧凑目录分段、隐藏差异、嵌套归属及自动定位到的完整资源路径。刷新期间左根保留树选区、编辑器的 UTF-16 选区和含 emoji 的未保存文本，重开该资源仍得到草稿，磁盘仍为原文。原实现的回归在左根缺少嵌套组时失败，接入有效值后通过。

在仓库根构建编辑核心，再从 `app/` 运行 Flutter 测试。

```text
bash scripts/build_core.sh
cd app
flutter test test/parity_cfg_07_configuration_reload_test.dart test/parity_cfg_01_defaults_test.dart test/parity_fs_06_test.dart test/parity_fs_06_filter_sort_test.dart test/parity_fs_06_file_nesting_test.dart test/parity_fs_06_auto_reveal_test.dart test/parity_cfg_05_configuration_layers_test.dart test/parity_cfg_06_configuration_scopes_test.dart test/parity_src_03_test.dart test/parity_src_02_ignore_test.dart
```

从仓库根运行参考探针，参数指向已构建的固定提交工作树。

```text
node tools/vscode-parity/parity-cfg-07-explorer-settings.mjs <已构建的固定 Code OSS 工作树>
python tools/vscode-parity/parity-fs-06.py <已构建的固定 Code OSS 工作树> [--file-nesting | --filter-sort | --auto-reveal]
```

Windows 快速基线通过，Flutter 2,617 项通过、8 项跳过。专项 53 项通过。Windows 完整 `bash init.sh` 通过，Flutter 2,618 项通过、8 项跳过。`cargo fmt --check`、`flutter analyze --no-pub` 和仓库 harness 均通过。GitNexus 完整变更分析覆盖 13 个文件，结果为低风险。

Windows Release 构建通过。使用同一主机和两套隔离的双根夹具，每根含 180 个样本文件并写入独立嵌套规则。`mem-probe watch` 以 1 秒间隔采样 45 秒，按进程树 Private Bytes 记录。

| 构建 | 峰值 MiB | 稳态中位 MiB |
| --- | ---: | ---: |
| 同场景改动前，源码与 `e9b39f4b` 一致 | 247.5 | 228.4 |
| 同场景 #194 | 232.4 | 224.5 |
| 项目历史空工作台 | 180.2 | 179.2 |

两次双根采样各运行一轮，记录用于观察该夹具的资源占用。项目历史空工作台使用更早的构建，场景为空窗口。[历史 Windows 基线](../../baselines/2026-10-26/alula-mvp-empty.md)
