# Issue #105 全文搜索忽略规则

搜索视图的路径筛选区提供「使用排除设置和忽略文件」。切换后立即用当前查询重跑。关闭时跳过配置排除与忽略文件，手填的 include 和 exclude 继续生效。选项随搜索视图状态保存。

每次搜索按当前工作区根读取用户设置、`.code-workspace` 设置和各根的 `.vscode/settings.json`。同名模式先在各配置层合并，再以 `search.exclude` 覆盖 `files.exclude`，包括显式 `false` 与兄弟文件条件。打开其他工作区会取消失效查询，下一次查询按新根生成规则。

ripgrep 负责嵌套 `.gitignore`、`.ignore` 及其否定规则，也支持没有 Git 仓库的目录。默认启用 `search.useIgnoreFiles`，默认关闭 `search.useParentIgnoreFiles` 与 `search.useGlobalIgnoreFiles`。显式 include 可恢复忽略文件排除的匹配，配置排除与手填 exclude 仍可以过滤该匹配。过滤发生在派发匹配和上下文之前，共用既有 500 条命中上限。 [固定版查询构造器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/search/common/queryBuilder.ts) · [固定版 ripgrep 入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/search/node/ripgrepTextSearchEngine.ts)

## 复测

固定版 Code-OSS 的 QueryBuilder、NativeTextSearchManager 和 ripgrep 使用共享语料，9 个规则场景逐一比较相对路径。已有的 SRC-01 匹配和 SRC-02 路径筛选夹具同时复验，分别通过 14 和 12 个场景。Alula 专项覆盖相同的 9 个场景、真实 Git 回退、工作台的临时切换及用「打开文件夹」切根。 [共享语料](../../../tools/vscode-parity/fixtures/src-02/ignore-rules.json)

```powershell
node tools/vscode-parity/parity-src-02-ignore.mjs E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
node tools/vscode-parity/parity-src-02.mjs E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
node tools/vscode-parity/parity-src-01.mjs E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub -j 1 test/parity_src_02_ignore_test.dart test/parity_src_02_test.dart test/parity_src_01_test.dart test/search_service_test.dart test/operation_notifications_test.dart test/workspace_search_decorations_test.dart test/parity_fs_12_test.dart
```

固定版对照运行于 Windows。Alula 在 Windows 和 WSL2 Ubuntu 24.04 各通过 49 项专项，使用 Flutter 3.47.8、实际 Rust 动态库和真实搜索子进程。Windows 完整门禁通过，Flutter 2,431 项通过、6 项跳过。Rust 格式、Flutter 静态分析与 harness 检查通过。

## 搜索进程内存

Windows 使用同一 1,200 文件语料，分别把 `622e4734` 和本切片的搜索服务编译成 Dart AOT 探针。两边均手填排除 `vendor`，本切片另启用同目录的配置排除。探针循环搜索，每轮均达到 500 条命中上限。使用 `tools/mem-probe watch --duration 12 --interval 1` 采样进程树 Private Bytes。

| 场景 | 峰值 MiB | 稳态 MiB |
| --- | ---: | ---: |
| `622e4734` | 19.5 | 12.7 |
| 本切片 | 19.9 | 14.2 |

同口径差值为峰值 +0.4 MiB、稳态 +1.5 MiB。仓库的完整空工作台基线峰值 180.2 MiB、稳态 179.2 MiB，进程构成和负载不同。上述短时抽样只反映该语料的独立搜索服务。 [仓库内存基线](../../baselines/2026-10-26/README.md)

## 覆盖边界

完整忽略语义由 ripgrep 提供。Git 回退提供配置排除、手填路径筛选和关闭 Git 标准排除的路径，父级规则与已跟踪文件仍按 Git 的搜索语义，`.ignore` 和显式 include 覆盖忽略规则的行为由 ripgrep 提供。在 WSL 中运行 Flutter 测试属于 Linux 测试进程验证。Alula 的原生桌面键鼠、macOS 实机与像素对照留待复测。

## 影响分析

GitNexus 将工作台搜索入口、面板和路径计划评为 LOW。查询入口的调用者为搜索面板和两个路径字段。SearchService 的部分调用和 `allows` 的调用未完整解析，通过源码核对了真实入口、流式过滤和回归测试。工作区切换、搜索子进程调度及结果选择继续走既有路径。

索引刷新后的全范围变更扫描返回 11 个文件、66 个符号，风险等级 LOW，未报告查询降级或结果截断。流程图对 Dart 回调和局部函数的可见性以源码和运行测试补证。
