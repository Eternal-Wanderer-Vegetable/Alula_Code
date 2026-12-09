# parity-cfg-07 设置损坏与保存恢复

对应 Issue #193。固定参考为 Code OSS 1.145.0，提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。

## 用例与证据

| 用例 | 固定参考（Windows） | Alula（Windows） |
| --- | --- | --- |
| `parity-cfg-07` 外部写入坏 JSONC | JSON 语言服务返回语法错误。配置模型读取完整的 `editor.fontSize: 28`，缺失值的 `editor.tabSize` 不进入模型。 | 打开的 Settings 显示 JSONC 错误和前往原文件的按钮。打开的 JSONC 显示语法标记。配置层使用这次文件中完整的键。 |
| `parity-cfg-07` 单键类型错误、删除及修复 | `editor.fontSize: "large"` 保留在配置模型中并有类型诊断，`editor.tabSize: 5` 仍可读取。删除后本层两个值均缺失。再次保存有效文本后配置和诊断恢复。 | 测试通过独立进程写盘，Problems 显示字号类型诊断，缩进值保持 5。删除后撤销文件层，重新写回后字号生效。 |
| `parity-cfg-07` 外部编辑与冲突恢复 | 用初始 mtime 和 etag 保存得到 `FILE_MODIFIED_SINCE`。保存处理器提供比较和显式覆盖。 | 真实文件事件触发冲突条。比较使用工作台的已保存版本差异视图。比较及关闭后，外部文件字节和 Rust 草稿全文均保持一致。 |
| `parity-cfg-07` 只读、写失败与重试 | 只读保存返回 `FILE_WRITE_LOCKED` 并提供解除只读后覆盖、另存、还原。将目录作为写入目标触发普通保存错误，提供重试、另存、还原。 | 测试为真实文件切换只读属性。首次覆盖失败后，逐字节核对磁盘及草稿。恢复权限后从冲突提示重新确认。在写入入口注入一次 `SaveFailed` 后再次保存，最终输出与预期 BOM、CRLF、Emoji UTF-8 字节逐字节相等，Settings 生效。 |
| `parity-cfg-07` 确认后再发生外部变更 | 固定版探针验证 mtime/etag 失配和保存提示。 | 测试在确认后、核心写入前替换磁盘文件。保存中止，双方内容均保留；显式还原后，草稿采用最新磁盘版本，磁盘字节不变。 |

配置读取包含用户文件、工作区清单的 `settings` 和各根目录配置。清单删除时，已打开工作区保留当前根。损坏配置的重读只恢复能够完整解码的属性值，结构化写入仍要求有效 JSONC。读盘失败时保留最近一次可读值。JSONC 编辑器的 Problems 标记继续使用既有设置 schema。

Alula 对当前配置文档使用既有核心原子保存，在弹出确认前检查保存点，并在实际写入前核对已确认版本的原始字节。只读恢复通过解除权限后重试或另存为。固定版还有解除锁定和提权流程；本切片的恢复流程沿用 Alula 的文件权限处理。测试覆盖写入开始前的变更及失败，文件系统原子替换的实现由既有 FS-14 验证。

## 复测

```text
node tools/vscode-parity/parity-cfg-07-settings-recovery.mjs <已构建的固定 Code OSS 工作树>
bash scripts/build_core.sh
cd app
flutter test test/parity_cfg_07_configuration_reload_test.dart test/parity_cfg_07_setting_activation_test.dart test/parity_cfg_04_settings_json_test.dart test/parity_fs_14_test.dart test/workbench_saved_compare_test.dart
```

参考探针运行固定提交编译后的配置模型、JSON 语言服务、文件服务与保存错误处理器。Alula 验收使用库构建、工作台 widget 测试、实际文件 I/O 和隔离的测试目录。单独的真实桌面交互和截图差异未在这份记录中测量。

## 门禁

- Windows 基线通过，Flutter 2,615 项通过、8 项跳过。改动后首轮全量发现工作区清单打开提示回归，恢复提示后，41 项专项和邻近测试通过，1 项按平台跳过。Flutter 静态检查无问题，Rust 格式门和仓库 harness 检查通过。
- 修复后 Windows `bash init.sh` 全部通过，Flutter 2617 项通过、8 项跳过。
- GitNexus 将工作台状态类的改动映射到大量共用流程，汇总为 Critical。代码路径限定当前配置文件的保存检查，邻近回归覆盖工作区清单、文件服务和通用差异视图。

[配置加载](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/configuration/common/configurationModels.ts#L341) · [文件服务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/files/common/fileService.ts#L457) · [保存错误与动作](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/editors/textFileSaveErrorHandler.ts#L104)
