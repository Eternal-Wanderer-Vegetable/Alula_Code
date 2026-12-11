# CFG-07 Zen 模式设置（#262）

## 固定参考

对照 Code OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的设置注册、进入、配置监听、退出及启动恢复分支。下表记录各设置的独立作用和读取时点。[设置注册](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/workbench.zenMode.contribution.ts#L21-L76) · [布局切换](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/layout.ts#L1455-L1630) · [启动恢复](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/layout.ts#L1200)

| `zenMode` 设置 | 固定版默认值 | 非默认值和实际影响 | 读取时点 |
| --- | --- | --- | --- |
| `fullScreen` | `true` | `false` 保持进入时的窗口状态。若 Zen 打开了全屏，退出时恢复窗口；进入前已有的全屏优先保留。 | 进入及恢复 Zen |
| `centerLayout` | `true` | `false` 保持现有居中状态。活跃时修改会更新编辑区两侧留白，退出后恢复独立居中状态。 | 进入、活跃设置更新及恢复 |
| `showTabs` | `multiple` | `single` 显示活动标签，`none` 隐藏标签区。退出恢复常规标签偏好。 | 进入、活跃设置更新及恢复 |
| `hideStatusBar` | `true` | `false` 保留状态栏的常规可见性。 | 进入、活跃设置更新及恢复 |
| `hideActivityBar` | `true` | `false` 保留活动栏的常规可见性。主侧栏、次侧栏和面板仍按 Zen 流程折叠。 | 进入、活跃设置更新及恢复 |
| `hideLineNumbers` | `true` | `false` 编辑器继续显示行号。 | 进入、活跃设置更新及恢复 |
| `restore` | `true` | `false` 重建工作台时回到进入 Zen 前的布局。编辑会话仍照常恢复。 | 启动 |
| `silentNotifications` | `true` | `false` 保持原先的通知过滤。启用时仅弹出错误通知。退出时解除 Zen 自行开启的免打扰。 | 进入、活跃设置更新及恢复 |

未显式配置居中和 Zen 标签时，已有会话仍可恢复原有的临时布局及 Zen 标签偏好。

## 实测与复测

用隔离的用户配置和工作区，通过已注册的 Zen 命令验证每个选项的非默认结果。起始有两个标签、四个展开的工作台区域和一份 UTF-16 光标位于偏移 4 的未保存草稿。第一次进入保留活动栏、状态栏与行号，保持窗口模式和非居中布局，只显示活动标签。随后在 Zen 中写入另一组磁盘配置，检查行号和标签隐藏、区域折叠、居中和免打扰，原生全屏到下次恢复时才切换。

Windows 集成用例运行桌面进程并读回原生窗口状态。用同一磁盘会话重新创建工作台，观察 Zen 启动恢复与原生全屏；退出后逐项核对原布局、双标签、焦点、草稿全文及选择。第二次写入 `restore=false` 时重新创建工作台，核对自动退出 Zen 并恢复草稿和布局。现有 Zen 回归另外覆盖进入前已有的原生全屏、系统主动退出全屏及独立布局偏好。

- 在仓库根目录运行 `bash scripts/build_core.sh`。在 `app/` 运行 `flutter test test/parity_cfg_07_zen_mode_settings_test.dart test/zen_mode_test.dart`。
- 在 `app/` 运行 `flutter test -d windows integration_test/zen_mode_settings_desktop_test.dart`。集成用例保留同一进程，通过磁盘日志重新挂载工作台，检验启动恢复分支。
- 运行 `bash init.sh`、`cargo fmt --check`、`flutter analyze` 和 `node scripts/validate_harness.mjs`。

普通 Windows Debug 程序另外使用同一隔离档案启动三个独立进程。第一进程在窗口模式下进入 Zen，热写配置后仍保持窗口模式，并用系统关闭消息正常退出。第二进程恢复 Zen，窗口边界与显示器边界一致；退出后恢复窗口模式，草稿选择仍为 `[8, 8]`，焦点仍在编辑区。再次进入 Zen 并写入 `restore=false` 后正常关闭，第三进程启动进入常规布局，草稿及选择仍在。三个进程的退出码均为 0，源文件二进制内容一致。

隔离候选通过 bash init.sh，Flutter 424 个测试文件共 2925 项通过、9 项跳过。Rust Workspace、Clippy、核心库构建、cargo fmt --check、Flutter analyze 和 harness 100/100 均通过。34 项定向用例及 Windows 桌面集成通过。测试门禁单独执行字体别名、搜索上限及删除历史三组，其余文件分批执行。系统临时目录使用 8.3 短路径时，已有字体别名用例读取结果为空。复测进程使用独立的规范路径作为 TEMP 和 TMP 后通过。
