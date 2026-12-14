# parity-lng-12-htmledit · HTML 配对编辑与格式化

关联 #439、P08 / feat-030 和 LNG-12。参考 Code-OSS 固定提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。ABI 102 复用 #438 随附的 HTML 语言服务与 UTF-16 文档同步。

| 能力 | 固定版贡献与工作台入口 |
|---|---|
| 配对编辑 | `textDocument/linkedEditingRange` 为当前标签名返回同一元素的范围。跟随 `editor.linkedEditing`、`editor.renameOnType` 和手动命令。选区离开范围或按 Escape 后停止配对。输入和纯文本粘贴将两个标签名作为同一次编辑，编辑器以当前主题的配对颜色显示范围 |
| 标签闭合 | `html/autoInsert` 用原生解析器生成闭合文本。只对以 `>` 或 `/` 结尾的单行插入发起请求，并校验活动视图、光标、文档版本和服务代次。尊重资源的 `html.autoClosingTags` 设置 |
| HTML 格式化 | 通过 `textDocument/formatting` 和 `textDocument/rangeFormatting` 注册 HTML 与 Handlebars 格式器。读取资源上的 `html.format.*` 和编辑器缩进设置。缩小替换范围以保留选区边界，避免替换范围末尾选中的换行符 |

[固定版 HTML 模式](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/html-language-features/server/src/modes/htmlMode.ts) · [闭合标签客户端](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/html-language-features/client/src/autoInsertion.ts) · [配对编辑宿主](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/linkedEditing/browser/linkedEditing.ts) · [范围格式化](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/html-language-features/server/src/modes/formatting.ts)

| N.2 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 嵌套同名、注释和空元素 | 原生范围只命中内层元素。`<br>` 和注释内容返回空。编辑内层一侧和选区粘贴均更新另一侧，保持外围同名标签及注释，撤销一次恢复两处 |
| 闭合、不完整标签和继续输入 | 输入 `>` 或 `</` 请求原生闭合。工作台将光标留在配对标签中间，一次撤销恢复输入前的内容。请求延迟内继续输入时拒绝旧结果；单行粘贴可闭合，多行粘贴保持原样 |
| 跨行属性和格式设置 | `force-aligned` 对齐跨行属性并保留注释。范围格式化只修改所选元素，保留两个邻接元素和选区，一次撤销还原。整篇格式化逐字对照，禁用后取消提供程序 |
| 编码和进程 | 原生测试按 UTF-16 校验 Emoji 后的配对范围。工作台从带 BOM 的文件加载夹具，编辑与格式化后保存并复验 BOM、已检测的 CRLF，以及原文件无换行时的默认 LF。原生编辑夹具按 0.25 秒采样，Private Bytes 峰值 70.3 MiB，观察结束时 0 个进程。#438 原生语言服务实测 70.6 MiB。[Windows 空工作台 Release 基线](../../baselines/2026-10-26/alula-w2-empty.md)峰值 204.7 MiB，采样负载不同 |

## 复测

```sh
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
cargo test -p editor-core --test p08_html_service -- --ignored --nocapture
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_12_html_editing_workbench_test.dart)
bash init.sh
```

[原生协议夹具](../../../crates/editor-core/tests/p08_html_service.rs) · [工作台编辑夹具](../../../app/test/parity_lng_12_html_editing_workbench_test.dart)

本地复测记录在 `E:/temp/alula-439-native-html-final.log`、`E:/temp/alula-439-flutter-final.log` 和 `E:/temp/alula-439-memory.json`。Linux 在主 CI 执行原生与 Flutter 夹具。macOS 桌面、ARM64 和同负载 Release 内存待复验。HTML 范围覆盖标记格式化，嵌入语言的格式验收归对应后续交付项。
