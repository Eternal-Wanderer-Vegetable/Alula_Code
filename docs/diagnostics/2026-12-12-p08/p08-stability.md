# Windows 路径与异步补全复验

2026-12-17 · [#565](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/565) · [阶段账本](p08-stage-exit.md) · Windows x64，Flutter 3.47.8，随包 Node 24.22.1 和 TypeScript 6.0.3，基线 main e9607c0a。标记为原生服务的调用使用真实 tsserver。工作台用 Flutter 测试进程，不能代替 #564 的桌面交互。

## 复现与修复

初始 `bash init.sh --fast` 使用默认测试顺序、同一物理大写盘符目录和原应用，Flutter 3,271 通过、12 跳过、1 失败。只有 [#435 提取函数](../../../app/test/parity_lng_11_tsfix_workbench_test.dart) 在选择 `left + right`、请求 `Extract to inner function in function 'calculate'` 后未显示命名框。以下是另起进程的同目录对照。TEMP、TMP 以及隔离的 LOCALAPPDATA 只换盘符大小写，各临时项目仍有随机子目录。保留原始的相等比较。

| 环境 | 提取函数修复前 | Quick Open 修复前 | 修复后 |
|---|---|---|---|
| E: | 目标 file:///E:/…，快照 file:///e:/…，失败 | 通过 | 两项通过 |
| e: | 两边均为 file:///e:/…，通过 | 期望 e:，实得 E:，失败 | 两项通过 |

- **提取函数。** 临时诊断记录两轮的当前版本和编辑版本均为 1，队列为 0，锚点与打开路径一致，目标含 `修复😀/entry.ts`。规划器以 URI 精确索引，第一轮没有命中快照。[提取预览](../../../app/lib/workbench/workbench_typescript_code_actions.dart) 先检查锚点和唯一文本编辑的文件身份，再按该编辑的确切 URI 生成快照。资源操作、版本、只读和 UTF-16 检查保留。真实改名为 combineValues、编辑前预览、选中名字及单次撤销均通过。
- **Quick Open。** [固定版 labels.ts](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/base/common/labels.ts#L140-L142) 和现有实现均把绝对路径盘符转为大写。[夹具](../../../app/test/quick_open_query_test.dart) 改用与主机无关的绝对路径，额外检查小写盘符、保留 MiXeD 大小写、相邻目录与根内相对路径。产品路径逻辑不变。
- **自动导入。** [#566 Ubuntu 首轮](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49855376794/job/153626222353) 首报旧窗口 pendingCount 断言，另外三个变体有后继异常。[#432 的新时序测试](../../../app/test/parity_lng_11_tsimport_workbench_test.dart) 在本机先验证已解析的 alpha。旧实现接受后、重建前，Rust 版本已到 4，挂载中的输入窗口仍为 1。新输入会进入旧队列。[补全事务](../../../app/lib/workbench/workbench_page.dart) 现在原位刷新窗口并还原控制器，沿用原选择范围，保留清空旧输入的要求。新断言验证版本一致、键入 x 后队列 0→1→0、正文和控制器一致，先撤销 x 再撤销导入。反向时序则点击未选择的 beta，确认编辑器焦点、真实 completionEntryDetails 序号推进和版本未变，在接收结果前键入 x，使过期编辑失效。另保留函数调用占位、禁用配置、JS、BOM/CRLF、保存和撤销。首轮 Ubuntu 的完整调度顺序无法从堆栈还原。
- **建议详情。** [#409](../../../app/test/parity_lng_06_resolve_workbench_test.dart) 的受控提供方可以在测试轮询前就写出回复事件。若轮询零次，尚未渲染 Escape 后的界面。现在先核对第二次加载和阻塞中的浮层，编辑并 Escape，渲染后确认隐藏，再放行回复，渲染并再次确认隐藏。
- **Problems。** [#458](../../../app/test/parity_lng_18_problems_workbench_test.dart) 的右根为推断 JS 项目。后台类型更新可触发强制重发诊断，旧分页游标会失效。无依赖夹具显式关闭自动类型获取，检查两个根都已连接、两个服务状态均已关闭该选项，清筛后必须显示 131 / 133 且下一页可点击。只点击一次，仍要求出现首页按钮、5 / 133，并复验缩减和清根。自动获取另有 [#430 专项](parity-lng-10-ata.md)。本次初始默认运行未复现 #409 和 #458 的历史失败，历史日志不足以确认当时的唯一原因。

## 复跑

先运行 `bash scripts/build_core.sh`、`python scripts/install_tsserver.py`、`python scripts/install_tsserver_test_sdk.py`、`npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund` 和 app 下的 `flutter pub get`。以下在 app 内用独立 PowerShell 7 会话执行。更换 TEMP 后要重新启动 Flutter。

~~~powershell
$env:npm_config_offline='true'
$env:PUB_CACHE="$env:LOCALAPPDATA\Pub\Cache"
foreach($drive in 'E','e') {
  $env:TEMP=$env:TMP=$drive+':\temp\alula-followups\case-temp'
  $env:LOCALAPPDATA=$drive+':\temp\alula-followups\case-cache'
  New-Item -ItemType Directory -Force $env:TEMP,$env:LOCALAPPDATA | Out-Null
  flutter test --no-pub --concurrency=1 --plain-name 'variant: extract' test/parity_lng_11_tsfix_workbench_test.dart
  flutter test --no-pub --concurrency=1 --plain-name 'Quick Open describes' test/quick_open_query_test.dart
}
$files='11_tsimport','18_problems','06_resolve','11_tsfix','21_accept' | ForEach-Object { "test/parity_lng_${_}_workbench_test.dart" }
flutter test --no-pub --concurrency=1 @files test/quick_open_query_test.dart
~~~

串行 6 个文件通过 53 项。按 [#566 CI](../../../.github/workflows/ci.yml) 的 12 组排序规则，用 `git ls-tree -rl e9607c0a app/test` 的 blob 字节数和路径降序重建覆盖这几个问题的第 2、7、8 组，避免 CRLF 或新增断言改变分组。每组 42 个文件，按原顺序在 Windows 默认并发运行。第 2 组通过 355 项、跳过 2 项，第 7 组通过 241 项、跳过 1 项，第 8 组通过 319 项、跳过 5 项。合计 915 通过、8 跳过，均无失败。三个分组与串行专项有重叠。

`mem-probe tree` 以运行单个自动导入文件的 PowerShell PID 为根，每轮采样后等待 125 ms。改前 84 次、改后 85 次，进程树 Private Bytes 采样峰值分别 1,460.0 和 1,451.0 MiB，并存进程均最多 12，结束 700 ms 后观测 PID 均无残留。包括 Flutter 工具、测试宿主和真实服务。与 [Release 空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 的 204.7 MiB 启动峰值工作负载不同，单次差值不用于推算应用内存收益。

Windows 使用真实 PHP、慢进程夹具与 clangd，`bash init.sh` 在默认顺序和并发度下通过。Rust 272 通过、22 忽略，Flutter 506 文件共 3,275 通过、9 跳过、0 失败。另行检查 `cargo fmt --check`、`flutter analyze --no-pub`、Harness 100/100，与完整门禁的 Clippy 和构建均通过。

本机记录在 `E:/temp/alula-followups/`，包括 fast.log、before/after 盘符日志、import-red.log、focused1.log、ci-shard*.log、mem-before.json、mem-after.json 和 565-gate.log。
