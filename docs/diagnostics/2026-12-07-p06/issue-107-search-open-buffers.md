# Issue #107 未保存缓冲覆盖磁盘搜索结果

全文搜索按平台规范路径和 Rust 文档身份收集工作区中的未保存编辑缓冲。同一文档的多个编辑视图只搜索一次。缓冲区的匹配先发布，已打开的脏文件即使在缓冲中零命中，也会屏蔽该路径上的磁盘匹配和上下文。缓冲与磁盘共用 500 条命中上限。

搜索视图观察已提交查询的缓冲版本。版本变化或最后一个视图关闭时，界面暂时隐藏旧结果，随后按同一查询刷新。切根、取消和新查询废弃旧任务。编辑缓冲沿用可取消的编辑器匹配 isolate，Rust 负责 UTF-16 行与列映射。 [固定版 SearchService 合并路径](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/search/common/searchService.ts)

## 复测

Windows 固定版 Code-OSS 通过 3 个共享场景。原生 ripgrep 返回磁盘匹配，真实编辑模型提供首次、编辑后和关闭后的匹配。Alula 工作台夹具使用两个同文档视图和真实磁盘，验证删除旧命中、添加 Emoji 和中文前缀的匹配、旧搜索启动时继续编辑、关闭单视图、放弃并关闭末视图及磁盘原字节回读。

Windows 工作台专项通过，WSL2 Ubuntu 24.04 搜索回归通过 50 项。根目录重连夹具改为等待搜索子进程的实际启动，覆盖异步缓冲阶段后的重连。修订后的两组夹具在 Windows 和 WSL2 各通过 3 项。Windows 完整门禁复跑通过，Flutter 2,437 项通过、6 项跳过。Flutter 静态分析、Rust 格式和 harness 检查通过。

```powershell
node tools/vscode-parity/parity-src-04.mjs E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub -j 1 test/parity_src_04_test.dart test/parity_src_03_test.dart test/parity_src_02_ignore_test.dart test/parity_src_02_test.dart test/parity_src_01_test.dart test/search_service_test.dart test/operation_notifications_test.dart
```

## 覆盖边界

覆盖有文件身份的工作区脏缓冲。临时无路径文档、原生桌面系统级输入、macOS 实机及像素对照未采证。单个缓冲匹配快照上限为 16 Mi UTF-16 代码单元，并沿用编辑器匹配的查询长度与超时边界。超限时搜索视图显示错误。

## 内存抽样

Windows 对同一 600 文件语料运行两个 Dart AOT 探针，各加载真实 Rust 库并打开约 13.6 万个 UTF-16 代码单元的编辑缓冲，每次查询取 500 条命中。使用 `tools/mem-probe watch --duration 12 --interval 1` 测量进程树 Private Bytes。基线 `2b51d160` 的峰值为 22.2 MiB、稳态为 21.1 MiB，缓冲覆盖路径的峰值为 23.1 MiB、稳态为 18.1 MiB。两组采样点捕获的短命 ripgrep 进程数有差异。仓库的完整空工作台基线为峰值 180.2 MiB、稳态 179.2 MiB，覆盖另一种负载。 [仓库基线](../../baselines/2026-10-26/README.md)

## 影响分析

强制重建图谱后，搜索面板只解析到侧栏与底部面板两个直接调用。文档脏状态入口为 CRITICAL，解析到 22 个直接调用和 5 个受影响流程，包括工作区编辑、编辑审阅与工作台恢复。新增通知仅用于已挂载搜索视图的版本变化。实际缓冲、打开/关闭和搜索进程生命周期经过运行复验。

全范围差异分析返回 12 个文件、67 个符号和 4 条涉及缓冲结果投影与 Rust 位置查询的流程，等级 MEDIUM，结果无截断或查询降级。
