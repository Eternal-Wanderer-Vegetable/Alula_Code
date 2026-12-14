# parity-lng-10-ata · JavaScript 自动获取类型

关联 #430、P08 / feat-030 和 LNG-10。固定 Code-OSS 提交为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。桌面语义服务默认启用 `js/ts.tsserver.automaticTypeAcquisition.enabled`。工作台保留旧关闭项 `typescript.disableAutomaticTypeAcquisition` 和旧 npm 路径项 `typescript.npm`。当新开关有显式值时，它优先于旧开关。npm 路径遵循固定版 machine 范围。[默认设置与范围](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/package.json#L2392) · [设置读取与兼容](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/configuration/configuration.ts#L207) · [启动参数](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/tsServer/spawner.ts#L191)

ABI 93 将设置随根服务传入。可信根使用已选择的 TypeScript SDK 和随附 Node.js。默认 npm 由该 SDK 按平台发现，可以用机器配置提供绝对路径。安装器使用原生 TypeScript 的依赖发现、`jsconfig.json` 的 `typeAcquisition` 选项和 SDK 主次版本的用户缓存。TypeScript 发起 npm 安装时禁用包脚本。重新配置会回收旧根服务和子进程，SDK 发布已缓存或新获取的类型时触发一次 Problems 刷新。[查找和排除依赖](https://github.com/microsoft/TypeScript/blob/v6.0.3/src/jsTyping/jsTyping.ts) · [版本化用户缓存](https://github.com/microsoft/TypeScript/blob/v6.0.3/src/tsserver/nodeServer.ts#L619) · [npm 安装器](https://github.com/microsoft/TypeScript/blob/v6.0.3/src/typingsInstaller/nodeTypingsInstaller.ts#L97) · [项目设置](https://www.typescriptlang.org/tsconfig/typeAcquisition.html)

| 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 默认推断 JS 工程 | 从 `package.json` 与 JS 导入发现包。受控 npm 收到 `types-registry@latest` 和 `@types/alula-example@ts6.0`，实测悬停显示夹具的字面量类型。安装完成信号到达 |
| 显式 include / exclude | `jsconfig.json` 排除本来可发现的包，并显式加入第二个包。受控 npm 仅获取第二个包，其全局类型在真实服务中可见 |
| 关闭与恢复设置 | 项目关闭设置阻止获取该项目的类型，产品关闭开关优先于项目启用。Flutter 工作台验证新旧设置优先级、默认启用、按根替换服务，以及机器范围的 npm 配置 |
| 缓存复用 | 使用同一 SDK 版本和用户缓存重启根服务，类型在真实 tsserver 中保持可见，测试未观察到第二次对应的 `@types` 安装 |
| 离线、工具缺失及拒绝访问 | 受控工具分别返回 `ENOTCACHED`、`EACCES`，并单独移除 npm 可执行路径。真实服务发布空类型集合，保留未解析导入并继续响应 JS 请求。该 SDK 的初始化失败详情留在安装器日志 |
| 项目关闭 | 安装中关闭根后，核对 tsserver、类型安装器和受控 npm 的 PID 均已退出。资源采样见下文 |

## 复测

```sh
python scripts/install_tsserver.py
python scripts/install_tsserver_test_sdk.py
cargo test -p editor-core --test p08_tsserver -- --ignored --nocapture
bash scripts/build_core.sh
(cd app && npm_config_offline=true flutter test --no-pub test/parity_lng_10_ata_workbench_test.dart test/parity_lng_10_tsdiag_workbench_test.dart test/parity_lng_10_project_workbench_test.dart test/parity_lng_10_tsserver_workbench_test.dart test/parity_lng_10_tsversion_workbench_test.dart)
npm_config_offline=true bash init.sh
```

[真实 tsserver 与受控 npm 夹具](../../../crates/editor-core/tests/fixtures/p08_tsserver_ata.rs) · [npm 夹具实现](../../../crates/editor-core/tests/fixtures/typings-npm-fixture.cjs) · [工作台设置夹具](../../../app/test/parity_lng_10_ata_workbench_test.dart)

Windows 八场景原生夹具按 0.25 秒采样，Private Bytes 峰值 317.9 MiB，结束快照无进程。空工作台 Release 基线为 204.7 MiB，其负载和构建模式与本夹具不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) · 本地记录 `E:/temp/alula-430-native-final.log`、`E:/temp/alula-430-flutter-regression.log`、`E:/temp/alula-430-memory-final.json`。

受控夹具使用真实 TypeScript 协议和每场景独立缓存，npm 包数据由本地脚本产生。Flutter CI 关闭 npm 网络访问。真实 npm 注册表的联网下载、第三方代理、macOS 实机、ARM64 实机和同负载 Release 内存对拍未验证。
