# parity-lng-15-mdrename · Markdown 改名与移动链接

2026-12-15，Issue #450。固定版 Markdown 扩展提供标题、引用标签改名和移动后的链接更新。发布包使用固定版语言服务，移动策略默认 `never`，可设为 `prompt` 或 `always`。目标文件使用 `markdown.updateLinksOnFileMove.include`，目录使用 `markdown.updateLinksOnFileMove.enableForDirectories`。[上游设置](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/markdown-language-features/package.json) · [上游移动监听](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/markdown-language-features/src/languageFeatures/linkUpdater.ts)

工作台在移动前请求 ABI 107。服务用移动后的 URI 计算相对路径，再把编辑目标映射回移动前的 URI。用户可以预览、勾选文本编辑或仅移动资源。移动与已选变更使用既有工作区资源事务和同一条撤销记录。Markdown 与 JS/TS 都返回编辑时，工作台在同一事务中接收两组结果。已有未保存的编辑继续保留在缓冲区。

| N.2 试例 | 预期与实测 |
|---|---|
| 标题和引用标签 | 固定版独立服务器与 Alula 的准备范围、替换文本及 UTF-16 位置相同。标题覆盖 3 个文件 5 处，引用标签覆盖 1 个文件 2 处。工作台接受含空格的名称，显示跨文件预览，可一次撤销 |
| 图片和相对路径 | 图片跨目录后 2 个文件各更新 1 处，带空格及中文名称使用上游的尖括号路径。移动包含 Markdown 的目录后 3 个文件共更新 5 处，保留 fragment，正确重算目录内部指向外部的相对链接。独立对拍的上游实例先实际移动测试夹具，再调用其移动更新请求 |
| 预览选择和设置 | `prompt` 展示链接，勾去另一文件后只编辑选中的链接，源文件原有 BOM、CRLF 和未保存草稿保持。 `always` 应用后可保存，`never` 仅移动。原生协议验证 include、目录开关和请求取消 |
| 取消、过期、冲突和撤销 | 存在同名目的文件时剪切粘贴被拒绝。预览后改动磁盘目标会阻止提交，关闭预览后可重新计算；撤销恢复原路径及未保存内容。服务拒绝向打开根外生成编辑 |
| 进程与上限 | 每个工作区共享一个 Markdown worker。请求复用有界快照、取消与版本校验，预检临时启动的 worker 在没有关联文档时回收。Windows 进程树 45 次采样的 Private Bytes 峰值为 85.5 MiB，测试结束后零 Markdown worker。[Windows 空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md)的负载与进程范围不同 |

同一份 [MDK-07 共享夹具](../../../scripts/html-language-server/fixtures/markdown_link_moves.json)可直接用于 P12，包含文件起始内容、标题和标签位置、原始图像位置和目标，以及目录移动前后的路径。固定版对拍结果和工作台复测均基于这份夹具。GitNexus 编辑前将文档版本采集、预览和请求队列列为 HIGH，Dart FFI 类列为 CRITICAL。改动复用原有版本检查和事务入口。

## 复测

~~~sh
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
node --test scripts/html-language-server/markdown_server.test.mjs
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_15_markdown_rename_workbench_test.dart)
bash init.sh
~~~

Windows x64 原生协议、Flutter 工作台和独立对拍见 `E:/temp/alula-450-node-final.log`、`E:/temp/alula-450-widget-final.log` 和 `E:/temp/alula-450-upstream-parity.log`。内存原始采样见 `E:/temp/alula-450-memory.json`。macOS 原生桌面、ARM64 实机、同负载 Release 内存和控件像素仍待复验。[协议测试](../../../scripts/html-language-server/markdown_server.test.mjs) · [工作台测试](../../../app/test/parity_lng_15_markdown_rename_workbench_test.dart)
