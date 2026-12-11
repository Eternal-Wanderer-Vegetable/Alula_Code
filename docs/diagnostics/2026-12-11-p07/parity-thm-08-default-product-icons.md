# parity-thm-08 默认产品图标（#250）

## 固定参考

Code OSS 固定版本为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。Windows 桌面工作台加载后，实际产品图标注册表有 1,161 个 ID，其中 788 个直接提供字形码点，373 个引用其他 ID。基本 Codicon 模块在注册时展开了 18 个显式别名，生成器从固定源文件恢复这些关系。因此应用目录包含 770 个直接定义和 391 个别名。全部 ID 解析到 657 个不同码点，固定字体的 Unicode cmap 均有对应字形。缺失 ID 清单为空。应用请求未注册的 ID 时显示 `error`，码点 `U+EA87`。[固定版注册表](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/theme/common/iconRegistry.ts) · [固定版 Codicon 别名](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/base/common/codicons.ts)

随包源字体 `codicon.ttf` 与固定版构建使用的 `@vscode/codicons` 0.0.46-47 字体逐字节一致，大小 154,012 字节，SHA-256 为 `f02cab1b8f75abbf7161715dfdd7d00443908214d972a1f9719bbf9b7b7086ca`。应用从本地字体资源读取字形。Outline 原有字号、颜色、符号名称和行号提示沿用同一入口。字体的 CC BY 4.0 署名与许可证继续随包提供。[固定版依赖锁](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/package-lock.json) · [锁定的 Codicons 包](https://www.npmjs.com/package/@vscode/codicons/v/0.0.46-47)

## 桌面对照

固定版使用普通 Windows Code OSS 窗口和隔离配置。Outline 复验用测试扩展为一个本地文档提供 Function 与 Class 符号，通过实际 Outline 渲染器读取字形和 `aria-label`。Alula 使用现有 Rust 分析入口，从本地文档读取符号并验证实际语义节点。

| 位置 | 固定版 ID 和实际码点 |
| --- | --- |
| 活动栏 Explorer、Search、Source Control | `explorer-view-icon` `U+EAF0`、`search-view-icon` `U+EC70`、`source-control-view-icon` `U+EA68` |
| 活动栏 Accounts 与 Manage | `accounts-view-bar-icon` `U+EB99`、`settings-view-bar-icon` `U+EB51` |
| Explorer 工具栏 | `new-file` `U+EA7F`、`new-folder` `U+EA80`、`refresh` `U+EB37` |
| 编辑器工具栏 | `split-horizontal` `U+EB56`、`toolbar-more` `U+EA7C` |
| Outline Function 与 Class | `symbol-function` `U+EA8C`、`symbol-class` `U+EB5B` |

Windows desktop runner 的 3 项测试通过，包含全目录解析、本地字体注册、工作台实际控件和 Outline 无障碍节点。Outline 保留符号名 `inspect_native_glyph` 及提示 `第 1 行`，文档字节保持原样。八个 28 逻辑像素的字形在黑底上的白色像素形状各异。以红色通道超过 160 统计，Explorer 194、Search 116、Source Control 144、新建文件 260、刷新 88、Function 148、Struct 320、未知 ID 的 error 回退 168。

## 复测

```sh
node tools/vscode-parity/generate-product-icons.mjs <已构建的固定版目录> --check
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_thm_08_default_product_icons_test.dart test/workbench_outline_indent_test.dart test/workbench_explorer_header_test.dart
flutter test -d windows --no-pub integration_test/default_product_icons_desktop_test.dart --dart-define=PRODUCT_ICON_REGISTRY_FIXTURE=<夹具绝对路径>
flutter build windows --release --no-pub
```

在固定版 Windows Code OSS 的工作台开发者控制台中读取默认注册表，可用下方表达式导出夹具输入。将返回对象保存为 JSON 后运行 `generate-product-icons.mjs <已构建的固定版目录> --capture <JSON>`。生成器核对固定版基本注册表和字体 cmap，再生成可离线读取的 Dart 目录。

```js
const base = location.href.split('/out/vs/')[0] + '/out/vs/'
const { getIconRegistry } = await import(base + 'platform/theme/common/iconRegistry.js')
copy(JSON.stringify({icons: getIconRegistry().getIcons().map(({id, defaults}) => [id, defaults])}))
```

Windows 产品 Release 下读回 `FontManifest.json`、随包 `codicon.ttf` 及其授权文件。Flutter 裁剪后的字体为 134,312 字节，重新解析 cmap 后全部 657 个要求的码点仍然可用。

## 检查记录

Windows 产品 Release 使用同一份含 32 个普通目录和一个重叠根的工作区，均以 Minimal 文件图标主题和独立档案启动。进程树 Private Bytes 每秒采集一次，持续 30 秒，稳态为尾部 40% 的中位数。

| 构建 | 峰值 MiB | 稳态 MiB |
| --- | ---: | ---: |
| #249 基线 | 253.9 | 222.1 |
| #250 候选 | 254.7 | 221.9 |

每种构建各采一次，读数包含运行间波动。[历史 W2 空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 峰值 204.7 MiB、稳态 189.9 MiB，采样场景为空窗。

隔离工作区的完整候选补丁通过 bash init.sh，Flutter 413 个测试文件共 2902 项通过、9 项跳过。Rust 测试、Clippy、核心动态库构建、cargo fmt --check 和 harness 100/100 均通过。GitNexus 将活动栏和工作台共享路径的上游影响标记为 CRITICAL。Dart 未解析的调用点以源码及相关回归复核。
