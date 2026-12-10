# CFG-16 从 GitHub Gist 读取并预览档案（#236）

固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。固定版使用匿名 GitHub 客户端读取 Gist，选择按 JavaScript 对象枚举顺序得到的首文件。处理器拒绝截断或二进制文件，取消会释放客户端。[固定版处理器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/configuration-editing/src/importExportProfiles.ts#L42-L77) · [固定版 Gist 字段映射](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/api/browser/mainThreadGitHub.ts#L319-L326)

在 Profiles 的「从 URL 导入」输入 Gist 网页链接、Gist ID 或 GitHub Profile 分享地址。支持 `vscode.dev/profile/github/…`、`vscode.dev/editor/profile/github/…` 和对应的桌面协议标识。Alula 使用匿名 GET 读取 GitHub Gist API，沿用通用 URL 的超时、大小限制和取消。首文件可读时沿用资源预览、勾选、同名确认与写入事务。Gist 本身及后续文件保持原样。[#235 通用 URL](./parity-cfg-16-profile-import-url.md) · [GitHub Gist API](https://docs.github.com/en/rest/gists/gists#get-a-gist)

## 固定版与受控验收

- 在固定版 checkout 运行 `npm run test-extension -- -l configuration-editing --grep "GitHub gist profile content handler"`。固定版扩展宿主 6 项通过，其中读取测试验证匿名客户端、首文件、截断、二进制和撤销请求。
- 在 Alula 的 `app/` 运行 `flutter test --no-pub test/parity_cfg_16_profile_gist_request_test.dart test/parity_cfg_16_profile_gist_import_test.dart`。回环 HTTPS 记录 GET、API 路径、Accept 及授权头，验证多种地址访问同一个 ID、首文件顺序与数字文件名、404、空列表、二进制、截断、403/429 限流及撤销。档案界面复验读取中取消、预览中取消及仅导入设置，核查登记原字节和未选任务。与通用 URL 和本地导入一起运行的定向测试共 13 项通过。

- 在 `app/` 运行 `flutter test --no-pub -d windows --reporter expanded integration_test/profile_gist_import_desktop_test.dart`，Windows 桌面验证取消、预览和部分导入，1 项通过。Windows Release 构建通过。

首轮本地全量门禁在 8 个既有用例报告失败后停止。FS-02、FS-11、FS-17、SRC-06 共 6 次清理目录遇到 Windows errno 32，FS-07 的两个平台变体未收到预期的 Explorer 装饰。相同暂存代码以 4 路并发复跑后，前述用例通过。复跑及首次分片运行另有 Quick Open 用例失败。同用例在未改动的基线复现了 800 像素窗口外的点击位置，原因是菜单中的临时文件全路径过长。使用较短临时目录的定向复跑通过，最终复验使用较短临时目录和仓库 CI 的四分片，399 个测试文件全部执行。相同暂存代码在两个工作树的补丁 SHA-256 一致，`bash init.sh` 通过，Flutter 2,865 项通过、8 项跳过。Rust 格式、Flutter 静态分析和 harness 校验通过。

## 真实 GitHub 验收

- 使用已发布的 WaveHDMI 样本进行只读复验。2026-12-10 21:12（UTC+8），GitHub 匿名 API 返回 403，剩余额度为 0。等待响应指定的重置时间后，21:20 复验收到 200。真实 Gist 包含一个未截断 UTF-8 文件 `vscode-config.json`，API 返回大小为 56,521 字节，档案名称为 `Config`。[公开样本](https://gist.github.com/WaveHDMI/f1cee09db52906400f80b885d2949fe8)
- 将 `ALULA_CFG16_LIVE_GIST` 设为上述 Gist 网页地址，在 `app/` 运行 `flutter test --no-pub test/parity_cfg_16_profile_gist_request_test.dart --plain-name "published Gist and share link"`。Alula 对网页链接和 `https://vscode.dev/profile/github/f1cee09db52906400f80b885d2949fe8` 各自发起匿名请求，核对同名和相同资源内容。随后在临时配置目录仅导入设置，确认键位和界面状态文件未创建。真实访问测试通过 1 项。
