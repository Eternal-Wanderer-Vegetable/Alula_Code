# parity-lng-17-math · 数值、图片、CSS 与建议

2026-12-16，Issue #457。固定版 [Emmet 10.0.0](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/emmet) 的 package.json、src/emmetCommon.ts、src/test 与锁文件为依据。沿用 [#454 的配置与入口表](parity-lng-17-emmet.md)、[#455 的标签测试](parity-lng-17-tags.md) 和 [#456 的导航测试](parity-lng-17-balance.md)。

## 命令核销

下表动作名省略 `editor.emmet.action.` 前缀。扩展贡献 22 个编辑动作和 1 个列表入口，共 23 个。22 项菜单条件均对应 `editorActive && !editorReadonly`，未贡献独立快捷键。另有核心动作和兼容入口各 1 个。工作台测试逐项比对 ID、隐藏别名与菜单条件，未知 ID 为 0。上游引用均在上述固定版扩展的 src 下。

| 贡献 | 实现与夹具 | 预期及对照 |
| --- | --- | --- |
| wrapWithAbbreviation、removeTag、updateTag、mergeLines、splitJoinTag、toggleComment | #455，emmet_tags.mjs | 6 个编辑命令复用片段或单次格式编辑，复跑撤销、取消和多光标 |
| matchTag、balanceIn、balanceOut、prevEditPoint、nextEditPoint、selectPrevItem、selectNextItem | #456，emmet_navigation.mjs | 7 个导航命令复跑定向选择与 CSS 属性遍历 |
| evaluateMathExpression | evaluateMathExpression.ts，@emmetio/math-expression 1.0.5 | 先选区再取光标左侧同行表达式。6 组固定版全文一致，另测负小数、非法输入、BOM、CRLF、Emoji 和反向选区，单位保留 |
| incrementNumberByOneTenth、incrementNumberByOne、incrementNumberByTen | incrementDecrement.ts，既有 Rust 数值计划 | 在 `-1.5rem` 内执行分别得到 `-1.4rem`、`-0.5rem`、`8.5rem`，逐项单次撤销恢复 |
| decrementNumberByOneTenth、decrementNumberByOne、decrementNumberByTen | 同一计划，取选区右端 | 分别得到 `-1.6rem`、`-2.5rem`、`-11.5rem`，逐项单次撤销恢复 |
| updateImageSize | updateImageSize.ts、imageSizeHelper.ts，image-size 1.0.2 | 3 组固定版 Base64 PNG 多光标全文一致。相对路径 SVG 37×26 的 @2x 结果为 18×13，保留属性引号与规则缩进，已有宽高只改值。缺失资源、URL 外光标和网络地址无编辑 |
| reflectCSSValue | reflectCssValue.ts | 4 组固定版光标或整属性选区全文一致。同规则无前缀及 webkit、moz、ms、o 值同步，不改相邻规则与不同属性 |
| `workbench.action.showEmmetCommands` | emmetCommon.ts | 打开预筛选命令面板，筛选计算命令后按 Esc，文档不变 |
| expandAbbreviation、`emmet.expandAbbreviation` | 核心 Tab 动作、运行时别名 | 展开动作仅有一个公开项，兼容入口不重复显示 |

## 建议联动与边界

- emmet_engine.test.mjs 直接加载锁定的 HTML、CSS、LESS、SCSS 语言服务和 Emmet。HTML 的 `<di` 有原生 div、无 Emmet，`<div>di` 相反。三种样式的 `.a { m` 同时有原生 margin 与 Emmet 属性片段。关闭展开建议或排除语言后 Emmet 消失，原生标签序列保持。
- editor_suggest.dart 只合并标签、片段内容、替换起止位置都相同的 Emmet 项，保留原生元数据。同名异编辑继续参与已有排序。Dart 候选夹具核对片段置顶、置底、隐藏，工作台真实接受展开并撤销。没有把合成排序用例当作跨平台弹窗像素证据。
- ABI 113 的三种新请求继续使用 Rust 版本检查、UTF-16 边界、最多 64 个选区和 1 Mi 个 UTF-16 单元。工作台在提交前复查文档、选区、工作区、信任状态。数字计划沿用原事务。表达式上限 4096 字符。图片顺序读取，内嵌数据或本地文件头最多 512 KiB，无常驻图片缓存。仅允许可信工作区内的相对文件，单文件使用所在目录。与上游 locateFile.ts 的远程 URL 和绝对路径不同，无网络加载，后续如需扩展应另核对资源权限与取消。
- Windows 本地测试使用 Rust 动态库和打包 Node 运行时，真实工作台夹具以 BOM 和 CRLF 写入。mem-probe 在四组工作台回归中对 Emmet 进程采样 122 次，合计私有内存峰值 66 MiB，结束残留 0。docs/baselines/2026-10-26/alula-w2-empty.md 是空窗，不能据此推算节省比例。三平台原生同屏几何、IME、跨窗口与多视图、压力下保存恢复、磁盘哈希对拍仍未验收。

## 复测与证据

```bash
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
node tools/vscode-parity/parity-lng-17-math.mjs "$CODE_OSS"
node --test scripts/html-language-server/emmet_engine.test.mjs
cargo fmt --check
bash scripts/build_core.sh
(cd app && flutter analyze && flutter test test/parity_lng_17_emmet_workbench_test.dart)
bash init.sh
```

本地 E:/temp/alula457/ 下 fixtures.log 对应固定版 13 组完整文档，all-node.log 对应 32 项 Node 测试，regressions.log 与 memory.json 对应 14 项语言工作台回归。固定版夹具脚本先校验 3 个测试源文件的 SHA-256，仅模拟编辑器接口，使用原测试断言检查 Alula 实际结果。

## 提交门禁

Windows 最终版本通过 cargo fmt、Rust 全工作区测试、Clippy、build_core、Flutter analyze、bash init.sh 和 harness。Flutter 在 494 个文件中通过 3221 项、跳过 9 项。TS 修复的四个变体独立运行，其余四组均一次通过。此前临时文件锁及运行中变更导致的失败保留在 initial-final.log，两个文件串行复验 16 项通过。完整日志在 E:/temp/alula457/ 下的 combined457.log、final.log、analyze-final.log、remaining0.log 至 remaining3.log。GitNexus 复核 19 个文件，未见 partial 或 truncated，见 graph.json。
