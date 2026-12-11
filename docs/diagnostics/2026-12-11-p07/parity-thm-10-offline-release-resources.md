# parity-thm-10 离线发布包资源与归属（#257）

## 归档核对

基准为 Code OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。验收目录逐项核对固定版的 19 个颜色主题、3 个文件图标主题和 89 条 grammar 声明。颜色主题的 include、图标定义引用的 SVG，以及 grammar 已登记的文件和 notice 均用解包后的路径读回。清单覆盖 252 个 Alula 与随附上游资源，文本在归一化为 LF 后核对 SHA-256，原始 grammar 和二进制资源按字节核对。[固定版贡献清单](../../plans/vscode-builtin-manifests.json) · [发布资源目录](../../../app/assets/release_resources/catalog.json)

| 资源 | 来源及发布包检查 |
| --- | --- |
| 颜色主题与文件图标 | 从固定版 Git 对象核对资源。递归解析颜色 include 和图标路径，依照目录核对适用的 Code OSS MIT 许可和图标 attribution |
| Seti | 许可与固定版第三方 notice 同时随包。源 WOFF 与本地 TTF 的所有字体表一致，`head` 中的校验和与修改时间字段除外 |
| Codicon | 固定版依赖锁选择 `@vscode/codicons` 0.0.46-47，构建时把其字体拷进工作台。Alula 源字体与该包的原始字体哈希一致。Flutter 发布构建使用裁剪后的字体，验收对 657 个注册码点逐一比较字宽与字形边界，并记录安装字体的实际 SHA-256 |
| 编辑器 Line Gap 与 Material Icons | Line Gap 源自 Alula 提交 `4574b0c57aa476cc733d65d4f18d564c66b05b27`。Material Icons 取自 Flutter 3.47.8 固定的 SDK 字体归档，经图标裁剪。四个字体家族及字体路径由实际 `FontManifest.json` 核对，授权、署名与 `NOTICES.Z` 随包可读 |
| Grammar 与转引 | 从包中读取 84 个 grammar 文件和 4 份 notice。实际 HTML 探针递归读取包括 CSS、JavaScript 和 Python 在内的 8 个 scope，并复查未解析引用 |

