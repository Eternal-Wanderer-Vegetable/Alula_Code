# Issue #103 全文搜索匹配选项与跨行结果

搜索面板复用 SearchService 的 ripgrep 子进程、取消和进程回收。默认按字面量搜索，用户可以切换区分大小写、全词匹配和正则表达式。Enter 执行，Shift+Enter 插入换行。上下文菜单可选 0、1、2、3、5 或 10 行。上下文行随命中流式显示，计数与 500 个命中上限按匹配范围计算。取消、无匹配和非法正则都有各自的状态。

ripgrep 的 UTF-8 字节区间一次扫描换算到磁盘文本的 UTF-16 范围。工作台打开文件后，从 Rust 文档读取匹配所涉及的逻辑行，核对文本并按编辑器的 LF 缓冲区映射 CRLF 偏移。若文件内容已变化，打开文件并定位到原结果行。Git 工作树回退支持单行字面量与 Git 的扩展正则。全词、跨行和上下文需要 ripgrep，回退时会显示对应提示。

## 固定版对照

基线查询 Alpha. 会同时返回夹具中的 Alpha. 和 Alpha?。改动后默认字面量只返回 Alpha.，和固定版一致。固定版 runner 核对提交 4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e 并运行其编译后的搜索提供程序及随附的 ripgrep 15.0.0。共享夹具逐例对比文件身份、1-based 行号、0-based UTF-16 列和上下文。非法正则经参考搜索输入的 JavaScript Unicode 语法校验验证。 [固定版搜索提供程序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/search/node/ripgrepTextSearchEngine.ts) · [共享夹具](../../../tools/vscode-parity/fixtures/src-01/search.json)

14 个用例涵盖 Unicode 大小写、含标点的全词、Unicode 邻接、字面元字符、正则锚点、Unicode 转义、Emoji、BOM、LF/CRLF、跨行、换行字符类、后顾断言、上下文、无效正则和无结果。工作台夹具通过实际键盘事件执行搜索，验证上下文行、点击后准确选中跨行文本和磁盘字节回读。另有进程退出、取消、失败重试、UTF-16 装饰及同一行多命中上限的回归。

~~~powershell
node tools/vscode-parity/parity-src-01.mjs E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub -j 1 test/parity_src_01_test.dart test/search_service_test.dart test/operation_notifications_test.dart test/workspace_search_decorations_test.dart
~~~

Windows 固定版对照通过 14 项。完整门禁通过 Rust 工作区测试、Clippy、动态库构建和 Flutter 全量测试。Flutter 全量以并发 6 复跑，2,419 项通过、6 项跳过。Rust 格式、Flutter 分析和 harness 校验通过。WSL2 Ubuntu 24.04 使用同版 linux-x64 二进制，通过 39 项搜索专项和 3 项宿主入口回归。入口回归覆盖分组侧栏收缩、F1 打开面板和搜索点击定位。在 Windows 复测时将参考版 node_modules/@vscode/ripgrep-universal/bin/win32-x64 放入 PATH。

提交前 GitNexus 扫描了 14 个变更文件和 40 个相关符号。搜索服务方法引用的上游边未解析，以工作台订阅和真实子进程夹具交叉核对。

## 内存采样

在 Windows 用 mem-probe watch 对同一份含 700 个分隔命中的文件采样。Dart AOT 夹具执行搜索并保留返回行。每组采样 10 秒，每秒读取进程树 Private Bytes。普通查询比较基线 1d250a07 与本分支，再测候选版每侧 10 行上下文。

| 搜索夹具 | 保留结果行 | 峰值 MiB | 稳态 MiB |
| --- | ---: | ---: | ---: |
| 基线普通查询 | 500 | 11.0 | 10.0 |
| 候选普通查询 | 500 | 10.9 | 9.9 |
| 候选每侧 10 行上下文 | 10,490 | 18.7 | 17.7 |

docs/baselines 最新的 W2 空工作台峰值为 204.7 MiB、稳态为 189.9 MiB。W2 数据包括桌面与工作台组件，同口径变化以本次同夹具的两版数据为准。 [历史基线](../../baselines/2026-10-26/README.md)

## 覆盖边界

参考侧为 Windows 编译产物的搜索提供程序。Alula 侧使用真实 ripgrep 和 Flutter 工作台夹具。原生桌面窗口、macOS 和像素对照待复测。文件排除、忽略规则、搜索替换和 Search Editor 归各自切片。
