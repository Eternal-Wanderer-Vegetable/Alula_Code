# Alula Code — Agent 工作守则

低内存跨平台代码编辑器：**Flutter 桌面工作台（`app/`）+ Rust 编辑核心（`crates/`）**。
当前优先完成固定版本 VS Code 默认能力的整体架构与功能复刻；复刻阶段保持可编辑、可保存、不卡死的稳定性，数值化内存优化在架构复刻后进行。
本文件只放路由与不变量；设计事实、验收标准与里程碑在 `docs/`，**`docs/03` 是任务
状态与 DoD 的唯一权威来源**，不要在本文件重复。

## 仓库地图

| 路径 | 内容 |
|---|---|
| `crates/` | Rust 工作区。缓冲和保存见 editor-buffer、editor-doc，合并见 editor-merge，文件与进程见 editor-workspace、editor-process，Git 见 editor-git，语言服务见 editor-lang、editor-lsp、editor-tsserver，FFI 入口见 editor-core |
| `app/lib/` | Flutter 桌面工作台。入口为 main.dart，工作台、编辑视图、Git 交互、FFI 分别在 workbench/、editor/、git/、bridge/ |
| `scripts/build_core.{sh,ps1}` | 构建 Rust 动态库与 alula-askpass，拷贝到 `app/native/`。运行 Flutter 或 core_sync_test 前先执行 |
| `tools/` | mem-probe 采集进程树内存，bench 运行基准，vscode-parity 提供对照夹具 |
| `docs/01–12` | 01–08 架构和评测，03 里程碑与 DoD，09 历史计划，10 固定版范围，11 逐行矩阵，12 字体规范 |
| `feature_list.json` / `progress.md` / `session-handoff.md` | agent 状态跟踪（harness） |

## Startup Workflow（会话启动）

每个会话开始时，按顺序：

1. 读 `session-handoff.md` 与 `progress.md` 的「Current State」恢复上下文；
2. `node .gitnexus/run.cjs status` 确认代码图谱新鲜度（stale 则 `analyze` 重建）；
3. `bash init.sh --fast` 确认基线全绿（不为绿就先修复，不带病开工）；
4. 从 `feature_list.json` 选一个 `in-progress` 或依赖已满足的 `not-started` 项开工。

## 硬性不变量

1. **UTF-16 口径**：FFI 协议中所有偏移/长度一律 UTF-16 code unit；Rust 侧换算为字节。
   改协议或 diff 逻辑必须带 Emoji（代理对）/CRLF/BOM 用例，`app/test/text_diff_test.dart`
   的随机对拍必须保持全绿。
2. **编辑核心无 GUI 依赖**：`crates/` 禁止依赖任何 GUI；新能力先在 crate 内实现并测试，
   再经 FFI 暴露。
3. **FFI ABI 是版本化契约**：改 ABI 必须双侧同步 + 版本握手 + 对拍用例，禁止单边修改。
4. **一致性校验失败是 bug**：本地文本与 Rust 权威全文逐字符比对不一致一律视为缺陷，
   不允许放宽容忍度。
5. **内存安全是设计约束**（docs/04）：避免无界缓存与常驻轮询；LSP/子进程按需启停、
   关闭工作区必须退出；新增常驻结构要有上限和观测。数值化占用优化按 docs/03 安排在整体复刻之后。
6. **字体只走 token**（docs/12）：字体族/字号统一由 `app/lib/theme/workbench_typography.dart`
   提供，按固定 Code-OSS 的简体中文（`:lang(zh-Hans)`）栈对齐；禁止在 widget 中写字面族名
   （尤其 `'monospace'`），新字号先在 docs/12 登记参考实测值。

## 范围纪律（Scope）

- **提交信息统一使用英文。** 提交标题和正文均使用英文。
- **One feature at a time**：同一时刻只推进 `feature_list.json` 中的一项功能；
  做完（含证据登记）再开下一项，不并行开挖。
- **Stay in scope**：发现相邻问题记录到 `progress.md`「下一步」，不顺手扩大改动范围；
  功能是否「做完」以下面 Definition of Done 为准，不以「看起来能跑」为准。

## Definition of Done（完成定义）— 提交前全部通过

