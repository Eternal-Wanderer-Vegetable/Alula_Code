# CFG-05 四层配置读取与值来源

Issue #181 对照 Code - OSS 1.145.0，固定提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。固定版对照运行 `ConfigurationModelParser`、`Configuration.getValue` 和 `Configuration.inspect`。 [固定版配置模型](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/configuration/common/configurationModels.ts)

Alula 的 `ConfigurationLayers` 按默认、用户、工作区、目录的顺序求值。查询以完整设置键为单位。标量、数组和显式 `null` 整体覆盖，只有两侧都是对象时才递归合并。检查结果包含有效值、存在的各层原值和最后定义该键的层。合并对象可以保留低层字段。无值时来源为空，原值表也为空。检查结果深层只读，且只复制被查询的键。目录层由调用方传入，工作台用同一求值器读取 Explorer 排序、自动定位和紧凑目录选项。

| 用例 | 输入和断言 |
| --- | --- |
| `parity-cfg-05-scalar` | `editor.tabSize` 在四层分别为 4、2、6、8。有效值为 8，来源是目录层，四层原值可检查。 |
| `parity-cfg-05-files` | 从用户 JSON、工作区的 `settings` 段和目录 JSON 读取。逐个删除目录、工作区和用户文件后，依次回退到 6、2、4。工作区 JSONC 含注释、尾逗号、Emoji、BOM 和 CRLF。 |
| `parity-cfg-05-recursive-object` | `files.exclude` 保留默认项和低层子字段，高层嵌套标量及布尔值覆盖。 |
| `parity-cfg-05-array` 和 `parity-cfg-05-shape-replacement` | 空数组整体替换非空数组。对象经过数组再被另一对象覆盖时，早先的对象字段不会恢复。 |
| `parity-cfg-05-explicit-null`、`parity-cfg-05-null-default` 和 `parity-cfg-05-missing` | 区分高层显式空值、注册表的空默认值和未定义键。 |
| `parity-cfg-05-isolation` | 尝试修改有效值、各层值和嵌套容器会失败。修改输入也不会改变先前的查询结果。 |

## 复测

在仓库根目录用同一个 JSON 夹具运行固定版对照与 Alula 测试。固定版脚本会核对参考 checkout 的 SHA。

```bash
node tools/vscode-parity/parity-cfg-05.mjs /path/to/built-code-oss
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_cfg_05_configuration_layers_test.dart test/parity_cfg_01_defaults_test.dart test/parity_fs_06_filter_sort_test.dart test/parity_fs_06_auto_reveal_test.dart
flutter analyze --no-pub
```

## 结果

- 固定版配置模型对拍通过，涵盖四层有效值与各层原值、移除层后的回退、对象递归合并、数组与类型替换、显式空值以及缺失键。固定版的来源层可由其 `inspect` 各层原值判定，Alula 同时直接返回该层。
- Windows Flutter 3.47.8 专项与相邻回归共 78 项通过，含 CFG-05、CFG-01、CFG-04、Explorer 筛选排序和自动定位、搜索忽略、UTF-16 diff 及真实 Rust 核心同步。Flutter 静态检查零问题。
- Windows 的 `cargo fmt --check`、Rust 工作区测试、Clippy 和核心库构建通过。首次完整 `bash init.sh` 的 Flutter 部分为 2,499 通过、6 跳过、7 失败。串行复跑覆盖这 7 条失败及同组变体，共 11 项全部通过。失败涉及 Explorer Git 装饰、搜索结果上限刷新、跨窗口行选区删除和 Git 变更列表。Git 变更列表在未改动的 Windows 基线上也复现过固定等待后焦点节点缺失。 [基线提交的托管 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/47956878787)
- GitNexus 前置分析以独立工作树 `fdb92833` 为基线。Explorer 设置读取为 MEDIUM，7 个直接调用方且未映射到已索引流程。默认值合并实现为 LOW，唯一直接调用方是 `ConfigurationDefaults.getValue`。该查询的上游图谱为 UNKNOWN，已通过源码核对默认值的现有调用。
- 提交前变更分析覆盖 11 个文件，映射基线中的 12 个符号或文档段落，风险为 LOW。

资源 URI 归属与作用域、语言覆盖和策略分别由后续三个切片验收。 [#182](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/182) [#183](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/183) [#184](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/184)
