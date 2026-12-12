# Windows TEMP 路径回归（#372）

在基线 `09450a6d` 上，将 Windows 子进程的 TEMP/TMP 指向目录 junction。两个定向用例分别读不到产品图标字形、在窗口标题中缺少 Git 的 `Modified` 状态。

- 产品图标主题先按贡献中的目录检查相对位置，再使用解析后的目录读取主题和字体。读取仍检查解析后的文件是否位于扩展目录下。
- 窗口标题在文档路径与 Git 工作树路径的拼写不同时，用实际文件系统路径匹配 Git 状态。模板里的文档路径保留打开时的写法。
- 两个常驻测试在 Windows 创建实际 junction。普通 Windows TEMP、8.3 短路径及同一位置的 junction 路径皆可直接用于测试。

```powershell
cd app
flutter test --no-pub test/parity_thm_08_product_icon_theme_picker_test.dart test/parity_cfg_07_window_title_templates_test.dart
```

指定 junction TEMP 后，修复前 1 项通过、2 项失败，修复后 3 项通过。

默认 TEMP 下，Dart 使用带有 8.3 短路径的临时目录。一次完整 `bash init.sh` 通过，Flutter 2,945 项通过、9 项跳过，Rust 工作区测试、Clippy 和动态库构建全部通过。`cargo fmt --check` 与 `flutter analyze --no-pub` 通过。
