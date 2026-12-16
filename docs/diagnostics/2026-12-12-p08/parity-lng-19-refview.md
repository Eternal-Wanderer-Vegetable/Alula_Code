# parity-lng-19-refview · References 侧栏

2026-12-16，P08 / feat-030，#460。固定参考为 [Code-OSS 4bda7217 的 references-view](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/references-view)。依据 package.json、src/tree.ts、src/references/index.ts、model.ts 与导航逻辑核对命令。复用 #431 的版本化 TS 导航以及已有 LSP、Peek 预览行读取和导航历史。

## 复测记录

[工作台测试](../../../app/test/parity_lng_19_refview_workbench_test.dart) 在 Windows x64 的 1540 × 1120、DPR 1 测试窗口运行。真实 TS 夹具使用已信任的临时工作区，entry.ts 的 Emoji 注释后声明 TaskPort，lib.ts 导入接口、实现 Runner 并声明变量。两文件为 UTF-8、BOM、CRLF，在声明内放置光标。以下短名均带 references-view. 前缀。

| 命令或入口 | 操作与预期 | 实测 |
| --- | --- | --- |
| findReferences、find、findImplementations | 先显式打开编辑器 Peek，再关闭并按 Shift+Alt+F12。查询实现时换用 implementation 提供程序 | 先有 4 项 Peek 且无侧栏，随后侧栏获取焦点，分 entry.ts 和 lib.ts 两组共 4 项且无 Peek。单独查询得到 1 处实现。旧名 find 也能触发请求 |
| copy、copyPath、copyAll | 选中声明，按 1 基行列复制行，文件头使用工作区相对路径，路径命令取绝对路径 | 声明为 1, 27，预览左侧 21 单位。全部内容含两文件、导入 1, 10 与使用 3, 20，文件间留空行。两组绝对路径各自正确 |
| next、prev | F4 转下一位置、上一位置返回 | 从 entry 声明选中 lib 的 TaskPort 导入，再回声明，按 UTF-16 精确选择。三平台键位与条件核对见 [CFG-08](../../../app/test/parity_cfg_08_default_keybindings_test.dart)。F4 / Shift+F4 在侧栏有可导航结果时优先于工作台搜索和 Peek |
| removeReferenceItem、refresh | 分别移除单行与整个文件，重查不受临时删除影响 | 单行删除 4 → 3，刷新 3 → 4。折叠并删除 lib 组后剩 1 项，entry 磁盘字节不变 |
| clear、pickFromHistory、refind、clearHistory | 清结果保留查询，选择旧项后重新请求，清历史移除列表 | 两类 TaskPort 分列，选择引用或再查最近一项都恢复 4 条，清空后 hasHistory 为 false |
| tree.focus、取消、空态 | 普通 txt 无提供程序。注入延迟响应后清结果，再返回响应，下一次返回空数组 | 无提供程序提示且焦点在侧栏。迟到结果未进入历史，空数组显示未找到引用 |
| 大集合、失效文件、工作区重置 | 注入 512 个位置，滚动到底，删除文件再点击，切换文件夹后重新聚焦侧栏 | 可见最后一行 512, 1。文件移除时整组清除，hasResult 为 false。新工作区结果和历史均空。该集合验证虚拟列表与失效处理，位置来自测试提供程序 |

通过转到菜单、命令面板或 tree.focus 进入主侧栏，右键提供复制及移除，标题栏可重查和清空。选择其他主侧栏视图可暂时隐藏。references.preferredLocation 默认 peek，TS CodeLens 选择 view 时复用已有结果，独立 Peek 命令保持原路径。默认镜头通过 tsdecor 回归，view 配置分支按代码核对。未新增持久活动栏按钮。历史限当前工作区 32 个去重查询锚点，按原路径与位置重查，大幅改写后未保证符号跟踪。没有跨会话持久化。

## 资源与边界

工作台最多保留 10000 处结果，超出或不可定位的计数明确展示。列表按需构建，最多 128 个预览任务或结果，并发读取 2，清空时取消待执行任务。复制有 8 Mi UTF-16 单位的内容保护，复用有界行预览，超长行或跨行目标尚未做逐字对照。没有常驻轮询。文件移除在访问时核对。系统剪贴板通过测试通道观测。未实测原生桌面像素、拖放、IME、跨窗口、极限内存压力或真实外部插件，未执行阶段审查。

```bash
python scripts/install_tsserver.py
cargo fmt --check
bash scripts/build_core.sh
(cd app && flutter analyze && flutter test test/parity_lng_19_refview_workbench_test.dart test/parity_lng_08_references_workbench_test.dart test/parity_cfg_08_default_keybindings_test.dart)
bash init.sh
```

本地证据目录为 `E:/temp/alula460/`。focus.log 三项、regressions.log 五个导航测试文件 43 项、key.log 四个快捷键与工作台文件 64 项通过，集合有交叉。mem-probe 覆盖回归期间的 TS 及 JSON 服务，78 次采样按 PID 去重，私有内存合计峰值 496.4 MiB，结束残留 0，见 memory.json、memory-unique.json。与[空窗基线](../../baselines/2026-10-26/alula-w2-empty.md)负载不同，不能直接相减。

Windows x64 完整门禁通过。cargo fmt、cargo test --workspace、Clippy、build_core、Flutter analyze 和 bash init.sh 见 build.log、analyze-final.log 和 final.log。497 个测试文件中 TS 修复 4 个变体独立执行，其余 496 个文件分四组，Flutter 合计 3227 通过、9 跳过。另见 remaining0.log 至 remaining3.log、harness.log（100/100）和 GitNexus graph.json。
