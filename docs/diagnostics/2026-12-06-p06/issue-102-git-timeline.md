# Issue #102 在 Timeline 查看 Git 文件历史

Explorer 时间线从活动文件所在目录发现仓库。Git 历史和本地历史使用各自的筛选、分页和刷新状态。Git 不可启动、文件在仓库外、仓库未产生提交或当前文件无提交记录时，时间线会显示相应状态。

首屏固定 HEAD。后续分段读取同一提交历史，按提交时间合并显示，同秒内保留 Git 返回顺序。分页读取多一条为当前页末尾提供比较基准。Git 跟踪重命名时使用每条提交记录的真实路径，刷新会重新读取最新 HEAD。

点击条目会以只读方式比较上一版本与所选提交。条目菜单可直接查看提交内容。工作台读取有大小限制的 Git blob，并沿用文档解码和预览逻辑。已删除提交以空白内容和删除标签表示。操作保留工作区文件、索引和当前编辑缓冲区。

## 复测

固定版 Code-OSS 为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。Windows 桌面和 Alula Flutter 使用同一个真实仓库夹具，覆盖中文路径、提交顺序、分页、双来源筛选和打开版本。参考版可以列出重命名之前的提交。打开该条目时，参考版按当前文件名取 blob 并报告找不到文件，Alula 用提交对应的路径读取旧版本。 [固定版 Git Timeline 提供程序](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/git/src/timelineProvider.ts) · [共享夹具](../../../tools/vscode-parity/fixtures/fs-17/git-history.json)

~~~powershell
python tools/vscode-parity/parity-fs-17.py E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e --git-history
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_fs_17_git_history_test.dart test/timeline_view_test.dart test/workbench_local_history_management_test.dart
~~~

Windows Flutter 专项 13 项通过。Git 夹具验证活动文件历史、无关提交排除、同秒顺序、翻页期间 HEAD 更新、刷新、缺失 Git、仓库外文件、空仓库、未跟踪文件，以及 BOM、CRLF 和 Emoji 的旧版本读取。工作台夹具还验证过滤后本地历史仍可用、只读预览后的磁盘及未保存输入。Windows 完整门禁的 Flutter 测试通过 2,403 项，跳过 6 项。

固定版 Git History 夹具两次通过。原有 Local History 夹具复跑通过 7 步和 3 项重启检查。

首轮 Linux CI 暴露了夹具的等待竞态，WSL2 复现了同一失败。Git 行先出现时，本地历史仍可处于加载中。夹具现在分别等到两种来源的条目出现再执行筛选，并在 WSL2 使用 Flutter 3.47.8 和 CI 构建的 Rust 动态库连续通过三轮。[首轮 Linux 日志](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/47608556075/job/145952867094)

## 覆盖边界

参考版复测使用原生 Windows 窗口。Alula 复测使用真实 Git 和 Rust 动态库的 Flutter 工作台夹具。Alula 原生桌面窗口、macOS 实机及像素对照尚未验证。此切片验收已提交的文件历史，暂存和未提交的 Timeline 条目、工作区历史视图以及 blame、graph 归后续 SCM 验收。
