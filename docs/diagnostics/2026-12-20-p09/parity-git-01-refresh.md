# parity-git-01-refresh · 仓库状态与刷新（#617）

2026-12-20，基于 main `c3f792ab`。延续 [#616 的工作树选择](parity-git-01-repos.md)。Windows x64，Git 2.56.0.windows.3，Flutter 3.50.3。固定版为 Code - OSS 1.145.0 开发快照 `4bda7217`。两端分别使用隔离的临时工作树、用户配置和本地提交，无远端操作。

## 入口、配置与预期

| 固定版依据 | Alula 映射及复测预期 |
| --- | --- |
| [git.refresh](../2026-10-27-p00/atomic-contributions.json#L1357396) · [命令面板](../2026-10-27-p00/atomic-contributions.json#L1401401) · [源代码管理标题](../2026-10-27-p00/atomic-contributions.json#L1440480) · [命令处理](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/commands.ts#L808-L811) | 从命令面板或 SCM 刷新按钮读取当前仓库。首次校验已找到物理根但状态仍在读取时，允许手动刷新替换旧读。关闭自动刷新后手动入口仍有效。 |
| [git.autorefresh](../2026-10-27-p00/atomic-contributions.json#L1504507) · [工作树和元数据](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L931-L955) · [锁文件排除](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L473-L501) | 窗口设置默认 true。文件变化、索引、HEAD、refs 和 packed-refs 等事件按物理根合并。排除临时锁和 Watchman cookie。关闭设置时清理自动队列、取消后台读取并释放额外监听。 |
| [空闲和焦点](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L3339-L3387) · [刷新与状态](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L1175-L1183) · [NUL 分隔](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/git.ts#L2830-L2856) | [读取实现](../../../app/lib/git/git_cli.dart) 在 status 前后校验分支和 HEAD，遇到切换最多重读一次。初次提交前 HEAD 为空，分离时分支显示 HEAD。沿用 porcelain v1 -z 的 XY 两列和重命名目标、原路径的顺序。 |

## 复测步骤与 Windows 结果

两端分别执行 `git init -b initial`。仅测试配置关闭信任提示，关闭自动拉取，显式设置 git.autorefresh 为 true。创建 `-中文 👩‍💻 é.txt`，包含前导短横、空格、ZWJ、组合重音。内容依次为 UTF-8 BOM、e、U+0301、空格、👩‍💻 和 CRLF。使用临时身份、关闭提交签名及 autocrlf。路径参数放在 `--` 之后。只在一次性夹具中执行下列复位操作。

固定版以本地开发扩展读取内置 Git API v1 的 HEAD、indexChanges、workingTreeChanges、untrackedChanges 和变化次数。窗口记录为失焦，自动事件等候期间状态未更新。每步至多等 9 秒，未变化时调用 git.refresh 并另记 Manual 行。Alula 使用 Windows Release 单独测试入口，挂载 WorkbenchPage，外部 Git 操作后从 GitChangesList 和命令上下文读取。普通入口另行构建用于内存采样。完整结果见 [两端读数、文件及构建 SHA-256](refresh-observations.json)。

| 动作 | 固定版实际值（失焦时取手动刷新结果） | Alula 自动或手动结果 | 版本 |
| --- | --- | --- | --- |
| 打开尚无提交的仓库 | initial，未跟踪 7，空 HEAD | initial，`??`，空 HEAD | 1 |
| 外部 add | 索引新增 1 | `A ` | 2 |
| 首次 commit | 两组清空，HEAD 为 f44a1faf | 两列清空，HEAD 为 c728b7a3 | 3 |
| mv 到 `新 名字 😀.txt` | 索引重命名 3，原名和新名完整 | `R `，现名与原名均保留 | 4 |
| reset --hard HEAD | 两组清空 | 两列清空 | 5 |
| switch -c next | next，提交不变 | next，提交不变 | 6 |
| 连续写 40 次，每次在原始内容后附不同单字节 | 工作树修改 5 | ` M`，读取到一次新版本 | 7 |
| add 后在原始内容后附 AB | 索引修改 0，工作树修改 5 | `MM`，暂存与未暂存各一项 | 8 |
| 关闭自动刷新，复位文件索引并切回 initial，等 6.9 秒 | 保持 next，变化次数 8 | 保持 next、`MM` | 8 |
| 手动刷新 | initial，工作树修改 5 | initial，` M` | 9 |
| 分离 HEAD，重新打开自动刷新 | 3 秒时仍为 initial，手动刷新后分支名为空 | 自动补读，显示 HEAD，提交不变 | 10 |
| Alula 关闭仓库，外部 add 后再等 3 秒 | 未做此步 | 关闭前的版本失效，命令不可用 | 0 |

两端提交时间不同，比较各自 HEAD 与本仓库的 rev-parse 结果及后续稳定性。初次 Alula 夹具在行尾多一个空格，核对字节时发现并修正。上表采用相同可执行文件、全新目录的重测记录。两端最终样本均为原始内容加 AB，SHA-256 为 `b8e6c919e9f0b0fdbeed10d5d209124dd2bcf99259f01299db91729ea9b0665f`。截图仅在本地诊断目录保存，JSON 包含文件名与哈希。

## 乱序、负载与释放

在 app 下运行 [flutter test test/parity_git_01_refresh_test.dart](../../../app/test/parity_git_01_refresh_test.dart)。四个用例分别覆盖以下行为。

- 控制两个仓库的异步返回顺序。A 的版本 2 先完成，版本 1 迟到不覆盖。B 从版本 1 独立起步。读前 500 次通知与读中 500 次通知只新增两次读取。禁用时取消在途自动请求，手动仍可读。删除并重新打开同一路径，旧结果丢弃。
- 双根文件初始未跟踪。右仓库外部 add 后，右侧资源管理器标记 U 变为 A，左侧活动分支和版本不变。
- 真实链接工作树从外部 Git 目录接收切换分支事件。移除后额外监听数归零，再切换不产生发布。
- 在真实工作台验证表中 HEAD、路径、两列、关闭自动刷新、手动入口及重新开启。修复慢查询回归时保留 [GIT-20](../../../app/test/parity_git_20_runner_test.dart) 原断言，首次读未完成也可刷新并回收子进程。SRC-08 的扩展未跟踪文件查询仍独立进行，Git 执行层中断时保留上次可用路径，不把失败发布为空范围。

[状态存储](../../../app/lib/git/git_status_store.dart) 归窗口所有。最多 64 个打开根，每根保留一个当前版本号和一个快照槽。缓存合计最多 50,000 项，超预算清退整份快照，活动面板单独保有完整结果，读取受原生输出上限约束。自动队列按根去重，后台串行读取，已有工作区监听批次约 600 ms，再合并 400 ms。工作区外的根和链接元数据最多每仓四个附加 WorkspaceWatcher，关闭即停止。无常驻轮询。ABI 122 未变。

普通入口用 mem-probe 以 1 秒间隔采样空窗进程树 30 秒。Private Bytes 峰值 230.7 MiB，尾部 40% 中位 216.7 MiB。#616 为 217.1 MiB，历史空窗 189.9 MiB。单次空窗读数不说明多仓峰值和性能差异。

## 本地验证

首轮键盘测试在固定延时结束时尚未挂载更改列表。改用已有的有界等待，先确认临时工作树文件出现，再确认 SCM 的 beta 行，保留 Space、Enter、多选、索引与磁盘字节断言。HTML 重命名测试曾在删除临时目录时遇到 Windows 文件占用，未改动其实现。两项单跑通过后重新执行完整门禁。

最终 cargo fmt --check、构建核心、cargo test --workspace、Clippy 全目标、flutter analyze 和 bash init.sh 通过。Rust 294 通过、31 忽略。核对全部 533 个 Flutter 文件，串行组 124 通过，语言服务组并发 3 通过 64 项，其余 5 组并发 6 分别通过 587、746、715、499、657 项，共 3,392 通过、13 跳过。GitNexus 预分析提示刷新、工作区事件与 GitCli 为高风险，按调用点复核取消、切换、编辑器和搜索路径。

## 差异和未验证项

固定版窗口失焦时等待用户返回，源码还包括空闲、仓库过大检查以及 5 秒节流。Alula 在后台也合并事件并刷新，重新启用时会主动补读，允许替换正在进行的状态读取。固定版前台自动刷新时序、超大仓库、真实多端并发、IME、同字体和 DPI 的像素误差、跨视图撤销与选区、磁盘满及强杀恢复、Linux/macOS 实机均未验证。Windows 构建有临时路径增量构建和可选媒体包提示，未测媒体播放。托管 CI 以 PR 当前提交为准。
