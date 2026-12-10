# CFG-16 从 URL 导入配置档案（#235）

固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。固定版先尝试档案内容处理器，再使用普通 GET。它从 HTTP 200 正文解析档案模板，可过滤个别资源，并报告非成功响应与无效 JSON。[解析与资源过滤](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/userDataProfile/browser/userDataProfileImportExportService.ts#L319-L363) · [通用 URL 回退](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/userDataProfile/browser/userDataProfileImportExportService.ts#L406-L441)

在 Profiles 选择「从 URL 导入」，输入普通 HTTP 或 HTTPS 地址并读取。同一页可以继续切换工作台编辑器。收到内容后选择「预览档案」，沿用本地导入的名称、逐资源预览、勾选与同名更新确认。只有确认导入才写入资源和登记，沿用 [#234 的恢复事务](./parity-cfg-16-profile-import-recovery.md)。本切片覆盖通用 URL，专用内容处理器由后续切片交付。

一次读取覆盖连接、重定向、响应与正文，受 15 秒期限和 4 MiB 正文上限约束。支持最多五次 HTTP 重定向。HTTPS 使用 Dart 默认受信根，跳转仍须保持 HTTPS。取消、改地址、重新提交或卸载输入界面都会关闭旧客户端。返回时再次核对请求身份，旧结果无法更新界面。预览前的读取只在内存中保留当前正文，没有下载文件。[Dart 默认证书上下文](https://api.dart.dev/dart-io/SecurityContext/defaultContext.html)

## 复测

- 将 `tools/vscode-parity/parity-cfg-16-pinned-profile-url.mjs` 放到固定版 checkout 的 `out/vs/workbench/services/userDataProfile/test/browser/parity-cfg-16-pinned-url.test.js`。将 `ALULA_CFG16_URL_TLS` 指向 Alula 的 `app/test/fixtures/profile_url_tls`，在固定版运行 `scripts\test.bat --run src/vs/workbench/services/userDataProfile/test/browser/parity-cfg-16-pinned-url.test.ts --reporter dot`。固定版 Electron 用真实 Node 请求服务向受控 HTTPS 服务器发送 GET，验证 200 模板和资源过滤、503 与无效正文。探针和注册表校验共 2 项通过。
- 在 `app/` 运行 `flutter test --no-pub test/parity_cfg_16_profile_url_request_test.dart test/parity_cfg_16_profile_url_import_test.dart`。测试证书仅由实验客户端信任，绑定 IPv4 回环。验证有效响应与本地解析一致、HTTP 503、无效 JSON、大小限制、重定向、HTTPS 降级以及收到部分正文后的超时。
- 工作台测试在服务端阻塞响应时创建并编辑文本，在取消或更换来源后才释放迟到响应。确认前对比登记原字节，确认后对比所选设置与独立的本地导入结果，并核查未选任务、活动档案和迟到档案没有改变。
- Windows 桌面用 `flutter test --no-pub -d windows --reporter expanded integration_test/profile_url_import_desktop_test.dart` 复测相同工作台路径，1 项通过。Windows Release 构建通过。与既有本地导入、导出和中断恢复一起运行的定向测试共 15 项通过。
- 暂存代码补丁在两个工作树的 SHA-256 一致。全量 `bash init.sh` 通过，Flutter 2,860 项通过、8 项跳过。Rust 格式、Flutter 静态分析与 harness 校验通过。
