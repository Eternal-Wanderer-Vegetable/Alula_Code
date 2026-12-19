# Alula Code

简体中文 · [English](README.md)

Alula Code 是一个面向低内存场景的桌面代码编辑器。Flutter 提供窗口、编辑器视图和工作台交互，Rust 负责文本缓冲、文件保存、语法分析和语言服务。项目以固定版本的 VS Code 默认工作流为参考，当前优先完善功能与稳定性，内存目标及实测结果见[性能预算和基准](docs/04-性能预算与测试基准.md)。

## 当前功能

- 打开文件和文件夹，在文件树与打开的编辑器列表中导航，使用多标签和拆分编辑器组。工作台支持恢复会话与布局。
- 使用命令面板、Quick Open 和工作区搜索定位文件、命令与文本。编辑器支持多光标、查找替换、撤销重做和原子保存。
- 使用 Tree-sitter 语法高亮。配置相应的语言服务器后，可使用 LSP 补全、诊断、定义跳转和符号导航。
- 查看 Git 状态与变更，比较文件并处理合并冲突。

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

应用启动后，可从「文件 → 打开文件夹」进入项目。语言功能依赖对应的外部 LSP 服务器，普通编辑和保存可直接使用。

## 开发

| 路径 | 内容 |
|---|---|
| [`app/`](app/README.md) | Flutter 工作台、编辑视图及 Dart FFI 绑定 |
| [`crates/`](crates/) | Rust 编辑核心、工作区、保存、语法高亮与 LSP |
| [`scripts/`](scripts/) | 核心库构建与仓库校验 |
| [`tools/`](tools/) | 性能采集、诊断和平台验证 |
| [`docs/`](docs/) | [架构](docs/01-目标与总体架构.md)、[技术设计](docs/02-关键技术设计.md)与验收证据 |

在仓库根目录运行 `bash init.sh` 可执行 Rust 测试、Clippy、核心库构建和 Flutter 测试。[工作台开发说明](app/README.md)列出了独立运行各检查的命令。

参与项目请参阅[贡献指南](CONTRIBUTING.md)、[行为准则](CODE_OF_CONDUCT.md)和[安全政策](SECURITY.md)。

[MIT 许可证](LICENSE)。
