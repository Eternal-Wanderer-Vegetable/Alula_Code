# parity-cfg-17 打开工作区外的文件

Issue #198。文件对话框、最近项目的同窗入口和编辑区文件拖放在创建编辑器前检查工作区与目标文件的信任。根内及独立可信目录内的文件按原路由打开。可信窗口接收不可信文件时，`prompt` 显示确认，`open` 复用窗口，`newWindow` 启动独立工作台。一次拖放中的文件共用一个信任决定及目标窗口。已明确选择新窗口或由普通开窗偏好选中新窗口时，新窗口直接按启动文件计算信任。

选择「打开」后，当前工作区的接受状态随本窗口会话保存。勾选「记住我对所有工作区的选择」会走既有设置编辑路径，只修改用户 JSONC 中的 `security.workspace.trust.untrustedFiles`。取消不写入任何选择。写入失败保留原设置，显示设置错误，并执行本次已确认的打开操作。独立文件窗口的信任同样随会话恢复。工作区清单与目录设置无法改写这项用户选择。

## 用例与复测

| 用例 | 操作与可观察结果 |
| --- | --- |
| parity-cfg-17-trusted-resources / cancel | 信任两个目录，打开第一个目录作为工作区。打开根内文件并保留一处脏编辑，再从文件菜单打开名称前缀相同的未信任邻目录文件。勾选记忆后按 Escape，原编辑、磁盘和最近项目均保持原值。打开第二个可信目录中的文件，直接在原窗打开。 |
| parity-cfg-17-workspace-acceptance | 选择「打开」且不勾选记忆，使用最近项目打开第二个不可信文件。重启原窗口后复测，切换到另一可信工作区时重新询问，切回原工作区时沿用其会话选择。 |
| parity-cfg-17-remember-open / remember-new-window | 两种选项分别勾选记忆，检查用户 JSONC 的写入值与原注释。在另一可信工作区写入相反的目录级值，重启后检查原窗打开或新窗请求。回到原标签后可读取之前未保存的编辑。 |
| parity-cfg-17-restricted-file-window-restored | 单独启动一个未信任文件，再通过文件对话框和最近项目打开其他不可信文件。窗口已经受限，因此留在本窗。恢复同一窗口会话时复查行为。 |
| parity-cfg-17-restricted-file-batch-window | 向编辑区边缘放下包含重复项的外部文件批次，选择受限模式。窗口启动器收到一个去重后的批次，原窗没有新标签或空拆分组。 |

固定参考为 Code OSS 1.145.0，提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。用编译后的请求和信任管理服务执行 18 个检查，覆盖用户设置的优先级、工作区接受状态、受限目的窗口及恢复。固定参考的工作区接受状态由工作区存储持有。Alula 按工作区身份记录在当前窗口的会话日志里，独立新建的会话各自记录。 [固定版请求与信任存储](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/workspaces/common/workspaceTrust.ts#L672-L743) · [固定版确认对话框](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/workspace/browser/workspace.contribution.ts#L115-L153) · [固定版编辑器路由](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/editor/browser/editorService.ts#L623-L635)

~~~text
node tools/vscode-parity/parity-cfg-17-untrusted-file-open.mjs <已构建的固定 Code OSS 工作树>
bash scripts/build_core.sh
cd app
flutter test --no-pub test/parity_cfg_17_untrusted_file_open_test.dart test/workbench_native_resource_drop_test.dart
~~~

## 验证与资源

基线 `b5a4bb29` 的 Windows 快速门禁通过，Flutter 2,646 项通过、8 项跳过。取消回归在基线上复现了缺少确认框的问题。首次全量运行中，两条 Welcome 导航用例使用了受此次默认询问影响的测试数据。它们改用显式设为 `open` 的隔离用户配置后，Welcome、外部文件和拖放专项共 17 项通过。

最终 Windows 完整门禁通过，Flutter 2,652 项通过、8 项跳过。Rust 格式、工作区测试、Clippy、核心库构建、Flutter 静态分析及 Harness 100/100 均通过。

Windows x64 Release 使用真实窗口进程与独立会话路径复测三项。可信启动文件记录为可信，混合批次在同一窗口载入两个磁盘文件并记录为受限，关闭并按会话启动后保持该信任状态与两个文件。三步均比较了原文件字节。此复测从真实启动载荷开始，文件对话框、最近项目与拖放的用户输入由前述 Flutter 工作台回归覆盖。

复测发布版时，先在隔离用户目录写入授权。用 `ALULA_WORKBENCH_WINDOW_OPEN` 设置启动载荷，包含 `kind: file`、首文件 `path`、其他文件 `additionalFiles` 和独立的 `session` 路径。对可信单文件与包含不可信文件的批次分别核对窗口标题和会话中的文件路径及 `payload.startupFilesTrusted`。关闭窗口后，仅传入同一个 `session` 再启动一次，检查两个文件与受限状态。

GitNexus 使用包含大型工作台源码的同工作树索引。全范围检查覆盖 19 个文件和 108 个变更符号，涉及 13 条流程，风险为 HIGH。打开路由、配置刷新、会话恢复和 Windows 发布版启动都已实测。

同一工作台共用一个待确认对话框。窗口关闭或工作区身份变化时，挂起的打开请求失效。工作区接受记录最多 32 条，每条身份最多 16,384 个 UTF-16 代码单元，写入现有会话日志，无新增轮询。启动信任仍从现有授权存储异步读取，有配置文件时沿用原有读取上限。macOS 实机、跨平台像素对照保留未验证。
