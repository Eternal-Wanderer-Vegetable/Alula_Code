# FS-06 Explorer Auto Reveal

Issue #93 对应 P06 FS-06 / feat-587。实施基线为 `c3321c1e`，包含 #77 的多根工作区和 #92 的可见行过滤。

| 场景 | 验收结果 |
| --- | --- |
| 活动编辑器切换 | 默认展开到当前文件，选中该行，并在行超出视口时滚动。夹具在两个根打开同名文件，按完整路径和所属根验证各自的行。自动定位保留编辑器键盘焦点。 |
| `focusNoScroll` 与关闭 | `focusNoScroll` 展开祖先并更新选中行，保留原滚动偏移。夹具随后滚动到目标，确认它已经选中。`false` 保留原树选择，手动 Reveal 仍可操作。 |
| 排除规则 | 窗口设置按用户与工作区合并。单文件夹窗口还读取该根的设置。相对模式以目标所属根计算，目录规则可以阻止后代的自动定位。Alula 专项另验绝对路径、`$(basename)` 同级条件与默认规则的 `false` 覆盖。 |
| 隐藏与外部路径 | 夹具在打开受排除的隐藏文件和工作区外的同名文件时保留原树选择。手动 Reveal 绕过自动定位排除，并使用 Explorer 的可见行进行选中。 |
| 手动 Reveal | 命令面板、编辑器标签和 Open Editors 行菜单使用同一定位路径。工作台测试覆盖显式指定另一已打开文件、选中目标并保留原活动编辑器。 |

[共享夹具](../../../tools/vscode-parity/fixtures/fs-06/auto-reveal.json)对照固定版 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的 [Explorer 视图](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/views/explorerView.ts#L486)、[排除规则与手动定位](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/explorerService.ts#L361)及[设置定义](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/files.contribution.ts#L444)。

## 复测

```bash
python tools/vscode-parity/parity-fs-06.py /path/to/compiled-code-oss --auto-reveal
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_fs_06_auto_reveal_test.dart
```

Windows 固定参考通过 16 个检查点。Windows Alula 工作台夹具通过相同的资源与滚动序列，并验证显式命令参数。面包屑回归按选择器范围检查候选，文件嵌套和监听夹具显式关闭自动定位以复验各自的展开操作。Quick Open 回归检查默认行为下的 Explorer 选中行。

Windows 完整门禁通过，Flutter 2,377 项通过、6 项跳过。`cargo fmt --check`、Flutter 静态分析、Windows 发布构建和仓库 harness（100/100）均通过。

## Windows 发布进程内存

在同一台 Windows 主机用相同的 Rust DLL 分别启动基线与候选版本。两版恢复同一个包含 1,500 个文件的目录和同一个活动编辑器。窗口标题出现目标文件后，以 `mem-probe tree --pid <pid>` 间隔约 1 秒取 15 个进程树 Private Bytes 样本，取后 9 个样本的中位数作为稳态。

| 构建 | 峰值 MiB | 稳态 MiB |
| --- | --- | --- |
| 基线 `c3321c1e` | 223.1 | 222.6 |
| 候选 | 232.4 | 224.7 |

本轮稳态增加 2.1 MiB，峰值增加 9.3 MiB。历史空工作台为 179.2 MiB，打开文件数量与启动场景不同。[历史基线](../../baselines/2026-10-26/README.md)

## 覆盖边界

夹具覆盖本地工作区中的编辑器切换。原生窗口之间的焦点切换、Linux 与 macOS 原生树交互、远程文件系统保留复测。
