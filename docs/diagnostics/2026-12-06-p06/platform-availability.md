# Platform Availability macOS 与 Windows 复验

基线为 `e0b126ba21bcf870eb4613aba2867edd08fcb243`。Linux 构建和启动检查通过。macOS Intel 的 Flutter 用例有 3 项失败，Release 构建未执行。Windows 包已生成，MSAA 检查在请求编辑器焦点时失败。[基线运行](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/47622613905)

| 检查 | 复现与修复 |
| --- | --- |
| Windows MSAA 与退出 | 基线产物的 MSAA 树显示 Welcome 页且没有角色 42 的编辑器节点，`msaaEditorFocusRequested=false`，`WM_CLOSE` 已正常退出。烟测改用工作台现有文件启动协议加载一个独立的 UTF-8/LF 文本夹具，继续检查 MSAA 聚焦、夹具文本、状态栏语义和退出。相同 Release 包本机使用该夹具后聚焦与退出断言通过，退出码为 0。 |
| macOS FS-06 筛选和 FS-07 装饰 | 用例按 `Platform.isMacOS` 发送组合键，工作台按 Flutter 的 `defaultTargetPlatform` 解释键位。两者不一致时，普通打开使 FS-06 保留被筛选的活动文件，保存键未执行使 FS-07 保留 dirty 装饰。在 Windows 宿主模拟 macOS 测试平台，两个原断言均复现失败。用例改用测试平台键位后，两项均通过，并明确覆盖 Linux、macOS、Windows 三种桌面键位。 |
| macOS 实际文件监视 | Reims-Go macOS 26.7.0 的 Dart 3.13.7 探针连续三轮收到订阅前创建工作区根目录的 `FileSystemCreateEvent`。根变更触发保守的工作区重扫，旧断言把同工作区的兄弟分支失效视为失败。原生用例继续检查嵌套写入、创建、移动、移后写入与删除，并检查工作区外的同前缀路径。更新后客体探针 15/15 项通过。同工作区兄弟分支的精确刷新继续由 `parity_fs_15_test.dart` 的注入事件验证。 |

Windows 本地专项 22 项通过。完整 bash init.sh 通过，Flutter 2,428 项通过、6 项跳过。Rust 格式检查、Flutter 静态分析和 harness 校验通过。YAML 与 Windows PowerShell 脚本均通过解析。macOS 实机验收继续由 [#155](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/155) 跟踪。

首轮托管复跑发现 Windows PowerShell 的 `Start-Process` 不支持 `-Environment`。修改后在启动子进程期间设置文件启动参数，启动后恢复当前步骤的环境。使用 Windows PowerShell 本机重跑已修改的步骤，MSAA 聚焦、夹具值和退出全部通过。首轮同一任务还记录了原生文本拖放等待 `drop.json` 超时，对照基线运行的三种拖放均通过。 [首轮 Windows 日志](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/47632353036/job/146027567564)
