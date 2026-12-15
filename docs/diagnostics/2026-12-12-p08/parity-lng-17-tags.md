# parity-lng-17-tags · Emmet 标签编辑

2026-12-16，Issue #455，P08 / feat-030。参考 [Code-OSS 4bda721 的 Emmet 贡献](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/emmet/package.json) 和 [命令注册](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/emmet/src/emmetCommon.ts)。六项均使用 `editor.emmet.action.` 前缀，在可写活动编辑器的命令面板中提供，无新增默认键位。工作台保留现有 Emmet 工作区信任、语言映射与排除设置。样式表只支持其中的注释操作。

## 固定版对照

[对照脚本](../../../tools/vscode-parity/parity-lng-17-tags.mjs) 校验上游 tagActions、toggleComment 和 wrapWithAbbreviation 三个测试文件的 SHA-256，采集原始输入、光标、选区、设置和首次操作的预期全文。按 UTF-16 逆序应用 [引擎返回的编辑](../../../scripts/html-language-server/emmet_tags.mjs)，校验无重叠且全文严格相等。65/65 通过。此处比较固定版测试期望，未启动上游桌面，未计入反向切换的第二次断言或 matchTag。

| 命令 | 固定版首次编辑预期与实测一致的组数 | 主要行为 |
| --- | ---: | --- |
| wrapWithAbbreviation | 30/30 | 标签内光标扩展到整节点，空光标取当前行，末尾空行排除，重合范围合并。验证多行列表、缩进、过滤器、模板、CDATA、美元符号和 JSX |
| updateTag | 3/3 | 共同标签名预填，替换起止名称，属性与子节点不动 |
| removeTag | 4/4 | 保留内容、去一层缩进，删除外围空行，移除空元素 |
| splitJoinTag | 4/4 | 合并丢弃内部内容，自闭合元素展开，JSX 使用 XHTML 间距 |
| mergeLines | 3/3 | 合并所选节点的行，单行不变，范围外文本保留 |
| toggleComment | 21/21 | 兄弟节点、父子重叠、撤销内部注释，CSS 属性、规则、嵌入样式和注释间距 |

## 工作台与边界

- [工作台](../../../app/lib/workbench/workbench_emmet.dart) 经 [ABI 111](../../../crates/editor-core/src/ffi_emmet.rs) 发送有版本的快照。工作区、活动视图、文档、版本、选区和语言变化会使待提交结果失效。包裹复用片段事务，其余操作共用工作区编辑规划和单次撤销。输入框关闭后恢复编辑焦点。
- [Windows 工作台夹具](../../../app/test/parity_lng_17_emmet_workbench_test.dart) 使用带 BOM 的 CRLF 文件和真实核心。双光标改名、移除、拆合、切换注释、合并与多行包裹后，一次撤销恢复全文。取消改名保留选区。包裹输入 `ul>li*` 会显示两行列表预览，取消保留版本、原文与选区。预览位于输入框下方，固定版在编辑器内原位显示，尚有呈现差异。
- [引擎夹具](../../../scripts/html-language-server/emmet_engine.test.mjs) 对照代理对、ZWJ、组合字符、CRLF、模板脚本、普通脚本、样式区域、无效缩写和不完整标签。跨嵌入区域拒绝写入，无节点时工作台显示状态信息。对受保护脚本的处理比上游保守。
- 保持原 Emmet 进程所有者和关闭路径。每次最多 64 个选区、1 Mi UTF-16 文档、128 KiB 请求、4 KiB 输入，标签操作最多返回 4096 个编辑。预览保留一个 120 ms 防抖计时器，关闭时释放，展示最多 4096 个 UTF-16 单元。
- Windows 本机四组工作台回归 9 项通过。mem-probe 采集 Emmet 进程树 87 次，Private Bytes 峰值 33.3 MiB，退出后剩余进程 0。#454 记录为 33.1 MiB，两次用例不同。[旧空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 是 Release 整窗数据，不可直接相减。日志在 `E:/temp/alula455/` 下的 `regressions.log`、`memory.json`、`node.log` 和 `upstream.log`。
- 未覆盖三平台原生桌面、像素、IME、同负载 Release 整窗、跨视图和磁盘故障矩阵。父阶段状态沿用 docs/03。

## 变更检查

- 命令面板按“拆分”筛选时，新动作起初排在拆分编辑器之前，两个入口回归。改为“切换自闭合标签”后，W3-1 与 Command Center 两个原有测试均通过，未调整既有断言。
- GitNexus 在基线索引中定位命令注册、键位优先级和通知等 7 条流程，整体风险为 HIGH。更新索引后复核 15 个文件，未返回受影响流程，保留基线的风险判断。
- Windows 全量基线中 TypeScript 提取用例在 Git Bash 下未出现命名框。保留全部断言，使用 PowerShell 单独运行该变体。其余三个变体也分别执行，其他 493 个测试文件按排序分四组，避免 Windows 命令行过长。

- 修正标题后完整 `bash init.sh` 通过。Rust 工作区测试、Clippy 和构建通过，Flutter 四组共 3212 项通过，另有 4 项独立变体通过，共 3216 通过、9 跳过。单独运行的 `cargo fmt --check`、`flutter analyze`、23 项 Node 协议测试和 harness 100/100 均通过。可查 `E:/temp/alula455/final4.log`、`remaining0.log` 至 `remaining3.log`、`analyze-title.log`、`all-node.log` 与 `graph.json`。

## 复测

在仓库根目录将 CODE_OSS 指向上述固定提交，先准备 Node、TypeScript 和核心库。Windows 另需仓库测试 SDK 和完整门禁所需的本机依赖。

```bash
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
node tools/vscode-parity/parity-lng-17-tags.mjs "$CODE_OSS"
node --test scripts/html-language-server/emmet_engine.test.mjs
cargo fmt --check
bash scripts/build_core.sh
(cd app && flutter analyze && flutter test test/parity_lng_17_emmet_workbench_test.dart)
bash init.sh
```
