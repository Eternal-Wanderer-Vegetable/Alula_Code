# parity-cfg-07 当前文档的缩进配置

## 参考

固定 Code OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。使用该提交编译出的 `guessIndentation` 运行七组对照，结果如下。状态栏文案和选择器按同一提交的模型选项及动作顺序复核。[配置求值](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/common/services/modelService.ts) · [缩进检测](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/common/model/indentationGuesser.ts) · [状态栏选择器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/editor/editorStatus.ts)

| 文本 | 配置回退 | 固定版和 Alula 的检测结果 |
| --- | --- | --- |
| 空白 | 制表符宽度 7 | 制表符宽度 7 |
| 制表符缩进 | 空格宽度 5 | 制表符宽度 5 |
| 两空格缩进 | 制表符宽度 8 | 空格宽度 2 |
| 包含空行和四空格缩进 | 制表符宽度 7 | 空格宽度 4 |
| 一个制表符行和一个空格行 | 空格宽度 4 | 空格宽度 4 |
| 逗号后的对齐行 | 空格宽度 4 | 空格宽度 4 |
| 2 与 4 的候选得分相近 | 空格宽度 4 | 空格宽度 2 |

## 工作台

打开文档、重开和变更语言时，通过资源 URI 和语言 ID 查询用户、工作区和文件夹的有效设置。文档共享制表符显示宽度、缩进宽度和插入空格模式，两侧分屏共用该状态。启用检测时读取 Rust 文档开头最多 65,536 个 UTF-16 单元，最多采样 10,000 行。已打开文档在相关配置值变化时重算。手动模式和显示宽度只作用于当前打开的文档，重开时使用配置和检测。

状态栏支持空格、制表符、仅更改显示宽度、按内容检测、转换和修剪尾随空格。显示宽度和缩进宽度不同时同时显示两者。语言选择器更新当前文档使用的语言设置。相同配置值的热更新保留手动选择。宽度参数支持 1 至 100。转换仍用 Rust 已有的 UTF-16 编辑计划，在扩展制表符前核对输出载荷。沿用 ABI v63 和原有转换与原子保存入口。

## 复测

```sh
flutter test --no-pub test/editor_indentation_test.dart test/parity_cfg_07_document_indentation_test.dart test/workbench_indentation_test.dart test/workbench_indentation_conversion_test.dart test/workbench_auto_indent_test.dart
flutter test --no-pub -d windows integration_test/configured_indentation_desktop_test.dart
```

在仓库根目录先构建 Rust 核心，Flutter 命令在 `app/` 运行。双根用例覆盖空白 Rust 文档、带制表符的 Rust 文档和两空格缩进的 Python 文档。同一文档切到 Python 时验证缩进宽度 3、显示宽度 6，再切回 Rust。用分屏验证切换到 6 列制表符、Tab、转换和撤销，并核对 Emoji 后面的 UTF-16 位置、BOM 和 CRLF 保存字节。按相同工作区重开后恢复配置，并修改根设置以验证打开文档热更新。

| 文档或动作 | 有效配置 | Windows 工作台状态栏 |
| --- | --- | --- |
| 左根空白 Rust | Rust 显示宽度 5，检测关 | 空格 5 |
| 右根带制表符的 Rust | 显示宽度 8，检测开 | 制表符宽度 8 |
| 右根两空格的 Python | 显示宽度 8，检测开 | 空格 2 |
| 左根 Rust 临时选 Python | 显示宽度 6，缩进宽度 3，检测关 | 空格 3，制表符宽度 6 |
| 同文分屏后选 6 列制表符 | 左根配置仍为 5 | 两个视图均为制表符宽度 6 |
| 左根文档保存后重开，再从外部修改设置 | 重开时 5，根设置热更至 7 | 依次显示空格 5 和空格 7 |

隔离候选通过 bash init.sh，Flutter 420 个测试文件共 2916 项通过、9 项跳过。Rust Workspace、Clippy、核心库构建、cargo fmt --check、Flutter analyze 和 harness 100/100 均通过。Windows 桌面集成测试运行了实际构建的工作台并完成上述双根、分屏、配置热更新及文件字节断言。基线首轮的字体别名测试已单独复验通过。测试门禁分别运行该测试和搜索上限测试，其余文件分批执行。

同一 Windows 主机以干净档案启动 #257 的 Windows Release 和候选，各采样 30 秒、每秒一次。进程树 Private Bytes 的空窗基线为峰值 239.5 MiB、稳态 223.5 MiB，候选为 239.1 / 224.3 MiB。打开相同的 6,000 行 Rust 文件时，基线为 310.9 / 276.2 MiB，候选为 318.7 / 283.2 MiB。[历史空窗基线](../../baselines/2026-10-26/alula-w2-empty.md)

共享文档状态和工作台构建路径的 GitNexus 风险为 CRITICAL。对无法定位的符号检查了命令注册、分屏、状态栏焦点、Rust 计划和写盘路径。预提交执行 GitNexus 全量变更分析。
