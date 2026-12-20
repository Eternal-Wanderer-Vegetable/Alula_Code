# parity-git-01-probe · 系统 Git 探测（#611）

2026-12-20 在 Windows x64 对照 Alula `d27fff58`、本次 Release 构建和 Code-OSS 1.145.0 开发快照。此次只核对 GIT-01 的工具探测部分。P06、仓库发现、G-P09 和阶段审查 #710 仍待完成。

## 固定版和复测方法

- [Git 配置及命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json)、[激活和提示](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/main.ts)、[路径选择](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts)。在独立用户目录运行固定提交的开发版，使用测试扩展激活内置 `vscode.git`，读取 `enabled`、`getAPI(1).git.path`、仓库数并调用 `git.refresh`。版本与候选路径从 Git 输出频道核实。第一轮子进程丢失 Git 配置空值，排除该轮。下表使用清除测试进程注入配置后的复测。
- 新建 `仓库 A😀`，单提交 main 上跟踪 `路径 A😀.txt`，内容为 UTF-8 BOM、组合字符、ZWJ Emoji 和 CRLF，提交后追加一行，不暂存。系统 Git 2.56.0.windows.3。旧版夹具只替换 `--version`，其余操作交给真实 Git。无远程读写。
- [Rust 测试和探测](../../../crates/editor-git/src/lib.rs)、[工作台测试](../../../app/test/parity_git_01_probe_test.dart)、[独立进程夹具](../../../tools/vscode-parity/fixtures/git-01/probe.py)。先运行 `bash scripts/build_core.sh`，再运行 `cargo test -p editor-git` 和 `python tools/vscode-parity/fixtures/git-01/probe.py`，最后在 app 运行 `flutter test --no-pub test/parity_git_01_probe_test.dart`。Python 用 rustc 在含空格、中文和 Emoji 的临时目录构建工具，仅在自己的进程中清除 PATH 和常见安装目录变量，验证错误分类、超时、取消及恢复。
- Windows Release 复测可将同目录的 `fixture.rs` 编译到独立目录，复制成 `old.exe`、`malformed.exe`、`slow.exe` 和 `custom.exe`。为应用进程设置 `FIXTURE_GIT` 为真实 Git 绝对路径、`PROBE_LOG` 为临时记录文件。打开上述仓库，编辑隔离用户 settings.json 中的 `git.path` 和 `git.enabled`，观察命令、SCM 与子进程。安装目录隔离只用于模拟工具不可用。

## 行为对照

| 入口或夹具 | 固定版预期与实测 | Alula 实测 |
|---|---|---|
| 默认安装或只保留 PATH | 两组均解析到系统 Git，1 个仓库，刷新成功 | Windows 常规安装优先，隔离后从 PATH 发现并返回绝对路径与版本 |
| `git.path` 字符串及数组 | 中文、空格和 Emoji 的绝对路径生效。无效单路径回退到系统 Git | 单路径实机执行，数组按顺序跳过失效项，系统回退时显示来源。沿用 machine 作用域，工作区配置不可指定程序。未受信任的根排除在候选外 |
| `git.enabled`，默认 true，resource 作用域 | false 时 API 未启用，调用刷新返回命令不存在 | 0.4.0 禁用后仍观察到 39 次 PATH 包装器调用。新版本同用例为 0。SCM 显示禁用原因，刷新不可用。Timeline、改动文件搜索与 git grep 也经统一选择 |
| Git 缺失、不可执行且无后备 | 两组均提示安装或配置 Git，刷新不可用 | SCM 区分缺失、执行或版本异常、超时，提供重新检测。失败不反复弹窗。异常工具下连续写文件 4 次，日志仅一次版本请求 |
| 模拟 Git 1.9.5 | 提示升级，1 个仓库，刷新成功 | 警告一次，仍可读取状态，低于 2.15 不传 `--no-optional-locks`。Windows 2.25/2.26 按上游条件单列升级提示，夹具验证 2.26.2 |
| `workbench.view.scm`、`git.refresh` | 命令面板要求启用、工具存在且有仓库，提供程序工具栏限定 Git，无独立默认刷新快捷键 | 复用 SCM 菜单与按钮，当前仓库就绪后启用刷新。禁用时命令仍注册但隐藏且不可执行。失败时从 SCM 手动重试 |
| 热更新与取消 | 固定版使用启用事件及启动发现逻辑 | Release 从旧版切至禁用，再切 30 秒慢工具，修改为正常工具后原 PID 消失并恢复 main 和 1 个未暂存文件。另从缺失切到错误版本输出再切正常路径，恢复成功 |
| 空窗、未保存文本 | 编辑与保存不依赖 Git | Flutter 打开无文件夹的独立文件，重试后保存成功。仓库内切换启用状态时磁盘仍为原始字节，Ctrl+S 后逐字节核对 BOM、CRLF、组合字符及 Emoji |

