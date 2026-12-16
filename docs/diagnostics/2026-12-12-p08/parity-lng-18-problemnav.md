# parity-lng-18-problemnav · 诊断详情、关联位置与修复

2026-12-16，P08 / feat-030，#459。对照固定版 Code-OSS 的 [Problems](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/markers) 与 [gotoError](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/gotoError/browser)，复用 [#458](parity-lng-18-problems.md) 的快照、#429 的 TS 诊断与 #435 的编辑预览。比较上游源码和 Windows x64 本地工作台实测。

## 复测及实测

[工作台夹具](../../../app/test/parity_lng_18_problemnav_workbench_test.dart) 在受信任的临时工作区中启用真实 tsserver。entry.ts 给 Item.name 传入数字，缺少 materialize 的导入。lib.ts 声明两者。两个 UTF-8 文件都带 BOM 和 CRLF，字段前含 Emoji。测试在 1540 × 1120、DPR 1 的 Flutter 测试窗口执行。

| 上游贡献及操作 | 预期 | 实测 |
| --- | --- | --- |
| gotoError.ts 的 F8、Shift+F8 和 markerNavigationService.ts | 首条选中 name，前后跨边界均回绕 | TS2322，错误级别 1，第 1/2 条。逆向到第 2/2 条 TS2304，正向回到 1。红色装饰的版本与 UTF-16 起止均对应 name |
| gotoErrorWidget.ts 与 markersTreeViewer.ts 的关联信息 | 问题树及详情显示关联项，点击详情链接跳至声明 | lib.ts 打开，选区恰为声明的 name，原详情关闭 |
| 项目重载、只读和编辑器焦点 | 重载后旧操作失效，只读仍可定位 | 重载关闭旧 TS 详情，旧回调不打开修复列表。将磁盘文件标为只读后选中 materialize，显示只读提示，未进入编辑预览 |
| markers.contribution.ts 的 problems.action.showQuickFixes | 返回 entry.ts，按 2304 过滤，Ctrl+↓ 聚焦行，Ctrl+. 选择导入修复 | 筛选不改变全局两条错误。确认预览后导入 Item, materialize，状态栏剩一条，筛选面板显示没有匹配的诊断 |
| markersView.ts、状态栏与行内装饰 | 清空筛选，F8，向右拆分，修复 name | 两视图均有红色装饰但计数为 1。将 1 改为字符串后计数为 0，两视图装饰及详情清空。旧快速修复不可用，缓冲区与期望全文一致，未保存的磁盘字节不变 |

编辑器导航按资源分组，按 problems.sortOrder 选择优先范围或优先严重性。上述两个错误同级，未用这组数据推断混合严重性排序覆盖率。未打开资源沿用分页，快速修复等待打开文件的新发布。关联入口为树和 F8 详情，表格不添加子行。旧 TS 详情撤回即关闭，其他提供者保留现有的过期快照行为。

[转换与边界测试](../../../crates/editor-core/src/typescript_diagnostics.rs) 将 tsserver 的 1 基 UTF-16 位置写入已有 relatedInformation，ABI 未变。每诊断最多取前 32 项，单项 URI 与消息合计最多 16 KiB，计入发布总字节预算。丢弃无位置、非法坐标和超长项。点击才检查目标，文件权限在修复请求时异步读取。未新增后台轮询或缓存。

```bash
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
cargo fmt --check
bash scripts/build_core.sh
cargo test -p editor-core related_spans_keep_utf16_ranges_and_respect_publication_limits
(cd app && flutter analyze && flutter test test/parity_lng_18_problemnav_workbench_test.dart test/workbench_unopened_diagnostics_test.dart test/workbench_paged_problems_test.dart)
bash init.sh
```

本地日志见 `E:/temp/alula459/`。unit.log 的 Rust 范围测试通过。regressions.log 中 8 个文件共 19 项通过。mem-probe 对回归期间的 TS、JSON 服务进程树采样 107 次，按每个采样的 PID 去重后私有内存合计峰值 790.4 MiB，结束残留 0，见 memory.json、memory-unique.json。含双根回归，无法直接与[空窗基线](../../baselines/2026-10-26/alula-w2-empty.md)比较。未验证三平台原生桌面交互、像素差、IME、系统 ACL 特例或压力恢复。

## 提交门禁

首次全量回归在双根切树后折叠失败。跟踪显示执行命令时 TS 临时撤回了右根诊断，命令当时只有左根 JS 和右根 JSON 已发布，随后右根 JS 才重新发布。夹具现在先验证两个 JS 组与总数 133 都已就绪，再折叠并断言两侧消息都隐藏、焦点留在结果区。没有改变生产折叠逻辑。失败见 final.log 与 before-focus/remaining0.log，并发复测见 diag-both.log（3 项通过）。

Windows x64 更新后 cargo fmt、build_core、cargo test --workspace、Clippy、flutter analyze 和 bash init.sh 均通过。496 个 Flutter 测试文件中，TS 修复 4 个变体独立跑，其余 495 个分四组，共 3224 通过、9 跳过。见 retry.log、analyze-final.log、remaining0.log 至 remaining3.log。harness.log 为 100/100，GitNexus 对 11 个文件执行 scope all，结果见 graph.json。
