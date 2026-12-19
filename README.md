# Alula Code

English · [简体中文](README.zh-CN.md)

Alula Code is a desktop code editor designed for a small memory footprint. Flutter provides the windows, editor views, and workbench. Rust handles text buffers, file saving, syntax analysis, and language services. The project uses the built-in workflows of a fixed VS Code version as a reference. Current work focuses on features and stability. See the [performance budgets and benchmarks](docs/04-性能预算与测试基准.md) for targets and measured results.

## Current features

- Open files and folders, navigate the file tree and Open Editors, and work across tabs and split editor groups. Restore workbench layout and session state.
- Find files, commands, and text through the Command Palette, Quick Open, and workspace search. Edit with multiple cursors, find and replace, undo and redo, and atomic file saves.
- Use Tree-sitter syntax highlighting. With a language server configured, use LSP completions, diagnostics, go to definition, and symbol navigation.
- Inspect Git status and changes, compare files, and resolve merge conflicts.

Windows, Linux, and macOS are the target platforms. See the [milestones](docs/03-里程碑计划与验收标准.md) and [feature matrix](docs/11-VSCode功能对照矩阵.md) for platform validation and work in progress.

## Download a preview

Get the portable archives and launch instructions from [GitHub Releases](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/releases). The [release guide](docs/releases/README.md) covers building and publishing new versions.

## Run from source

Install Git, stable Rust, Flutter 3.50.3, and the desktop build tools for your platform. Run `flutter doctor -v` to check your setup. Windows requires Visual Studio's Desktop development with C++ workload. Linux requires Clang, CMake, Ninja, pkg-config, and development libraries for GTK 3, X11, Xi, and libmpv. macOS requires Xcode. Start in the repository root.

**Windows (PowerShell)**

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
flutter run -d linux   # on macOS, use -d macos
```

Choose **File → Open Folder** to open a project. Language features use an external LSP server for the relevant language. Basic editing and saving are available on their own.

## Development

| Path | Contents |
|---|---|
| [`app/`](app/README.md) | Flutter workbench, editor views, and Dart FFI bindings |
| [`crates/`](crates/) | Rust editor core, workspace, saving, syntax highlighting, and LSP |
| [`scripts/`](scripts/) | Core library builds and repository checks |
| [`tools/`](tools/) | Profiling, diagnostics, and platform validation |
| [`docs/`](docs/) | [Architecture](docs/01-目标与总体架构.md), [technical design](docs/02-关键技术设计.md), and validation evidence |

From the repository root, run `bash init.sh` for Rust tests, Clippy, the core library build, and Flutter tests. See the [workbench developer guide](app/README.md) for individual commands.

See the [contributing guide](CONTRIBUTING.md), [Code of Conduct](CODE_OF_CONDUCT.md), and [security policy](SECURITY.md).

[MIT license](LICENSE).
