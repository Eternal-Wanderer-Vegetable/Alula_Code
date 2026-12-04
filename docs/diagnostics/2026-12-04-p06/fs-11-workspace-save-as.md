# FS-11 工作区另存与根路径重定位

Issue #80 对应 feat-574，基线为 #78 和 #79 合入后的 1a881de0。

| 场景 | 验收行为 |
| --- | --- |
| 保存无标题工作区 | 从文件菜单或命令面板运行“将工作区另存为…”。目标缺少后缀时补上 .code-workspace，并尽可能使用相对于目标目录的路径。 |
| 跨目录另存 | 相对根以目标目录为新基准，显式绝对根和本地文件 URI 对应的根仍以绝对位置保存。重新打开后，根顺序、名称和路径身份一致。 |
| JSONC 配置 | 保存时重新读取源文件。当前窗口提供根顺序和名称，磁盘提供最新配置数据。保留 settings、tasks、launch、显式 schema、未知字段，以及 folders 数组外的注释。活跃根条目的附加字段一并保留。 |
| 失败与重试 | 已有目标要求确认覆盖。先校验目标配置，再经 Rust 原子保存。成功后采用新配置路径并更新最近项目。取消、拒绝覆盖或写入失败时可继续编辑和保存原来的文档。 |

固定版重写 folders 数组，并尽量使用相对路径保存无标题工作区。夹具从不同目录解析保存结果，对照资源身份、名称、绝对与相对路径的选择，并检查配置段和扩展字段。[固定版 Save Workspace As 入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/browser/actions/workspaceActions.ts#L259-L292) · [固定版重定位函数](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/workspaces/common/workspaces.ts#L242-L269)

## 复测命令

    # 固定版 checkout 需含编译后的 out/。
    node tools/vscode-parity/parity-fs-11.mjs "/path/to/pinned-code-oss"
    cargo fmt --check
    bash init.sh
    node scripts/validate_harness.mjs
    cd app
    flutter analyze --no-pub
    flutter test --no-pub test/parity_fs_11_test.dart test/parity_fs_10_test.dart test/parity_fs_09_test.dart test/recent_history_store_test.dart test/welcome_page_test.dart

## 验证记录

- 固定版 4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e 在 Windows 与 WSL2 Ubuntu 24.04 均通过 FS-11 夹具。
- 两个平台的工作台专项各通过 33 项。其中 3 项新增回归验证跨目录重开、无标题根保存与失败恢复，使用真实目录和 Rust 动态库。
- Windows 完整门禁通过，Flutter 通过 2,318 项、跳过 5 项。Rust 格式、测试、Clippy、动态库构建、Flutter 分析和仓库状态校验均通过。
- GitNexus 将命令注册、菜单及配置解析判为 LOW。复用的文件保存路径对话框判为 MEDIUM，其直接调用方为编辑器另存和按编码保存。
- GitNexus 提交前变更检查覆盖 11 个文件、34 个符号和 4 条执行流程，整体风险为 MEDIUM。

## 待验收

macOS 实机、原生窗口交互、跨盘及 UNC 网络卷仍待实机复测。JSONC 的 folders 数组会按活跃根重建，数组内的注释和已折叠的重复根记录随之移除。远程工作区 URI 由后续工作区支持范围决定。
