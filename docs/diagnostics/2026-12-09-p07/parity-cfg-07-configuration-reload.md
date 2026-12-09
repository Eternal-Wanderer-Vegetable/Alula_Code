# parity-cfg-07 配置实时生效

Issue #191，前置 #182。设置界面写入和普通文档保存会在写盘成功后把配置路径加入队列。用户设置、工作区清单和根目录配置的文件事件也进入同一队列。工作台在 50 ms 静默窗口后从磁盘读取当前文件，将有效配置交给 Settings 和 Explorer。已有工作区目录监听保留原批处理间隔。语义内容未变化时沿用快照，另一根的配置层和 Explorer 过滤规则继续复用。

监听覆盖直接写入、创建、改名替换与删除。打开的用户设置或工作区文件沿用既有的干净文档重载与脏缓冲区冲突处理。删除清单时移除其设置层，工作区会话保留当前根。JSONC 不完整或读取暂时失败时保留最近一次可用配置。工作区切换时丢弃已离开路径的待处理事件，窗体释放时取消定时器和订阅。清单中的根目录变更、需重启和写入失败的交互属于同阶段其他切片。

## 固定参考

Code OSS 1.145.0，提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。用户设置层汇合原生文件事件和文件服务写入，并用 50 ms 调度重读。目录设置与清单也合并文件事件，资源感知的变化通知再次比较目标资源的有效值。 [用户设置来源](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/configuration/common/configurationModels.ts#L548) · [窗口配置调度](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/configuration/browser/configuration.ts#L162) · [资源感知通知](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/platform/configuration/common/configurationModels.ts#L1219)

## 用例与结果

| 用例 | Windows 自动化观察 |
| --- | --- |
| `parity-cfg-07` 用户设置创建、界面与外部写入 | 子进程首次创建缺失的配置目录与文件，已打开的 Settings 显示字号 15。GUI 写为 19，外部进程连续写 24 和 26，已打开的控件只从 19 更新到 26。无效 JSONC 保留 26，删除后恢复默认，改名写回读取 32。 |
| `parity-cfg-07` 普通文件连续保存 | 通过工作台 JSON 编辑器连续保存工作区缩进 5 和 7，磁盘与已打开的 Settings 都读取 7。 |
| `parity-cfg-07` 多根、清单与切换 | 左根变更为 9 并隐藏左侧文件，右根保持 8，右侧文件可见。删除左根设置后继承清单值，替换及删除清单后刷新工作区层。切换到另一清单后，旧根和旧清单的写入不影响当前结果。 |

## 复测

在仓库根构建原生编辑核心，再从 `app/` 运行专项。另在仓库根运行固定参考探针，参数指向已构建的固定提交工作树。

```text
bash scripts/build_core.sh
cd app
flutter test test/parity_cfg_07_configuration_reload_test.dart test/workspace_watcher_test.dart test/workspace_watcher_recovery_test.dart
```

```text
node tools/vscode-parity/parity-cfg-07.mjs <已构建的固定 Code OSS 工作树>
```

固定参考探针在 Windows 验证文件服务创建、原生文件监听连续外部写入、改名替换、删除，以及资源级通知只命中左根。Flutter 专项使用独立 Dart 进程写盘，在工作台控件中观测操作系统发出的文件事件。

## 本地验证

- Windows 基线 `bash init.sh --fast` 通过，Flutter 2,608 项通过、8 项跳过。首轮全量有两个 Windows 夹具因共享句柄尚未释放而清理失败，功能断言通过。修正夹具后，46 项定向回归通过，完整 `bash init.sh` 重跑通过，Flutter 2,611 项通过、8 项跳过。`cargo fmt --check`、`flutter analyze --no-pub` 和仓库 harness 通过。
- Windows Release 桌面构建通过。空工作台使用隔离用户目录，`mem-probe watch` 以 1 秒间隔采样 45 秒，单进程 Private Bytes 峰值 220.4 MiB，尾部 40% 中位数为 211.1 MiB。项目历史空 MVP 的峰值为 180.2 MiB、稳态为 179.2 MiB。两次测量使用不同阶段的构建，差值覆盖期间所有功能变更。[历史 Windows 基线](../../baselines/2026-10-26/alula-mvp-empty.md)
