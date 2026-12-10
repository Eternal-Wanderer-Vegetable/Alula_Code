# parity-cfg-13 用户任务配置（Issue #225）

固定 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的 `workbench.action.tasks.openUserTasks` 取当前用户设置文件同目录的 `tasks.json`。首次创建前显示任务模板选择器。[命令注册](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/tasks/browser/abstractTaskService.ts#L691) · [用户资源定位](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/tasks/browser/abstractTaskService.ts#L1842) · [模板定义](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/tasks/common/taskTemplates.ts#L13)

## 入口和文件边界

- 命令面板「任务: 打开用户任务 (Open User Tasks)」和「文件 → 首选项 → 任务」进入活动档案的 `tasks.json`。默认档案落在 `~/.alula/tasks.json`。空窗、单根和已保存的 `.code-workspace` 使用同一个用户资源。工作区任务独立保存在各根的 `.vscode/tasks.json` 和已保存工作区的 `tasks` 属性。
- 首次打开选择 MSBuild、maven、.NET Core 或 Others。Escape 取消创建。选中模板后以现有 Rust 原子发布接口创建新文件。若选择器打开期间其他窗口创建了文件，命令打开已经存在的内容。
- 已存在的用户文件沿用普通编辑器打开和保存。再次打开时重用文档与未保存文本。用户文件中的注释、尾逗号及 Unicode 文本可以正常保存、重开。只读保存失败时保留磁盘原文和编辑缓冲。任务执行由 P11 交付。

## 复测

1. 用独立档案启动空窗，通过命令面板打开用户任务。取消一次，确认文件尚未创建。再次执行并选择 Others，对比 `version`、`tasks` 及保存路径。
2. 编辑 JSONC，加入注释、尾逗号和含 Emoji 的文本。未保存时再次执行命令，核对同一文档与原磁盘字节。执行保存，重开后检查相同字节。
3. 打开单根和 `.code-workspace`，每个工作区保留不同任务内容。运行 Open User Tasks，核对选中的是个人文件。将个人文件设为只读，尝试保存另一份内容，检查错误与草稿，最后恢复临时文件属性。
4. 在另一个档案启动模板选择器，由外部创建同名任务文件后接受模板。核对现有字节及打开的正文。构建核心后运行 `app/test/parity_cfg_13_user_tasks_test.dart`。

## 实际结果

- 锁定 Code-OSS 的任务配置测试 60 项通过、5 项待定。另执行固定版 `getTemplates()`，四个名称、顺序和解析后的任务 JSON 与 Alula 一致。
- Windows Release 用三次隔离启动验证空窗取消和创建、同一脏文档复用、真实 Ctrl+S 保存和单根、多根重开。只读尝试保留了磁盘字节和待保存草稿。两份文件夹任务和 `.code-workspace` 原始字节均保持原样。
- 23 项任务和首选项专项测试通过。最终 `bash init.sh` 通过 Rust 全工作区测试、Clippy、核心构建和 Flutter 全量，Flutter 2,832 项通过、8 项跳过。`cargo fmt --check`、`flutter analyze --no-pub` 和 harness 100 项校验通过。
