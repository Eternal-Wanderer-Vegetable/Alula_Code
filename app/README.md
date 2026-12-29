# Alula Code Flutter 工作台

[项目中文说明](../README.zh-CN.md) · [English overview](../README.md)

工作台负责桌面窗口、布局和编辑交互。它经 Dart FFI 向 Rust 编辑核心提交增量编辑。跨语言的文本偏移和长度使用 UTF-16 code unit。

- [`lib/workbench/`](lib/workbench/) 实现文件导航、编辑器组、面板和命令。
- [`lib/editor/`](lib/editor/) 实现编辑视图、差异显示和文本交互。
- [`lib/git/`](lib/git/) 管理 Git 请求与仓库状态，工作台展示源代码管理和差异。[Rust Git 服务](../crates/editor-git/) 调用系统 Git，[进程监督器](../crates/editor-process/)管理子进程。
- [`lib/bridge/`](lib/bridge/) 封装动态库加载、版本化 ABI 和编辑协议。
- [`test/`](test/) 包含单元、组件和真实 FFI 测试。[Rust 示例工作区](test/fixtures/rust-mini/)供需要打开本地文件的测试使用。
- [`integration_test/`](integration_test/) 包含桌面集成测试。

## 开发与测试

安装环境和启动命令见[从源码运行](../README.zh-CN.md#从源码运行)。平台 runner 已包含在仓库中。运行 Flutter 前，先从仓库根目录执行 `bash scripts/build_core.sh`，或在 Windows PowerShell 中运行 `.\scripts\build_core.ps1`。

构建会在 `app/native/` 下生成平台动态库及 `alula-askpass`（Windows 为 `alula-askpass.exe`）。更新 Rust 或 ABI 后重新构建。Windows 上先退出占用该 DLL 的应用或测试进程，再执行复制。

## 语言服务与测试依赖

从仓库根目录执行以下步骤可准备 [CI](../.github/workflows/ci.yml) 使用的 TypeScript 运行时、独立测试 SDK 和 HTML 等服务依赖。需要 Python 3、npm 和网络访问，Windows 上可将 `python3` 替换为 `python`。搜索使用 ripgrep，请将 `rg` 加入 PATH。Git 集成测试需系统 Git。

```bash
python3 scripts/install_tsserver.py
python3 scripts/install_tsserver_test_sdk.py
npm ci --prefix scripts/html-language-server --ignore-scripts --no-audit --no-fund
cargo build -p editor-core --bin async_completion_fake_lsp
```

## 验证

从根目录执行以下命令。先构建核心，随后在 `app/` 目录中解析依赖、分析并测试。

```bash
cargo fmt --check
bash scripts/build_core.sh
cd app
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
```

单独检查 Git 中断恢复时，可在 `app/` 运行 `flutter test --no-pub test/parity_git_20_interrupt_test.dart test/parity_git_20_interrupt_ui_test.dart`，在根目录运行 `cargo test -p editor-git --test remote push::interrupt`。复现实仓与模拟服务的条件见 [P09 记录](../docs/diagnostics/2026-12-29-p09/p09-stage-exit.md)。

根目录的 `bash init.sh` 会运行 Rust 工作区测试、Clippy、核心构建与 Flutter 测试。`--fast` 只跳过 Clippy。两种方式都需要另行准备上述语言依赖，另跑格式和静态分析。缺少条件依赖时核对跳过项，真实平台结果与组件测试分别记录。
