# main CI · Explorer 重命名时的 Git 读取

2026-12-31 · 基线 `bcecca7d`（[#939](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/939)）。本次仅改[重命名夹具](../../../app/test/parity_git_17_move_ui_test.dart)，不更改 Git 产品逻辑、命令范围和 CI 分片。#851 单独交付。

## 故障与证据

- [#938 首轮](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52947984167/job/163930916206)和 [#939 合并后 main 首轮](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52959883069/job/163970442323)的 Linux Flutter 分片都在原第 366 行等待 SCM 仓库重新可用时失败。后者磁盘状态已有旧路径 MD、新路径 ?? 和无关文件的暂存改动，最后一条 Git 记录为第 23 次调用 rev-parse，110 ms 后失败且没有退出码。此时没有在途读取，显式 git.refresh 尚未执行。
- [工作台](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/blob/bcecca7d7e607cb75337b2bc1457e783c575993c/app/lib/workbench/workbench_page.dart#L47731-L47753)为子目录中的活动文件排入跟随编辑器的异步刷新。其[仓库发现](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/blob/bcecca7d7e607cb75337b2bc1457e783c575993c/app/lib/workbench/workbench_page.dart#L48366-L48448)先调用 rev-parse，稍后才设置 git.statusPending。发现失败可使仓库退出就绪态，夹具关闭了自动刷新。
- Windows 10.0.26300，Flutter 3.50.3。在原测试临时记录 GitProgress.output.running 与最后一条已完成记录，分别在原第 354 行前、第 356 行后和显式刷新得到两个路径后取值。以下为一次本机原序运行输出。探针未入库。

```text
move-ci open pending=false reads=() last=9 symbolic-ref
move-ci cancel pending=false reads=() last=22 diff
move-ci before-index pending=false reads=(rev-parse) last=22 diff
move-ci after-status pending=false reads=(rev-parse) last=22 diff
move-ci after-refresh pending=false reads=(cat-file) last=32 symbolic-ref
```

已证实原测试调用 Process.runSync 启动 ls-files 和两次 status 时，工作台仍有未完成的原生 Git 请求。仅读取 pending 标志无法排除这种重叠。[同仓 Linux 跟踪](../2026-12-27-p09/parity-git-14-https.md#L58)曾观察到 Dart 的 wait4(-1) 取走正常退出的 Git 子进程，Rust 等待同一 PID 时收到 ECHILD。该机制可解释本轮症状。[桥的错误文案](../../../app/lib/bridge/alula_git.dart)无法区分 invalid 和 unavailable，失败作业没有保留系统调用记录，无法确认这两次具体的底层错误。

## 修复与验证

在 SCM 可见时取得同一份 GitOutput。独立 Git 采样前等待在途操作清空、状态读取结束。重命名后立即检查磁盘文件、暂存对比、原文档身份和未保存文本，再恢复同一仓库，执行显式刷新，确认列表的 MD 和 ??。保存前独立核对完整索引，用一次 status 的同一快照验证两条路径。保存后仍检查新文件字节、旧文件缺失和完整索引。没有增加失败重试、延长等待上限或跳过断言。

```powershell
bash scripts/build_core.sh
Push-Location app
flutter.bat test --no-pub --plain-name 'Explorer rename leaves' --reporter expanded test/parity_git_17_move_ui_test.dart
flutter.bat test --no-pub --reporter expanded test/parity_git_17_move_ui_test.dart
Pop-Location
```

Windows 专项连续三轮通过，同文件五项全部通过。GitNexus 的文件上游为三处 P09 文档，未解析的测试内部函数已核查实际引用。

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 477 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4228 通过、14 跳过）和 Harness 100/100。原提交[失败作业重跑](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52959883069/attempts/2)通过，不能仅以重试结果判断修复有效。
