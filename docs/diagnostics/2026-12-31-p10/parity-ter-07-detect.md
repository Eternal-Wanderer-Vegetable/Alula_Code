# TER-07 · 平台 shell 探测与默认配置（#836）

2026-12-31，Windows 10.0.26300 x64，基于 [#923](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/923) 的合并提交 `5c89a950`。直接依赖 #825 已合并。

## 固定版本映射

| Code-OSS | Alula |
| --- | --- |
| [按平台发现与配置覆盖](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalProfiles.ts) | [TerminalProfileDetector](../../../app/lib/terminal/terminal_profile_detector.dart) 从 [P07](../../../app/lib/configuration/configuration_layers.dart) 读取 `terminal.integrated.profiles.{windows,linux,osx}`、同平台 `defaultProfile` 和 `useWslProfiles`。一个请求只用一次配置快照，不写回。工作区信任、文件夹作用域和对象叠加沿用 P07。 |
| [PowerShell 来源](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/base/node/powershell.ts#L250-L305)与 [Windows 候选](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalProfiles.ts#L80-L164) | [Windows 来源](../../../app/lib/terminal/windows_shell_sources.dart)检查稳定版、商店、全局工具、预览版、Scoop 和系统 Windows PowerShell。Git 取 PATH 及常用安装点。检查 cmd、Cygwin、MSYS2、Cmder 启动脚本。只在允许时查 WSL 并过滤 Docker 内部分发版。 |
| [默认值](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalProfileService.ts#L117-L134)、[系统回退](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalProfileResolverService.ts#L238-L272)和[警告](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/terminal/browser/terminalProfileQuickpick.ts#L237-L262) | 已验证的显式配置或 WSL 匹配优先。无效时 Windows 依次尝试 PowerShell、Windows PowerShell、Command Prompt、Git Bash。Unix 优先 SHELL，再查 sh 和已发现的常用 shell。保留禁用项。保守差异为无安全候选时返回空，避免任意自定义命令自动执行。可疑可执行文件或必要脚本均携带路径和提示，自动回退将其排除。 |
| [文件与 WSL 枚举](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/terminal/node/terminalProfiles.ts#L365-L449) | [DesktopProfileProbe](../../../app/lib/terminal/terminal_profile_probe.dart) 使用异步文件访问，候选只查文件。唯一子进程为系统目录下的 `wsl.exe -l -q`，指定 UTF-16LE，1 秒后终止，读取限 64 KiB。取消和超时都会通知枚举结束。 |

## 用例

[测试和夹具](../../../app/test/parity_ter_07_detect_test.dart) 含隔离文件表、可延迟的 WSL 查询，以及真实 Windows 文件系统。重建动态库后执行下列测试，11 项探测和 10 项回归均通过。

```powershell
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_ter_07_detect_test.dart test/parity_cfg_01_defaults_test.dart test/parity_ter_01_bridge_test.dart
Pop-Location
```

| 用例 | 操作、预期与结果 |
| --- | --- |
| parity-ter-07-detect-normal | 提供 7、10、预览 11 和缺文件的 12。命中稳定 10。逐层移除后为预览、系统 PowerShell、cmd、空。PATH 找到非常规 Git 目录，保留两个登录参数。 |
| parity-ter-07-detect-boundary | 空路径、缺环境变量、拒绝访问后继续查 PATH，命中带 Emoji 的程序。工作区信任变化后 null 删除条目，文件夹覆盖无效，原用户 JSON 不变。300 个别名和 65 个路径触发上限，再探测正常。 |
| parity-ter-07-detect-failure | 用未完成的查询模拟阻塞，取消、150 ms 超时、后一次刷新分别完成，旧结果不污染新列表。Cygwin、MSYS2、Cmder 标出实际风险路径，脚本删除即消失。只剩危险项与自定义命令时未静默选择。 |
| parity-ter-07-detect-platform | Windows 检查真实 cmd 与 Windows PowerShell，在临时目录新建含空格的伪可执行文件，命中后删除，回退成功。WSL 夹具过滤禁用、重复和 Docker 项，保留参数边界。Unix 夹具处理注释、重复 zsh 至 (3)、macOS 登录参数和 Linux 独立默认值。 |

## 生命周期与基线

每个使用方持有一个探测器，无常驻扫描或跨请求缓存。主动取消或再次探测会令旧请求失效。默认限时 4 秒，已发出的系统文件查询可稍后结束，返回后停止该次工作。单轮最多 256 个候选、每项 64 个路径、128 个 PATH 目录、2048 个文件检查缓存项。Unix shells 输入 64 KiB，目录枚举最多 512 个条目。结果由调用方持有，设置改变时传入新的 ConfigurationLayers 重跑。

将下列样本保存为临时 836.dart，运行 `dart compile exe --packages=app/.dart_tool/package_config.json <836.dart> -o <836.exe>`，再用 `mem-probe watch --exe <836.exe> --duration 25 --interval 0.02 --label parity-ter-07-detect`。[进程树采样](parity-ter-07-detect-probe.json) 62 个样本，末次约 1.28 秒，Private Bytes 峰值 17.8、末端 40% 中位 17.1 MiB，结束列表为空。首尾均选中 PowerShell，另有 Windows PowerShell、Git Bash 和 Command Prompt。初次 JIT 100 轮包含编译器，峰值 517.6 MiB。AOT 千轮和[空工作台](../../baselines/2026-10-26/alula-w2-empty.md)的 204.7 / 189.9 MiB 测量对象不同，不能推导应用增量。

```dart
import 'package:alula_app/configuration/configuration_layers.dart';
import 'package:alula_app/terminal/terminal_profile_detector.dart';

Future<void> main() async {
  final detector = TerminalProfileDetector();
  const settings = ConfigurationLayers(
    user: {'terminal.integrated.useWslProfiles': false},
  );
  for (var i = 0; i < 1000; i++) {
    final snapshot = await detector.detect(settings);
    if (snapshot.state != DetectionState.ready || snapshot.selected == null) {
      throw StateError('discovery failed at $i');
    }
    if (i == 0 || i == 999) {
      print([i, snapshot.selected?.name, snapshot.profiles.map((p) => p.name)]);
    }
  }
  detector.cancel();
}
```

真实 Windows 测试关闭 WSL 枚举，未在实机验证 WSL、商店或所有替代安装来源。Linux/macOS 系统文件、权限和进程未实测，未接 Unix PTY。选择器、确认框、配置写回归 #837，真实面板启动归 TER-04，本次不执行 #911。GitNexus 对私有 exists、validate、fallback 预报 CRITICAL，其中 Git 差异计算有同名局部函数。核对导入和实际调用，仅新终端模块与夹具引用本库。

## 本地门禁

Windows 本地通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`（0 问题）、`bash init.sh`（Rust 469 通过、31 忽略，全目标 Clippy -D warnings 通过，Flutter 3.50.3 4150 通过、14 跳过）和 Harness 100/100。GitNexus 变更分析覆盖 10 个文件、92 个符号，风险为 LOW。
