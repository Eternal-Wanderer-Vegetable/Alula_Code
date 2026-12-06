# Issue #104 全文搜索路径筛选

搜索视图的展开按钮显示「要包含的文件」与「要排除的文件」。在任一字段按 Enter 执行当前查询。逗号可分隔条件，花括号和字符类中的逗号保留在 glob 内。单根文件夹的 `./shared` 从打开的根匹配，多根工作区以 `./<根显示名>/shared` 选择根。未加 `./` 的目录模式可匹配任意深度。两个字段都接受正斜杠和反斜杠，显式排除优先。

工作台在执行查询时保存当前根列表和路径条件。路径计划先选择工作区根，现有 ripgrep 和 Git 回退再以根相对路径过滤命中。各根依次执行，共用 500 条命中上限。取消和根失效沿用子进程终止与回收路径。搜索结果显示根与相对文件路径，悬停显示完整路径。点击按实际来源根打开文件，等待打开完成后核对当前文档并定位命中行。

## 复测

共享夹具在两个物理根创建同名目录和同名文件，生成匹配行和不匹配行。固定版 Code-OSS 的 QueryBuilder、NativeTextSearchManager 和 ripgrep 对照通过 12 个场景。Alula 在两种真实后端各比对一遍文件集合，工作台夹具验证次根落点与清空筛选，另有跨根命中限额和既有通知、取消、重连覆盖。 [固定版搜索查询构造器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/search/common/queryBuilder.ts) · [共享夹具](../../../tools/vscode-parity/fixtures/src-02/path-filters.json)

```powershell
node tools/vscode-parity/parity-src-02.mjs E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub -j 1 test/parity_src_02_test.dart test/search_service_test.dart test/operation_notifications_test.dart test/parity_fs_12_test.dart
```

固定版复测在 Windows 运行。Alula Flutter 专项在 Windows 和 WSL2 Ubuntu 24.04 各通过 26 项，含真实 Rust 动态库与真实搜索子进程。Windows 完整门禁通过，Flutter 2,407 项通过、6 项跳过。Rust 格式、Flutter 静态分析和 harness 100/100 均通过。

## 进程与内存采样

Windows 用同一 1,200 文件语料独立编译 Dart AOT 搜索探针，循环运行查询。基线为 `1d250a07` 的无筛选搜索，对照为本切片的 `**/*.txt`，两者每次都命中 500 条。使用仓库 `mem-probe watch --duration 12 --interval 1` 采样私有内存，基线峰值和稳态为 21.9、16.9 MiB，启用筛选为 19.4、18.4 MiB。短命搜索进程在采样间隔内启停，两组观测到的进程数不同。该样本用于观察搜索服务的短时行为。仓库较早的空工作台基线使用完整 Flutter 应用和空目录，测试负载不同。 [仓库基线](../../baselines/2026-10-26/README.md)

## 覆盖边界

本切片按 Issue #104 验收手填路径条件与当前工作区根。工作区外的绝对路径和父目录搜索会显示范围错误。ignore 文件、`files.exclude`、`search.exclude` 与其开关由后续 SRC-02 切片验收。Alula 的系统级桌面键盘、macOS 实机和像素对照未采证。

## 影响分析

GitNexus 修改前对搜索面板、结果打开和查询入口评为 LOW，对 SearchService 与工作区根更新评为 MEDIUM。精确查询未解析出搜索方法和 Flutter dispose 的部分调用，已核对工作台入口、框架生命周期和现有测试调用。全范围扫描为 11 个文件、35 个符号、421 条流程，等级 CRITICAL。图谱把新增的私有 `_parse` 关联到其他文件的同名函数和流程。源码复核该解析函数的调用只来自同文件的 `SearchPathFilter.forWorkspace`。

## 与 SRC-01 对齐

PR #153 合入后，匹配选项和路径条件共用搜索任务。普通命中、同一行拆分的命中以及上下文行都携带来源根。文件筛选在派发结果与消耗命中限额之前进行，限额按所有根的匹配次数累计。点击结果保留 #153 的 UTF-16 跨行选区和 CRLF 到 LF 的映射。

组合回归覆盖排除文件的上下文、跨根命中限额及次根同名文件的上下文回跳与跨行选区。固定版两套夹具分别通过 14 和 12 个场景。Windows 与 WSL2 分别通过 46 项专项。Windows 完整门禁的 Flutter 为 2,424 项通过、6 项跳过，静态分析无问题。仓库 harness 100/100。

```powershell
cd app
flutter test --no-pub -j 1 test/parity_src_01_test.dart test/parity_src_02_test.dart test/search_service_test.dart test/operation_notifications_test.dart test/workspace_search_decorations_test.dart test/parity_fs_12_test.dart
```
