# parity-lng-11-tsfix · JS 和 TS 快速修复与重构

关联 #435、P08 / feat-030 和 LNG-11。固定 Code-OSS 提交为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。ABI 98 在同一文档版本配置格式和用户偏好，再请求 `getCodeFixes`、`getCombinedCodeFix`、`getApplicableRefactors` 或 `getEditsForRefactor`。工作台合并现有 LSP 与原生候选，只使用当前脚本的有效诊断。多处同类诊断使用服务端返回的批量修复 ID，编辑范围由服务端生成。[固定版快速修复](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/quickFix.ts) · [固定版重构](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/refactor.ts)

响应位置沿用 UTF-16。服务端同一位置的连续插入按响应顺序合并。现有工作区预览处理版本、磁盘快照和一次关联撤销。提取可在预览前命名。自定义名称使用临时文档上的原生语义改名合成同一份预览，确认前源缓冲区保持不变，结束后关闭临时文档并回收服务。

| N.2 夹具 | Windows x64 预期与实测 |
|---|---|
| 单个和同类批量诊断 | 两处 TS2304 返回原生导入及批量修复选项，合并修复只加入一次导入。TS2339 返回跨文件插入方法及换行，预览和一次撤销覆盖真实编辑 |
| 原生重构可用性 | 选择 `import` 时保留原生拒绝原因；选择 `left + right` 时原生提取内部函数并给出新名称和定位 |
| 提取与命名 | 自定义名称同时更新调用和声明。确认前源文本不变，应用后选中新名称，一次撤销恢复原文 |
| 事务和失效 | 取消批量预览保留原文。冷目标在预览后发生磁盘变化时拒绝整批提交，目标及源文本保留。诊断所属文档版本变化后拒绝应用 |
| 编码与进程 | 夹具包含 UTF-16 代理对和 CRLF/BOM。原生快速修复夹具按 0.25 秒采样，Private Bytes 峰值 150.5 MiB、结束进程数为零。空工作台 Release 基线为 204.7 MiB，两次采样负载不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) |

## 复测

```sh
python scripts/install_tsserver.py
python scripts/install_tsserver_test_sdk.py
cargo test -p editor-core --test p08_tsserver -- --ignored --nocapture
bash scripts/build_core.sh
(cd app && npm_config_offline=true flutter test --no-pub test/parity_lng_11_tsfix_workbench_test.dart test/parity_lng_08_code_action_workbench_test.dart test/parity_lng_11_tsrename_workbench_test.dart test/parity_lng_10_tsdiag_workbench_test.dart test/parity_lng_09_save_workbench_test.dart)
npm_config_offline=true bash init.sh
```

[原生协议夹具](../../../crates/editor-core/tests/fixtures/p08_tsserver_code_actions.rs) · [工作台预览与撤销夹具](../../../app/test/parity_lng_11_tsfix_workbench_test.dart)

带不透明服务端命令的修复显示为禁用。输入额外目标的交互式重构未启用。单文件提取支持应用前自定义命名，其他返回原生定位的操作应用后定位编辑器。macOS 桌面、ARM64 实机和同负载 Release 内存待复验。Linux 夹具随 CI 运行。
