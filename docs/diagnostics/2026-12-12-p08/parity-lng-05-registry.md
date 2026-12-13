# parity-lng-05-registry · 语言能力注册与选择

关联 [#402](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/402)、P08 / feat-030、LNG-05。固定 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。

`LanguageProviderRegistry` 按带实现类型的能力键注册和注销。每次注册有自己的注销回调，同一个实现重复注册可分别撤销。选择使用语言模式、资源 scheme、可相对根的 glob、文档同步状态和可选笔记本信息。一个选择器的字段同时成立，多条选择器取最大分值。精确命中得 10 分，只有通配命中得 5 分。同分追加实现优先于内置实现，再按最近注册优先。排他选择器独占当前匹配，递归查询跳过排他选择器。注册还能限制工作区信任和有效设置。活动匹配或顺序变化时通知订阅者。

工作台调用层级和类型层级先查询注册表，再从实际挂接的 LSP 查询能力。现有 rust-analyzer 路径作为额外服务，只对受信任工作区里的 `file` / `rust` 文档显示可用能力。切换活动编辑器后重新评估，沿用现有诊断服务回调读取服务器能力变化。显式调用无匹配能力时显示空状态。下表的固定版贡献用于后续 provider 对照，当前只在注册表发布已有实际实现的层级能力。

| 固定版贡献 | 文档选择器及 scheme | 受限工作区和有关设置 |
|---|---|---|
| TypeScript / JavaScript | `javascript`、`javascriptreact`、`typescript`、`typescriptreact`。语法选择器只指定语言。桌面语义选择器另限制 `file`、`untitled`、`walkThroughSnippet`、`vscode-notebook-cell` 和 `vscode-chat-code-block`。客户端另排除 `git`、`vsls`、`github`、`azurerepos` 和 `chat-editing-text-model` | 扩展声明受限工作区不支持，服务启动和按功能注册含独立配置条件 |
| HTML | `html` 和已声明的 HTML 参与语言，固定随附 Handlebars 提供 `handlebars`。参与语言选择器无 scheme 限制 | 支持受限工作区。`html.validate.scripts`、`html.validate.styles` 控制对应诊断 |
| CSS | `css`、`scss`、`less`，客户端选择器无 scheme 限制 | 支持受限工作区。`css.validate`、`scss.validate`、`less.validate` 分别控制诊断 |
| JSON | `json`、`jsonc`、`snippets` 和已声明的 JSON 参与语言，文档选择器无 scheme 限制 | 受限工作区提供部分功能。`json.validate.enable` 控制诊断。HTTP(S) schema 下载检查 `json.schemaDownload.enable`、工作区信任与允许域名 |
| Markdown | `markdown`、`prompt`、`instructions`、`chatagent`、`skill`，客户端选择器无 scheme 限制 | 受限工作区提供部分功能，对 `markdown.styles` 应用受限配置规则 |
| PHP | 补全、悬浮和签名使用 `php`，文档选择器无 scheme 限制。扩展声明虚拟工作区不支持 | 受限工作区提供部分功能。执行 PHP 验证要求信任并检查 `php.validate.enable`，`php.validate.executablePath` 为受限配置，`php.validate.run` 控制触发时机 |
| Emmet | 补全按内置模式和 `emmet.includeLanguages` 注册，scheme 为 `*` | 支持受限工作区。`emmet.excludeLanguages` 和 `emmet.showExpandedAbbreviation` 控制建议 |

[固定版选择器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/common/languageSelector.ts) · [固定版注册表](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/common/languageFeatureRegistry.ts) · [固定版扩展及 manifest](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions)

## 验证与复跑

夹具生成器直接运行固定版的 `score` 和 `LanguageFeatureRegistry`，采集 14 条评分和 7 组排序。Windows x64 专项覆盖两个根、同名文档、未命名文档、语言切换、信任授予与撤销、设置更改、重复注册和有无服务响应。工作台通过 Rust 桥接真实启动仓库自带的协议对端，验证编辑器菜单和快捷键条件。真实 rust-analyzer 启动、Linux/macOS 原生设备操作与其他语言服务的整套能力由后续交付复验。

```sh
node tools/vscode-parity/parity-lng-05-registry.mjs <built-fixed-checkout> \
  /absolute/path/registry.json
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_05_provider_registry_test.dart \
  test/parity_lng_05_provider_registry_workbench_test.dart test/call_hierarchy_test.dart)
```

[固定版夹具](../../../tools/vscode-parity/fixtures/lng-05/registry.json) · [注册表测试](../../../app/test/parity_lng_05_provider_registry_test.dart) · [真实菜单与协议夹具测试](../../../app/test/parity_lng_05_provider_registry_workbench_test.dart)

## N.2 回填

- 第 1–3 条。记录固定版选择规则、工作区和设置条件，验证活动能力事件、菜单与无匹配状态。报告按协议夹具、Windows 工作台和未复验平台分别记录。
- 第 4 条。沿用现有 Rust ABI 和工作区设置解析，完整门禁、GitNexus 变更分析和精确提交的 CI 见 PR。
- 第 5–7 条。注册表仅保存活动选择和明确注册的实现，关闭活动编辑器清除当前快照。服务器能力复用现有回调，按需检查可用性。夹具覆盖动态注销与重复句柄。
- 第 8 条。里程碑、矩阵、功能清单、进度和交接已回填。
