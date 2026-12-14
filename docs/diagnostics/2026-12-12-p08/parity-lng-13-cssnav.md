# parity-lng-13-cssnav · 样式定义、引用和重命名

关联 #442、P08 / feat-030 和 LNG-13。参考 Code-OSS 固定提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 和随附的 `vscode-css-languageservice 7.0.0-next.2`。CSS、SCSS、LESS 复用已有的工作台导航、引用 Peek、工作区编辑预览和文档链接路径。FFI ABI 保持 103。

| 能力 | 固定版贡献与 Alula 入口 |
|---|---|
| 定义与引用 | `textDocument/definition` 使用原生定义目标，引用来自同一原生语法树。仅用法入口过滤声明。类选择器仍可使用原生引用与改名；没有本地声明的变量返回空态 |
| 改名 | 准备范围来自原生符号高亮，编辑来自 `doRename`。在内存副本重解析，核对改名后引用组和定义位置。捕获同名符号时返回空结果。有效编辑携带文档版本并进入既有预览和单次撤销事务 |
| 链接 | CSS `@import`、SCSS `@use` 和 LESS 链接通过原生文档链接映射回原文。工作区内的文件探测复用带路径边界的文件系统，支持原生 SCSS partial 候选探测 |

[固定版样式服务器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/css-language-features/server/src/cssServer.ts) · [固定版链接上下文](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/css-language-features/server/src/utils/documentContext.ts)

| N.2 夹具 | 预期与 Windows x64 实测 |
|---|---|
| CSS 属性与选择器 | `var(--ink)` 定位到 `:root` 中的声明，引用区分声明与用法。两个 `.card` 原生范围一起改名。含 Emoji 的行按 UTF-16 定位，工作台 F12 将光标放到原生定义起点 |
| SCSS 与 LESS 作用域 | SCSS 内层 `$tone` 返回三个范围并保留外层同名声明。混入声明与 `@include` 返回两处改名编辑。LESS 内层 `@ink` 返回两处范围并保留外层 |
| 链接 | CSS 与 LESS 链接分别指向实体样式文件。SCSS `@use "./palette"` 返回 `_palette.scss`，通过工作台链接命令打开 partial |
| 空态、冲突与撤销 | 未声明的 CSS 属性以及只能通过导入找到的属性均无定义目标或可改名范围。三种方言的同作用域冲突改名返回空结果。工作台的有效改名先预览两处，再一次撤销还原；冲突改名和未保存编辑后源文件字节一致 |
| 进程与资源 | 原生定位与改名夹具每 0.25 秒采样，Private Bytes 峰值 85.5 MiB，结束时观测零进程。#441 原生样式夹具峰值 76.5 MiB。[Windows 空工作台 Release 基线](../../baselines/2026-10-26/alula-w2-empty.md)为 204.7 MiB，三者负载不同 |

## 复测

```sh
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
cargo test -p editor-core --test p08_stylesheet_service --test p08_html_service -- --ignored --nocapture
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_13_cssnav_workbench_test.dart)
bash init.sh
```

[原生协议夹具](../../../crates/editor-core/tests/p08_stylesheet_service.rs) · [工作台导航夹具](../../../app/test/parity_lng_13_cssnav_workbench_test.dart)

三种方言的定义、引用、有效改名编辑和链接返回与固定版逐项对账，记录在 `E:/temp/alula-442-pinned-probe.log`、`E:/temp/alula-442-service-probe.log`。Windows 原生、工作台和资源记录见 `E:/temp/alula-442-native-first.log`、`E:/temp/alula-442-flutter-second.log`、`E:/temp/alula-442-memory.json`。Linux 原生和工作台夹具随主 CI 执行。macOS 桌面、ARM64 实机、同负载 Release 内存和完整的 Sass 包链接组合待复验。
