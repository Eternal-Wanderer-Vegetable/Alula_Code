# parity-lng-14-remote · 远程 JSON schema 下载与缓存

关联 #445、P08 / feat-030 和 LNG-14。固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的 JSON 客户端和 Node 缓存，语言服务沿用锁定的 `vscode-json-languageservice 6.0.0-next.4`。

| 固定版入口 | Alula 行为 |
|---|---|
| 下载开关、工作区信任、域名规则和显式关联 | 从资源有效设置读取 `json.schemaDownload.enable` 与 `json.schemaDownload.trustedDomains`。网络请求和缓存读取均经过授权。支持回环、通配子域、协议和路径前缀边界、`json.schemas` 显式 URL，以及随附服务内置的 schema。重定向最多五跳并逐跳检查。关闭下载后 Problems 隐藏架构加载诊断 |
| 请求和相对引用 | JSON 工作区服务使用 Node HTTP/HTTPS，沿用默认 TLS 证书验证，读取 `http.proxy`、`http.proxySupport` 和环境代理。重定向后的相对引用使用实际响应 URL。未信任、超时、断网、HTTP 错误或内容损坏通过 schema 诊断报告 |
| ETag、SchemaStore、清除缓存 | 有 ETag 的响应存入当前 Profile 的缓存。普通地址重新获取时发条件请求，304 复用内容，200 更新缓存。两处 SchemaStore 域名保留 48 小时新鲜窗口。JSON 清理架构缓存命令更换缓存代次并刷新各窗口中打开的文档 |
| 资源和生命周期 | 每个响应至多 1 MiB，每个 Profile 64 个固定槽。架构句柄及重定向基址达到 128 个 URL 后在下一操作轮换；并发下载上限为 16，余项在同一有界队列等待。发出的请求总时限 5 秒。关闭根或替换设置时取消旧下载和缓存监听。缓存读取失败可重新获取 |

[固定版远程入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/json-language-features/client/src/jsonClient.ts#L405) · [固定版域名匹配](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/json-language-features/client/src/utils/urlMatch.ts) · [固定版缓存重验](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/json-language-features/client/src/node/jsonClientMain.ts#L96)

| N.2 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 受控 HTTP 首次、重复与更新 | 首次收到 302 与 200，并发同 URL 合并。重复收到带 `If-None-Match: "v1"` 的请求并返回 304。版本更新时同一验证头返回 200 和新内容。头仅发送给缓存记录的最终 URL |
| 受控信任与离线 | 关闭下载、受限工作区和非信任目标无新请求。验证域界、路径界及重定向检查。关停测试端口、暂扣响应、404、损坏响应和超限响应分别返回有界失败。关闭适配器中断暂扣请求，服务端观察到连接断开。破损槽和旧代次重验为缓存未命中 |
| 工作台设置、诊断及保存 | 暂扣重定向响应期间仍可编辑 Rust 缓冲并保存，磁盘字节保留 Emoji、BOM 和 CRLF。切换资源下载设置后无旧诊断发布。重新启用后相对引用产生 `remote-ok` 诊断。再次启用发送两个 ETag，根 schema 返回 304，引用返回更新并将诊断更新为 `remote-new`。清理后三个请求均无条件头，关闭工作台后 JSON 工作区服务回到 idle |
| 公开外部 schema | Windows 随附 Node 24.22.1 通过实际下载器读取 JSON Schema 2020-12 元架构。收到 2452 字节，包含七个顶层 `allOf` 引用。原生 JSON 服务对夹具中的 `"type": 42` 在第 3 行第 11 列报枚举诊断。[实际 URL](https://json-schema.org/draft/2020-12/schema) |
| 内存和进程 | 128 个候选可排队完成，下载峰值为 16，轮换后第 129 个 URL 可加载，磁盘槽不超过 64。`mem-probe` 以 0.25 秒间隔采样 Node 测试运行器和受控 HTTP 夹具。Private Bytes 峰值 96.8 MiB，结束时观察到零进程。最新 Windows 空工作台 Release 基线为 204.7 MiB，采样范围与负载不同。[基线](../../baselines/2026-10-26/alula-w2-empty.md) |

## 复测

```sh
python scripts/install_tsserver.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
node --test scripts/html-language-server/json_remote_schema.test.mjs
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_14_remote_workbench_test.dart test/parity_lng_14_json_workbench_test.dart)
bash init.sh
```

Windows 受控 HTTP 请求、工作台请求与诊断、公开 schema 下载及协议响应与生命周期采样见 `E:/temp/alula-445-http-tests.log`、`E:/temp/alula-445-remote-widget-final.log`、`E:/temp/alula-445-public-schema.log`、`E:/temp/alula-445-public-lsp.log` 和 `E:/temp/alula-445-memory.json`。主 CI 在 Windows 和 Linux 跑受控 HTTP，Linux 跑工作台夹具。实际企业代理、macOS 桌面、ARM64 实机和同负载 Release 内存待复验。公开地址独立采样，CI 使用本机受控服务。

[受控 HTTP 夹具](../../../scripts/html-language-server/json_remote_schema.test.mjs) · [工作台夹具](../../../app/test/parity_lng_14_remote_workbench_test.dart)
