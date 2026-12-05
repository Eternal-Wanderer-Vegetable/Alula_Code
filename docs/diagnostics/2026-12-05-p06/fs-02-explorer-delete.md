# FS-02 · Explorer 删除与回收站

Issue #84 对应 feat-578，基线为 `a5f69508`，依赖 #73 的本地文件服务。Explorer 资源菜单、命令和键盘共用 `moveFileToTrash` 与 `deleteFile` 两个入口。Windows 和 Linux 使用 Delete 或 Shift+Delete。macOS 可用 Cmd+Backspace 或 Cmd+Option+Backspace，Delete 也可移到回收站。

| 场景 | 证据 |
| --- | --- |
| 确认与取消 | 两条路由分别确认。脏文件和目录中的脏文档有明确提示。取消后磁盘字节、缓冲与 Explorer 焦点仍可使用。确认期间变脏或版本变化时停止操作。 |
| 多选 | 文件与目录可以混选。选中父目录时，已有选中的子路径只处理一次。工作区根及包含工作区根的目录受保护。 |
| 原生回收站 | Windows 探针通过 Shell 从真实回收站按本次唯一文件名找到原路径记录，执行还原后逐字节核对。Linux 探针核对 FreeDesktop Trash 的条目及源路径记录，再把夹具文件恢复到原路径并核对字节。 |
| 失败 | 已消失目标返回失败。回收站路由报告失败并保留永久删除入口供用户另行发起。批量处理按实际成功路径更新编辑器和树，失败项可见。 |
| 永久删除与撤销 | 另行确认后移除文件或文件夹。工作台可用“撤销永久删除”或 Explorer 焦点下的 Ctrl+Z（macOS 为 Cmd+Z）恢复最近一批中已保存快照的普通文件。快照按批合计 5,000,000 字节、最多 256 个文件。恢复核对原始字节并拒绝覆盖同路径新文件。目录、链接、超过预算以及无法读取的文件没有快照。 |

ABI 58 把删除与恢复接入 Rust 本地文件服务。Windows 使用 Shell 的 `FOFX_RECYCLEONDELETE`，Linux 使用 FreeDesktop Trash，macOS 调用系统 Trash。永久删除在后台 isolate 执行，恢复通过同目录暂存文件的排他持久化。Rust 按工作区根校验路径，链接资源可以作为叶项删除。辅助窗口、模态编辑器中的相关文档，以及正在保存或合并的相关文档，需要先释放或完成操作。

## 复测

```bash
node tools/vscode-parity/parity-fs-02.mjs /path/to/compiled-code-oss
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_fs_02_test.dart test/parity_fs_01_rename_test.dart test/workbench_explorer_compare_test.dart
dart run tool/fs_02_native_probe.dart
```

Linux 在隔离的 Trash 目录中执行探针。将 `XDG_DATA_HOME` 指到普通文件可注入真实的原生回收站失败。

```bash
XDG_DATA_HOME="$(mktemp -d)" dart run tool/fs_02_native_probe.dart
XDG_DATA_HOME="$(mktemp)" dart run tool/fs_02_native_probe.dart --expect-trash-failure
```

## 验证记录

- Windows 11 的 `init.sh` 全量门禁通过，Flutter 2,329 项通过、5 项跳过。Dart 静态分析通过，仓库 harness 为 100/100。FS-02 专项在 Windows 和 WSL2 Ubuntu 24.04 各通过 5 项。
- 两个平台运行固定版夹具并核对永久删除快照中的原始字节。Windows Shell 回收站条目与原路径一致，原生还原后逐字节一致。WSL2 FreeDesktop Trash 成功移入并取回，同时验证了回收站目录不可用时保留源文件。
- Windows `mem-probe` 以 50 毫秒间隔分别采集 6 秒。使用同一 Dart 进程夹具，空闲私有内存尾部中位数为 209.8 MiB，执行永久删除并持有 5,000,000 字节快照时为 230.0 MiB，差约 20.2 MiB。两组启动峰值均约 292 MiB。现有 189.9 MiB 基线来自空闲 Release 工作台，采样进程与操作不同。[仓库内存基线](../../baselines/2026-10-26/alula-w2-empty.md)

## 固定版对照和覆盖边界

共享夹具锁定 Code-OSS 提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，运行编译后的 Explorer 确认处理器与批量删除计划。持久化字节由固定版磁盘 FileService 读取及写回。固定版回收站在 headless 对照中采用适配器，Alula 回收站由独立原生探针验收。固定版失败弹窗可以发起第二次永久删除确认，Alula 在失败通知后由用户单独重新发起。Alula 保留每次确认，常规小文件撤销仅保留最近一次永久删除。回收站条目通过操作系统还原。[固定版 Explorer 删除](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/fileActions.ts#L87-L251) · [固定版批量删除](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/bulkEdit/browser/bulkFileEdits.ts#L225-L283)

macOS 实机 Trash、第三方文件管理器还原、网络卷和真实窗口键鼠属于待覆盖项。macOS 键位在 Flutter 平台变体中运行。