[Codicons 固定版依赖锁](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/package-lock.json) · [Flutter 字体归档 pin](https://github.com/flutter/flutter/blob/3.47.8/bin/internal/material_fonts.version) · [原始 grammar 验收](parity-thm-10-offline-grammar-assets.md)

## 解包后运行

`--offline-resource-probe` 从空目录创建隔离档案，通过实际工作台及设置热更新路径执行以下步骤。每种状态保存 PNG，并记录正文语法 scope、词元数、编辑器背景、文件图标实际来源及 Explorer 字形。产品只随附一个默认产品图标主题，因此切换复验使用本地测试贡献，以解包产物内的 Codicon 字体创建一个覆盖，再恢复随附默认主题。

| 状态 | 颜色主题 | 文件图标 | Explorer 产品图标 | 活动文件 |
| --- | --- | --- | --- | --- |
| 初次启动 | Dark 2026 | Seti 字形 | 默认 `U+EAF0` | Rust |
| 隔离档案启用本地覆盖 | Light+ | Modern Icons SVG | 本地 `U+EA87` | Rust |
| 恢复默认产品图标 | Dark+ | Minimal SVG | 默认 `U+EAF0` | Rust |
| 从 Explorer 打开第二个样本 | Dark+ | Minimal SVG | 默认 `U+EAF0` | JSONC |

探针在同一工作台内打开第二个文件。采集会核对编辑区像素是否匹配主题，并等待与前几次相异的画面。发布校验另外核对每个主题预期的背景色和 PNG 摘要。

Release 任务从每个实际归档解包并运行同一验收。Linux x64、arm64 使用只有 loopback 的网络命名空间。Windows x64 验收在 Runner 上为待测 EXE 安装并确认有效的入站和出站拦截规则，随后移除规则。macOS x64、arm64 验收将 .app 的签名与架构检查保留在正常流程，并在进程网络沙箱内启动 .app 中的实际二进制。每个平台将 `release-resources.json`、`artifact-verification.json`、grammar 报告及截图上传到 `evidence-offline-resources-<平台>-<架构>`。[Windows Firewall 的程序规则](https://learn.microsoft.com/en-us/windows/security/operating-system-security/network-security/windows-firewall/configure-with-command-line)

macOS x64 的离线探针让签名归档内的可执行文件使用 Skia，macOS ARM64 保留默认 Impeller。x64 验收同时要求引擎日志确认渲染器和四个实际画面通过。发布工作流先上传离线日志和四份画面，再检查使用默认渲染器的普通窗口启动。[Flutter 3.47.8 macOS 渲染设置](https://github.com/flutter/flutter/blob/737ba8f885dc774b53b442759999a312c9461e4e/engine/src/flutter/shell/platform/darwin/macos/framework/Source/FlutterDartProject.mm)

本机 Windows 探针使用同样的 ZIP 内容和空档案。当前本机进程没有管理权限，Windows 断网证据由 Release Runner 验收，另行记录本机的资产与渲染对照。Windows 的普通主窗启动、Linux 的链接依赖和普通主窗、macOS 的签名及 Mach-O 架构均继续独立检查。

## 复测

```sh
python tools/vscode-parity/offline-release-resources.py generate <已构建的固定版 Code OSS> <Flutter 3.47.8 SDK> --check
python tools/vscode-parity/offline-release-resources.py verify <解包的 flutter_assets> <探针输出目录> <解包的 LICENSE> <windows|linux|macos>
```

`generate --check` 需要固定版 Code OSS 的锁定依赖和 Flutter SDK 已下载的 Material Fonts 资产。探针参数与操作系统网络隔离入口见 [Release 工作流](../../../.github/workflows/release.yml)。

## 检查记录

首次 macOS x64 Release 验收报告截图未通过背景色或图像摘要检查。此前探针用第二次 `runApp` 切换文档，日志同时记录旧工作台的会话保存计时器访问已关闭文档并收到 `UnknownDoc`。改用 Explorer 的打开路径，并把画面就绪检查放在探针内。[首次 Release 记录](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/48746753576/job/149852354685)

第二次 macOS x64 Release 运行在第一份 Rust 文档等待 Impeller 画面时退出。工作台检查已识别正确主题、Seti 和默认产品图标，截图像素检查持续报错。Windows 和 macOS ARM64 及两个 Linux 归档同轮通过。[第二次 macOS x64 Release 记录](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/48751206624/job/149867320229)

随后 x64 runner 出现探针阶段信号终止、Flutter SDK 下载连接重置，以及归档验收步骤超时后无日志的情况。将签名与架构校验、离线渲染及普通窗口启动分步执行，并把引擎日志实时写入发布任务和上传目录。[发布任务重试记录](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/48755577053)

隔离工作区的候选通过 bash init.sh。Flutter 419 个测试文件共 2,913 项通过、9 项跳过。Rust 测试、Clippy、核心库构建、cargo fmt --check、Flutter 静态检查、发布脚本语法及 harness 100/100 均通过。GitNexus 入口和加载器为 CRITICAL，已复验普通启动和解包后的探针。

本机 Windows x64 Release ZIP 解包后验证 252 个资源、657 个裁剪字体字形和四种实际渲染状态。ZIP SHA-256 为 55d05d0088859291058b6dd730ebfc628bd77e581d04e232b9705e9c056c4bc4。三个空档案分别跑完实际工作台验收。将 Rust 的 PNG 复制为 JSONC 截图时，校验器定位到这两份重复画面。篡改隔离副本中的 Red 主题后，校验器定位到对应文件并报错。进程树 Private Bytes 对照在同一主机分别启动 #256 和 #257 的空白 Release 窗口，每秒采样，共 30 秒。基线峰值 242.5 MiB、稳态 219.6 MiB，候选峰值 240.2 MiB、稳态 217.1 MiB。[历史 W2 空窗基线](../../baselines/2026-10-26/alula-w2-empty.md) 峰值 204.7 MiB、稳态 189.9 MiB。
