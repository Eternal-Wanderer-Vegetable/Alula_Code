# parity-lng-03-lang · 语言模式选择与文件关联

关联 [#388](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/388)、P08 / feat-030、LNG-03。参照固定 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。

| 固定版贡献 | Alula 入口与夹具 | 预期与 Windows x64 实测 |
|---|---|---|
| `ChangeLanguageAction`、编辑器状态栏和语言名称表 | [状态栏](../../../app/lib/workbench/status_bar.dart)打开同一个工作台选择器。[工作台测试](../../../app/test/parity_lng_03_lang_test.dart)用原生 Rust 文档驱动 Flutter 控件。 | 配置覆盖的 JSONC 可以手选 Rust，两个分屏采用 Rust 的缩进设置。取消或提交无效语言 ID 后保持原模式。切换保持 Rust 版本、文本、选区及撤销／重做。无标题文档可选 Python。 |
| `registerConfiguredLanguageAssociation` 和 `getAssociationByPath` | [关联解析](../../../app/lib/editor/configured_language_associations.dart)读取 P07 的窗口配置。路径模式匹配绝对路径，同长度后登记优先。[共享样本](../../../tools/vscode-parity/fixtures/lng-03/associations.json)复用两端。 | 同名 `left/same.json` 与 `right/same.json` 分别得到工作区 JSONC 和用户 Python。带大小写变体的绝对路径通过。清除用户及工作区关联后，回到内置 JSON，关闭重开仍为 JSON。 |
| `configureFileAssociation`、用户或既有工作区关联目标 | 工作台选择器的扩展名关联动作经现有 JSONC 写入服务保存单个键。 | 将 `*.json` 改为 Shell Script，已有设置注释及 `*.note` 记录均保留。文档热更新，未保存编辑和带 BOM／CRLF 的磁盘内容分别保持切换前的状态。 |

[固定版语言操作](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/parts/editor/editorStatus.ts) · [固定版路径匹配](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/common/services/languagesAssociations.ts)

`files.associations` 保持固定版窗口作用域。用户与工作区两层由现有配置合并，包含路径分隔符的模式按每个已打开资源匹配。手选模式保存在共享文档，设置重载后仍优先，选“自动识别语言”时读取最新规则。运行时通知覆盖语言专属设置、语法任务、已有 LSP 文档注册和命令上下文。无效 ID 或不可解析模式从配置匹配中跳过。

## 复跑

```sh
node tools/vscode-parity/parity-lng-03-lang.mjs <built-fixed-checkout>
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_lng_03_lang_test.dart test/parity_lng_01_assoc_test.dart \
  test/parity_cfg_07_document_indentation_test.dart test/parity_cfg_02_settings_complex_test.dart \
  test/parity_cfg_07_window_title_templates_test.dart
```

## N.2 回填

- 第 1–3 条。固定版路径与清除规则各 3 项通过。Windows x64 使用真实 Rust 文档与 Flutter 工作台控件，新增专项 3 项通过。验证了代理对／ZWJ、组合字符、BOM／CRLF、双视图、选区、撤销／重做、文件读回及语法配置同步。真实 provider 的协议级复测、三平台桌面进程和像素差分待验证。
- 第 4 条。完整门禁、静态分析和关联 CI 见交付 PR。改动前 GitNexus 将语言检测与配置重载标为 HIGH，覆盖打开、重绑定、语言设置及命令注册，专项覆盖这些入口的相关路径。
- 第 5–7 条。按配置快照编译关联，快照随工作区配置释放。重载按共享文档去重，在文件命中改变时刷新现有订阅。沿用有上限的首行读取、设置大小及原子写入。
- 第 8 条。已登记阶段、矩阵、功能清单、进度与交接。
