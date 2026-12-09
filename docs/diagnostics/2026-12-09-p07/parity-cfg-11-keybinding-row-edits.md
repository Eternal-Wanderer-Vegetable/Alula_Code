# parity-cfg-11 图形键位增改删、条件与复位（Issue #211）

## 固定参考

固定 Code-OSS 版本为 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。定义未绑定命令会追加用户规则，添加第二个键会保留原绑定。更改或移除系统键时，以带原键与原条件的负命令禁用默认规则。复位选定用户键后，清除该命令的默认移除规则，使默认键重新参与分派。[固定版编辑服务](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/keybinding/common/keybindingEditing.ts) · [固定版行操作](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/preferences/browser/keybindingsEditor.ts)

Alula 用有效规则的源位置定位选中用户键，支持同命令及同条件下的多键。更改键或条件时，保留记录中的参数、无关字段和相邻注释。系统物理键使用原扫描码写入禁用条目。录制期间显示同键规则数，保存后由现有键位热重载路径刷新表格与实际分派。

写入复用工作台的原子配置保存路径，可拒绝未保存编辑和磁盘冲突，并按实际编辑区间映射打开的 JSON 文档光标。表格在失败时显示错误并保留焦点，随后可重试。

## 复测

1. 执行 `node tools/vscode-parity/parity-cfg-11-keybinding-row-edits.mjs <已构建的固定版源码目录>`。共享用例直接驱动固定版的编辑服务和保存动作。9 个文件编辑结果通过。[共享用例](../../../app/test/fixtures/parity-cfg-11-keybinding-row-edits.json)
2. 构建 Rust 核心，在 `app/` 运行 `flutter test test/parity_cfg_11_keybinding_row_edits_test.dart test/parity_cfg_11_keybinding_recording_test.dart test/parity_cfg_11_keybindings_search_test.dart test/parity_cfg_11_keybindings_table_test.dart test/parity_cfg_10_keybindings_reload_test.dart test/keybindings_test.dart`。88 项通过。
3. 打开图形键位表，为未绑定命令录制 F9，添加 F10，再把第二条改为 F7。编辑 F7 的条件为 `editorTextFocus`。在正文及资源管理器分别按 F7，核对条件分派。删除 F7 后核对 F9 保留。替换一条系统规则，观察其负命令写入，随后复位，核对原规则的图形、磁盘和分派状态。
4. 捕获按键后取消，核对原字节和焦点。另一次捕获期间从外部改写文件，确认工作台拒绝陈旧操作。模拟路径不可写，恢复后重试。验证 BOM、CRLF、Emoji 注释、无关字段和打开文档的选区映射。
5. 在 Platform Availability 的隔离 X11 中以两套 XKB 布局录制和替换同一物理键，再添加第二键、改条件、移除和复位。用生产键位表读取每次落盘结果。[原生 Linux 测试](../../../app/integration_test/keybinding_recording_linux_test.dart)

## 本地门禁

Windows `bash init.sh` 在新建的临时目录中完整复跑通过，Flutter 2,799 项通过、8 项跳过。首次运行的 FS-02 混合选择永久删除用例在清理临时目录时遇到 Windows errno 32。Rust 格式、Flutter 静态分析和 harness 100/100 均通过。
