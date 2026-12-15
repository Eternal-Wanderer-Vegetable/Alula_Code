# parity-lng-18-problems · 多来源 Problems 诊断

2026-12-16，#458，P08 / feat-030。沿用 [#425 的诊断快照](parity-lng-18-markers.md) 和 #24 的分页与导航。上游基准为 [Code-OSS 4bda7217 的 markers](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/markers/browser)。比较固定版代码、真实语言服务输出和本地工作台行为。

## 映射与复测结果

[双根工作台夹具](../../../app/test/parity_lng_18_problems_workbench_test.dart) 使用真实 tsserver 和 JSON 语言服务。左根 client 与右根 server 各有 main.js，另开 entry.ts 与 data.json。左根通过 tsconfig 启用 checkJs、allowJs 和 noEmit，项目诊断显式开启，未打开的 batch.ts 含 130 个未定义标识符。右根 JSON 匹配本地必填字段 schema。没有外部网络依赖。

| 上游贡献 | 操作与预期 | Windows 实测 |
| --- | --- | --- |
| markersView.ts、markers.contribution.ts 的 problems.defaultViewMode、视图切换、折叠 | 设置 table，无显式会话选择时首开表格，切换树后折叠全部，Ctrl+↓ 展开匹配文件 | 首次为表格，树模式保留结果焦点。折叠后消息隐藏，键盘可重新展开 |
| markersModel.ts 的 compareResourceMarkers 与文件内排序 | 树以文件内最高严重性、路径分组，组内按严重性和起止位置，同位置保留发布顺序 | 交错输入的两个 index.ts 聚为两个文件，同行按 UTF-16 列排序，原数组未修改 |
| markersTable.ts 的表格排序 | 按严重性、路径、范围排列，跨严重性分段的同一文件仍可准确选中 | 两行同名 JS 诊断分别显示 client/main.js 和 server/main.js，逐行复制路径不同 |
| markersFilterOptions.ts、markersViewActions.ts 的来源、文本和严重性筛选 | 首次 128 条未打开诊断加 3 条打开诊断。@source:ts 2339 只保留两个 JS 错误。关闭警告隐藏 JSON 缺失字段 | 首末两页分别显示 131 / 133 和 5 / 133，来源与代码共同筛选得到 2 / 133。清空筛选恢复输入焦点 |
| markers.contribution.ts 的 focusProblemsFromFilter、复制与导航 | Ctrl+↓ 选择，方向键移到下一行，Ctrl+C 核对序列化数据 | 左根 JS 复制结果为 ts、2339、严重性 8、第 2 行第 5 列。下一行来自右根，消息含 rightProblem。JSON 警告严重性 4。剪贴板由测试通道截获 |
| markersView.ts 的刷新、空结果和焦点 | 筛选 missingSymbol129 跨页定位，复制后修复到仅余一条 TS 错误，再删除 batch.ts，分别重载项目 | 总数 133 → 4 → 3，翻页按钮消失，匹配项消失时焦点留在结果区，复制不会带出过期内容。清除筛选后可见 JSON 警告，左根 JS 的 BOM、Emoji 和 CRLF 字节保持 |

排序只覆盖当前加载的打开文件和未打开页，不跨页缓存或全量排序。路径比较使用 Dart 字符串顺序，未核对不同区域设置下的语言学排序。problems.sortOrder 在上游用于编辑器内导航。本批不改变导航次序。工作台仍按 URI 和诊断所有者识别行，持久化显式选择的视图，配置提供未选择时的默认值。

## 复测

```bash
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
cargo fmt --check
bash scripts/build_core.sh
cargo test --workspace
(cd app && flutter analyze && flutter test test/parity_lng_18_problems_workbench_test.dart test/workbench_paged_problems_test.dart test/parity_lng_18_markers_workbench_test.dart)
bash init.sh
```

Windows x64 本地日志在 `E:/temp/alula458/`。focused-final.log 两项通过，regressions.log 八个诊断相关测试文件共 16 项通过。mem-probe 对 TS 和 JSON 服务进程树采样 88 次，同一采样中按 PID 消除重叠后，私有内存合计峰值 788.5 MiB，结束残留 0，详见 memory.json 和 memory-unique.json。此工作负载含两个项目，不能与 [空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 直接相减。排序临时列表随当前快照释放，未新增常驻服务。三平台原生桌面像素、系统剪贴板、IME、跨窗口与压力恢复未验。

## 提交门禁

Windows 的 cargo fmt、Rust 工作区测试、Clippy、build_core、Flutter analyze 和 bash init.sh 均通过。首次运行有 editor-tsserver 测试进程 DLL 初始化失败，独立重新启动后再完整运行，见 final.log、isolated.log 与 retry.log。Flutter 共 495 个测试文件，TS 修复测试的 4 个变体独立执行，其余 494 个文件分四组，3223 通过、9 跳过。GitNexus 检查 8 个文件，未见 partial 或 truncated，见 graph.json。harness.log 为 100/100。