```bash
cargo fmt --check                   # Rust 格式门
bash scripts/build_core.sh          # 或 PowerShell: .\scripts\build_core.ps1
cargo test --workspace              # Rust 全绿
cargo clippy --workspace --all-targets -- -D warnings   # 零警告
(cd app && flutter analyze)         # Dart 静态检查零问题
(cd app && flutter test)            # Flutter 3.50.3，依赖准备见 app/README.md
bash init.sh                        # Rust 测试、Clippy、核心构建、Flutter 测试。fmt 与 analyze 另跑
```

- 改动影响内存/性能 → 用 `tools/mem-probe` 采集并对比 `docs/baselines/` 最新基线。
- 完成的功能在 `feature_list.json` 登记 evidence（命令输出/截图路径/文档链接），
  并更新 `progress.md`。

## End of Session（会话收尾）

收尾例程，保证下个会话 clean restart（restartable）：

1. 跑 `bash init.sh` 确认全绿；未完成的半成品退回 `not-started` 并注明阻塞点；
2. 更新 `feature_list.json`（status + evidence）与 `progress.md`（今日做了什么、证据）；
3. 重写 `session-handoff.md`：Last Updated、当前目标、Blockers、涉及文件、Next Session 首步；
4. commit 前按 GitNexus 规则做 graph change analysis（见下方 gitnexus 块）。

## GitNexus

<!-- gitnexus:start -->
# GitNexus — Code Intelligence

This project is indexed by GitNexus as **Alula_Code**. Run `node .gitnexus/run.cjs status` in the active worktree to verify the indexed commit.

> Index stale? Run `node .gitnexus/run.cjs analyze --index-only` from the project root — it auto-selects an available runner. No `.gitnexus/run.cjs` yet? Bootstrap with `npx`, `bunx`, or `pnpm dlx` — e.g. `bunx gitnexus@latest analyze` (npm 11 npx crash; #1939).

## Always Do

- **MUST run impact before editing.** Use `impact({target: "symbolName", direction: "upstream"})` or `node .gitnexus/run.cjs impact "symbolName" --direction upstream --repo .`; report callers, processes, and risk. Never substitute grep for graph analysis.
- **MUST analyze graph changes before committing.** Use `detect_changes({scope: "all"})` (MCP) or `node .gitnexus/run.cjs detect-changes --scope all --repo .` (CLI fallback). `partial: true` or `truncated: true` is not a clean check — a zero means unseen, not unaffected; re-run it. For regression review: `detect_changes({scope: "compare", base_ref: "main"})` or `node .gitnexus/run.cjs detect-changes --scope compare --base-ref "main" --repo .`.
- MUST warn on HIGH/CRITICAL `risk` pre-edit; never use `riskSharedAxes` to waive a HIGH/CRITICAL `risk` warning. Compare File/symbol: MCP File omits axes; Graph-RAG expands File.
- **MUST treat `risk: UNKNOWN` as unresolved, not as low.** An empty caller set is not evidence the symbol is unused — it can also mean the callers are not resolvable by the index (plain-object property access, dynamic dispatch, cross-language calls). `impact` pairs `UNKNOWN` with a `riskNote` saying so. Confirm with a text search before treating the symbol as safe to change or delete; do not proceed on the strength of a zero.
- **MUST use `query({search_query: "concept"})` for concepts/flows, `context({name: "symbolName"})` for a named symbol, or `impact` for blast radius, on read-only callers, dependencies, imports, or execution flow.** Graph first; text search only for empty/`UNKNOWN`/literals.
- For security review, `explain({target: "fileOrSymbol"})` lists taint findings (source→sink flows; needs `analyze --pdg`).

## Never Do

- NEVER edit a function, class, or method before MCP/CLI impact analysis.
- NEVER ignore HIGH or CRITICAL risk warnings from impact analysis, and never read `UNKNOWN` as an all-clear — it means the walk could not answer, which is the one verdict that requires confirming by other means.
- NEVER rename symbols with find-and-replace — use `rename` which understands the call graph.
- NEVER commit before MCP/CLI graph change analysis.

## Resources

| Resource | Use for |
| --- | --- |
| `gitnexus://repo/Alula_Code/context` | Codebase overview, check index freshness |
| `gitnexus://repo/Alula_Code/clusters` | All functional areas |
| `gitnexus://repo/Alula_Code/processes` | All execution flows |
| `gitnexus://repo/Alula_Code/process/{name}` | Step-by-step execution trace |

## CLI

Use the matching locally installed GitNexus skill for exploration, debugging, impact analysis, or refactoring. Run `node .gitnexus/run.cjs --help` for the CLI command reference.

<!-- gitnexus:end -->
