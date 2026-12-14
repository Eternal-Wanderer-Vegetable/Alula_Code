# parity-lng-10-project · 配置项目与推断项目

关联 #427、P08 / feat-030、LNG-10。固定 Code-OSS 提交为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，随附 TypeScript 6.0.3。工作台使用同一根的原生 `projectInfo` 和 `reloadProjects` 查询并重载。由 tsserver 解析 tsconfig、jsconfig、继承、项目引用、包含和排除规则以及路径映射。工作台向当前根发送固定版默认选项与 `js/ts.implicitProjectConfig.*` 设置。工作区设置刷新时原会话继续服务。[上游命令贡献](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/package.json#L2831) · [配置跳转与推断选项](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/tsconfig.ts) · [项目引用](https://www.typescriptlang.org/docs/handbook/project-references.html)

| 夹具 | Windows x64 预期与实测 |
|---|---|
| 多根与嵌套配置 | 两个根有不同的真实 Node PID。`左边😀/packages/app/入口.ts` 属于内层 tsconfig，外层使用项目引用。引用 `@library` 经继承的 paths 跳到同根库的 `index.ts` |
| 排除与推断 | `excluded.ts` 被内层配置排除，归入推断项目；右根 `src/managed.js` 属于 jsconfig，`松散.js` 归入推断项目。右根的推断 checkJs 开启时返回 TS2339，关闭时清空 |
| 重载前后 | 修改、删除并重建内层配置后逐次重载，打开文件在配置项目与推断项目之间切换。未保存的 `未保存😀` 字面量始终从同一 Rust 文档返回。右根 PID 与代次保持稳定，右根迹线没有重载请求 |
| 错误反馈 | 无效选项返回原生 TS5023，包含配置文件和一基 UTF-16 行列。读取普通事件后仍能读取该诊断快照。工作台重载后显示错误，通知操作打开配置并定位到该选项 |
| 项目命令 | 工作台从 TS 文件打开实际所属的内层 tsconfig，从无配置 JS 显示推断项目说明并打开待保存的 jsconfig 模板。工作区 checkJs 在真实工作台生效，同时通过 #426 的崩溃恢复和重启回归 |

## 复测

```sh
python scripts/install_tsserver.py --verify
cargo test -p editor-core --test p08_tsserver -- --ignored --nocapture
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_10_project_workbench_test.dart test/parity_lng_10_tsserver_workbench_test.dart test/parity_lng_05_language_process_workbench_test.dart test/parity_cfg_07_configuration_reload_test.dart test/core_sync_test.dart)
bash init.sh
```

[两个真实项目根与路径映射](../../../crates/editor-core/tests/p08_tsserver.rs) · [工作台命令夹具](../../../app/test/parity_lng_10_project_workbench_test.dart) · [工作台项目入口](../../../app/lib/workbench/workbench_typescript_projects.dart)

ABI 90 按会话保存最近 32 个配置的最新诊断，总预算 256 KiB。普通事件的消费独立于这份快照。工作台在跳转与重载命令期间等待原生响应，等待上限为八秒。配置重载读取磁盘上的配置，未保存的源文档继续由 Rust 同步。重建配置时，原生文件监视器可以在重载回包后更新项目归属。夹具等待归属更新并核对已打开的文档。测试的 TS5023 位于第 3 行第 5 列。

Windows 两根原生夹具以 0.25 秒间隔采样，Private Bytes 峰值 784.2 MiB，结束时 0 个进程。包含两个 Node 进程和对配置项目的多次重建。此前单根生命周期夹具的原始采样间隔为 1 秒，峰值 46.8 MiB。空工作台 Release 基线为 204.7 MiB，三个运行场景的负载不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) · 本地记录 `E:/temp/alula-427-memory-final.json`、`E:/temp/alula-427-native-final.log`、`E:/temp/alula-427-flutter-regression.log`。

Linux 的原生及工作台夹具随 CI 执行。macOS 原生协议、两平台桌面手测、ARM64 本机实测及同场景 Release 内存待补。
