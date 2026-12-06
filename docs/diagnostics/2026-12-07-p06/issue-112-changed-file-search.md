# Issue #112 限定搜索到源代码管理的变更文件

固定版 Search 展开搜索详情后，在「files to include」旁显示「Search only in Changed Files (Source Control)」。代码根据 SCM 资源组是否有条目决定开关可用性。固定版桌面使用内置 Git 扩展和隔离配置实测，有变更时可用，无仓库时禁用。同一文件同时存在暂存和未暂存变更时只显示一次。 [固定版开关](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/search/browser/patternInputWidget.ts) · [固定版查询构造](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/search/common/queryBuilder.ts)

Alula 复用 `git status --porcelain -z` 解析，变更搜索展开未跟踪目录，路径按实际仓库根换算为工作区相对路径。搜索在每个根内取变更路径与现有包含、排除及忽略条件的交集。磁盘、缓冲搜索和 Git 回退共用这组路径约束。范围为空时结束为零命中。范围较小的查询将精确文件 glob 传给 ripgrep，达到命令行预算时继续使用原有遍历和精确路径过滤。

暂存 `staged.txt`、未暂存 `working.txt`、未跟踪 `nested/untracked.txt` 和双重变更 `both.txt` 共四个文件。加入 `*.txt` 和排除 `working.txt, nested` 后，双方返回 `staged.txt` 与 `both.txt`。干净的 `clean.txt` 在关闭开关后恢复。Alula 另验证工作区位于仓库子目录时的相对路径。

## 复测

```powershell
py tools/vscode-parity/parity-src-08-changed.py E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub -j 1 test/parity_src_08_changed_test.dart test/parity_src_08_folders_test.dart test/parity_src_04_test.dart test/git_cli_test.dart test/operation_notifications_test.dart
```

固定版桌面和 Alula 复用同一 Git 文件夹夹具。Alula 通过 Flutter 工作台、实际 Git 与 ripgrep 验证开关与混合筛选，检查无仓库时普通搜索仍可执行。Windows 全量检查通过，Flutter 2453 项通过、6 项跳过，静态分析无问题。WSL2 搜索、Git 与取消回归 26 项通过。

## 内存样本

Windows 用 `tools/mem-probe watch --duration 12 --interval 1` 对同一 600 文件语料采样。两个 Dart AOT 探针均返回 32 个匹配。普通搜索的进程树 Private Bytes 峰值 17.9 MiB、稳态 12.2 MiB，限定搜索包含 Git 探测与文件状态读取，峰值 21.0 MiB、稳态 13.9 MiB。采样时可见的短命子进程数不同。仓库空工作台基线峰值为 204.7 MiB、稳态 189.9 MiB，覆盖完整 Release 窗口。 [空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md)

## 覆盖边界

固定版桌面证据来自 Windows 上的本地工作区。Alula 按现有工作区根查找 Git 工作树，新增实时输入、SCM 扩展和任意嵌套仓库扫描留待独立验收。macOS 实机待采证。
