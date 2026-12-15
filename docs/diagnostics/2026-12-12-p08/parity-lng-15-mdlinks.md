# parity-lng-15-mdlinks · Markdown 路径补全与链接验证

2026-12-15，Issue #449。固定版 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的 Markdown 扩展通过原生 provider 提供路径、标题和引用标签补全。其 `markdown.suggest.paths.enabled` 默认为开启，`includeWorkspaceHeaderCompletions` 默认为双 `#`。`markdown.validate.enabled` 默认为关闭。Alula 沿用固定版 provider 的文本编辑及验证选项，并使用已有的工作台补全控件和 Problems 所有者版本机制。[上游设置与可选值](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/markdown-language-features/package.json) · [上游锁文件](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/markdown-language-features/package-lock.json) · [上游链接验证](https://code.visualstudio.com/docs/languages/markdown#_link-validation)

| N.2 试例 | 预期与 Windows x64 实测 |
|---|---|
| 补全和插入范围 | 相对路径、图片、当前文件和其他文件的标题、引用标签均使用服务提供的 UTF-16 插入和替换范围。空格、字面百分号和不成对的括号按上游编辑转义。双 `#` 可显式提及其他根的标题，普通相对路径保持源文件所在目录范围 |
| 编辑器动作 | 带 Emoji 的路径只替换目标片段，接受目录候选会继续请求该目录的候选。修改期间磁盘源文件的 BOM、CRLF 与内容保持原样。关闭路径建议后不会返回该 provider 的路径、图片或引用候选 |
| 本地验证和严重性 | 缺失文件、当前文档锚点、其他文件锚点与坏引用分别诊断。其他文件锚点的 `inherit` 沿用当前文档锚点级别。重复定义为警告，未使用定义为提示。忽略规则按原始链接匹配。远程 HTTP 链接沿用上游的空路径建议及无本地目标诊断行为 |
| 刷新和根隔离 | 改动未保存的目标标题后重新计算相邻文档诊断。新增和删除未打开的文件后，下一次路径查询读取最新内容，工作台文件监听也自动重算标记。右根设为忽略时，左根仍按热更新前后的错误、警告配置显示自己的结果 |
| 独立上游对拍 | 启动固定版 `vscode-markdown-languageserver@0.5.0`，逐项比较八个补全上下文的候选与编辑、11 条诊断的码位及级别、禁用后的空候选。补全和诊断按稳定键排序后逐字段相等 |
| 进程与内存 | 复用 #448 按工作区启动的单 worker 和请求快照。验证由配置、文档和既有工作区监听触发，120 ms 防抖，最多一轮顺序队列。Windows 原生进程 24 次采样中 Private Bytes 峰值 84.9 MiB，工作台结束后零进程。Windows 空工作台 Release 基线 204.7 MiB 使用不同负载与采样范围。[基线](../../baselines/2026-10-26/alula-w2-empty.md) |

ABI 106 增加同一文档会话的 Markdown 配置入口。进入验证队列的请求使用有上限的即时快照，每次设置、文档版本或文件监听失效后重新计算。Rust 接收含文档版本的诊断，并通过现有所有者快照呈现。阶段内的链接改名和更新后续由 #450 起的独立切片承接。

GitNexus 编辑前将设置重载标为 HIGH（10 个直接调用、3 个流程），将 Dart FFI 类标为 CRITICAL（108 个直接调用、13 个流程）。改动复用流转入口，原生回归同时检查先前的 Markdown 符号、定义、链接和文件引用。

## 复测

```sh
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
node --test scripts/html-language-server/markdown_server.test.mjs
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_15_markdown_links_workbench_test.dart)
bash init.sh
```

Windows 记录见 `E:/temp/alula-449-node-final.log`、`E:/temp/alula-449-widget-final.log` 和 `E:/temp/alula-449-memory.json`。独立服务器对拍见 `E:/temp/alula-448-markdown-sdk/compare-449.mjs` 和 `E:/temp/alula-449-upstream-parity.log`。macOS 原生桌面、ARM64 实机、同负载 Release 测量及控件像素仍待复验。[原生协议夹具](../../../scripts/html-language-server/markdown_server.test.mjs) · [工作台夹具](../../../app/test/parity_lng_15_markdown_links_workbench_test.dart)
