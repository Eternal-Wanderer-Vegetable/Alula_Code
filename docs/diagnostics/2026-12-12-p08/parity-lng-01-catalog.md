# parity-lng-01-catalog · 固定版随附语言清单

关联 #381、P08 / feat-030、LNG-01。固定参考为 Code‑OSS 1.145.0 开发快照 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，Git tree `1eda2e0b7d26792acb7ded9945676df13e36c18b`。范围取 P00 的 90 个非 AI 产品 manifest。每条 `contributes.languages` 原值以 manifest、扩展 ID 和 JSON Pointer 定位，配置另列来源路径。相同 ID 保留所有声明及其顺序。

- [固定版上游 extensions](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions) · [固定 manifest 索引](../../plans/vscode-builtin-manifests.json) · [P00 原子登记](../2026-10-27-p00/atomic-contributions.md)
- [生成的清单和差异](parity-lng-01-catalog.json) · [74 个识别夹具](../../../tools/vscode-parity/fixtures/lng-01/recognition.json) · [差异测试](../../../tools/vscode-parity/parity-lng-01-catalog.test.mjs)

## 复测

从 Alula 仓库根目录运行。`--check` 离线比较已提交产物，变化按 ID 报告。去掉 `--check` 可重建产物。`--source` 从指定 Git 对象读取 90 份原始 manifest 并检查所声明配置文件的存在。`--replay` 另需固定版检出已生成 `out/`，把原始声明按索引顺序送入上游 `LanguagesRegistry`，以夹具键为预期 ID。

```sh
node --test tools/vscode-parity/parity-lng-01-catalog.test.mjs
node tools/vscode-parity/parity-lng-01-catalog.mjs --check
node tools/vscode-parity/parity-lng-01-catalog.mjs --check --source=<built-fixed-checkout> --replay
```

## 预期与实测

| 检查 | 预期 | Windows x64 / Node 24.22.1 实测 |
|---|---|---|
| 固定源码及 P00 映射 | 全部声明保留原值与源位置，P00 同一声明可追踪 | 90 份 Git manifest、81 条声明、74 个 ID。81 条均找到 P00 登记号；69 条声明中的配置路径在固定 Git tree 中存在。 |
| 重复声明 | 合并 ID 并保留各来源 | `ignore`、`json`、`jsonc`、`properties` 四个 ID 有多处声明。`ignore` 保留 Git Base 配置以及缺配置的另两条贡献。 |
| 缺配置 | 能区分声明级缺配置与整个 ID 无配置 | 12 条声明无配置路径，其中 `bibtex`、`juliamarkdown`、`log`、`markdown-math`、`search-result` 共 5 个 ID 的全部声明无配置。 |
| 识别夹具 | 每个 ID 有可复跑用例 | 固定版通过 74/74。57 个按路径，13 个按首行，其中 Python 含 BOM。`jsx-tags`、`cpp_embedded_latex`、`markdown_latex_combined`、`markdown-math` 走注册 ID 检查。 |
| 运行时对账 | 区分出现的 ID、来源扩展可见性和运行时独有项 | P00 Windows client-only 快照只发现探针。随附清单中只有 `log` 出现在 5 个全局 ID 中，81 条贡献的所属扩展均未被发现，包含 `vscode.log`。`Log`、`code-text-binary`、`plaintext` 是 P00 运行时独有，`scminput` 有 P00 核心源码登记。 |
| 未知和范围外 | 动态 ID 与范围外 manifest 可追踪 | 19 条未解析的 TypeScript 登记单列，含 ID 为空和表达式来源的标签，例如 `Binary`。另有 Copilot manifest 的 `ignore`、`markdown` 两条范围外贡献。 |
| 漂移 | 同数量变更也能指出具体 ID | 自动测试覆盖 `bat` 同数量字段漂移、新旧运行时 ID、P00 声明失配、缺少和过期夹具，4/4 通过。临时副本的离线重建与源码生成结果字节一致。注入 `bat` 后缀后，CLI 返回 1 并定位 `bat`，清单文件字节保持原样。 |

运行时观测复用 [P00 注册快照](../2026-10-27-p00/runtime-registry.json)。该快照的扩展可见性只适用于当时的参考构建。上游夹具复跑为进程内注册器调用，正式发行包扩展扫描、Alula 打开文件和另存为交由后续验收。Linux、macOS 桌面识别保留未验证。

## N.2 回填

- 第 1 条。上游范围、声明路径、识别夹具、差异和未解析源已逐项登记。未解析项排除在 74 个 ID 的夹具计数之外。
- 第 2、3 条。本切片交付参考清单和脚本。打开、另存为、选区、撤销、编码、真实桌面和平台交互由 [#382](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/382) 按实际行为验收。
- 第 4 条。Windows x64 的 `cargo fmt --check`、`bash init.sh`、`flutter analyze --no-pub` 通过。完整门禁包含 Rust 工作区测试、Clippy 和核心库构建，Flutter 2,945 项通过、9 项跳过，静态分析 0 问题。
- 第 5–7 条。目录生成与复跑由命令行进程一次性执行，读取仓库和固定 Git 数据并按命令写入清单。
- 第 8 条。同步 docs/03、docs/11、feature_list、progress 和交接。GitNexus 全量 diff 映射完成，11 个文件、20 个符号、0 个命中流程，风险为低。P08 主项保持 `not-started`，P06/P07 前置仍按阶段账本跟踪。
