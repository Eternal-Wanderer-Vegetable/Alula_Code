# TER-02 · VT 字节回放与主屏（#830）

2026-12-30，Windows 10.0.26300 x64，基于 `970099ed`。依赖 #825 已随 [#912](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/912) 合入。

## 固定版入口与选型

[Code-OSS XtermSerializer](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/ptyService.ts#L1044-L1081) 和 [浏览器写入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/xterm/xtermTerminal.ts#L558-L560)共用 xterm 语义。[锁文件](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/package-lock.json#L5500-L5513)分别固定 headless 6.1.0-beta.303 和浏览器版 6.1.0-beta.304。对拍使用前者的字节入口，核对安装包 integrity 一致。固定版服务本身接收解码后的字符串，非法传输字节以 headless 的 Uint8Array 行为为参考。

| 方案 | 许可和选择依据 |
| --- | --- |
| xterm.js | MIT。直接复用 JS 组件可贴近固定版，但会让 Rust 核心需要额外运行时。仅用于离线生成期望值，不分发 npm 包。 |
| [vt100 0.18.1](https://docs.rs/vt100/0.18.1/vt100/struct.Parser.html) | MIT。已有 process 和 screen 接口。仍需独立追踪错误字节边界并核对内部网格的延迟换行和清除行为。 |
| [vte 0.15.0](https://docs.rs/vte/0.15.0/vte/struct.Parser.html) | Apache-2.0 或 MIT。提供解析回调，网格、恢复计数和参数溢出策略仍由宿主负责。 |
| [Rust 解析器](../../../crates/editor-terminal/src/vt/parser.rs)和[主屏](../../../crates/editor-terminal/src/vt.rs) | 采用仓库 MIT 下的自有实现。有限状态按字节推进，直接控制超限丢弃、偏移和可观察网格。代价是每个新控制序列需要自行维护与对拍。没有新增运行时依赖。测试复用工作区 serde_json。 |

## 复跑

在仓库根目录执行以下命令。正常测试直接读取[已提交的参考结果](../../../crates/editor-terminal/tests/fixtures/parity-ter-02-vt.json)，无需 Node 或网络。重新取样时将 `NODE_PATH` 指向单独安装固定包的 node_modules，再执行[生成程序](../../../crates/editor-terminal/tests/fixtures/parity-ter-02-vt.cjs)。每条流在独立终端上关闭历史，使用指定行列、默认选项和 allowProposedApi。参考端等待每次写回调，并断言整块和逐字节一致。NUL 标记空单元格，与真实空格区分。

```powershell
npm install --prefix "$env:TEMP/alula-vt-ref" --ignore-scripts --save-exact @xterm/headless@6.1.0-beta.303
$env:NODE_PATH = "$env:TEMP/alula-vt-ref/node_modules"
node crates/editor-terminal/tests/fixtures/parity-ter-02-vt.cjs
cargo test -p editor-terminal --test parity-ter-02-vt -- --nocapture
```

[集成用例](../../../crates/editor-terminal/tests/parity-ter-02-vt.rs)将相同字节按整块、每次一字节、64 个固定种子每次 1–11 字节喂入。150 组共 9900 次，检查行列、每格字符、光标和每行 wrapped，另核对所有切分下的异常记录一致。

| 用例 | 操作与预期 | 实测 |
| --- | --- | --- |
| parity-ter-02-vt-normal | normal、utf8、position、relative、index、reverse 覆盖 CR/LF、BS、HT、BOM、多字节单列字符、相对及绝对定位、正反向索引。五个 erase 样本覆盖 ED、EL、ECH | 逐格一致。normal 光标 (9,1)，utf8 为 (2,1)，坐标从零开始 |
| parity-ter-02-vt-boundary | pending、wrap、scroll、linefeed 和 margin 5 个起始状态 × 26 种操作，覆盖满行与跨行。另测 1×1 和分配边界 | 初次扩展发现 22 处差异，调整满行 BS、RI、EL、ED 和硬换行标记后全部一致。写满 4 列的光标为 (4,0)，下次打印才换行 |
| parity-ter-02-vt-failure | cancel、invalid、reset、unknown，另测未完成的 CSI、OSC、UTF-8 和超长数字。按已经消费的字节数定位 | CAN 在 8，非法流两次错误最后在 4，打断 CSI 的 ESC 在 9。结束部分序列后可继续输入。16 MiB 数字到第 132 字节报告一次超限，直到 D 结束均忽略，后面的 ! 出现在 (1,0)。128 位数字饱和定位到末行，RIS 清空后重新显示 OK |
| parity-ter-02-vt-platform | Windows ConPTY 12×4，cmd /d /q /c "echo 0123456789ABC&echo Second&echo Third&echo Last"，退出 0，保留全部 130 字节控制流 | 四行分别为 Second、Third、Last 加 8 个实空格和空行。光标 (0,3)，无异常。Unix PTY 未实测 |

## 边界与资源

每个 Terminal 持有一屏，最多 4096 行且不超过 524288 格，分配前拒绝超限。滚动复用行，随实例释放。解析器存储不超过 128 字节的 CSI 内容、4 字节 UTF-8 暂存和固定统计，未知字符串不保留内容。finish 丢弃残余半包并记录异常。调用方用 feed 后的累计 consumed 观测处理进度，不自动操作 PTY 或发送确认。

[Windows 进程树采样](parity-ter-02-vt-probe.json)用 `mem-probe watch --exe <Debug 集成测试 exe> --arg --nocapture --duration 25 --interval 0.02 --label parity-ter-02-vt`。约 0.15 秒，7 个样本，Private Bytes 峰值与末端 40% 中位均 3.1 MiB，结束进程列表为空。相对最近[空工作台基线](../../baselines/2026-10-26/alula-w2-empty.md)的 204.7 / 189.9 MiB，测试进程、构建模式及负载均不同，不能据此推算工作台开销或长期稳态。

此处只验单列字符和主屏。样式与 OSC 状态、备用屏与输入模式、宽字符与字素、滚动历史、桥接依次归 #831–#835。未变更 UTF-16 编辑协议、命令、菜单、设置与 UI。没有跑浏览器渲染、三平台设备交互、压力与磁盘故障验收，未认定 N.2 或 #911 通过。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 451 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4135 通过、14 跳过）和 Harness 100/100。
