# Issue #114 Quick Open 跨根搜索及续取

Quick Open 跨工作区根遍历。每批仍为 200 条，使用实际的多一个候选决定是否提供下一页。工作区根同名时，文件行显示能区分两个根的路径片段。嵌套根由自身负责遍历。用户配置、工作区配置和文件夹配置的 `files.exclude` 与 `search.exclude` 作用于文件候选，`.git` 不进入遍历。最近文件与明确输入的文件路径继续沿用 #20 的打开语义。

共享夹具包含双同名根、2020 个可见文件和两个应排除的路径。固定版实际文件搜索用 Quick Open 的评分模式和 512 条上限。宽查询返回 512 条并标记上限，收窄后返回两个不同根的同名文件，配置排除后没有匹配，取消请求会拒绝返回。Alula 的 11 批完整无重复，跨过第 2000 个文件。工作台用收窄后的查询打开第二根文件并核对 UTF-16 位置及 Escape 焦点。Windows 和 WSL2 各通过 67 项专项。

## 复测

```powershell
node tools/vscode-parity/parity-src-14-files.mjs E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub -j 1 test/parity_src_14_files_test.dart test/quick_open_query_test.dart test/workbench_quick_open_query_test.dart test/quick_input_async_test.dart
```

## 覆盖边界

Windows `bash init.sh` 全绿，Flutter 2458 项通过、6 项跳过。Dart 静态分析通过，Harness 校验 100/100。

固定版证据运行于 Windows 和 WSL2 的已编译 Code-OSS 文件搜索服务。Alula 的分页按根遍历后对页内候选排序。重查会返回第一页，固定目录内容才能保持连续分页。`.gitignore`、符号链接遍历、原生 macOS 和桌面视觉对照留待单独采证。 [固定版选择器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/search/browser/anythingQuickAccess.ts)

Windows Dart AOT 搜索夹具以 `mem-probe watch --duration 12 --interval 1` 采样进程树 Private Bytes，同一夹具反复续页并保留一批候选。基线访问首根 2000 项，峰值 / 稳态为 84.2 / 71.4 MiB。候选访问双根 2020 项，峰值 / 稳态为 82.7 / 68.4 MiB。AOT 夹具覆盖分页和遍历，不加载 Flutter 窗口及工作区配置。[原生空工作区基线](../../baselines/2026-10-26/alula-w2-empty.md)
