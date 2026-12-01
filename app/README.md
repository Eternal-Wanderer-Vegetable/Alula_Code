# Alula Code Flutter 工作台

[项目中文说明](../README.zh-CN.md) · [English overview](../README.md)

工作台负责桌面窗口、布局和编辑交互。它经 Dart FFI 向 Rust 编辑核心提交增量编辑。跨语言的文本偏移和长度使用 UTF-16 code unit。

- [`lib/workbench/`](lib/workbench/) 实现文件导航、编辑器组、面板和命令。
- [`lib/editor/`](lib/editor/) 实现编辑视图、差异显示和文本交互。
- [`lib/bridge/`](lib/bridge/) 封装动态库加载、版本化 ABI 和编辑协议。
- [`test/`](test/) 包含单元、组件和真实 FFI 测试。[Rust 示例工作区](test/fixtures/rust-mini/)供需要打开本地文件的测试使用。
- [`integration_test/`](integration_test/) 包含桌面集成测试。

## 开发与测试

安装环境和启动命令见[从源码运行](../README.zh-CN.md#从源码运行)。平台 runner 已包含在仓库中。运行 Flutter 前，先从仓库根目录执行 `bash scripts/build_core.sh`，或在 Windows PowerShell 中运行 `.\scripts\build_core.ps1`。

单独运行 Flutter 测试前，先在仓库根目录执行 `cargo build -p editor-core --bin async_completion_fake_lsp`，为真实 FFI 测试准备模拟语言服务器。随后在 `app/` 中运行：

```bash
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
```

在仓库根目录运行 `bash init.sh` 也会准备这些依赖并执行全量 Flutter 测试。
