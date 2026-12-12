# parity-thm-04 工作台颜色定制（#244）

## 固定参考与生效规则

从现有窗口配置层读取 `workbench.colorCustomizations`。固定版先读全局值，再按字典出现顺序合并匹配的主题组。主题组使用主题设置 ID，支持精确名称、前缀、后缀、包含和相邻的多个主题限定。精确项与通配项同时匹配时，较晚的有效限定取值。切换主题或编辑设置后，现有窗口按当前配置重算；预览主题采用自己的限定组。[固定版主题颜色实现](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/themes/common/colorThemeData.ts)

四种十六进制形式 `#RGB`、`#RGBA`、`#RRGGBB` 和 `#RRGGBBAA` 保留固定版透明度规则。固定版把无法识别形状的字符串转换为红色，长度有效的十六进制字符串用零代替无效的数字位。非字符串值按配置层和限定组的原有规则处理。显式 `default` 跳过随附主题中的同名颜色，回到颜色注册表，包括别名、透明度和亮度变换。删去定制后重新使用随附主题和注册表的组合。[固定版十六进制解析](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/base/common/color.ts) · [注册表缺省值](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/theme/common/colorUtils.ts)

生成器提取 145 个已接入颜色 ID 和 9 个缺省值依赖，保留随附主题是否明确提供色值。配置重载后缓存当前主题的一份解析结果；辅窗经现有版本化通道接收有变化的最终色值。测试覆盖相同主题的调色板判等、辅助窗口载荷往返、可空颜色和不合法的载荷字段。

## 取样结果

Windows Debug runner 同一工作台内改写设置并取样渲染帧。标题栏坐标为 `(4, 10)`，活动栏对照坐标为 `(13, 578)`。取样期间编辑器状态、文本和标题栏位置保持。半透明标题栏与全透明阶段测得的底色叠加，在 Impeller 中按每色通道最多 1 个单位复核。

| 场景 | 标题栏配置 RGBA | 标题栏实际 RGB | 活动栏实际 RGB |
| --- | --- | --- | --- |
| Dark 2026，全透明 | `#00000000` | `#14161a` | `#191a1b` |
| 同一 Dark 2026，限定通配规则胜出 | `#335577bb` | `#2a445e` | `#191a1b` |
| Quiet Light，回落到全局规则 | `#11223380` | `#131c27` | `#ededf5` |
| 同一 Quiet Light，删除定制 | `#c4b7d7ff` | `#c4b7d7` | `#ededf5` |

四张渲染帧逐一复核了 PNG 坐标和像素。[全透明](./parity-thm-04-workbench-color-frames/transparent-dark.png) · [限定覆盖](./parity-thm-04-workbench-color-frames/scoped-dark.png) · [全局覆盖](./parity-thm-04-workbench-color-frames/unmatched-light.png) · [删除覆盖](./parity-thm-04-workbench-color-frames/reset-light.png) · [采样与图像哈希](./parity-thm-04-workbench-color-frames/native-samples.json)

## 复测

```sh
node tools/vscode-parity/generate-color-themes.mjs <已构建的固定版目录> --check --customizations app/test/fixtures/workbench_color_customizations.json
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_thm_04_workbench_color_customizations_test.dart
flutter test --no-pub integration_test/workbench_color_customizations_desktop_test.dart -d windows --dart-define=ALULA_THM04_CAPTURE_DIR=<空的可写目录>
```

固定版构建产物对照通过 6 组用例。另以 19 个主题 × 145 个 ID × 5 组配置做了 13,775 项交叉比较。四组相邻回归的 23 项定向测试通过，Windows runner 通过 2 项并输出 4 帧，一项本地文件对照在原生入口按条件跳过。Dart 静态检查及普通 Windows Release 构建通过。隔离工作区的完整候选补丁通过 bash init.sh，Flutter 407 个测试文件共 2889 项通过、8 项跳过。Rust 测试、Clippy、核心动态库构建、cargo fmt --check 和 harness 100/100 均通过。GitNexus 将共享调色板更新与主辅窗路由的上游影响标记为 CRITICAL。图谱全文搜索扩展不可用，未解析的 Dart 调用以源码引用、载荷与桌面回归复核。

## 空窗内存

Windows 产品 Release 采用进程树 Private Bytes，每种配置独立启动一次，按 1 秒间隔采集 30 秒。Dark 2026 默认配置峰值 237.2 MiB、稳态 215.9 MiB。带 6 个顶层定制条目的 Dark 2026 峰值 232.4 MiB、稳态 222.3 MiB。同口径的 #240 Dark 2026 峰值 238.4 MiB、稳态 214.2 MiB，[历史 W2 空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 峰值 204.7 MiB、稳态 189.9 MiB。单次采样差值包含构建间和运行间波动。
