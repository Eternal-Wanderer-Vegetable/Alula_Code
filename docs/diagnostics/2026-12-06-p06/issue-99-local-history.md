# Issue #99 本地历史条目生成与展示

P06 FS-17 / DOC-17 / feat-593 依赖 Issue #98 的 Timeline 宿主，并复用 P02 的 Rust 原子保存。保存成功后捕获磁盘字节，覆盖编码、BOM 和行尾的真实落盘形式。命令面板中的「本地历史记录：创建条目」允许为活动文件的磁盘版本命名。Timeline 随活动文件切换，并在写入后只刷新本地历史来源。历史写入异常在通知中心报告，原文件保存结果继续可用。

同源条目在合并窗口内更新最近快照，保留条目 ID。保存和手动命名使用各自来源。存储位于会话配置目录下的 local-history，按资源身份分桶。索引原子发布后淘汰过期快照，正常关窗等待已开始的历史写入。保留和加载上限按文件计算。应用硬上限为每文件 500 条、每份快照 16 MiB、等待写入的快照总量 32 MiB 且最多 64 次；固定版默认值为每文件 50 条、自动捕获 256 KiB、合并窗口 10 秒。与参考一致，自动捕获应用大小和排除规则，显式创建可以为排除项留存磁盘版本。

## 复测

- 固定版 Code-OSS 4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e 的 Windows 桌面通过 7 个操作步骤和重启后 3 个 Timeline 检查。读取真实历史索引和快照，核对上限淘汰、字节内容和条目顺序。参考源码见 [Local History](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/localHistory) 与 [Working Copy History](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/workingCopy/common)。
- Windows Flutter 3.47.8 专项涵盖共享夹具、并发保存的快照顺序、带 Emoji/BOM/CRLF 的字节、保留上限、分页、实际保存入口与命令面板。共享夹具位于 tools/vscode-parity/fixtures/fs-17/local-history.json。

~~~powershell
python tools/vscode-parity/parity-fs-17.py E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
cd app
flutter test --no-pub test/local_history_store_test.dart test/workbench_local_history_test.dart test/timeline_view_test.dart test/p02_savepoint_test.dart
flutter analyze --no-pub
~~~

- WSL2 Ubuntu 24.04 运行 Rust 格式、工作区测试、clippy、core 构建和 Flutter 静态分析。Flutter 全量为 2,394 项通过、4 项跳过。Flutter 复测使用已解析的离线依赖与通过包哈希校验的 ICU4X 缓存。
- Windows 全量运行暴露出旧夹具清理时与历史写入重叠的问题。编辑器标签、比较和括号夹具现在等待历史写入结束再删除临时配置目录。全量中另外出现 Explorer 永久删除的临时目录占用和 Git Changes 列表的时序失败，已复跑通过。最终 Windows 专项 75 项通过，另有 Git Changes 失败用例单独通过。Windows 全量结果保留为原次运行记录。

## 覆盖边界

产品端以真实 Rust 保存和 Flutter 工作台测试复验，Windows、Linux 和 macOS 的产品原生窗口流程未单独执行。条目重命名、删除、比较和恢复归 #100，已删文件恢复继续按 FS-18 跟踪。Git Timeline 来源由独立切片验收。
