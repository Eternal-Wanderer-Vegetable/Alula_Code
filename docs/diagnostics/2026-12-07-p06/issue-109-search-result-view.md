# Issue #109 搜索结果树、列表与统计

搜索面板默认按文件分组，列表按工作区根列出文件。树视图在根和文件之间展示目录。根路径参与结果身份，因此两个根中的同名文件和同一文件不同位置的命中分别计数。切换布局、排序和接收下一批结果均使用同一结果集合。

结果支持按路径、文件名、扩展名、最近修改和匹配数排序。匹配数相同的文件按目录模型提供的次序稳定排列。用户可以通过行按钮移除文件夹、文件或单条命中，也可以用方向键折叠或展开，并用 Delete 或 macOS 的 Command+Backspace 移除当前项。续批保留折叠、移除和当前行。移除当前行时优先选择下一条同类型结果，末项移除时回看前面的同类型结果。

面板同时显示匹配数和文件数，并区分空结果、后端失败、取消与达到上限。双方均在 499 条时正常结束，在恰好 500 条或存在第 501 条时提示已达上限。保留已有 500 条搜索预算，浏览更多全文结果见 #113。

## 复测

```powershell
node tools/vscode-parity/parity-src-06.mjs E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub -j 1 test/parity_src_06_test.dart test/parity_src_01_test.dart test/parity_src_02_test.dart test/parity_src_02_ignore_test.dart test/operation_notifications_test.dart test/parity_src_04_test.dart
```

固定版 Code-OSS 的模型、排序比较器、移除后焦点规则和真实 ripgrep 在 Windows、WSL2 Ubuntu 24.04 共用夹具通过。Flutter 专项覆盖同名文件和增量批次、列表与树切换、稳定顺序、折叠和焦点、移除以及真实 ripgrep 上限。普通工作台回归继续覆盖点选后真实 Rust 选区。Windows 全量检查通过，Flutter 2441 项通过、6 项跳过，静态分析无问题。WSL2 搜索回归 36 项通过。GitNexus 解析到搜索面板的两个直接调用入口及工作台渲染流程。

Windows 另用真实文件时间验证最近修改排序及文件已失效的回退。预提交 GitNexus 归为高风险，列出的六条流程均位于结果视图，涉及投影、键盘选择、移除后滚动定位和文件时间。

## 内存样本

Windows 使用仓库 `mem-probe tree --pid <fixture-pid>` 对两个独立 Flutter 测试进程树采样。工作台均通过真实 ripgrep 保留同一文件中的 500 条结果，确认计数后每秒采样一次，共 12 次。基线 `b58eebdc` 的峰值和中位分别为 247.6、246.9 MiB，候选版为 240.0、237.7 MiB。此样本包含 Flutter 测试引擎；仓库的 `alula-w2-empty` 以完整 Release 空工作台为负载，峰值 204.7 MiB、稳态 189.9 MiB。两种场景用于不同口径的观察。 [空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md)

## 覆盖边界

固定版比较器与结果模型使用 Node 运行，焦点规则使用注入的树导航，折叠与打开回归由 Alula Flutter 工作台夹具验证。六种排序可通过面板选择。独立工作台进程重启后的偏好记忆、macOS 实机输入、原生桌面视觉对照以及笔记本结果留待后续采证。 [固定版排序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/search/browser/searchCompare.ts) · [固定版移除与焦点](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/search/browser/searchActionsRemoveReplace.ts)
