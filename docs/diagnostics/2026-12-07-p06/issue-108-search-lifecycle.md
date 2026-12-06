# Issue #108 全文搜索增量与子进程回收

现有 #16 的通知与搜索子进程清理路径通过复验。新增共享夹具使用两个真实目录和 Node 子进程，输出与 ripgrep 相同的 JSON 匹配事件。子进程先输出两组匹配，再等待外部放行最后一组。测试在子进程仍活跃时观察到首批命中。

工作台复验从搜索面板取消后立即重查，确认旧子进程已退出，界面只显示当前查询的文件。随后重复慢查询，通过「打开文件夹」替换旧工作区，确认旧进程退出，进度通知清除，新目录的同查询只返回新目录结果。四次实际搜索启动均核对退出状态。既有通知测试继续覆盖启动尚未完成时取消、失败提示和重试。

固定版使用同一子进程夹具驱动已构建的 NativeTextSearchManager 和 RipgrepTextSearchEngine，复验首个文件在子进程退出前送达、取消和立即重查、旧根取消后新根搜索及子进程回收。Code-OSS 按文件合批，取消后可能刷新已收到的第二个文件，夹具确认等待放行的第三个文件未到达。 [固定版文本搜索](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/search/node/ripgrepTextSearchEngine.ts) · [固定版搜索模型](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/search/browser/searchTreeModel/searchModel.ts)

## 复测

```powershell
node tools/vscode-parity/parity-src-05.mjs E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub -j 1 test/operation_notifications_test.dart test/parity_src_04_test.dart test/parity_fs_12_test.dart
```

Windows 固定版对照通过。Windows 提交前全量检查通过，Flutter 2438 项通过、6 项跳过，静态分析无问题。WSL2 Ubuntu 24.04 的通知、工作区重连和脏缓冲回归共 11 项通过。Rust 格式与 harness 检查通过。

## 覆盖边界

夹具的 Node 子进程提供可重复的停顿和事件顺序。生产 ripgrep 的平台覆盖见 SRC-01 至 SRC-04 的专项。本轮关根使用工作台替换当前文件夹；桌面系统关窗、macOS 实机、真实大目录延迟和像素对照待采证。
