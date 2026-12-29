# Alula Code

简体中文 · [English](README.md)

Alula Code 是一个面向低内存场景的桌面代码编辑器。Flutter 提供窗口、编辑器视图和工作台交互，Rust 负责文本缓冲、文件保存、语法分析和语言服务。项目以固定版本的 VS Code 默认工作流为参考，当前优先完善功能与稳定性，内存目标及实测结果见[性能预算和基准](docs/04-性能预算与测试基准.md)。

## 当前功能

- 打开文件和文件夹，在文件树与打开的编辑器列表中导航，使用多标签和拆分编辑器组。工作台支持恢复会话与布局。
- 使用命令面板、Quick Open 和工作区搜索定位文件、命令与文本。编辑器支持多光标、查找替换、撤销重做和原子保存。
- 使用 Tree-sitter 和随附语法高亮代码。补全、诊断、定义跳转和重命名取决于语言、已安装的服务和项目配置。
- 在源代码管理中切换仓库，比较工作树与索引，按文件、块或选区暂存并提交。可查看提交图、行作者与文件历史，管理分支、标签、储藏和工作树，处理合并冲突并同步远端。

## 试用 Git 工作流

安装系统 Git，从「文件 → 打开文件夹」选择已有仓库。打开「源代码管理」，多仓时先选目标仓库。在改动列表中打开差异，选择需要提交的行并暂存。提交前打开暂存区的差异，确认只包含预期内容。若推送中断，先核对远端分支指向的提交，再决定是否重试。

以上为主线功能。下载包的具体内容以对应发行说明为准。[语言服务复核](docs/diagnostics/2026-12-12-p08/p08-stage-exit.md)与 [Git 复核](docs/diagnostics/2026-12-29-p09/p09-stage-exit.md)列出验证环境和已知差异。内置终端联调、GitHub 真实建仓和三平台完整桌面对照仍待验证。

Windows、Linux 和 macOS 是目标平台。各平台验证进度和仍在开发的能力见[里程碑](docs/03-里程碑计划与验收标准.md)与[功能对照矩阵](docs/11-VSCode功能对照矩阵.md)。

## 下载预览版

便携包与启动说明见 [GitHub Releases](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/releases)。构建和发布新版本的步骤见[发布指南](docs/releases/README.md)。

## 从源码运行

安装 Git、稳定版 Rust、Flutter 3.50.3，以及目标平台的桌面构建工具。先用 `flutter doctor -v` 检查工具链。Windows 需要 Visual Studio 的 C++ 桌面开发工具，Linux 需要 Clang、CMake、Ninja、pkg-config 以及 GTK 3、X11、Xi 和 libmpv 开发库，macOS 需要 Xcode。以下命令从仓库根目录执行。

**Windows（PowerShell）**

```powershell
.\scripts\build_core.ps1
Set-Location app
flutter pub get
flutter run -d windows
```

**Linux / macOS**

```bash
bash scripts/build_core.sh
cd app
flutter pub get
flutter run -d linux   # macOS 改用 -d macos
```

构建脚本将核心动态库和 Git 凭据提示助手复制到 `app/native/`。普通编辑和保存可独立使用。语言服务和测试依赖的安装步骤见[工作台开发说明](app/README.md)。

## 开发

| 路径 | 内容 |
|---|---|
| [`app/`](app/README.md) | Flutter 工作台、编辑视图及 Dart FFI 绑定 |
| [`crates/`](crates/) | Rust 编辑核心、工作区、保存、语法高亮、LSP、Git 和进程监督 |
| [`scripts/`](scripts/) | 核心库构建与仓库校验 |
| [`tools/`](tools/) | 性能采集、诊断和平台验证 |
| [`docs/`](docs/) | [架构](docs/01-目标与总体架构.md)、[技术设计](docs/02-关键技术设计.md)与验收证据 |

在仓库根目录运行 `bash init.sh` 可执行 Rust 测试、Clippy、核心库构建和 Flutter 测试。另跑 `cargo fmt --check` 和 `app/` 下的 `flutter analyze`。[工作台开发说明](app/README.md)列出了独立运行各检查的命令。

参与项目请参阅[贡献指南](CONTRIBUTING.md)、[行为准则](CODE_OF_CONDUCT.md)和[安全政策](SECURITY.md)。

[仓库许可证 · Apache License 2.0](LICENSE)。
