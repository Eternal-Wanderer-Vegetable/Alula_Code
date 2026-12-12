# parity-lng-02-token · TextMate 逐行增量词元

关联 #384、P08 / feat-030、LNG-02。固定参考为 Code-OSS 开发快照 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，使用其锁定的 vscode-textmate 9.3.2 与 vscode-oniguruma 1.7.0。

| 上游来源 | Alula 入口与夹具 | 预期与实测 |
|---|---|---|
| Rust 和 JSONC 的语法注册、仓库规则、捕获与跨行栈 | [固定版采集脚本](../../../tools/vscode-parity/parity-lng-02-token.mjs)、[逐词元夹具](../../../crates/editor-lang/tests/fixtures/parity-lng-02-token.json) 和 [Rust 对拍](../../../crates/editor-lang/tests/textmate_parity.rs) | Rust 嵌套注释、跨行 raw 字符串、JSONC 多行注释及嵌套结构的全部非空行内词元逐项匹配。范围为全篇 UTF-16，scope 栈从根到内层，包含标点和转义捕获。覆盖 BOM、CRLF、Emoji、ZWJ 和组合字符。 |
| 在注册表中加载外部 scope，再按 repository 键包含规则 | `source.fixture` 通过 `source.fixture.external#word` 匹配跨行区域中的标记 | 固定版引擎与 Rust 注册表执行同一份语法夹具。外部规则、双捕获和完整 scope 栈逐项匹配。 |
| `tokenizeLine` 的入行栈与跨行延续 | [Rust 增量缓存](../../../crates/editor-lang/src/textmate.rs) 和 [文档入口](../../../crates/editor-core/src/lib.rs) | 插入和删除多行注释及 raw 字符串后，增量结果与全量重算一致。共同前缀保留，在未改后缀上比较入行栈，收敛后复用。相同快照解析 0 行。 |
| 编辑器本地词法高亮与结构数据 | 工作台现有高亮入口、Rust FFI 和分版本读回 | Rust 符号从 Tree-sitter 提取。文档切换和同 ID 重开无 scope 或版本污染。超长行无词法着色，后续行继续着色。插入 Emoji 和 CRLF 后，逐字节读回 BOM、换行和正文。 |

[固定版 Rust 贡献](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/rust) · [固定版 JSON 贡献](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/json) · [固定版逐行引擎](https://github.com/microsoft/vscode-textmate/tree/v9.3.2/src/grammar)

Paste As 小部件在输入窗口切换后的首帧从当前窗口读取选区，粘贴后立即显示。生成的 59,846 字节 JSONC 主题含 6,470 词元与 41,059 个 scope 条目，按完整 scope 栈渲染。关闭语义高亮时，Rust 回退到 TextMate 词元。

## 缓存、取消与降级

文档注册表保存最近一次请求的至多一份行缓存。切换时释放旧快照，关闭和重开清理对应文档。每行检查版本及 scope，编辑和保存可以在分词期间取得文档锁。并发刷新时仅最新请求可写回缓存，发布结果前复核文档。测试在逐行处理中取消，确认候选更新未提交，旧快照仍可用。

| 上限 | 超限表现 |
|---|---|
| 一行 20,000 UTF-8 字节 | 跳过该行语法，保留入行规则栈。该行显示普通文字，后续行继续着色。 |
| 全文 65,536 UTF-16、4,096 行、8,192 词元、65,536 词元 scopes、单行状态深度或单词元 scope 深度 64、累计状态帧 16,384 | 跳过整个 TextMate 结果，编辑和保存仍走常规文档路径。 |

Windows x64 用 `mem-probe watch` 对同一 Python FFI 进程采集 Private Bytes，每秒一次，共约十秒。旧核心与候选都打开含 500 行多行注释的 JSONC，依次进行 50 轮高亮和插入，关闭文档前后各保留采样。旧核心／候选峰值为 14.0／14.1 MiB，尾部中位数为 14.0／13.4 MiB，驱动内操作耗时为 381.5／278.0 ms。[历史产品基线](../../baselines/2026-10-26/README.md) 的空工作台峰值为 180.2 MiB。历史场景包含 Flutter 工作台，本次数字用于同负载 DLL 比较。

## 复跑

在仓库根目录执行。固定版检出需装好锁定的 Node 依赖。

```sh
node tools/vscode-parity/parity-lng-02-token.mjs <fixed-checkout> > token.json
git diff --no-index -- crates/editor-lang/tests/fixtures/parity-lng-02-token.json token.json
cargo test -p editor-lang --test textmate_parity
cargo test -p editor-core --lib syntax_tokens_over_ffi
cargo test -p editor-core --lib textmate_degradation
bash scripts/build_core.sh
cd app
flutter test --no-pub test/rust_string_context_test.dart test/parity_thm_05_textmate_scope_themes_test.dart test/parity_thm_05_editor_textmate_customizations_test.dart test/parity_thm_09_token_scope_inspector_test.dart test/core_sync_test.dart
```

## N.2 回填

- 第 1 条。登记两条随附语法与一个外部 include 夹具。嵌入语言、注入分派和其余随附语法的运行时对拍由后续 LNG-02 切片承接。
- 第 2、3 条。范围和 scope 用同一输入逐词元比对。Windows x64 的 Rust、FFI 与 Flutter 专项覆盖刷新、词法渲染及编辑保存。Linux、macOS 桌面、三平台像素差分与系统级输入法待实测。
- 第 4 条。Rust 工作区测试、格式、Clippy、Windows 核心库和 Flutter 静态检查通过。Windows 全量首轮 3,042 通过、9 跳过、4 失败。两项合并编辑器失败在缩小选区修复范围后复跑通过。搜索上限和 Git 变更列表焦点分别串行复跑通过。具体提交与托管门禁见关联 PR。
- 第 5–7 条。预算和释放由文档注册表管理。分词无服务、子进程、网络任务或额外轮询。取消、降级、切换及保存证据见上，磁盘满和原生设备压力待验证。
- 第 8 条。阶段和矩阵账本、功能清单、进度和交接同步登记，P08 状态以 docs/03 为准。
