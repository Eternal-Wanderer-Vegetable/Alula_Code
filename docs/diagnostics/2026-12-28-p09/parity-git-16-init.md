# #702 · 在所选目录初始化仓库并立即发现

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3，Node v24.22.1。固定参考为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git)。`$ref` 指向该提交的独立检出。仅在隔离的临时用户目录和本地仓库执行。

## 固定版入口、预期与观测

[对照夹具](../../../tools/vscode-parity/fixtures/git-16/init.cjs)执行固定版 CommandCenter.init、Git.init、Model.openRepository 与状态解析方法，配合隔离 Git 工作树。选择框、工作台服务、信任、SCM 登记及旧版本号由夹具提供。权限错误在参考端以注入复现。

| 固定版位置 | 预期与实测 |
| --- | --- |
| extensions/git/package.json 97–101、1237–1238、4313–4345，package.nls.json 408、416 | git.init 通过面板进入。Git 已启用且可用时，单根欢迎入口传 true，多根不传参数。空窗口通过命令面板选择文件夹。 |
| src/commands.ts 1113–1214 | true 且恰有一根时直接初始化。其他有根窗口先选择工作区文件夹或另选目录。无根时直接选目录。选取主目录或其上级会确认。取消两种选择或取消确认均不写。已有仓库可重初始化而保留分支，父仓内可以直接创建嵌套仓库。 |
| src/commands.ts 651–652、1180–1184，src/git.ts 434–442，package.json 3360、3402 | git.defaultBranchName 默认 main，git.branchWhitespaceChar 默认连字符。规整分支名，非空且版本不低于 2.28 时传 -b，空配置或旧版本交由 Git 选择。实测非法名称 x?y 被 Git 拒绝，但留下部分 .git。 |
| src/model.ts 600–705、1114–1147，src/commands.ts 5656–5669、5689–5703 | 工作区目录直接登记 SCM 并排队刷新。外部目录可打开、新开窗口，已有工作区时还可添加。关闭提示回到模型的仓库发现策略。信任、已关闭和忽略设置会影响登记。权限错误可查看 Git 输出。 |

## Alula 实现与复测

- [命令与欢迎入口](../../../app/lib/workbench/workbench_page.dart)联动 Git 可用性和初始化状态。[工作台](../../../app/lib/workbench/workbench_git_init.dart)提供工作区选择、路径输入和主目录确认。选择时保留工作区身份，写入前检查信任、启用状态与占用。初始化完成后通过原有手动打开流程激活 SCM。外部目录可选择仅在 SCM 中打开、打开文件夹、新窗口或添加到当前工作区。
- [Git 客户端](../../../app/lib/git/git_init.dart)复用分支命名规则，限制版本、名称和参数。成功后复读仓库根、无提交状态、分支与未跟踪文件，遵守状态条数上限。创建后复读失败明确提示已创建，不能直接重放。输出仅记命令和脱敏诊断。
- [Rust 执行器](../../../crates/editor-git/src/runner/init.rs)核对物理目录、已有 .git、父目录、裸仓与重定向环境。在所选目录内的临时目录执行 Git，验证元数据和 HEAD 后再次核对目标，排他移动 .git。在 Windows 使用 MoveFileExW，在 Linux、macOS 使用已锁版本的 rustix。异常、取消和目标竞争均不会覆盖已有 .git。

```powershell
node tools/vscode-parity/fixtures/git-16/init.cjs $ref
cargo test -p editor-git --lib --test init --test runner
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_git_16_init_test.dart test/parity_git_16_init_ui_test.dart
Pop-Location
```

| 证据 | Windows 实测 |
| --- | --- |
| [Rust 实仓](../../../crates/editor-git/tests/init.rs) | 初始化、重复执行、父仓、非法参数、并发创建、超时和取消。含库和执行器测试共 54 项通过。 |
| [Git 客户端](../../../app/test/parity_git_16_init_test.dart) | 11 项通过，含分支规整、中文路径、实际未跟踪文件、限额、旧版本号、权限注入、损坏的 .git、裸仓与复读失败。 |
| [工作台](../../../app/test/parity_git_16_init_ui_test.dart) | 9 项通过，涵盖空窗口、单根直达、多根取消和只初始化第二根、其他目录的打开选择、已有仓库和父仓拦截、非法名称及禁用 Git。新窗口验证到启动器收到的目录。 |

## Windows 桌面实测

在临时用户配置启用工作区信任豁免，仅作用于测试进程。关闭 git.autoRepositoryDetection、git.autorefresh 和 git.autofetch。设置初始分支为 `--topic/起点 one`，空格替换为下划线。使用 Windows 窗口消息操作带截图入口的 Release，导出 Flutter 层画面，使用独立 Git 命令读回。

1. [初始目录](git-init/before.json)含中文、表情和两个既有文件。单击 [SCM 欢迎页](git-init/scm.png)的初始化按钮，[立即显示](git-init/initialized.png)一个仓库和两条未跟踪记录。[读回](git-init/initialized.json)根为选定目录，符号 HEAD 指向 refs/heads/topic/起点_one，rev-parse --verify -q HEAD 退出 1，索引为空。
2. 通过命令面板[选择同一根](git-init/againpicker.png)，[拒绝重初始化](git-init/existing.png)，[配置摘要未变](git-init/existing.json)。再[选择子目录](git-init/sub.png)，[提示父仓库](git-init/nested.png)，[未生成嵌套仓库](git-init/nested.json)。
3. 仅在同批临时[测试目录](git-init/readonlypath.png)拒绝当前账户创建子目录，验证实际系统调用被拒绝后点击初始化。工作台[提示权限不足](git-init/denied.png)，[读回](git-init/denied.json)无新增 .git，三个文件仍保留原有 BOM、表情及 CRLF。撤销拒绝后[重新创建目录成功](git-init/permission.json)。访问规则与同级初始目录相同，Windows 标记自动继承，因此原始权限描述字符串不完全相同。

标准版、截图版和 app/native 的核心库与 Askpass 程序 SHA-256 分别一致。[标准 Release 空窗采样](git-init/702-after.json)每秒一次，共 30 次。进程树私有字节峰值 233.2 MiB，尾段中位数 218.1 MiB，比[上项](git-interrupt/701-after.json)高 5.0 MiB，比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 38.9 MiB。单次空窗采样不能推断初始化过程的开销。

Flutter 定向回归 140 项通过。首次全量运行中，LNG-09 格式化测试删除临时目录遇到 Windows 文件占用错误 32。未改动该测试，单独重跑此文件 2 项通过，再跑全部验证。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 424 项通过、31 项忽略，Clippy 零警告，Flutter 4,047 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 36 个文件、61 个符号、4 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 为避免误写已有仓库，本票主动拦截已存在、父仓、损坏元数据和无效分支名。拒绝重定向路径，初始化时禁用模板目录以免引入自定义钩子。固定版会重初始化或直接建嵌套仓库。工作台沿用路径输入框及本地工作区信任策略，分支设置按所选路径解析，主目录保护按实际路径边界判断。
- 固定版使用 TypeScript 夹具，没有启动完整上游桌面。旧版 Git 使用模拟版本号，未实装。未验证 Linux、macOS 桌面、远程工作区、自定义模板迁移和新窗口启动后的独立进程状态。
