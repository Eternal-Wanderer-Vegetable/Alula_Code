# parity-lng-17-balance · Emmet 选区和导航

2026-12-16，Issue #456，P08 / feat-030。对照 [Code-OSS 4bda721 的 Emmet 命令面板贡献](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/emmet/package.json) 和 [运行时注册](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/emmet/src/emmetCommon.ts)。以下命令前缀均为 `editor.emmet.action.`，在可写活动编辑器的命令面板显示，无新增默认键位。复用 Emmet 的语言映射、排除配置和工作区信任。

| 命令 | 固定版入口 | 夹具预期与实测 |
| --- | --- | --- |
| matchTag | matchTag.ts | 同名内层节点从起始标签跳到闭合名，反向跳回。空节点和正文内部不动，闭合标签的末端可跳回。模板脚本按内层节点处理 |
| balanceOut | balance.ts | 从文本扩到内容，再到完整标签和祖先。闭合标签内起步时保留反向选区。空节点选择自身 |
| balanceIn | balance.ts | 连续扩选后逐层还原之前的选区。光标变化后从当前节点按内容、首子节点顺序缩选 |
| nextEditPoint、prevEditPoint | editPoint.ts | 以锚点为起点，在空双引号、相邻尖括号、带缩进的空行之间往返，无目标时停在原处 |
| selectNextItem、selectPrevItem | selectItemHTML.ts、selectItemStylesheet.ts | HTML 标签名、整属性、属性值、分词和 CSS 选择器、属性、值、单词，覆盖 SCSS 嵌套规则与模板 HTML，双向遍历 |

## 验收与边界

- [逐步对照工具](../../../tools/vscode-parity/parity-lng-17-balance.mjs) 校验上游 editPointSelectItemBalance.test.ts 的 SHA-256。使用原始文件、初始选区、连续操作和预期方向，10 组 139 个检查点逐个一致。工具模拟回退栈，实际工作台的栈由 Flutter 夹具独立验证。matchTag 另在 [引擎测试](../../../scripts/html-language-server/emmet_engine.test.mjs) 和 [工作台测试](../../../app/test/parity_lng_17_emmet_workbench_test.dart) 验证，不计入 139 项。
- [ABI 112](../../../crates/editor-core/src/ffi_emmet.rs) 在规范起止偏移之外传递反向标记。[导航计算](../../../scripts/html-language-server/emmet_navigation.mjs) 使用 UTF-16 快照，只返回选区。覆盖 BOM、CRLF、代理对、组合字符、同名标签、多光标和无目标。工作台在写回前复核活动视图、位置、版本、语言和工作区代次。
- [工作台](../../../app/lib/workbench/workbench_emmet.dart) 仅为当前视图保留一组弱引用及最多 64 层、每层最多 64 个选区。文档、版本、选区不匹配或非平衡导航重置历史，停服清空。既有共享选择方法保持不变。纯导航未改变版本和全文，撤销命令保持禁用。在编辑点插入 X 后只需一次撤销。
- Windows 本机 Emmet 引擎 15 项、工作台及 HTML、CSS、PHP 回归 11 项通过。mem-probe 对 Emmet 进程树采样 102 次，Private Bytes 峰值 33.5 MiB，关闭后剩余 0。#455 为 33.3 MiB，此次增加导航负载。[历史基线](../../baselines/2026-10-26/alula-w2-empty.md) 为整窗数据，不能据此推断整窗增量。日志见 `E:/temp/alula456/` 下的 `balance-ref.log`、`regressions.log`、`node.log`、`memory.json`。
- 三平台原生桌面轨迹、超长文档跨窗选择、IME、分屏、像素和同负载 Release 内存未复测。父阶段维持 docs/03 所列状态。

## 复测

从仓库根运行，CODE_OSS 指向上述固定版根目录。

```bash
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
node tools/vscode-parity/parity-lng-17-balance.mjs "$CODE_OSS"
node --test scripts/html-language-server/emmet_engine.test.mjs
cargo fmt --check
bash scripts/build_core.sh
(cd app && flutter analyze && flutter test test/parity_lng_17_emmet_workbench_test.dart)
bash init.sh
```

## 提交门禁

Windows 的 cargo fmt、Rust 工作区测试、Clippy、核心库构建、Flutter analyze、bash init.sh 和 27 项 Node 协议测试均通过。494 个 Flutter 测试文件中，TypeScript 修复测试的四个变体分别运行，其余文件分四组，共 3218 项通过、9 项跳过。GitNexus 将共享选区方法标为 CRITICAL，保持该方法不变，通过现有接口设置选区。复查 15 个文件，未见 partial 或 truncated。日志在 `E:/temp/alula456/final.log`、`analyze-final.log`、`all-node.log` 和 `graph.json`。
