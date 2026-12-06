# Issue #113 续读超过 500 条的全文搜索结果

全文搜索每次展示最多 500 条命中。到达上限时保留现有提示，发现额外命中时提供「继续读取搜索结果」。下一批替换当前批次。读取完成、取消或切换工作区后，仍由现有搜索生命周期管理后端子进程。

同一查询使用工作区根顺序和稳定文件遍历。续读重放已消费的命中并核对累积摘要，确认前缀一致后才显示下一批。修改查询、路径条件或前缀命中后，旧续读位置失效。磁盘和未保存缓冲继续共享结果计数和范围约束。

共享夹具包含同一行的 615 条中文与 Emoji 命中、同一根的 20 条追加命中、第二根的 420 条命中。固定版按 500 限制时返回 500 并报告达到上限，默认 20000 限制下返回全部 1055。Alula 的 500、500、55 三批按根、文件和 UTF-16 位置逐条核对，覆盖同一行切批和跨根末尾。工作台回归同时检查失效续读位置和取消时真实子进程退出。

## 复测

```powershell
node tools/vscode-parity/parity-src-14-text.mjs E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub -j 1 test/parity_src_14_text_test.dart test/parity_src_06_test.dart test/parity_src_04_test.dart test/operation_notifications_test.dart test/parity_src_08_changed_test.dart
```

Windows `bash init.sh` 全绿，Flutter 2456 项通过、6 项跳过。WSL2 Dart/Flutter 专项 17 项通过。进程树 Private Bytes 在 Windows 用 `mem-probe watch --duration 12 --interval 1` 采样。600 个小文件共 1200 条命中，旧版只取首批，候选版本读完各批。旧版峰值 / 第 6 秒后中位数为 22.62 / 20.60 MiB，候选版本为 20.21 / 19.63 MiB，两者均最多观测到 3 个进程。1 秒采样可能错过短时子进程峰值。该 Dart AOT 夹具与仓库 [Windows 原生空工作区基线](../../baselines/2026-10-26/alula-w2-empty.md)的 204.7 / 189.9 MiB 对应不同负载。

## 覆盖边界

固定版对照在 Windows 和 WSL2 使用真实 ripgrep 的查询管理器，Alula 专项使用真实 ripgrep 和 Flutter 工作台。排序和计数作用于当前批次，后续每次读取会重新验证前缀，所需扫描量随已读命中增加。编辑缓冲继续受原有正则和 UTF-16 读取预算约束。macOS 实机和长时间交互负载待采证。 [固定版默认上限](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/search/common/search.ts) · [固定版截断提示](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/search/browser/searchView.ts)
