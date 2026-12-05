# FS-05 Explorer 多选和树导航

Issue #89 对应 P06 FS-05 / feat-583，基线为 `4f9fe42b`。对照版本为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。Explorer 沿用工作台文件树、文件监听及资源操作入口。树行分别暴露焦点、选择和展开状态，焦点用边框呈现，选择延续多选高亮。

| 场景 | 观测结果 |
| --- | --- |
| 方向键与展开折叠 | 上下键与 Home/End 移动焦点。右键展开目录或进入首个可见子项，左键折叠目录或回到父项。再次展开后原有子项选择重新可见。 |
| 键盘和指针多选 | Shift+↑/↓ 随焦点伸缩选择，Ctrl/Cmd+Shift+Enter 切换当前项。Ctrl/Cmd+单击切换文件或目录，Shift+单击更新可见区间并保留区间外的独立选择。 |
| 输入定位 | 首字符从当前焦点之后开始查找并环绕，继续输入时从当前项匹配。800 毫秒空闲后重新开始，移动焦点期间保留选择。 |
| 文件监听触发刷新 | 在选择之前插入新行后，原焦点、选择和展开态保留。删掉聚焦且被选的文件会移除该身份。随后在原路径新建文件时，剔除的选择不会自动恢复。 |

固定版行为可查阅 [Explorer 树配置和资源标识](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/views/explorerView.ts#L528)、[键盘命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/actions/listCommands.ts#L221)及[指针区间](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/base/browser/ui/list/listWidget.ts#L817)。

## 复测

```bash
python tools/vscode-parity/parity-fs-05.py /path/to/compiled-code-oss
cargo fmt --all -- --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_fs_05_test.dart test/explorer_type_ahead_test.dart test/workbench_tree_find_test.dart test/workbench_explorer_compare_test.dart test/parity_fs_01_rename_test.dart test/parity_fs_03_test.dart test/parity_fs_04_test.dart test/parity_fs_04_native_import_test.dart
```

固定版夹具需要 Python Playwright 与已经编译的固定版 Code-OSS。Windows 11 的 Code-OSS 桌面进程通过 4 个场景、32 个检查点。Playwright 读取 Explorer 的资源焦点、ARIA 选择和展开状态，磁盘变更由文件监听自然触发。Alula 使用同一 JSON 驱动工作台键鼠事件，并通过实际文件系统和 Rust 目录读取验证刷新。Windows 专项通过 61 项、跳过 1 项。

WSL2 Ubuntu 24.04 的 Rust 核心构建和 Flutter 静态检查通过。共享夹具、输入定位、树查找与文件比较专项共 22 项通过。Flutter 测试进程通过本地回环连接，复跑时清除了环境代理变量。

Windows 完整 `init.sh` 通过，Flutter 全量通过 2,371 项、跳过 6 项。Rust 格式检查与 Flutter 静态检查通过，仓库 harness 为 100/100。

GitNexus 在基线 `4f9fe42b` 上检查了键盘、选择、渲染、刷新与目录开合的影响。焦点入口为 MEDIUM，调用方包括新建、复制、移动和重命名，文件操作验收沿用原有专项。键盘回调为 UNKNOWN，源码确认当前入口是 Explorer 的 `Focus.onKeyEvent`，共享夹具直接驱动该入口。

## 覆盖边界

共享夹具使用单根工作区和展开后的常规目录，覆盖前缀输入与循环定位。重叠工作区根的同一路径、压缩目录、快捷键重映射、输入法、屏幕阅读器、Alula 原生窗口事件、Linux 与 macOS 的 Code-OSS 桌面，以及 macOS 实机均保留复验。Alula 现有比较专项含模拟 macOS Command 键位。
