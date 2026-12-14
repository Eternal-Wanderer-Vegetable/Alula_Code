# parity-lng-10-tsversion · TypeScript SDK 选择与回退

关联 #428、P08 / feat-030、LNG-10。依据固定 Code-OSS 提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的版本选择命令、工作区信任、提示和语言状态。用户设置用于确定默认 SDK，工作区的 `js/ts.tsdk.path`、旧版 `typescript.tsdk` 和 `node_modules/typescript/lib` 提供工作区候选。选择及提示偏好保存在当前档案的工作区和根记录中。状态栏从实际已连接的服务读取版本，悬停显示服务器脚本路径。[版本选择和信任](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/tsServer/versionManager.ts) · [SDK 发现](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/tsServer/versionProvider.electron.ts) · [语言状态](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/ui/versionStatus.ts)

ABI 91 启动已选择的脚本后，通过 tsserver 原生 `status` 核对实际版本和包元数据。所有 SDK 使用随附 Node.js。切换时释放旧根会话，由 Rust 文档恢复打开的资源并重建项目。旧版 SDK 的 `reloadProjects` 通过后续同一队列的 `projectInfo` 确认。SDK 在五秒内未报告版本或启动异常时，回收该子进程并启用随附 SDK。

| 夹具 | Windows x64 预期与实测 |
|---|---|
| 两个实际 SDK | 随附 `6.0.3` 使用 `app/native/tsserver/typescript/lib/tsserver.js`；工作区夹具 `5.3.3` 使用 `app/native/tsserver-test-sdk/lib/tsserver.js`。原生状态回包与路径核对相符。相同配置的 `module: Preserve` 在 6.0.3 可用，在 5.3.3 返回 TS6046 |
| 提示、取消及重开 | 工作台打开后启用工作区提示设置，已有会话显示提示。取消提示或版本选择器后服务 PID 保持稳定；状态栏选择工作区版本后，PID、展示版本和实际启动脚本更新。在 5.3.3 上重载项目返回成功，重开同一工作区仍选择 5.3.3 |
| 信任和工作区隔离 | 切至未信任的另一根时原根进程已退出，另一根的状态栏与进程快照保持空。命令提供管理信任入口。授权并重开后启动随附版本 |
| 无效路径与启动失败 | 无效路径在选择器中标为无法读取。一个元数据有效、启动立即退出的 SDK 触发通知，状态恢复到真实 6.0.3。原生夹具核对失败后该根无子进程，工作台关窗后回退服务也已退出 |

[TypeScript 5.3.3](https://github.com/microsoft/TypeScript/releases/tag/v5.3.3) · [TypeScript 5.4 中引入 Preserve](https://www.typescriptlang.org/docs/handbook/release-notes/typescript-5-4.html#support-for-require-calls-in---moduleresolution-bundler-and---module-preserve) · [历史 SDK 校验和夹具入口](../../../scripts/install_tsserver_test_sdk.py)

## 复测

```sh
python scripts/install_tsserver.py
python scripts/install_tsserver_test_sdk.py
cargo test -p editor-core --test p08_tsserver -- --ignored --nocapture
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_10_tsversion_workbench_test.dart test/parity_lng_10_tsserver_workbench_test.dart test/parity_lng_10_project_workbench_test.dart test/status_bar_focus_test.dart test/parity_cfg_17_workspace_trust_test.dart test/parity_cfg_17_manage_workspace_trust_test.dart test/core_sync_test.dart)
bash init.sh
```

[原生 SDK 和失败启动夹具](../../../crates/editor-core/tests/p08_tsserver.rs) · [工作台选择与重开夹具](../../../app/test/parity_lng_10_tsversion_workbench_test.dart) · [版本选择入口](../../../app/lib/workbench/workbench_typescript_sdk.dart)

Windows 原生 SDK 切换夹具以 0.25 秒间隔采样，Private Bytes 峰值 165.8 MiB，结束时进程快照为空。空工作台 Release 基线为 204.7 MiB，负载与本夹具不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) · 本地记录 `E:/temp/alula-428-native-target.log`、`E:/temp/alula-428-flutter-regression.log`、`E:/temp/alula-428-memory-final.json`。

Linux 的原生和工作台夹具随 CI 执行。macOS 桌面手测、ARM64 本机实测、扩展贡献的预览 SDK 和同场景 Release 内存待补。
