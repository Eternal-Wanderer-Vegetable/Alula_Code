# parity-git-05-input · 按仓库隔离 SCM 提交输入与消息验证（#638）

2026-12-22，基于 main `1fac3b0b`。Windows x64，Git 2.56.0.windows.3，Code - OSS 1.145.0 Development，Alula Windows Release（Flutter 3.50.3，ABI 123）。[采样记录](input-observations.json)分列固定版 Git API、文档诊断、DOM、Alula 工作台和普通入口内存读数。

## 入口与行为

| 固定版 | Alula |
| --- | --- |
| [提交框显隐](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/repository.ts#L1051)和[自动高度](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmInput.ts#L682-L696) | 按资源读取 `git.showCommitInput`、`scm.inputMinLineCount` 和 `scm.inputMaxLineCount`。默认可见，1 到 10 行，设置各限在 1 到 50 行。最小行数超过最大值时按最大值，另限 SCM 更改区高度的 45%，长文在框内滚动。 |
| [校验触发与整行范围](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/diagnostics.ts#L55-L99)和[默认值](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/package.json#L3690-L3708) | [提交输入](../../../app/lib/git/git_commit_input.dart)随文字或设置更新，`git.inputValidation` 默认关。首行 `git.inputValidationSubjectLength` 默认 50，显式 null 取 `git.inputValidationLength`，后者默认 72。按 UTF-16 单元计数，CR、LF 和 CRLF 不计入行长。超长仅警告。 |
| [上一个和下一个输入框](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scmViewPane.ts#L2068-L2101)、[scm.acceptInput](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/scm/browser/scm.contribution.ts#L420-L438) | [工作台](../../../app/lib/workbench/workbench_page.dart)注册 `workbench.scm.action.focusNextInput` 和 `workbench.scm.action.focusPreviousInput`，无默认快捷键。框外先聚焦活动仓库，框内按可见仓库顺序循环，跳过隐藏输入框。[快捷键](../../../app/lib/workbench/keybindings.dart)在框内绑定 Ctrl+Enter，macOS 用 Cmd+Enter。沿用已有暂存、冲突、变基及忙碌检查。隐藏提交按钮仍可用快捷键，隐藏输入框则禁止提交草稿。 |

## 夹具与复测

1. 两端使用独立配置目录、禁用自动刷新、选择模式 multiple。建立 `left/same` 和 `right/same`，分支分别为 left、right。各自提交含分支名的 shared.txt，追加 staged 一行并暂存。各装一个输出 fixture-block 并以 1 退出的 pre-commit 钩子。将两根加入同一工作区，打开源代码管理。
2. 执行聚焦下一个输入框。固定版首次聚焦右仓，Alula 首次为左仓。输入中文组词，确认成 `中文😀abc`，粘贴两行 `正文😀` 和 `七个字🙂abc`，含两个 CRLF。执行下一框，填入[短草稿](alula-git-input-right.png)“右侧”，再执行上一框。两端均切到另一仓，返回后三行逐字保留。固定版同时渲染两个输入框，Alula 只渲染当前仓库的输入框，按真实根路径分开保存。为对照后续步骤，固定版从 disabled 起统一为左仓长稿、右仓短稿。
3. 先设置主题 4、正文 6，关闭校验时无提示。开启后两端均有两条警告。固定版文档诊断的零基范围为第 0 行 [0,7) 和第 2 行 [0,8)，分别超 3、2。主题改 null 后分别超 1、2。Alula 原文绝对范围为 [0,7) 与 [15,23)，[提示行](alula-git-input-enabled.png)显示光标行或第一条警告及总数，点击选中对应原文。固定版依据诊断 API 计数，DOM 的 squiggly-warning 选择器未命中。
4. [隐藏输入框](alula-git-input-hidden.png)，再打开。固定版两个草稿与诊断仍在，Alula 恢复原文并重新计算警告，两端均未自动抢回焦点。右仓改成一个空格、CRLF、两个空格，整段提示仅含空白。清空后无长度或空白诊断。Alula 空框按 Ctrl+Enter 提示“提交信息不能为空”，填入有效文字后清除该提示。
5. 右仓再次填入“右侧”，按 Ctrl+Enter。两端均[提交失败](alula-git-input-failed.png)，该仓 HEAD 与原文保持不变。固定版弹出包含钩子输出的对话框，Alula 保留输入焦点，显示退出码 1 和脱敏错误。`alula.messages` 仅筛选超长、空白、空提交和钩子明文，脱敏结果见截图。两端夹具分别创建，HEAD 仅做各自前后比较。

## 证据范围与未验证项

- 固定版由测试扩展执行命令、读取文档与 Git API，CDP 模拟组词和按键。DOM 在注入前、API 在注入后取样，因此 focus 和 compose 的文本有一步差异。Alula 临时 Release 入口挂载实际 WorkbenchPage，注入编辑值和 Flutter 按键消息，采集状态与截图。首轮只更新了键盘状态，未投递焦点事件，已补齐后重测。
- [自动化测试](../../../app/test/parity_git_05_input_test.dart)另用模拟剪贴板 Ctrl+V、输入法组合区、两仓真实 Git、index.lock、成功提交后读取日志、设置热更新、快捷键冲突与移除绑定。验证警告不阻断提交、仅成功仓库清空草稿。基线曾在 Git 通知等待和 LNG-09 临时目录清理失败，原提交两文件单独复跑及完整基线复跑通过。
- 沿用 64 仓上限和序列化草稿合计 1,048,576 个 UTF-16 单元预算，校验不保留逐行缓存。普通入口空窗每秒采样，共 30 秒。进程树 Private Bytes 峰值 235.1 MiB，末段 40% 中位数 223.7 MiB。#637 为 220.0 MiB，历史基线 189.9 MiB。单次空窗不能说明输入时内存变化。启动有 media_kit 媒体库缺失告警。
- 未验证物理中文 IME 候选窗、系统剪贴板和键盘、Linux/macOS 原生桌面、逐像素 golden、极长输入性能及媒体播放。macOS 与 Linux 快捷键仅验证解析。阶段审查留给 #710。
