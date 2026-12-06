# Issue #106 全文搜索文件范围与编码

工作区按根应用现有的排除规则、`search.followSymlinks` 和 `files.encoding`。隐藏文件默认可搜索，并受原有 glob 和忽略规则约束。全文搜索使用 ripgrep 的 BOM 嗅探与二进制检测。UTF-8、UTF-16 LE/BE 和 GBK 复用编辑器支持的编码。打开带显式编码的结果时，Rust 读取文件并保留 BOM 解析结果，再校验 UTF-16 命中范围。

目录链接默认跟随。ripgrep 报告单个或少量环时，正常命中仍可查看。超过 1,000 个环报告时停止当前子进程，关闭该根的链接跟随后重试，按文件跳过先前已发布的结果。现有取消和 500 命中上限覆盖两次尝试。 [固定版 ripgrep 文本搜索](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/search/node/ripgrepTextSearchEngine.ts)

## 复测

固定版 Code-OSS 在 Windows 通过 7 个场景。共享矩阵核对隐藏文件及排除、二进制负样本、GBK、两种无 BOM UTF-16 和 BOM 优先的路径、行号及 UTF-16 列。另用真实目录链接验证跟随、关闭跟随和环终止。

Windows 和 WSL2 Ubuntu 24.04 各通过 49 项 Alula 专项测试，包含 1,001 个实际循环链接触发重试和 UTF-16 编辑选区回读。Windows 完整门禁通过，Flutter 2,436 项通过、6 项跳过。Flutter 静态分析与 harness 检查通过。

```powershell
node tools/vscode-parity/parity-src-03.mjs E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub -j 1 test/parity_src_03_test.dart test/parity_src_02_ignore_test.dart test/parity_src_02_test.dart test/parity_src_01_test.dart test/search_service_test.dart test/operation_notifications_test.dart
```

## 覆盖边界

指定编码与链接跟随由 ripgrep 提供，Git 回退按 Git 的文本范围搜索。编码范围限于当前 Rust 编辑器可打开的四种编码。工作台组件测试覆盖无 BOM UTF-16 结果回跳。macOS 实机、桌面系统级交互和像素对照待采证。

## 进程内存抽样

Windows 为 `82711f30` 和本切片各编译一个 Dart AOT 搜索探针，使用同一目录的 600 个文件及一个链接别名，每次搜索均触及 500 命中上限。使用 `tools/mem-probe watch --duration 12 --interval 1` 记录进程树 Private Bytes。基线峰值 19.5 MiB、稳态 16.7 MiB，启用链接跟随后的峰值 22.8 MiB、稳态 17.6 MiB。短命 ripgrep 子进程在两组采样点的可见数量有差异。仓库的完整空工作台基线峰值为 180.2 MiB、稳态为 179.2 MiB，属于不同负载。 [仓库内存基线](../../baselines/2026-10-26/README.md)

## 影响分析

GitNexus 将工作台的通用打开入口评为 HIGH，识别 23 个直接调用点。搜索结果打开复用该入口和 Rust 文件解码，新增参数默认省略。搜索查询及路径计划的影响为 LOW。局部函数的调用与目录参数通过源码及真实子进程复验。
