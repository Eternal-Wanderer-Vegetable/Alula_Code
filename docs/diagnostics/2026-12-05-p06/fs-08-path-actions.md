# FS-08 Explorer 路径操作

[Issue #96](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/96) 依赖 #77。Explorer 文件、目录与多根工作区的根菜单提供「路径操作…」。绝对路径保留完整本地路径，相对路径按资源最深层的所属根计算。复制命令和 Quick Open 沿用同一剪贴板写入逻辑。多选中右键点击已选文件时，复制保留选中路径的顺序。

固定版 Code-OSS 1.145.0（`4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`）用每个 URI 的所属根生成相对标签，剪贴板关闭根名前缀。系统定位向原生宿主传完整路径。集成终端收到文件父目录或目录本身。参考：[复制命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/fileCommands.ts#L214)、[系统定位](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/electron-browser/fileCommands.ts#L15)、[终端 cwd](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/externalTerminal/browser/externalTerminal.contribution.ts#L34)。

Alula 的 Windows 定位直接调用 `SHOpenFolderAndSelectItems`。两个分离的 `explorer.exe` 参数曾返回进程启动成功，但没有选中样本。用 Shell API 复测时，Windows 11 文件资源管理器的无障碍树显示「选中 1 个项目」和目标 `notes with space 🐙.txt`。macOS 使用 `open -R`，Linux 通过 FileManager1 定位，失败时打开父目录。macOS 与 Linux 验证命令参数，真实桌面定位仍待复测。

## 复测

- [共享夹具](../../../tools/vscode-parity/fixtures/fs-08/path-actions.json)包含两个同名根和带空格、Unicode 的同名文件。固定版执行 `python tools/vscode-parity/parity-fs-08.py <编译后的固定版源码目录>`。Windows 通过三组检查。四次系统剪贴板读回与预期一致，右根文件提供系统定位入口，参考版集成终端的 `cd` 输出指向右根。
- Windows 在 `app/` 执行 `flutter test --no-pub test/parity_fs_08_path_actions_test.dart test/workbench_explorer_compare_test.dart test/open_editors_view_test.dart test/workbench_quick_open_query_test.dart`。Alula 组件夹具验证实际菜单发送的剪贴板文本、定位目标、终端 cwd、以及原文件内容。
- Windows Shell 复测先将 `ALULA_FS08_NATIVE_FILE` 指向由夹具创建的目标文件，再在 `app/` 执行 `flutter test --no-pub test/parity_fs_08_path_actions_test.dart --plain-name 'Windows Shell selects the fixture file'`。通过 Shell 返回结果和资源管理器的选中状态确认定位。

Windows 本地门禁通过。Git Bash 运行 `init.sh` 前把工作树内的 shell 脚本行尾转为 LF。Rust workspace 测试、Clippy 和核心库构建通过。Flutter 全量 2,381 项通过、6 项跳过。`cargo fmt --check` 与 `flutter analyze --no-pub` 额外通过，harness 为 100/100。

GitNexus 在 `e0f48f89` 工作树检查了 Explorer 菜单、复制与定位入口。单个入口的影响为 LOW，`WorkbenchPage` 为 MEDIUM。重建索引后两次变更扫描均为 CRITICAL，返回 11 个文件与 17 个符号，流程列表有输出上限。部分编辑流程被映射到新增的 Windows Shell 函数。源码调用点核对显示，该函数只经 `revealInFileManager` 从 Explorer、Open Editors 和专项复测进入。

Alula 的终端入口将 cwd 传给工作台的终端宿主回调。默认工作台没有集成终端宿主，选择该项会提示不可用。实际 PTY 与进程生命周期由 P10 验收。固定版终端的多选启动行为与跨根文件比较未纳入 #96 的产品验收。
