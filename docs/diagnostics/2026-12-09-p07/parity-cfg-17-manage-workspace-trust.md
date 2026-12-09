# parity-cfg-17 管理工作区信任

Issue #196。文件菜单和命令面板都执行 `workbench.trust.manage`。信任页显示此窗口的状态、各根和清单的适用来源，以及应用级信任列表。添加文件夹复用工作台路径选择框，确认后写入原有信任存储。撤销确认列出受影响的授权路径。多根授权在同一把锁和同一次原子替换中提交，应用重开时从磁盘读取。

## 用例与复测步骤

| 用例 | 操作与检查点 |
| --- | --- |
| parity-cfg-17-manage-entry | 打开单文件夹。从文件菜单选择管理工作区信任，再用 F1 搜索并按 Enter 重开。页面应显示当前根、信任状态和来源。 |
| parity-cfg-17-manage-folder | 添加包含空格、`#` 与 Emoji 的父目录。分别用鼠标和键盘提交、取消。确认添加后子目录继承信任，重建窗口后列表仍在。选择不存在的路径应显示错误且不写盘。 |
| parity-cfg-17-manage-remove | 在继承信任的子目录中确认没有当前文件夹的直接撤销动作。用鼠标或 Tab/Enter 打开信任列表的移除提示，取消保留原授权并回焦。确认移除后状态变为未受信任，重建窗口读回空列表。 |
| parity-cfg-17-manage-choice | 对单文件夹用 Ctrl/Cmd+Enter 打开确认。Esc 取消，Tab/Enter 提交。信任后显示撤销动作，撤销成功后焦点回到添加按钮。 |
| parity-cfg-17-manage-multi | 打开含两个同名根的 `.code-workspace`。取消整组授权后存储仍为空，写入失败也不发布部分授权。重试成功后磁盘应包含两根及清单，页面隐藏整组撤销。切换到包含同样根的另一份清单时，旧根仍有来源，新清单显示无来源，工作区未受信任。 |

## 固定参考

Code OSS 1.145.0，提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。Windows 桌面从受限状态入口打开信任编辑器，实测单目录授予和撤销、父目录授权后隐藏直接撤销、移除父目录后转为未受信任，以及取消选择框后焦点回到添加按钮。编译后的服务探针还验证父目录和当前目录都有授权时禁止直接撤销，以及多根授权写入两个根与清单、切换清单后回到未受信任。Alula 通过工作台模态页面呈现，信任与移除动作均显示待写入的路径并要求确认。 [命令入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/workspace/browser/workspace.contribution.ts) · [信任编辑器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/workspace/browser/workspaceTrustEditor.ts) · [信任服务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/workspaces/common/workspaceTrust.ts)

```text
node tools/vscode-parity/parity-cfg-17-workspace-trust.mjs <已构建的固定 Code OSS 工作树>
bash scripts/build_core.sh
cd app
flutter test test/parity_cfg_17_manage_workspace_trust_test.dart test/parity_cfg_17_workspace_trust_test.dart
```

## 实测证据

Windows 基线 Flutter 2,624 项通过、8 项跳过。专项 10 项通过，其中 4 项运行完整 Workbench、真实 Rust 核心和隔离磁盘存储，覆盖 Windows Ctrl 与 macOS Cmd 的 Flutter 平台变体。既有进程探针补充验证独立进程读取已提交授权及撤销。

Windows 完整 `bash init.sh` 通过。Flutter 2,628 项通过、8 项跳过，Rust 测试、Clippy 和核心库构建通过。`cargo fmt --check`、`flutter analyze --no-pub` 和仓库 harness（100/100）通过。

GitNexus 全范围差异扫描覆盖 10 个文件和 46 个符号，因共享工作台类关联到 348 条流程，评级为 `CRITICAL`。源码复核确认新增页面只由管理命令打开，批量提交由信任页和既有单项写接口调用。全量扫描未报告 `partial` 或 `truncated`。

本切片按需读写现有 1 MiB、4,096 条授权上限的存储。窗口关闭后释放页面与焦点，信任管理没有常驻监听。平台原生交互与跨平台几何对照尚未完成。受限配置求值归 #197，外部文件规则归 #198。
