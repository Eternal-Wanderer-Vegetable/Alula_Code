# parity-lng-02-colors · 逐声明对拍与失败报告

关联 [#387](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/387)、P08 / feat-030、LNG-02。固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。以 manifest 路径及 `#/contributes/grammars/<index>` 标识声明。共享 scope、语法文件和样本文本的声明各保留一条结果。

| 固定版贡献 | 样本 | 预期 |
|---|---|---|
| `extensions/html/package.json#/contributes/grammars/1` | HTML 写入 JS、CSS，含 UTF-16 代理对、组合字符、BOM 和 CRLF | 45 词元，嵌入标识是 JavaScript、CSS 或 HTML |
| `extensions/markdown-math/package.json#/contributes/grammars/2` | 在 Markdown 宿主内放行内数学与含美元符号的代码 | 14 词元，LaTeX 只在注入生效的区间。仅从参考注册移除该注入时，生成器要求结果出现变化 |
| `extensions/ini/package.json#/contributes/grammars/0` 与 `/1` | 对同一份设置文本运行共享 `source.ini` 的 INI 和 Properties | 各 9 词元，分别携带 `ini` 与 `properties` |

[样本定义](../../../tools/vscode-parity/parity-lng-02-colors.samples.json) · [固定版逐词元夹具](../../../app/test/fixtures/parity_lng_02_colors.json) · [Alula Rust 采集](../../../crates/editor-lang/src/colorize_parity.rs) · [Flutter 主题采集](../../../app/test/parity_lng_02_colors_test.dart)

参考生成从固定 Git 对象读取语法，调用固定版的 TextMate 和主题解析。Alula 采集调用实际 Rust 编译与分词、Flutter 随附主题读取和 scope 解析。两个结果比较 UTF-16 起止、完整 scope 栈、语言 ID 以及 Dark+、Monokai 的前景色和字形样式。测试模式能选定尚未在工作台启用的声明，例如 INI 和 Properties。报告的设备列记录桌面端实测状态。

## 复跑

从仓库根目录运行，固定版检出应已有编译产物与锁定依赖。

```sh
node tools/vscode-parity/generate-textmate-scope-fixture.mjs <built-fixed-checkout> --colorize \
  tools/vscode-parity/parity-lng-02-colors.samples.json /absolute/path/reference.json
export ALULA_COLORIZE_REFERENCE=/absolute/path/reference.json
export ALULA_COLORIZE_RUST_OUTPUT=/absolute/path/rust.json
export ALULA_COLORIZE_ALULA_OUTPUT=/absolute/path/alula.json
cargo test -p editor-lang collect_colorize_tokens
bash scripts/build_core.sh
(cd app && flutter test test/parity_lng_02_colors_test.dart)
node tools/vscode-parity/compare-textmate-colorize.mjs \
  "$ALULA_COLORIZE_REFERENCE" "$ALULA_COLORIZE_ALULA_OUTPUT" /absolute/path/report.json
node --test tools/vscode-parity/compare-textmate-colorize.test.mjs
```

报告定位源路径、scope、声明 ID 与首个差异的词元和字段。实测将 INI 的首词元附加错误 scope 并删掉 Properties 声明后，定位到 INI 的词元 0、UTF-16 偏移 0 与 Properties 的声明缺失，退出码为 1。登记但没有样本的声明为 `not-collected`，桌面设备待测为 `not-tested`。已采集的输入、修改的词元与漏项定位在 [报告专项](../../../tools/vscode-parity/compare-textmate-colorize.test.mjs) 中复现。

## N.2 回填

- 第 1–3 条。上表登记来源、样本与预期，Windows x64 上，参考和 Alula 的 4 条声明、77 个词元全部匹配。报告记录 4 通过、0 失败、85 待采集；后续 #394–#401 逐组补采。Windows、Linux、macOS 的桌面设备、像素差分及系统输入法由运行时验收覆盖。
- 第 4 条。固定版可重生成仓库夹具。旧 Rust 和 JSONC 参考生成兼容复验通过。Rust 与 Flutter 的默认套件分别校验词元与主题；跨组件对拍另采集一次。
- 第 5–7 条。采集器只在验证时运行，使用现有有界分词入口。无常驻任务、磁盘迁移或 FFI 变更。
- 第 8 条。矩阵、阶段、功能清单、进度和交接登记本切片。
