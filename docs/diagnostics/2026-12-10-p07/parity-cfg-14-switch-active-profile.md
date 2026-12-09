# parity-cfg-14 切换当前窗口的配置档案（Issue #219）

固定 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 在档案选择器标记当前档案，取消选择时保留原档案。切换可因宿主停止失败而撤回，需要重载时由工作副本备份保留文本。Profiles 的新建草稿由编辑器保存或撤回。固定版原生 Working Copy Backup Tracker 的 RELOAD 用例 16 项通过。[切换动作](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/userDataProfile/browser/userDataProfile.ts#L324) · [切换生命周期](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/userDataProfile/browser/userDataProfileManagement.ts#L143) · [重载备份](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/workingCopy/electron-browser/workingCopyBackupTracker.ts#L113)

## 窗口行为

- 「切换配置档案」命令和 Profiles 列表的「在此窗口使用」均可切换。当前项有勾选标记。确认后刷新输入，写入同一窗口的会话，再记录档案 ID 并启动替换进程。旧进程通过原生关闭路径退出。用户设置和键位由重载后选中的档案加载。
- 取消确认时原窗口和档案保持活动。切换选择器等候打开的编辑对话框先保存或取消。Profiles 表单草稿保存后进入已有档案登记表。
- 窗口的档案 ID 位于对应 `session.json.profile`，用同目录原子替换保存。启动失败会恢复原选择。ID 缺失或失效时启动默认档案。活动的命名档案需先切到其他档案才能删除。
- 文档恢复沿用原会话，继续保留脏文本及其原文件关联。新增的选区字段采用 UTF-16 偏移。恢复时按当前文本长度约束选区，缺少字段的旧会话继续可用。

## 复测

1. 打开始终保存原文件的测试工作区，分别留下正文和设置 JSON 的脏编辑。选中含代理对的文字，将附带的设置 JSON 从模态移入标签。在首选项打开 Profiles 并核对默认项的活动标记。
2. 新建一个档案草稿，在表单未提交时尝试切换。检查表单可继续保存或取消。选中命名档案，第一次取消重载并核对原选区，第二次确认重载。核对命名档案的键位、普通文档和附带 JSON 的草稿、选区及磁盘原件。切回默认并重开，核对原档案和同一份草稿。
3. 用两个不同的窗口会话路径检查活动 ID，模拟原子替换或进程启动失败并核对先前选择。将所选档案移出登记表后复验默认回退。
4. 先运行核心构建，再在 `app/` 执行 `flutter test test/parity_cfg_14_active_profile_test.dart test/parity_cfg_14_default_profile_test.dart test/parity_cfg_14_named_profiles_test.dart`。
5. Windows Release 使用临时用户目录、独立的默认和命名档案，分别用 `Ctrl+Alt+Shift+F8` 和 `Ctrl+Alt+Shift+F9` 调起切换。模拟正反两次切换及取消，核对退出码、原生热键注册、窗口活动 ID、文档磁盘字节和 journal 的两个 UTF-16 选区。关闭命名档案窗口并独立启动，确认读回其活动身份。

## 实际结果

- Windows Release 验证取消重载、默认与命名档案双向切换、命名档案独立重开。两个被替换进程退出码均为 0，目标档案的 Windows 原生热键、原文件字节和两个未保存选区通过核对。
- 本地档案专项 8 项通过，另复验 FS-02 的 5 项用例。Windows 全量门禁通过，Flutter 2,817 项通过、8 项跳过，静态分析无问题。Harness 登记 100/100 通过。
- Windows Release 空档案用 `mem-probe` 间隔 1 秒采集 30 秒，进程树 Private Bytes 峰值 234.1 MiB、尾部中位数 213.8 MiB。近期同口径 #216 为 234.0 / 214.7 MiB，W2 空窗为 204.7 / 189.9 MiB。[近期采样](parity-cfg-12-multi-window-system-wide-keybindings.md) · [空窗基线](../../baselines/2026-10-26/alula-w2-empty.md)
