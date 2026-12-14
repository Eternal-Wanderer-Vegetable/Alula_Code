# parity-lng-12-html · HTML 标签、属性和链接语言服务

关联 #438、P08 / feat-030 和 LNG-12。固定 Code-OSS 提交为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。使用其锁定的 `vscode-html-languageservice 6.0.0-next.2`、`vscode-languageserver 10.1.1` 和仓库已随附的 Node 24.22.1。ABI 101 按需启动 HTML 与 Handlebars 的服务，复用 LSP 文档同步、编辑器补全、悬浮和本地链接交互。同一工作区根可同时运行 HTML 和 Rust 服务，退出时分别回收。

| 能力 | 固定版贡献与宿主行为 |
|---|---|
| 标签、属性、属性值和路径补全 | `textDocument/completion` 接通原生 HTML 提供程序，保留触发字符、补全范围、布尔属性和 snippet。资源设置选择属性引号、内置 HTML5 建议及结束标签建议 |
| 悬浮及文档链接 | `textDocument/hover` 保留原生说明及范围；`textDocument/documentLink` 按文档所在根解析链接，经版本与服务代次检查后复用编辑器的本地链接入口 |
| 自定义数据 | 合并工作区各根设置的本地来源，同时纳入工作区清单和用户配置来源。文件按来源目录解析；保留每文档的建议和悬浮设置。内容缓存按文件状态失效，无效来源在 Problems 中显示警告，其余数据仍可用 |

[固定版锁文件](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/html-language-features/server/package-lock.json) · [固定版 HTML 模式](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/html-language-features/server/src/modes/htmlMode.ts) · [固定版自定义数据收集](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/html-language-features/client/src/customData.ts)

| N.2 夹具 | Windows x64 预期与实测 |
|---|---|
| 补全、片段和悬浮 | 原生返回 `disabled` 布尔属性、`mode='$1'` 片段、自定义值 `ready` 和 `child.html` 路径。工作台插入片段、确认光标位于引号内、撤销，并显示项目标签文档 |
| 链接与编码 | 在含 BOM、CRLF 和 Emoji 的文档中核对原生链接的 UTF-16 绝对范围；工作台从相对 `href` 打开左根的 `child.html`，源文件字节一致 |
| 多根和缓存 | 左右根的自定义标签均参与补全，各根的内置建议设置独立生效。修改数据文件后旧标签消失、新标签出现，JSON 损坏时清除旧结果并显示警告，恢复文件后补全恢复 |
| 进程与资源 | 同一根的 Rust 和 HTML 进程同时就绪，右根另外启动自己的 HTML 服务，关闭工作台后进程数为零。原生夹具按 0.25 秒采样，Private Bytes 峰值 70.2 MiB，观察结束时零进程。[Windows 空工作台 Release 基线](../../baselines/2026-10-26/alula-w2-empty.md)峰值 204.7 MiB，采样负载不同 |

## 复测

```sh
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
cargo test -p editor-core --test p08_html_service -- --ignored --nocapture
cargo build -p editor-core --bin async_completion_fake_lsp
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_12_html_workbench_test.dart test/parity_lng_05_language_process_workbench_test.dart)
bash init.sh
```

[原生协议夹具](../../../crates/editor-core/tests/p08_html_service.rs) · [真实多根工作台夹具](../../../app/test/parity_lng_12_html_workbench_test.dart)

Windows 本地记录见 `E:/temp/alula-438-native-html.log`、`E:/temp/alula-438-flutter-targeted.log` 和 `E:/temp/alula-438-memory.json`。Linux 原生与工作台夹具随 CI 运行。macOS、ARM64 和同负载 Release 桌面采样待复验。自定义数据验证覆盖磁盘上的本地来源。未保存的数据缓冲区、远程数据 URI、扩展贡献以及外部链接打开属于后续宿主覆盖项。
