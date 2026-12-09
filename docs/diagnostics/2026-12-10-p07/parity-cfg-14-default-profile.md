# parity-cfg-14 默认配置档案（Issue #217）

固定 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 使用 `__default__profile__` 标识默认档案，并直接从原用户数据目录解析 `settings.json` 和 `keybindings.json`。固定版的默认档案与档案列表测试共 2 项通过。[固定版服务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/userDataProfile/common/userDataProfile.ts)

Alula 默认档案在 `~/.alula` 原地接管设置、键位和 `session.json`。打开档案列表只解析路径。设置和键位入口调用现有 JSONC 编辑器，继续支持相同的工作台命令和显式路径。原会话位置及 `.bak`、`.tmp` 的恢复顺序由既有 journal 实现处理。

## 复测

1. 用包含注释、CRLF、Emoji 和自定义快捷键的旧用户目录启动。在「文件 → 首选项 → 配置档案」或命令面板打开默认档案，确认资源指向现有文件。由自定义键打开档案，核对设置和键位正文、原文件字节以及未保存的恢复正文。
2. 以相同用户目录重新启动。在已存在完整主日志的目录留下部分临时日志，核对主日志仍可恢复。再模拟完整临时日志刷盘后写入失败，核对选择最新有效代、原地重试，以及配置文件的原始字节。用空用户目录启动并打开档案入口，设置和键位文件由既有编辑命令按需创建。
3. 在 `app/` 构建核心后运行 `flutter test test/parity_cfg_14_default_profile_test.dart test/session_store_test.dart test/workbench_preference_modal_routes_test.dart`。22 项通过，含两次工作台挂载、新目录、保存中断与强杀后的恢复、JSONC 和首选项路由。
4. Windows Release 从隔离旧用户目录连续启动并正常退出两次。每次使用原 Windows 系统快捷键打开原参数路径，再从新写入日志核对带 Emoji 和 CRLF 的未保存正文。两次的设置、键位及原磁盘文档均按字节检查。首轮启动前放入一份不完整的 `.tmp` 日志，应用仍从有效日志恢复正文。空用户目录也实测启动并正常退出。

Windows `bash init.sh` 通过，Flutter 2,812 项通过、8 项跳过。Rust 格式、Flutter 静态分析、harness 100/100 通过。
