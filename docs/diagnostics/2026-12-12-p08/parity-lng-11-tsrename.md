# parity-lng-11-tsrename · JS 和 TS 符号改名与移动时更新导入

关联 #434、P08 / feat-030 和 LNG-11。固定 Code-OSS 提交为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。ABI 97 先按文档配置原生服务，再查询 `rename` 或 `getEditsForFileRename`。符号改名取提供程序的触发范围及拒绝原因，保留每处位置的前后缀语义，进入现有跨文件文本预览。编辑器模块路径改名保留扩展名并使用混合资源事务。Explorer 文件和目录的移动或重命名读取 `js/ts.updateImportsOnFileMove.enabled` 及对应语言旧键。询问模式可以预览导入路径差异并在同一批次移动，清除全部路径编辑可以仅移动资源。自动模式应用同一原子事务。禁用模式使用原有 Explorer 移动入口。[原生改名](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/rename.ts) · [固定版移动和确认偏好](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/typescript-language-features/src/languageFeatures/updatePathsOnRename.ts)

移动使用发生前的文件和文档快照，盘上的移动、缓冲区中的导入修改及标签重新绑定共用回滚和撤销。预览期间任何目标变化使事务失效。无可复用的脚本编辑器时，在工作区信任加载后短暂打开服务文档，查询完成后关闭。未保存的导入和调用方留在编辑器，显式保存后验证驻盘字节。

| 夹具 | Windows x64 预期与实测 |
|---|---|
| 符号改名 | TS 6.0.3 返回声明、导入和重导出的四组引用。别名自身的改名只命中导入绑定和未保存调用，重导出前后缀保留公开别名。工作台复验初始选区、跨文件预览和一次关联撤销 |
| 三种移动策略 | TS 询问模式渲染相对路径、路径别名及重导出的更新。JS 自动模式移动文件并更新导入，无额外确认。禁用模式移动文件且保持原路径文本。排除目录保持原始字节 |
| 取消、并发改动与冲突 | 预览打开后改动冷目标文件会拒绝整批应用，取消后原路径和草稿保留。JS 自动移动后在原位置创建冲突时，Explorer 撤销保留两份文件；清除冲突后一次恢复路径和缓冲区 |
| 无打开脚本与驻盘验收 | 从无 JS/TS 编辑器的工作区移动目录，临时原生文档查询跨目录导入和 tsconfig 映射。显式保存后核对别名路径、相对路径、重导出、BOM、CRLF 和未保存的 Emoji 调用 |
| 资源 | Windows 原生夹具按 0.25 秒采样，Private Bytes 峰值 145.3 MiB，观察结束时无进程。#433 导入整理夹具为 273.5 MiB，空工作台 Release 基线为 204.7 MiB，场景各异。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) |

## 复测

```sh
python scripts/install_tsserver.py
python scripts/install_tsserver_test_sdk.py
cargo test -p editor-core --test p08_tsserver -- --ignored --nocapture
bash scripts/build_core.sh
(cd app && npm_config_offline=true flutter test --no-pub test/parity_lng_11_tsrename_workbench_test.dart test/parity_lng_08_rename_workbench_test.dart test/parity_lng_08_workspace_files_test.dart test/parity_fs_03_test.dart)
npm_config_offline=true bash init.sh
```

[原生两阶段改名和移动夹具](../../../crates/editor-core/tests/fixtures/p08_tsserver_rename.rs) · [工作台预览、取消及恢复夹具](../../../app/test/parity_lng_11_tsrename_workbench_test.dart) · [移动与改名入口](../../../app/lib/workbench/workbench_typescript_rename.dart)

本地记录位于 `E:/temp/alula-434-native-final.log`、`E:/temp/alula-434-flutter-regression.log` 和 `E:/temp/alula-434-memory.json`。原生集成九项通过。Linux 夹具随 CI 运行。跨卷移动、macOS 桌面、ARM64 实机、旧工作区 SDK 的完整改名矩阵及同负载 Release 内存待复验。JSX 成对标签的专门路径另随 JSX 能力复测。
