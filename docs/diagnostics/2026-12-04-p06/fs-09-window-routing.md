# FS-09 空窗、单文件窗与文件夹窗口

Issue #76 对应 feat-570，基线为 `0aec51a8`。复用 #17 的 Welcome、水印、文件选择和最近项目入口，以及 #18 的原生编辑器落点与输入焦点通路。[功能矩阵](../../11-VSCode功能对照矩阵.md) · [固定版窗口策略](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/windows/electron-main/windowsMainService.ts#L1240-L1273) · [固定版最近项目入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/actions/windowActions.ts#L183-L224)

| 场景 | 观察与复验 |
| --- | --- |
| 应用内打开文件 | 缺省以及 `off` 复用当前窗。显式 `default` 在对话框入口也复用当前窗。设为 `on` 时，从空窗、单文件窗或已有文件夹的窗口启动独立工作台。 |
| 应用内打开文件夹 | 缺省、`default` 和 `off` 复用当前窗。`on` 或「在新窗口打开文件夹」命令选择新窗。当前窗已打开同一目录时继续使用当前窗。复用时沿用编辑器脏状态确认，取消后保留当前根目录和最近记录。 |
| 最近项目 | 缺省文件设置为 `off`。显式 `default` 在 Windows/Linux 从最近项目打开文件时新开窗，在 macOS 复用。最近选择器接受 Ctrl/Cmd 强制新窗和 Alt/Option 强制复用，两者同时按下时复用优先。 |
| 完成与取消 | 选择器取消后不启动窗口或写最近项目。新窗沿用真实文档加载，成功打开后才写共享 MRU。关闭源窗后新窗可以继续使用，已打开的文件和目录可从重启后的最近列表回开。 |

两项窗口设置读取用户的 `.alula/settings.json`，支持 JSONC 注释和尾逗号。独立工作台使用各自的布局和会话 journal，最近项目继续读取原有共享 journal。提交更新时在同一文件锁内读取并写入 MRU，窗口回焦或打开最近选择器时刷新读回。编辑器落点仍走已有的目标组和拆分组路径。

## 复测命令

```bash
# 源码根目录，参考目录需要包含固定版 Git HEAD 和 out/。
node tools/vscode-parity/parity-fs-09.mjs "/path/to/pinned-code-oss"
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_fs_09_test.dart test/welcome_startup_test.dart \
  test/recent_history_store_test.dart test/workbench_native_resource_drop_test.dart \
  test/breadcrumb_overflow_test.dart test/open_editors_close_group_test.dart \
  test/workbench_merge_result_close_test.dart
```

原生复测使用发布构建与隔离用户数据。准备一个空窗、两个含空格的目录和两个文本文件。依次从欢迎页、文件夹命令及最近选择器取消并确认，切换两项设置的 `on` 和 `off`，检查原工作台与新工作台的窗口与 journal。关闭并重新启动应用后，分别从最近列表选择文件和文件夹。用原始字节比较验证 BOM、Emoji、CRLF 文件未被打开操作改写。

## 平台与覆盖边界

- Windows 完整 `bash init.sh` 通过，Flutter 2,304 项通过、5 项跳过。Rust 格式、Flutter 静态分析与仓库 harness 通过。GitNexus 提交前分析覆盖 11 个文件、45 个已有图谱符号和 3 条执行流程，风险为 Medium。
- 固定版编译产物在 Windows 和 WSL2 Linux 各执行 84 项路由判断，覆盖 Windows、Linux、macOS 的对话框、最近项、设置值与显式覆盖。该夹具执行实际策略方法，原生窗口由 Alula 发布构建另行验证。
- Windows 发布构建启动文件窗和文件夹窗，确认两窗分别写入自己的会话日志并更新共享最近记录。关闭空白源窗后，两窗继续存活。覆盖的是原生启动和资源加载，Windows 原生键鼠对话框的端到端复验仍待完成。
- WSL2 Linux 使用 Xvfb、Xfwm4 与 xdotool 执行 6 个原生检查点。取消、空窗复用、单文件窗切到目录、配置新开目录窗、关闭源窗后子窗存活、重启后回开两类最近项目均通过。关闭窗口时出现 Flutter embedder 隐式视图移除告警，进程正常退出。原生文件新开策略另有工作台夹具和 Windows 发布构建启动证据。
- Windows 用 `tools/mem-probe` 对三个同时存活的 Release 进程执行 `mem-probe tree --pid <PID>`。单次 Private Bytes 为主空窗 211.2 MiB、单文件窗 268.5 MiB、文件夹窗 229.3 MiB。仓库[空窗基线](../../baselines/2026-10-26/alula-w2-empty.md)的稳态中位数为 189.9 MiB，提供历史量级参照。独立窗口每个拥有一个完整工作台进程。
- macOS 实机窗口、Dock/Finder、系统文件关联和物理 Linux 显示保留复测。跨进程发现并聚焦已有目标目录仍待实现。多根 `.code-workspace`、配置 UI 和全量窗口热退出恢复各由相关后续验收覆盖。
