# parity-cfg-08 三平台默认键位（Issue #199）

## 固定参考与范围

Code-OSS 1.145.0，提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。从已加载的桌面工作台读取 `KeybindingsRegistry.getDefaultKeybindingsForOS`。随附清单包含 Git、Markdown Language Features 和 References View。Copilot 随附扩展按 docs/10 的 EX-01 边界排除。核心注册表中引用其他阶段或外接能力的键位可供对账。

每行记录 `command`、`key`、`when`、可选 `args`、主权重、次权重和来源。核心记录标记显式平台覆盖，随附记录保留扩展 ID。定义键位命令的 `resource` 条件用 `<profile>` 标记运行时用户数据目录。Explorer 粘贴规则保留上游冒泡标记。目录另记无键位命令和显式清空键位的平台覆盖。

- [上游三平台默认键位导出](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/keyBindingsExport/electron-browser/keybindingsExport.contribution.ts)
- [核心键位注册与平台覆盖](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/keybinding/common/keybindingsRegistry.ts)
- [首选项命令注册](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/preferences.contribution.ts)

## 对账结果

| 平台 | 核心规则 | 随附规则 | 无绑定命令 | 直接接入的定版规则 |
|---|---:|---:|---:|---:|
| Windows | 1,120 | 88 | 2,144 | 23 |
| Linux | 1,110 | 88 | 2,146 | 21 |
| macOS | 1,187 | 88 | 2,118 | 21 |

用独立 Code-OSS 配置运行原生 `--export-default-keybindings`。对三份导出按 `command`、`key`、`when`、`args` 全量匹配，规范化上述配置目录后全部 3,681 条一致。

| 代表用例 | Windows | Linux | macOS |
|---|---|---|---|
| 命令面板次要键位 | F1 | F1 | F1 |
| 打开文件 | Ctrl+O | Ctrl+O | Cmd+O |
| 关闭活动编辑器 | Ctrl+F4，Ctrl+W | Ctrl+W | Cmd+W |
| 快速打开视图 | Ctrl+Q | Linux 显式清空 | Ctrl+Q |
| 禅模式 | Ctrl+K Z | Ctrl+K Z | Cmd+K Z |
| 打开默认键盘快捷方式 (JSON) | 无默认键位 | 无默认键位 | 无默认键位 |

## 产品接入

生成器从同一目录产出供分发使用的现有命令投影。新增打开文件、禅模式和上次编辑位置的默认快捷键。分发、快捷键提示、默认键位 JSONC 共用工作台的默认规则构建路径，用户覆盖在运行时应用。已有编辑器及工作台适配规则继续进入该路径。生成目录保留上下文、布局和命令宿主尚待接入的原始贡献。默认文件顶部可复制的数组列出当前 Alula 默认规则，注释可查固定版贡献和无绑定命令。

从命令面板打开「首选项：打开默认键盘快捷方式 (JSON)」可见只读文档。重复打开回到同一文档，编辑和保存走只读限制。会话日志跳过该虚拟文档。生成目录按需读取当前平台资产。实时键盘布局与物理键解析由 #200 验收。

## 复测

1. 在上述提交编译并启动 Code-OSS 开发版。使用独立 `--user-data-dir` 和 `--extensions-dir`，并设置 `--remote-debugging-address=127.0.0.1 --remote-debugging-port=9319`。另用一个独立配置启动 `--export-default-keybindings=<输出目录>`，得到三份参考文件。
2. 运行 `node tools/vscode-parity/parity-cfg-08-default-keybindings.mjs <固定版检出> 9319 --check <输出目录>`。刷新产物使用 `--write`。
3. 从仓库根构建核心库。进入 `app/` 运行 `flutter test test/parity_cfg_08_default_keybindings_test.dart` 和现有键位、Quick Access、Zen、默认设置回归。专项在 Windows Flutter 测试进程切换三种 `TargetPlatform`，覆盖相同键、不同键、无绑定、用户覆盖、命令提示、分发、只读与重复打开。源端三平台映射由 Code-OSS 导出器执行。Linux 和 macOS 的物理设备键盘验收保留。

Windows 基线 Flutter 2,652 项通过、8 项跳过。交付版专项和相邻回归 119 项通过，完整 `bash init.sh` 的 Flutter 2,658 项通过、8 项跳过。Rust 工作区测试、Clippy、动态库构建、`cargo fmt --check`、`flutter analyze --no-pub`、harness 100/100 与 GitNexus 全范围变更检查通过。
