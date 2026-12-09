# parity-cfg-07 设置生效时机

Issue #192，前置 #191。工作台在同一个配置读盘队列中处理 Settings 写入、普通文件保存和外部修改。即时设置沿用当前窗口的更新路径。用户保存 `window.titleBarStyle` 后，正在使用的标题栏继续使用本次启动的样式，提示会显示已保存值和当前窗口样式。恢复当前样式会撤去提示。相同值的事件只产生一次提示。

取消保留已保存的设置和当前编辑器。确认复用正常关窗的辅助窗口文档移交、本地历史刷新和会话 journal 写入，再启动替代进程。启动配置在显示原生窗口前读取用户 JSONC。显式 `--native-titlebar` 和 `--custom-titlebar` 优先于用户设置，独立新窗口同样经由启动配置求值。

## 固定参考

Code OSS 1.145.0，提交 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。Explorer 监听 `explorer.compactFolders` 并重算压缩节点。桌面端检测 `window.titleBarStyle` 变化，在活动窗口请求完整重启。Web 分支对 `workbench.enableExperiments` 提示重载，宿主以页面重载执行。Alula 本次交付的启动入口为 Flutter 桌面。 [即时生效](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/views/explorerView.ts#L584) · [桌面和 Web 提示](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/relauncher/browser/relauncher.contribution.ts#L150-L244) · [Web 重载宿主](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/host/browser/browserHostService.ts#L623)

## 用例

| 用例 | 自动化观察 |
| --- | --- |
| `parity-cfg-07` 即时更新 | 通过 Settings 关闭 `explorer.compactFolders`，已展开的单子目录链从压缩行变为独立行，磁盘保存为 `false`，无重启提示。 |
| `parity-cfg-07` 取消和下次启动 | Settings 保存 `native` 后取消，当前窗口保留自绘命令中心和未保存草稿。重复写入相同值只刷新即时设置。重新读取同一份 JSONC 和会话 journal 后，窗口采用原生样式，草稿仍可编辑。 |
| `parity-cfg-07` 去重、撤回和确认 | 外部保存引发单一提示。恢复当前应用值时撤去提示。再次变更后确认，启动回调只调用一次，调用时已能读到完整的未保存草稿。 |
| `parity-cfg-07` 命令行优先 | 显式使用 `--custom-titlebar`，Settings 保存 `native`，当前窗口继续采用命令行指定样式。 |

## 复测

构建核心后在 `app/` 运行 Settings、外部配置更新和标题栏启动用例。

```text
bash scripts/build_core.sh
cd app
flutter test test/parity_cfg_07_setting_activation_test.dart test/parity_cfg_07_configuration_reload_test.dart test/window_chrome_configuration_test.dart
```

用固定版的已编译工作树运行桌面分支和 Web 分支的 Code OSS 探针。探针执行上游编译后的配置监听贡献和启动样式查询，使用测试宿主记录重启和重载请求。

```text
node tools/vscode-parity/parity-cfg-07-setting-activation.mjs <Code OSS checkout> --desktop
node tools/vscode-parity/parity-cfg-07-setting-activation.mjs <Code OSS checkout> --web
```

运行桌面发布构建，创建一份未保存文本。在 User Settings 更改 `Window: Title Bar Style`。取消后检查编辑器仍可用和当前标题栏样式，随后正常关闭并重新启动。再更改为另一种样式并确认重启，通过新进程的窗口标题栏和恢复文本验证结果。Linux 与 macOS 使用同一启动配置和平台对应的窗口装饰。

## 实测结果

- Windows Release 使用隔离用户目录。Settings 将样式改为 `native` 后显示重启对话框，进程仍是 15364，客户区上边距保持 1 个物理像素。取消并重复写入同一标题栏值后没有再弹窗，仍可切回未保存文本。正常关窗再打开后，进程 9956 的客户区上边距为 38 个物理像素，系统标题栏与草稿同时可见。
- 在进程 9956 的草稿追加文本，通过外部文件写入将样式改回 `custom`，对话框保留当前的原生标题栏直到确认。点击重启后旧进程退出，进程 16048 显示自绘命令中心，客户区上边距回到 1 个物理像素，恢复的稿件及 journal 均含确认前的完整文本 `CFGNATIVETEST X`。
- Windows 基线 `bash init.sh --fast` 通过，Flutter 2,611 项通过、8 项跳过。修改后 `bash init.sh` 全部通过，Flutter 2,615 项通过、8 项跳过。`cargo fmt --check`、`flutter analyze --no-pub`、两种固定参考探针和 harness 通过。发布构建使用隔离的 Pub 缓存避开本机插件对隐藏 AppData 目录的路径解析问题。
- Linux 和 macOS 的原生重启与窗口装饰仍待实机复验。
