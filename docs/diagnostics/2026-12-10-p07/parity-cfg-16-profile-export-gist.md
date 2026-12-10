# CFG-16 将选定档案资源导出到 GitHub Gist（#237）

固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。固定版请求带 `gist` 和 `user:email` 范围的 GitHub 会话，通过该会话创建 `public: false` 的 Gist，并取得 ID 和链接。[固定版导出处理器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/configuration-editing/src/importExportProfiles.ts#L21-L40)

在 Profiles 选中档案，打开导出预览并勾选资源。选择「导出到 GitHub Gist」后，Alula 从现有 GitHub CLI 会话读取本次凭据，使用 `GET /user` 核验实际账号及 OAuth 范围。显示账号和链接可读性提示后，由用户确认提交。会话凭据只在当前操作中使用。通用账号登录、授权管理、多账号和官方互通继续由 P13 跟踪。[GitHub CLI 会话](https://cli.github.com/manual/gh_auth_token) · [GitHub OAuth 范围](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/scopes-for-oauth-apps)

确认后，应用将预览的完整选中内容提交为一个 `.code-profile` 文件，显式指定 `public: false`。导出大小上限为 1 MB，以便通过 [#236 的首文件处理器](./parity-cfg-16-profile-import-gist.md) 完整读回。成功页显示 Gist ID 和可复制的 Profile 分享链接。服务器错误或连接中断时，提示核对远端创建结果，重新提交由用户确认。[GitHub Gist API](https://docs.github.com/en/rest/gists/gists#create-a-gist)

## 固定版与受控验收

- 在固定版 checkout 运行 `npm run test-extension -- -l configuration-editing --grep "GitHub gist profile content handler"`。扩展宿主 6 项通过，包括请求两个 OAuth 范围、提交 `public: false`、返回链接、授权或写入失败后释放会话。
- 在 Alula 的 `app/` 运行 `flutter test --no-pub test/parity_cfg_16_profile_gist_export_test.dart`。由受控 HTTPS 检查授权拒绝、权限不足、无账号、取消、HTTP 403、服务错误和可见性校验。通过实际导出对话框提交时，核对唯一一份 POST 正文等于勾选预览。用返回的分享链接走匿名导入路径读回，复核选中设置及取消前后的档案登记。含本地文件和 Gist 读取回归，共 11 项定向测试通过。
- 在 `app/` 运行 `flutter test --no-pub -d windows --reporter expanded integration_test/profile_gist_export_desktop_test.dart`。Windows 桌面验证账号确认、取消时 POST 数为零、成功返回 ID 与链接，以及匿名读回，1 项通过。Windows Release 构建通过。
- 两个工作树的暂存代码补丁 SHA-256 一致。使用较短的 Windows 临时目录及仓库 CI 四分片运行 `bash init.sh`，400 个测试文件全部执行，Flutter 2,869 项通过、8 项跳过。Rust 格式、Flutter 静态分析和 harness 校验通过。

## 真实服务条件

2026-12-10，本机的 GitHub CLI 会话有 `gist` 范围，缺少固定版要求的 `user:email`，当前也没有具备该授权的测试账号。通过 Alula 实际会话校验路径发送只读 `GET /user`，复验产品报告缺少权限。正式创建与返回链接验收使用受控服务。本次验证的真实 GitHub 请求限于授权读取。
