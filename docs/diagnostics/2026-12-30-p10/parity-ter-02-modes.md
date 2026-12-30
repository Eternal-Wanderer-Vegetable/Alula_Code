# TER-02 · 主备屏与终端输入模式（#832）

2026-12-30，Windows 10.0.26300 x64，基于 #831 的 [#919](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/919) 合并提交 `90be0a89`。直接依赖 #830 已随 #918 合入。

## 固定版与夹具

Code-OSS 固定版 [写入和调整大小](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L558-L565)、[主屏识别](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L792)、[无界面序列化](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/ptyService.ts#L1044-L1085)。使用锁定的 @xterm/headless 6.1.0-beta.303，scrollback=0。Rust [解析入口](../../../crates/editor-terminal/src/vt.rs)与[屏幕操作](../../../crates/editor-terminal/src/vt/modes.rs)按主备两页保存网格、滚动区和光标存档。Screen::modes 向后续输入层提供按值快照。

[Windows 录制](../../../crates/editor-terminal/tests/fixtures/parity-ter-02-modes-vim.json)来自真实 ConPty::spawn，设置 TERM=xterm-256color，40×8 启动 Git for Windows 自带的 `vim.exe -Nu NONE -i NONE -n -X -T xterm-256color -c "call setline(1, 'ALULA832')"`（Vim 9.2，补丁 1–1178）。等标记出现并静默约 1.1 秒，ConPty::resize 到 44×10 后写入 `:redraw!` 加 CR。再次等标记和静默后写入 `:qa!` 加 CR，等到退出码 0。三段分别为 533、1206、151 字节，已逐字节核对 JSON 解码与原始录制一致。此处实际 Vim 退出后由 ConPTY 清空主屏，另用 swap 保证非空主屏恢复。

[生成程序](../../../crates/editor-terminal/tests/fixtures/parity-ter-02-modes.cjs)对每次动作读取活动页类型、坐标、每格内容、换行与模式。连续两次生成[参考帧](../../../crates/editor-terminal/tests/fixtures/parity-ter-02-modes.json)一致。只需 Rust 即可[复跑测试](../../../crates/editor-terminal/tests/parity-ter-02-modes.rs)。更新参考帧时才需要前三条命令。

```powershell
npm install --prefix "$env:TEMP/alula-vt-ref" --ignore-scripts --save-exact @xterm/headless@6.1.0-beta.303
$env:NODE_PATH = "$env:TEMP/alula-vt-ref/node_modules"
node crates/editor-terminal/tests/fixtures/parity-ter-02-modes.cjs
cargo test -p editor-terminal --test parity-ter-02-modes -- --nocapture
cargo test -p editor-terminal --test parity-ter-02-vt --test parity-ter-02-rendition
```

## 实测

12 组共 60 个检查点，每段按 1、3、7 字节和整块处理，240 次全部匹配。比较 10 个公开模式字段，另测鼠标报告编码。

| 用例 | 操作与预期 | 结果 |
| --- | --- | --- |
| parity-ter-02-modes-normal | swap、saved、input、reset。47/1047/1049 切屏，ESC 7/8、CSI s/u、1048 保存与恢复。1、66、ESC = 或 >、9/1000/1002/1003、1004、2004、25、RIS | 主屏 main 恢复并补写 !，光标 (5,0)。应用方向键、小键盘、X10/VT200/拖动/移动、焦点、粘贴和光标显隐逐帧一致。SGR 鼠标、像素编码及关闭另有断言 |
| parity-ter-02-modes-boundary | region、origin、rows、columns、edit、wrap、resize。在第 2–4 行滚动，正反索引、插删行列和字符、原点、插入、右侧覆盖、反向换行、尺寸变化 | 滚动区外内容保留，反向边界与位置一致。禁用换行的 1234 后写 567 得 1237，恢复后换行。缩小到 6×4 返回主屏 home。另测 1×1 上的大参数 |
| parity-ter-02-modes-failure | 重复进入备用屏，拒绝 65535×65535 后在半条切屏序列处模拟 EOF。128×128 循环 1000 次切换 | 拒绝尺寸后活动页和光标保持。finish 释放备用屏，保留 main 和坐标 (1,1)，恢复完整滚动区、默认输入模式。重复切屏后仍为绿色粗体，光标保持 |
| parity-ter-02-modes-platform | Windows Vim 实录回放，进入、调整大小、重绘和退出分别检查 | 进入备用屏时方向键、小键盘、焦点、粘贴均开。调整后标记仍在，退出回到主屏 (0,0)，与参考相符。未验证 Unix PTY |

## 资源与限制

备用屏按需分配，退出即释放，不嵌套。各页沿用 524288 格上限，当前每格 20 字节，两屏格数据至多 20 MiB。调整大小先验证并构造新页再替换，短时可能同时持有新旧页，另计行及容器开销。错误退出须由会话宿主调用 finish。此次 resize 保持光标附近的矩形内容，历史和软换行重排归 #834。

[进程树采样](parity-ter-02-modes-probe.json)用 `mem-probe watch --exe <Debug 集成测试 exe> --arg --nocapture --duration 25 --interval 0.02 --label parity-ter-02-modes`，约 0.14 秒、7 个样本，Private Bytes 峰值及尾部 40% 中位均 1.7 MiB，结束进程列表为空。相较[空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md)峰值 204.7、稳态 189.9 MiB，采样对象与运行时长不同，不能据此评估工作台内存增量。

本次不更改 UTF-16 编辑协议、UI、命令、菜单和设置。未验证实际输入事件编码、Win32 输入扩展、同步输出、IME、三平台原生视觉和压力恢复。阶段复核仍由 #911 负责。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 458 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4135 通过、14 跳过）和 Harness 100/100。

[PR #920 首次 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52770091867) 在 Windows 和 Ubuntu 的 Rust 1.101.0 Clippy 报告两处 needless_range_loop。本机原有 1.97 工具链未报告。用隔离的 Rust 1.101.0 在 Windows 复现后，将区域清行和列移动两处循环改为 VecDeque::range_mut，未放宽规则。同版本 cargo clippy -p editor-terminal --all-targets -- -D warnings 和三个 modes 集成测试通过。Cargo 1.101 另提醒根清单的 editor-terminal 工作区依赖尚未使用，留待桥接任务。上方内存采样取自循环调整前。
