# parity-thm-06 语义词元主题规则（#246）

## 固定参考与数据路径

Rust 沿现有版本化请求，用每个 LSP provider 的 legend 将相对 UTF-16 区间、类型下标和 modifier 位解码为词元。Flutter 复用 `type.modifier` 格式，语言取自现有 `didOpen` 路由。正文和小地图共用同一主题的样式函数。内置主题、窗口设置 `editor.semanticTokenColorCustomizations` 及匹配的主题组按固定版顺序计算。每个属性分别比较得分，具体类型、语言和匹配的 modifier 数量都影响得分，同分采用较晚规则。空 `fontStyle` 会显式重置四个字形属性。[固定版 selector](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/theme/common/tokenClassificationRegistry.ts) · [固定版主题求值](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/themes/common/colorThemeData.ts)

未由主题或用户规则指定的属性按 67 条固定版 TextMate scope 探测规则补齐，含核心注册表和内置 JavaScript、TypeScript 文法扩展贡献。禁用、缺少当前语义结果或版本失效时使用当前本地语法捕获。窗口设置变更与主题切换都会重算缓存，单主题缓存至多 256 种词元分类样式和 16 个语言调用入口。渲染沿用现有按版本选择词元列表的路径，语义范围以外的正文使用编辑器基本样式。

## 对拍与桌面证据

- 固定版 Dark+、Monokai 与三类配置共 78 项对照。覆盖类型通配、语言限定、多个 modifier 的顺序、同分规则、主题通配组、用户属性叠加、内置或默认回退，以及禁用。[固定参考夹具](../../../app/test/fixtures/semantic_token_themes.json)
- 两个受控 LSP 进程在相同 UTF-16 位置返回相同下标。legend A 的下标 0 是 `function`，modifier 顺序是 `readonly`、`static`。legend B 的下标 0 是 `property`，顺序是 `static`、`readonly`。两个范围都界定原始词元。越界下标在现有 FFI 路径返回 `InvalidSemanticTokens`。
- Windows 原生 runner 验证在同一份 Rust 文档上从 Dark+ 切换到 Monokai，随后删除用户规则，两个词元均与固定版对应配置的前景和字形一致。再对 Rust 禁用语义着色，当前 Rust parser 的 `keyword` 及 scope 栈重新用于渲染。文件正文与文档标识保持，原生 3 项通过。
- #245 的主题选择及逐词对拍、语义版本选择也在定向回归中通过，共 7 项。Dart 静态检查与普通 Windows Release 构建通过。预编辑 GitNexus 将共享主题加载和设置影响标记为 CRITICAL。代码变更扫描对 12 个文件报告 7 个已有符号，图谱没有解析相关流程，实际调用经配置热更、FFI 和 Windows runner 复核。隔离工作区的完整候选补丁通过 bash init.sh，Flutter 409 个测试文件共 2894 项通过、8 项跳过。Rust 测试、Clippy、核心动态库构建、cargo fmt --check 和 harness 100/100 均通过。

| 固定版输入与配置 | 前景 | 粗体 | 斜体 | 下划线 | 删除线 |
| --- | --- | --- | --- | --- | --- |
| Dark+，`function.readonly.static:rust`，无定制 | `#dcdcaa` | — | — | — | — |
| Monokai，同一词元，无定制 | `#a6e22e` | 关 | 关 | 关 | 关 |
| 任一主题，`function.readonly.static:rust`，用户规则 | `#fedcba` | 开 | 关 | 开 | 开 |
| 任一主题，`function.readonly.static:python`，用户规则 | `#fe3200` | 关 | 开 | 开 | 开 |
| 任一主题，`property.readonly.static:rust`，用户规则 | `#33669980` | 关 | 关 | 开 | 关 |

表中的「—」表示规则未指定该属性。原生主题切换保留同一显式用户覆盖，删除规则后读回 Monokai 的缺省样式。

## 复测

```sh
node tools/vscode-parity/generate-semantic-token-fixture.mjs <已构建的固定版目录> --check
bash scripts/build_core.sh
cargo build -p editor-core --bin async_completion_fake_lsp
cd app
flutter test --no-pub test/parity_thm_06_semantic_token_themes_test.dart
flutter test --no-pub -d windows integration_test/semantic_token_themes_desktop_test.dart --dart-define=SEMANTIC_TOKEN_FIXTURE=<夹具绝对路径> --dart-define=SEMANTIC_TEST_LSP=<受控服务执行文件绝对路径>
```

## 进程树内存

Windows Release 两次独立启动同一份 60 个函数的 Cargo 小工作区，均使用 Dark+、同一用户语义规则和本机 rust-analyzer 1.97.1。两个会话均记录 `lib.rs`，结束时均为 3 个进程。进程树 Private Bytes 每秒采样 45 秒，稳态取最后 40% 的中位数。

| Windows Release | 进程树峰值 MiB | 进程树稳态 MiB | 主进程结束时 MiB |
| --- | --- | --- | --- |
| #245 基线 | 631.2 | 623.6 | 231.8 |
| #246 候选 | 639.8 | 622.6 | 233.0 |

每个版本各运行一次，差值含进程启动及 rust-analyzer 波动。[历史 W2 空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 峰值 204.7 MiB、稳态 189.9 MiB，采样场景为空窗。
