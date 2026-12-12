# P07 Windows 原生复验（#370）

近期 Windows 托管运行在 Flutter 安装阶段缺少 `unzip`。运行日志显示缺少 smoke 元数据是安装失败后继续走到验证步骤的结果。较早运行中 Windows Release 构建成功，失败步骤为 P03.7 桌面套件。[12 月 11 日运行](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/48806615139) · [12 月 10 日运行](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/48640743311)

Platform Availability 复用 Release 工作流采用的 Windows `tar.exe` ZIP 提取方式。客户端 smoke 仍逐项校验 MSAA 编辑器可聚焦、可读以及 `WM_CLOSE` 后退出。捕获失败时保留捕获步骤的错误。工作流归档 Release、客户端 PNG/JSON 以及下表的集成日志。

| 切片 | 常驻入口 | 原生验证点 |
|---|---|---|
| #259 | [粘贴集成入口](../../../app/integration_test/resource_paste_settings_desktop_test.dart) | Windows 系统剪贴板放入文本、HTML、URI 并读回。前台进程校验通过后用 Win32 注入 Ctrl+V 和 Ctrl+Z，核对双根配置、分屏和保存后的 BOM/CRLF 字节。 |
| #264 | [面包屑集成入口](../../../app/integration_test/breadcrumb_settings_desktop_test.dart) | 将两组焦点恢复和路径、符号选择器加入常驻 Windows 桌面套件。夹具的指针输入来自 Flutter 测试运行器。 |
| #265 | [面包屑展示与复制](../../../app/test/parity_cfg_07_breadcrumb_presentation_test.dart) | 使用 Windows 系统剪贴板读回默认和自定义符号分隔符，并在恢复默认值后再次核对。 |

这些新增入口的 Windows 原生验收以该提交的 Platform Availability 为准。以下采集仍在 #370 跟踪。

| 切片 | 待取证 |
|---|---|
+| #190、#193 | 系统键鼠、像素对照和独立桌面交互 |
| #198、#200、#206 | 真实文件对话框/最近项目/拖放，运行中切换两个系统键盘布局，Ctrl+J 默认绑定恢复 |
| #208、#209、#210 | 历史键位表截图归档、系统键盘录制与配置写盘 |
| #213、#220、#222、#227 | 冲突通知内容与去重、另存和关联回滚与启动载荷、片段真实 Ctrl+Z、档案设置共享的真实系统输入 |
| #237、#239、#243 | 真实 Gist 创建和返回链接、可见客户区采样、系统高对比开关 |
| #249、#257、#261 | 辅窗截图与 JSON 归档、独立断网复测、工作区信任菜单的 Alt+F 平台验证 |