固定版与 Alula 在 Windows 上分别截取 1440 × 900 的窗口。依据仓库忽略规则，截图留在本地本目录。固定版为 `code-oss-git-legacy.png`、`code-oss-git-missing.png`，Alula 为 `alula-git-legacy.png`、`alula-git-missing.png`、`alula-git-unusable.png`、`alula-git-recovered.png`。界面语言、缩放及通知布局有差异。固定版的下载、升级和不再提示按钮未复刻。未作像素误差验收。

## 后台刷新回归

全量复测中，树查找用例清理临时目录遇到 Windows 错误 32，引用导航用例卸载后发现待执行的计时器。后者堆栈从 GitCli.worktreeRoot 到 Process.start。前者没有捕获占用者。对普通目录的被动刷新增加异步预检，沿真实路径查找 .git 文件或目录。只有找不到标记时才跳过仓库查询，显式刷新、环境指定 Git 目录和检测异常时仍交给 Git。保留原树查找和引用导航测试，另测嵌套目录和 .git 文件。修复后的五文件串行组 54 项通过，包含 6 个新增用例。重建 Release 后复跑取消、切换、异常输出和恢复，4 张 Alula 窗口截图的 SHA-256 与修复前一致。

## 状态与资源

- Release 两组设置切换前后分别核对，HEAD 均为 `e87607090d2f9027e986c1fbfba51b8cf69a0264`，索引树 `c60aeb6d42ce1530e068c46b2ed8aa6fd14b23c7`，工作文件 Git blob `d4c5061f767a8ebc7035ca3e9643d8a1dc35779a`。原文件仍只有工作树修改。
- ABI 118。窗口仅缓存当前配置的一次探测结果，含失败。设置变化、重试、关根和销毁使旧结果失效。跨 isolate 前分配票据，最多 32 张，取消时终止受监督进程树。单次 32 个配置候选、256 个绝对 PATH 目录、128 KiB 请求、1 KiB 标准输出和 3 秒子进程总等待预算。文件系统自身的阻塞不在进程等待计时保证内。
- `mem-probe watch` 分别启动 0.4.0、首轮构建和后台预检修复后的 Windows Release，独立空配置、空窗、30 秒、1 秒间隔。进程树 Private Bytes 峰值依次为 228.0、235.2、228.4 MiB，稳定态为 221.6、223.9、215.8 MiB。结束均仅有应用进程。[历史 W2 空窗](../../baselines/2026-10-26/alula-w2-empty.md) 为 189.9 MiB。每版只有一轮，未达到后续 200 MiB 目标，无法归因于单一改动。原始摘要和工具调用计数见 [观测记录](probe-observations.json)。

## 本地门禁

- Flutter 3.50.3 / Dart 3.14.3。最终 `cargo fmt --check`、`flutter analyze --no-pub`、`bash init.sh` 全通过。Rust 工作区 285 项通过、31 项忽略，Clippy 全目标以 -D warnings 通过，核心库与 Windows Release 构建通过。Windows 链接器打印导出库路径，打包脚本提示 AppData 链接路径和 media_kit 可选库，Release 进程实际运行成功。
- Windows 使用 Git Bash，FLUTTER_BIN 将测试按文件分组，每次使用同一 SDK 的 `flutter test --no-pub`。先串行执行文件装饰、探测、树查找、定义导航和操作通知，再执行 16 个语言服务文件，其余按排序轮转至 5 组。清单与 app/test 下全部 527 个测试文件逐项核对，3,376 项通过、13 项跳过。首次失败和共享构建目录的单独重跑占用 icu4x.dll 均未计作通过。

## 验证范围

Windows 本机运行 Rust、Dart、Flutter widget 及 Release 桌面复测。Linux 和 macOS 原生交互、真实旧版 Git、macOS 无开发工具的系统桩、跨平台错误提示和 N.2 全部故障场景仍未验证。托管 CI 单独按 PR 提交核实。通用 Git 命令的执行迁移后续跟进，当前 Rust 负责发现与版本检测。
