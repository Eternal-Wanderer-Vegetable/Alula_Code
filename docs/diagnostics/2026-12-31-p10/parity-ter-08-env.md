# TER-08 · 启动目录与环境（#838）

2026-12-31，Windows 10.0.26300 x64。基于 [#925](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/925) 的 `5151548b`，已确认 #837 与 #197 均关闭。

## 映射与边界

| 固定 Code-OSS 入口 | 实现和验证 |
| --- | --- |
| [选择目录](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalEnvironment.ts#L186-L227)与[路径整理](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/common/terminalEnvironment.ts#L111-L121) | [TerminalLaunchContext](../../../app/lib/terminal/terminal_environment.dart) 按窗口、用户档案和工作区建立。使用资源 URI 选择最长匹配根，未指定则取首根。显式 cwd、profile cwd、terminal.integrated.cwd、根、用户目录依次优先。相对设置依根拼接，空窗回用户目录，Windows 盘符大写，去除成对外引号。异步检查目录存在性。 |
| [变量](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/configurationResolver/common/variableResolver.ts#L167-L196)与[按平台合并](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalEnvironment.ts#L23-L56) | 读取 [WorkspaceConfiguration.forResource](../../../app/lib/workbench/workspace_configuration.dart) 和 [P07 过滤](../../../app/lib/configuration/configuration_layers.dart)，每次重新发现配置。支持 env、config 标量、userHome、workspaceFolder 及其命名根、workspaceRoot、workspaceFolderBasename、路径分隔符和常用文件变量。按元素展开后再[转义 Windows 参数](../../../app/lib/terminal/terminal_profile_menu.dart)。同名命名根不猜测。 |
| [基础环境](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalProcessManager.ts#L478-L502)与[严格模式](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/common/terminalEnvironment.ts#L244-L305) | inheritEnv 打开时使用传入的 shell 环境，未提供时使用应用环境。关闭时使用应用环境。清理[宿主内部变量](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/base/common/processes.ts#L104-L126)，依次合并 terminal.integrated.env.&lt;os&gt;、profile env、显式环境，再设置 TERM_PROGRAM、可选版本、COLORTERM 和 detectLocale。Windows 忽略名称大小写并保留首个拼写。严格模式仅采用请求给定的非 null 值，不展开其中的变量，无自动注入。 |
| [子进程启动](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalProcessManager.ts) | [TerminalBridge](../../../app/lib/bridge/alula_terminal.dart) 的 open 增加可选环境。[Rust](../../../crates/editor-core/src/ffi.rs) 与 [Dart](../../../app/lib/bridge/alula_core.dart) 握手 129 → 130。[JSON 入口](../../../crates/editor-core/src/ffi_terminal.rs)经[会话宿主](../../../crates/editor-core/src/terminal_host.rs)、[启动描述](../../../crates/editor-terminal/src/conpty.rs)和[监督器](../../../crates/editor-terminal/src/conpty/supervisor.rs)把完整映射传到 [CreateProcessW](../../../crates/editor-terminal/src/conpty/native.rs)。未传时保留继承路径。空映射显式提交双 NUL。 |

本次提供按需计算与可直接使用的启动接口。调用方需传入当次档案和工作区快照，在启动前后检查代次。配置文件、信任或窗口变化后应重新创建上下文。设置不会写回，诊断仅含分类和计数。目录不存在或仍含未解析占位符时阻止启动。缺失环境变量展开为空，其他未知变量在参数和环境中保留原样，无命令执行。未覆盖全部交互式变量、单语言区域码推断和远程窗口。实际面板与资源管理器消费、环境贡献和 Git 会话由后续票集成。Unix 原生环境与 PTY #826 仍未实测，未执行 #911。

## 夹具和结果

```powershell
cargo test -p editor-terminal --lib parity_ter_08_env
cargo test -p editor-core --lib ffi::terminal::
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub --reporter expanded --concurrency=5 test/parity_ter_08_env_test.dart test/parity_ter_07_profiles_test.dart test/parity_ter_07_detect_test.dart test/parity_ter_01_bridge_test.dart test/core_sync_test.dart test/text_diff_test.dart test/merge_ffi_test.dart
Pop-Location
```

[Windows 进程与跨平台输入](../../../app/test/parity_ter_08_env_test.dart) 6 项，含回归共 76 项通过。Rust 环境块 2 项、终端 FFI 3 项通过。未传环境的 [ConPTY](../../../crates/editor-terminal/tests/parity-ter-01-conpty.rs)、[流控](../../../crates/editor-terminal/tests/parity-ter-21-flow.rs)、[监督](../../../crates/editor-terminal/tests/parity-ter-21-supervise.rs)仍显式走继承路径。

| 用例 | 操作与预期 | 实测 |
| --- | --- | --- |
| parity-ter-08-env-normal | 两个 same 根，以右侧文件 URI 选择文件夹设置。带中文与空格路径，环境覆盖、空值和 null 删除 | 工作目录为右根的工作子目录。参数含完整右根、a b.txt、home 和配置数字。按键逐一比对最终环境，文件夹的窗口级环境未生效 |
| parity-ter-08-env-boundary | 空窗使用相对目录，切换信任和档案，严格模式和 Windows / POSIX 大小写 | 空窗回 home。受限工作区未注入目录、配置或环境，用户值保留，恢复后不污染旧结果。Path 与 PATH 仅 Windows 合并，strict 空映射保留为空 |
| parity-ter-08-env-failure | 双根重名、未知变量、缺失目录、非法键、超额、启动前后代次变化 | 同名根不误选。返回分类且不含敏感串。原生拒绝非法环境后相同终端标识可以重新启动，迟到的实例释放成功 |
| parity-ter-08-env-platform | Windows 真实 DLL 与 ConPTY 启动 PowerShell 和 cmd，子进程回读环境、目录和父进程标记 | PowerShell 原样回传 BOM、中文、ZWJ、肤色、组合音标、CRLF 和等号的 UTF-8 Base64，目录逐字节匹配。cmd 显式空块中 USERPROFILE 不存在。Rust 断言 UTF-16 排序、终止符、空值与拒绝歧义名称 |

变量替换每轮最多 4096 次，替换值累计和最终环境各限 96 Ki UTF-16 单元，FFI 原请求仍限 192 KiB，目录查询默认 3 秒。启动环境块在系统调用后释放，不持久化。独立运行本票测试的 [mem-probe 进程树](parity-ter-08-env-probe.json) 包含 Flutter tools 和编译器，间隔 0.25 秒，22 个样本，Private Bytes 峰值 1258.5、末端 40% 中位 1199.5 MiB，结束列表为空。与[空工作台 Release 基线](../../baselines/2026-10-26/alula-w2-empty.md)的 204.7 / 189.9 MiB 非同类测量，不能推导应用增量。

GitNexus 预检对共享 ABI 绑定和启动描述报告 CRITICAL，原生 Launch 为 HIGH。手动核对跨语言和条件编译调用，保留握手、原有空缺参数行为和所有权校验。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 471 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4162 通过、14 跳过）和 Harness 100/100。Rust 1.101.0 的 editor-terminal 和 editor-core 全目标 Clippy 通过。GitNexus 变更分析覆盖 20 个文件、102 个符号，报告 7 条路径，整体风险 HIGH。
