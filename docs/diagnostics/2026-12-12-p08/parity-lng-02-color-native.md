# parity-lng-02-color-native · 系统语言和着色器逐声明对拍

关联 [#398](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/398)、P08 / feat-030、LNG-02。固定 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。索引来自各扩展的 `package.json#/contributes/grammars`。

| 扩展 / 索引 | Scope | 输入中触发的规则 | 原始 / 跨行编辑后词元 |
|---|---|---|---:|
| cpp / 0 | `source.c` | 头文件、`#if`、带参数的 `#define` 和续行 | 44 / 46 |
| cpp / 1 | `source.cpp.embedded.macro` | `source.cpp` 宿主第 2 行的宏，验证 lambda、`sizeof`、整数后缀及续行 | 44 / 46 |
| cpp / 2 | `source.cpp` | 模板参数、跨行原始字符串及其后的 C++ 表达式 | 54 / 39 |
| cpp / 3 | `source.c.platform` | 独立语法的已弃用平台常量及类型，跨行移动符号 | 5 / 5 |
| cpp / 4 | `source.cuda-cpp` | `__global__`、线程索引及跨行内核启动标记 | 66 / 65 |
| objective-c / 0 | `source.objc` | `#import`、接口、实现及跨行消息发送和格式占位符 | 51 / 52 |
| objective-c / 1 | `source.objcpp` | Objective-C 方法体内的 C++ 命名空间、模板实参与跨行初始化 | 53 / 54 |
| rust / 0 | `source.rust` | `macro_rules!`、元变量、泛型及跨行原始字符串 | 71 / 64 |
| swift / 0 | `source.swift` | 泛型约束、多行扩展定界符字符串及插值 | 39 / 40 |
| go / 0 | `source.go` | 泛型 `comparable`、跨行反引号原始字符串 | 40 / 35 |
| hlsl / 0 | `source.hlsl` | 宏、纹理、系统语义、采样和跨行块注释 | 33 / 20 |
| shaderlab / 0 | `source.shaderlab` | 第 4–8 行 `HLSLPROGRAM` 和第 9–11 行 `CGPROGRAM` 中的 HLSL 语义及 ShaderLab `fixed4`，编辑移动结束边界 | 63 / 61 |
| 合计 | 12 条声明 | 12 组跨行编辑与撤销 | 563 / 527 |

C++ 宏语法通过宿主的直接引用进入，参考生成器移除贡献时词元发生变化。独立 HLSL 声明和 ShaderLab 宿主分别保留夹具，并临时用 ShaderLab 输入复跑 HLSL 的移除实验，确认直接引用影响宿主词元。ShaderLab 固定版在着色器区块保留 `shaderlab` 词元语言，同时叠加 HLSL scope。样本使用 CRLF，并在 C++、Objective-C、Rust、Swift 和 Go 中覆盖代理对。

[固定版扩展](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions) · [输入与规则断言](../../../tools/vscode-parity/parity-lng-02-colors.samples.json) · [原文及编辑后的固定版快照](../../../app/test/fixtures/parity_lng_02_colors.json)

## 复跑

```sh
node tools/vscode-parity/generate-textmate-scope-fixture.mjs <built-fixed-checkout> --colorize \
  tools/vscode-parity/parity-lng-02-colors.samples.json /absolute/path/reference.json
cargo test -p editor-lang collect_colorize_tokens
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_02_colors_test.dart)
node --test tools/vscode-parity/compare-textmate-colorize.test.mjs
```

可用共享夹具中的 `shaderlab-hlsl-cg` 输入复跑 HLSL 直接引用实验。临时样本只保留 HLSL 声明键，`file` 设为 `shaderlab-hlsl-cg`，`editedFile` 设为 `shaderlab-hlsl-cg-edited`，`host` 设为 `extensions/shaderlab/package.json#/contributes/grammars/0`。参考生成器会校验移除该贡献前后的词元流。

跨组件采集沿用 [#387 的环境变量与报告步骤](parity-lng-02-colors.md)。Windows x64 的 Rust 声明采集和 Flutter 主题解析全部吻合。本次 12 条全部通过，0 差异、0 未采集。共享报告为 63 通过、0 失败、26 待采集。

## N.2 回填

- 第 1–3 条。按声明索引验证 UTF-16、完整 scope 栈、词元语言及 Dark+、Monokai 主题。12 组增量编辑与撤销均与新建全文分词一致。Linux/macOS 实机交互、系统输入法和像素差分待验证。
- 第 4 条。固定版与现有分词实现一致，沿用 Rust ABI 69。完整门禁与精确提交的 CI 见 PR。
- 第 5–7 条。样本、移除贡献实验和配对快照在验证时运行，沿用 [#394 的有界增量分词入口及采样记录](parity-lng-02-color-web.md)。
- 第 8 条。里程碑、矩阵、功能清单、进度和交接已回填。
