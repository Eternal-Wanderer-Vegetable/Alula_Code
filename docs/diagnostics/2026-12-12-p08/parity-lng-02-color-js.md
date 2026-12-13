# parity-lng-02-color-js · JavaScript、TypeScript 与 CoffeeScript 的逐声明对拍

关联 [#395](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/395)、P08 / feat-030、LNG-02。固定 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，索引来自各扩展的 `package.json#/contributes/grammars`。

| 扩展 / 索引 | Scope | 输入中触发的规则 | 原始 / 跨行编辑后词元 |
|---|---|---|---:|
| javascript / 0 | `source.js.jsx` | JSX 属性和子元素、模板插值及跨行 JSX 注释 | 46 / 40 |
| javascript / 1 | `source.js` | 正则中的转义斜线、除法运算符和跨行模板插值 | 54 / 59 |
| javascript / 2 | `source.js.regexp` | 命名组、向前断言、字符区间和量词 | 24 / 24 |
| typescript-basics / 0 | `source.ts` | 接口、跨行泛型约束、返回类型和对象类型实参 | 70 / 70 |
| typescript-basics / 1 | `source.tsx` | 泛型箭头函数、TSX 标签及属性和跨行子元素表达式 | 79 / 81 |
| typescript-basics / 2 | `documentation.injection.ts` | 宿主 `source.ts` 的第 4–5 行 JSDoc `@param` 与 `@returns`，位置在函数前的文档注释内 | 64 / 66 |
| typescript-basics / 3 | `documentation.injection.js.jsx` | 宿主 `source.js` 的第 4–5 行 JSDoc `@param` 与 `@return`，位置在函数前的文档注释内 | 56 / 58 |
| coffeescript / 0 | `source.coffee` | 函数箭头、字符串插值、多行正则及内嵌 JavaScript | 49 / 49 |
| 合计 | 8 条声明 | 八组跨行编辑及撤销 | 442 / 447 |

固定版生成器分别移除两条注入声明并验证宿主词元流变化。两条贡献的第二注入目标分别是 `source.tsx` 和 `source.js.jsx`，表中记录各自实际移除注入的宿主。JavaScript 夹具断言正则与除法使用不同的 scope，两种文档注释均断言实际 JSDoc 词元，而 JSX、TSX、CoffeeScript 和独立正则均有本声明规则的触发断言。

[固定版扩展](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions) · [输入与规则断言](../../../tools/vscode-parity/parity-lng-02-colors.samples.json) · [原文和编辑后的固定版快照](../../../app/test/fixtures/parity_lng_02_colors.json)

## 复跑

```sh
node tools/vscode-parity/generate-textmate-scope-fixture.mjs <built-fixed-checkout> --colorize \
  tools/vscode-parity/parity-lng-02-colors.samples.json /absolute/path/reference.json
cargo test -p editor-lang collect_colorize_tokens
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_02_colors_test.dart)
node --test tools/vscode-parity/compare-textmate-colorize.test.mjs
```

跨组件采集沿用 [#387 的环境变量与报告步骤](parity-lng-02-colors.md)。Windows x64 的 Rust 声明采集与 Flutter 主题解析全部吻合。本次八条均通过，0 差异、0 未采集。共享报告为 22 通过、0 失败、67 待采集。

## N.2 回填

- 第 1–3 条。八条按 manifest 索引登记。范围、完整 scope、语言和 Dark+、Monokai 前景及样式均对照固定快照。增量文档验证编辑与撤销，每个阶段和新建全文分词一致。Linux/macOS 实机交互、系统输入法和像素差分待验证。
- 第 4 条。沿用 ABI 69 和 #394 的增量验证。完整门禁与精确提交的 CI 见 PR。
- 第 5–7 条。新增固定样本由测试采集，有界分词入口及其缓存设计沿用既有实现。[HTML 性能对照记录](parity-lng-02-color-web.md)
- 第 8 条。里程碑、矩阵、功能清单、进度和交接已回填。
