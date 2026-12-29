# Alula Code

English · [简体中文](README.zh-CN.md)

Alula Code is a desktop code editor designed for a small memory footprint. Flutter provides the windows, editor views, and workbench. Rust handles text buffers, file saving, syntax analysis, and language services. The project uses the built-in workflows of a fixed VS Code version as a reference. Current work focuses on features and stability. See the [performance budgets and benchmarks](docs/04-性能预算与测试基准.md) for targets and measured results.

## Current features

- Open files and folders, navigate the file tree and Open Editors, and work across tabs and split editor groups. Restore workbench layout and session state.
- Find files, commands, and text through the Command Palette, Quick Open, and workspace search. Edit with multiple cursors, find and replace, undo and redo, and atomic file saves.
- Highlight code with Tree-sitter and bundled grammars. Completion, diagnostics, go to definition, and rename depend on the language, installed services, and project settings.
- Switch repositories in Source Control, compare the working tree and index, and stage files, hunks, or selected lines before committing. Inspect the commit graph, blame, and file history. Manage branches, tags, stashes, and worktrees, resolve merge conflicts, and sync with remotes.

## Try the Git workflow

Install Git and choose **File → Open Folder** to open an existing repository. In **Source Control**, select the target repository if several are open. Open a changed file, select lines in the diff, and stage the selection. Review the staged diff before committing. If a push is interrupted, check which commit the remote branch points to before retrying.

These features describe the main branch. Check the release notes for the contents of each download. The [language service review](docs/diagnostics/2026-12-12-p08/p08-stage-exit.md) and [Git review](docs/diagnostics/2026-12-29-p09/p09-stage-exit.md) document the environments tested and known differences. Integrated terminal workflows, live GitHub repository creation, and full desktop comparisons on all three platforms still need verification.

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

The build script stages the core library and the Git prompt helper in `app/native/`. Basic editing and saving work independently of language services. See the [workbench guide](app/README.md) for language service and test dependencies.

## Development

| Path | Contents |
|---|---|
| [`app/`](app/README.md) | Flutter workbench, editor views, and Dart FFI bindings |
| [`crates/`](crates/) | Rust editor core, workspace, saving, syntax highlighting, LSP, Git, and process supervision |
| [`scripts/`](scripts/) | Core library builds and repository checks |
| [`tools/`](tools/) | Profiling, diagnostics, and platform validation |
| [`docs/`](docs/) | [Architecture](docs/01-目标与总体架构.md), [technical design](docs/02-关键技术设计.md), and validation evidence |

From the repository root, run `bash init.sh` for Rust tests, Clippy, the core library build, and Flutter tests. Run `cargo fmt --check` separately and run `flutter analyze` in `app/`. See the [workbench developer guide](app/README.md) for individual commands.

See the [contributing guide](CONTRIBUTING.md), [Code of Conduct](CODE_OF_CONDUCT.md), and [security policy](SECURITY.md).

[Repository license · Apache License 2.0](LICENSE).
