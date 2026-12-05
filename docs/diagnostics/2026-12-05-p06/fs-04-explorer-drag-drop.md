# FS-04 · Explorer 内部拖放与跨根拖放

Issue #87 对应 P06 FS-04 / feat-581，基线为 `e93c9976`。实现使用 #85 的复制服务和 #86 的排他移动，沿用 #83 的工作副本迁移。固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。[Explorer 拖放处理器](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/views/explorerViewer.ts#L1499)

| 场景 | 验收结果 |
| --- | --- |
| 同根和跨根 | 默认移动。Windows/Linux 按 Ctrl、macOS 按 Option 切换到复制，释放鼠标时读取修饰键。文件行指向父目录，目录行指向自身，空白区域指向最后一个根。 |
| 多选 | 一起拖动选中的文件和目录。父目录已选中时只处理一次后代，保留空目录、BOM、CRLF 和二进制字节。单文件移动保留打开文档的身份和未保存文本。 |
| 无效落点与取消 | 自身、后代及移回原父目录被拒绝。按 Escape、拒绝移动或拒绝覆盖时，源和目标的整棵目录快照相同。 |
| 同名资源 | 默认复制使用 `copy` 后缀，保留原目标。移动先确认，再询问是否替换同名文件或非空目录，确认完成前整批无写入。替换暂存旧目标，源移动失败时还原旧目标。 |

## 复测

```bash
node tools/vscode-parity/parity-fs-04.mjs /path/to/compiled-code-oss
cargo fmt --all -- --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub test/parity_fs_04_test.dart test/parity_fs_03_test.dart test/parity_fs_10_test.dart
```

- Windows 11 和 WSL2 Ubuntu 24.04 分别通过 14 个固定版场景。夹具运行编译后的拖放命中、移动确认、复制命名和覆盖分支。鼠标落点及确认由适配器输入。磁盘操作使用固定版 FileService 和 DiskFileSystemProvider，逐场景比对两个根的目录和文件字节。
- Flutter 复用相同 JSON，通过鼠标事件、修饰键和实际确认框驱动工作台，调用 Rust 文件服务并验证磁盘快照。专项另验 Escape、macOS Option 组件键位以及替换失败后的目标还原。FS-03 和 FS-10 复测剪贴板操作与工作区根重排。Windows 专项为 33 项通过、1 项跳过，WSL2 专项为 34 项通过。
- Windows `init.sh` 完整门禁通过，Flutter 2,358 项通过、6 项跳过。Windows 与 WSL2 `flutter analyze --no-pub` 均无问题。Rust 格式检查通过，harness 为 100/100。

## 覆盖边界

本次验收集中于同一工作台中的本地目录，跨根样本位于同一卷。跨卷移动沿用文件服务的失败路径，跨窗拖放与系统导入由 FS-04 的后续切片处理。覆盖目标含有打开的文档或工作区根时会拒绝操作。Explorer 的「撤销移动」可将源移回原路径，被替换的旧目标只在移动失败时还原。若文件系统同时拒绝还原，错误会报告旧目标的暂存路径。复制使用默认命名，移动始终需要确认。目录悬停自动展开、符号链接、网络卷以及三平台的桌面原生指针未验收。macOS Option 已通过组件级测试。
