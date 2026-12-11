# parity-thm-09 生成当前颜色主题与定制诊断（#256）

## 固定参考

使用 Windows Code OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的 `workbench.action.generateColorTheme`。采集脚本在隔离档案中加载本仓库的三组设置，通过 F1 执行开发者命令，并用窗口的另存为功能保存生成文档。同一个窗口用于读取实际颜色注册表和三组设置的 schema。固定版 JSON 语言服务验证输入、坏值和修复后的输入。[固定版生成命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/themes/browser/themes.contribution.ts#L735-L779) · [设置 schema](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/themes/common/themeConfiguration.ts) · [生成夹具](../../../app/test/fixtures/generated_color_theme.reference.jsonc)

## 生成、编辑与另存

Alula 执行同一开发者命令。从活动主题和当前解析的全局及主题限定设置生成一个未命名、可编辑的 JSONC 文档。另存为提供 JSONC 文件名并沿用工作台现有保存和路径绑定。生成过程从设置对象和随附资源读取，关闭生成文档后回读用户设置字节。

| 检查项 | 固定版与 Alula 的逐行对拍 |
| --- | --- |
| 文档即 JSONC | `$schema` 为 `vscode://schemas/color-theme`，`type` 为 `dark` |
| 显式颜色 | 44 项。Dark+ 限定值覆盖全局的 `editor.background`，输出 `#234567`。同一文件中的 Light+ 设置不参与 |
| 继承色 | 942 条注释，其中 135 个值为 `null`。将 `activityBar.foreground` 设为 `default` 后，它出现在注释中，值为 `#ffffff` |
| TextMate | 共 75 条规则。包括主题内置规则、全局快捷分组、显式规则、当前主题定制和默认日志级别词元。颜色大小写、缩写展开和分组规则顺序与参考一致 |
| 语义边界 | 样本启用语义高亮并设置带语言、修饰符的规则。固定命令的导出文档包含四个顶层字段，省略 `semanticHighlighting` 与 `semanticTokenColors` |

复验使用实际命令面板，检查生成正文的 Rust JSONC 词法作用域。将生成文件的 `editor.background` 改为 `#345678`，从另存为对话框指定新路径，再读回完整文件并核对只有这一处编辑。关闭生成文档后，原用户设置文件的字节与生成前一致。

## 设置 JSON 诊断

使用 `workbench.action.openSettingsJson` 打开用户设置。输入以下三个坏值，复验正文的 UTF-16 范围绑定到当前文档版本。恢复有效值后，原有下划线清除。固定版诊断位置以零起点行列记录，结束列为开区间。

| 定制项 | 坏值 | 固定版范围 |
| --- | --- | --- |
| 当前主题的工作台背景色 | `"not-a-color"` | 12 行，27 至 40 列 |
| TextMate 规则字形 | `"rainbow"` | 27 行，23 至 32 列 |
| 语义规则 italic | `"yes"` | 54 行，18 至 23 列 |

原始与修复后的固定版样本均无诊断。应用复测从相同三组设置进入，检查坏值的完整范围和恢复后的清空结果。固定版允许的主题限定键、形状和颜色字面量通过各自样式 schema 校验。

## 复测

```sh
python tools/vscode-parity/capture-generated-color-theme-reference.py <隔离输出目录> <已构建的固定版> --check
node tools/vscode-parity/validate-theme-customization-reference.mjs <已构建的固定版> <隔离输出目录>
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_thm_09_generate_color_theme_test.dart
flutter test -d windows --no-pub integration_test/generate_color_theme_desktop_test.dart --dart-define=GENERATED_THEME_FIXTURES=<app/test/fixtures绝对路径>
```

采集需要 Python Playwright 和固定版 Code OSS 的 Windows 构建。诊断对照直接使用固定版 JSON 扩展的语言服务模块和采集到的运行时 schema。

## 检查记录

隔离工作区的最终候选通过 bash init.sh。Flutter 419 个测试文件共 2,913 项通过、9 项跳过。搜索上限用例独立运行，其余测试分为四批。Rust 测试、Clippy、核心库构建、cargo fmt --check、Flutter 静态检查与 harness 100/100 均通过。GitNexus 将共享工作台与设置诊断标为 CRITICAL，已复验设置 JSON、工作台颜色、TextMate 及语义样式。

Windows x64 原生 runner 的主题生成、编辑、另存为和设置诊断复验通过。Windows Release 构建通过。检查常规编辑路径的进程树 Private Bytes 时，使用同一个 60 函数 Rust 工作区与同一 rust-analyzer，检查器与主题生成入口保持关闭。对 #255 与 #256 的 Release 分别启动一次，每秒采样，共 45 秒，结束时均有三个进程。基线峰值 695.0 MiB、稳态 631.0 MiB，候选峰值 695.3 MiB、稳态 630.9 MiB。[历史 W2 空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 峰值 204.7 MiB、稳态 189.9 MiB。
