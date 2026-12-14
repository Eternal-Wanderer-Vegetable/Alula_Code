# parity-lng-09-picker · 文档色块与颜色表示

关联 #424、P08 / feat-030、LNG-09。ABI 87 传送文档颜色与表示请求，按服务协商的位置编码转换，Flutter 按文档 UTF-16 绝对范围布置色块。颜色面板从色块打开，保留半透明预览及所选表示，选择应用后将主编辑和附加编辑一起提交。色块限额、鼠标触发方式及内置识别读当前资源的配置。[LSP 文档颜色](https://raw.githubusercontent.com/microsoft/language-server-protocol/gh-pages/_specifications/lsp/3.17/language/documentColor.md) · [LSP 颜色表示](https://raw.githubusercontent.com/microsoft/language-server-protocol/gh-pages/_specifications/lsp/3.17/language/colorPresentation.md) · [固定版色块检测](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/colorPicker/browser/colorDetector.ts) · [固定版颜色编辑](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/colorPicker/browser/colorPickerParticipantUtils.ts)

| 夹具 | Windows x64 预期与实测 |
|---|---|
| 位于 emoji 后的同色值 | 包含 BOM 与 CRLF 的文件由 UTF-8 夹具返回两个同色范围。鼠标在第二个色块上打开相邻面板，显示原始半透明颜色。拖动不透明度，按 Enter 切换 RGBA 表示并应用。第一处保持原值，附加标记编辑和第二处文本由一次撤销恢复，磁盘字节保持原样 |
| 关闭、取消及过期 | Escape 关闭面板并保留原文。主编辑指向相邻同色值时拒绝应用。请求期间编辑文档会关闭面板并取消旧请求，迟到结果未重开面板。将色块配置设为 false 后移除色块 |
| 多视图 | 分屏中每个视图显示同一文档的色块。一个视图应用表示后，两个输入镜像和色块均更新 |
| 内置与只读 | 无语言服务时识别 HEX、RGB(A) 和 HSL(A)。无标题文档应用表示并撤销。文件只读属性阻止应用，工作台显示只读状态后，色块仍可见而点击不会打开面板 |
| 真实 CSS 服务 | Windows x64 上运行 vscode-langservers-extracted 4.10.0 的 CSS 服务，经 ABI 87 返回两个颜色和八种表示。对第二个颜色应用不透明度 0.25 的 RGBA 编辑，Rust 全文核对第一处原样、第二处文本正确。工作台的附加编辑由受控协议夹具验证 |

## 复测

```sh
bash scripts/build_core.sh
cargo build -p editor-core --bin async_completion_fake_lsp
cargo test -p editor-lsp document_colors
(cd app && flutter test --no-pub test/parity_lng_09_picker_workbench_test.dart test/parity_lng_09_inlay_workbench_test.dart test/editor_inline_overlay_test.dart test/parity_lng_09_format_workbench_test.dart test/parity_lng_09_save_workbench_test.dart)
bash init.sh
```

[工作台验证](../../../app/test/parity_lng_09_picker_workbench_test.dart) · [UTF-8 协议夹具](../../../crates/editor-core/src/bin/async_completion_fake_lsp.rs) · [颜色转换与范围校验](../../../crates/editor-lsp/src/document_colors.rs)

专项及相关回归 54 项通过。Windows 工作台夹具进程树 Private Bytes 峰值 1,095.7 MiB，包含 Flutter 编译器和测试宿主。空工作台 Release 基线 204.7 MiB，运行场景不同。[Release 基线](../../baselines/2026-10-26/alula-w2-empty.md) · 本地采样 E:/temp/alula-424-memory.json · CSS ABI 样本 E:/temp/alula-424-css-ffi.log

内置扫描检查前 65,536 个 UTF-16 单元，支持数值 HEX、RGB(A) 和 HSL(A)。语言服务可返回其自身支持的格式。原生颜色列表最多 5,000 条，面板最多显示 24 种表示。应用由显式按钮或键盘确认。macOS 原生窗口、触控板及同场景 Release 内存未实测。
