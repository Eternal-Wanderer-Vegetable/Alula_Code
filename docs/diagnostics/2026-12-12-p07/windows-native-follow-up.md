# P07 Windows 原生复验（#370）

近期 Windows 托管运行在 Flutter 安装阶段缺少 `unzip`。运行日志显示缺少 smoke 元数据是安装失败后继续走到验证步骤的结果。较早运行中 Windows Release 构建成功，失败步骤为 P03.7 桌面套件。[12 月 11 日运行](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/48806615139) · [12 月 10 日运行](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/48640743311)

Platform Availability 复用 Release 工作流采用的 Windows `tar.exe` ZIP 提取方式。客户端 smoke 仍逐项校验 MSAA 编辑器可聚焦、可读以及 `WM_CLOSE` 后退出。捕获失败时保留捕获步骤的错误。工作流归档 Release、客户端 PNG/JSON 以及下表的集成日志。

首轮修复后的托管 Windows 已完成 SDK 安装和 Release 构建。客户端捕获与 MSAA 生命周期步骤通过，焦点节点读回夹具文本，`WM_CLOSE` 后退出码为 0。#264 和 #265 两项原生集成测试通过。该轮 P03.7 在释放临时目录时遇到 errno 32，#259 的前台注入未改变文本。后续 P03.7 改用共享夹具清理，#259 由桌面测试运行器触发命令并使用真实系统剪贴板。[Windows 托管任务](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/48932493042/job/150497903841) · [客户端 PNG](windows-native-evidence/hosted-smoke/alula-windows-client.png) · [MSAA JSON](windows-native-evidence/hosted-smoke/alula-windows-client.json) · [面包屑日志](windows-native-evidence/hosted-smoke/breadcrumb_settings_desktop_test.dart.log)

| 切片 | 常驻入口 | 原生验证点 |
|---|---|---|
| #259 | [粘贴集成入口](../../../app/integration_test/resource_paste_settings_desktop_test.dart) | Windows 系统剪贴板放入文本、HTML、URI 并读回。桌面运行器触发粘贴与撤销，核对双根配置、分屏和保存后的 BOM/CRLF 字节。 |
| #264 | [面包屑集成入口](../../../app/integration_test/breadcrumb_settings_desktop_test.dart) | 将两组焦点恢复和路径、符号选择器加入常驻 Windows 桌面套件。夹具的指针输入来自 Flutter 测试运行器。 |
| #265 | [面包屑展示与复制](../../../app/test/parity_cfg_07_breadcrumb_presentation_test.dart) | 使用 Windows 系统剪贴板读回默认和自定义符号分隔符，并在恢复默认值后再次核对。 |

归档 #208、#209 已有的 8 张 Windows Release 原图。截图均为 1320 × 840，源探针记录退出码为 0，报告中 `app.so` SHA-256 与原切片记录一致。复制后逐个核验 PNG 字节哈希。[#208 表格截图](../2026-12-09-p07/parity-cfg-11-keybindings-table.md) · [#209 搜索截图](../2026-12-09-p07/parity-cfg-11-keybindings-search.md)

本机重新构建 Windows Release 辅窗探针，`change` 和 `restart` 两个进程均退出 0。Minimal 的两张图在图标采样区各匹配 29 个像素，None 的三张图分别匹配 0 个，包括运行中的辅窗和新进程恢复的辅窗。该构建的 `app.so` SHA-256 为 `3ef17bf39bf09991bcb04ba54ba9f37bfaa5a66824396354563c05eae74cea16`。[#249 PNG/JSON](windows-native-evidence/file-icons) · [第一次运行](windows-native-evidence/file-icons/accepted-change.json) · [重启](windows-native-evidence/file-icons/accepted-restart.json)

产品 Windows Release 通过两项键位复验，实际组合键用左 Ctrl 和扫描码发送给已确认归属的前台窗口。`app.so` SHA-256 为 `015dc9aad62420160ad3304a6d5fd7e516d495891fa885d103ca994761555242`。

- #206 在配置更新前用 Ctrl+J 打开、关闭面板。移除规则期间 Ctrl+J 保持关闭，删除移除规则后无需重启即可再次打开和关闭。[结果 JSON](windows-native-evidence/native-ctrl-j.json)
- #222 独立 Rust 和 Python 文档插入同前缀片段，分别核对文本和第一个占位符，再用 Ctrl+Z 撤回一次。两个初始空文件的磁盘字节保持为空。[探针日志](windows-native-evidence/native-snippet-undo.log)

同一产品 Release 又运行七个独立 Windows 进程，用系统快捷键保存文件并核对 #227 的本地历史。测试覆盖两个命名档案与默认档案的独立设置、共享设置、热更新、重开和解除共享，同时确认命名档案设置文件字节未变。[探针日志](windows-native-evidence/native-shared-profile-setting.log)

采用上述修正后，Windows 本机的 #259 常驻入口 1 项通过，P03.7 整个桌面套件 25 项通过。[#259 测试输出](windows-native-evidence/native-resource-paste.log) · [P03.7 测试输出](windows-native-evidence/native-p03-7.log)

第二轮托管 Windows 的 MSAA 生命周期及 #259、#264、#265 三项常驻测试全部通过。P03.7 的 errno 32 出现在多光标剪贴板套件内另外四个目录，均为卸载工作台后的清理失败。将该套件的目录清理统一接入已有的限次等待后，P03.7 本机复验 25 项全部通过。[第二轮 Windows 托管任务](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/48934758853/job/150505282728) · [本机套件日志](windows-native-evidence/native-p03-7.log)

以下采集仍在 #370 跟踪。本机当前仅加载一套键盘布局。GitHub CLI 会话有 `gist` 权限，但缺少 #237 所需的 `user:email`。

| 切片 | 待取证 |
|---|---|
+| #190、#193 | 系统键鼠、像素对照和独立桌面交互 |
| #198、#200 | 真实文件对话框/最近项目/拖放，运行中切换两个系统键盘布局 |
| #210 | 系统键盘录制与配置写盘 |
| #213、#220 | 冲突通知内容与去重、另存和关联回滚与启动载荷 |
| #237、#239、#243 | 真实 Gist 创建和返回链接、可见客户区采样、系统高对比开关 |
| #257、#261 | 独立断网复测、工作区信任菜单的 Alt+F 平台验证 |
