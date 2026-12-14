# parity-lng-10-ts · 随附 TypeScript 与原生会话

关联 #426、P08 / feat-030、LNG-10。固定 Code-OSS 提交为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e)。按上游扩展锁文件使用 TypeScript 6.0.3（Apache-2.0），保留 LICENSE 和第三方声明。独立进程使用同一提交 `.nvmrc` 的 Node.js 24.22.1，随包保留 Node.js LICENSE 及其内含第三方许可。上游运行在 Electron 43.8.3 的 Node.js 24.22.0 上。Alula 的发布任务固定下载地址，以官方 Node.js SHA-256 和 TypeScript npm SHA-512 校验归档。[TypeScript 扩展锁](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/package-lock.json#L918) · [上游 Node.js 固定版本](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/.nvmrc) · [Node.js 发布与许可](https://nodejs.org/en/blog/release/v24.22.1) · [Electron 43.8.3](https://releases.electronjs.org/release/v43.8.3)

ABI 89 为可信工作区内已打开的 JS、JSX、TS、TSX 按需连接。每个窗口和工作区根有独立会话，同根文档共享进程。Rust 发送换行结尾的 tsserver JSON，按 `Content-Length` 读取响应和事件。编辑位置以 UTF-16 转换为一基行列，文档版本与进程代次限定响应。窗口使用上游的 `typescript.restartTsServer` 和 `typescript.openTsServerLog` 命令入口。日志保留协议元数据。[上游 tsserver 启动](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/tsServer/serverProcess.electron.ts) · [原生协议说明](https://github.com/microsoft/TypeScript/wiki/Standalone-Server-%28tsserver%29) · [上游命令贡献](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/package.json#L2858)

| 夹具 | Windows x64 预期与实测 |
|---|---|
| 归档与许可 | 从发布清单装配两个固定版本，Windows 测试 ZIP 解包后核对 Node.js、TypeScript、脚本和许可文件 |
| 原生打开、编辑与关闭 | Unicode 路径下打开四种语言，Rust 编辑含 BOM、代理对和 CRLF 的同一行。真实 `quickinfo` 从 `const value: 1` 更新为未保存的新字面量类型。关闭一份文档后，同根会话仍在，协议迹线出现 `close` |
| 请求、事件和取消 | 响应的 `request_seq` 与请求一致。`geterr` 原生取消标记与 `requestCompleted` 事件使用同一个请求号，已取消结果不会交给调用方 |
| 按需启动和崩溃恢复 | 工作台只打开 TXT 时进程快照为空。打开 TS 后启动一个服务根进程。终止实际 Node 子进程后，订阅收到退出，服务换 PID 与代次并从 Rust 恢复未保存文本 |
| 重启、日志和退出 | 工作台重启命令再次换 PID，并保留未保存文本。日志入口打开只读编辑器并显示实际 `quickinfo` 序号记录。卸载工作台后，进程监督器里该工作区的全部进程消失 |

## 复测

```sh
python scripts/install_tsserver.py
python scripts/install_tsserver.py --verify
cargo test -p editor-core --test p08_tsserver -- --ignored --nocapture
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_10_tsserver_workbench_test.dart)
bash init.sh
```

[运行时与归档摘要锁](../../../scripts/tsserver-runtime.lock.json) · [原生端到端夹具](../../../crates/editor-core/tests/p08_tsserver.rs) · [Workbench 端到端夹具](../../../app/test/parity_lng_10_tsserver_workbench_test.dart)

原生夹具实例的取消请求号为 11，收到 `requestCompleted` 事件的 `body.request_seq=11`，恢复后代次从 1 变为 2。Windows 原生夹具由 mem-probe 以 0.25 秒间隔观察，Private Bytes 峰值 46.8 MiB，结束时 0 个进程。空工作台 Release 基线峰值为 204.7 MiB，夹具与基线属于不同运行场景。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) · 本地记录 `E:/temp/alula-426-native-test.log`、`E:/temp/alula-426-flutter-target.log`、`E:/temp/alula-426-memory.json`。

每根最多 128 份打开文档，每份镜像最多 256 Ki UTF-16 单元。每会话最多 32 个在途请求，写队列为 16 项，帧上限 2 MiB，事件缓存上限 1 MiB，保留最近 128 条协议元数据。崩溃后的自动重试每次工作区打开期间最多一次，可手动重启。Windows 和 Linux 的 Rust CI 执行原生夹具，Linux 的 Flutter CI 执行工作台夹具。macOS 发布任务验证归档中的运行时。macOS 原生协议、Linux 和 macOS 的桌面手测、ARM64 本机实测与同场景 Release 内存待补。tsconfig/jsconfig、版本选择、类型获取及后续编辑能力见 P08 后续子票。
