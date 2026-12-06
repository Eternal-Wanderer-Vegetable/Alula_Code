# Issue #119 Search Editor 重搜与编辑交互

搜索编辑器的查询栏支持提交、取消、匹配选项和文件范围。焦点命令选择查询文字，重搜快捷键从查询栏和结果正文触发。复用命令选择最近使用的 Search Editor，侧开命令创建独立编辑组和文档。配置随工作区会话保存，按 `search.searchEditor.reusePriorSearchConfiguration` 和上下文行数配置继承。

复用 SearchService 和工作台文档编辑事务。修改查询或取消会终止当前搜索并等待进程释放，工作区和文档身份一并核对。取消、进程失败或过期响应保留上次可用结果和手工正文。成功重搜替换结果正文，沿用文档撤销及保存点。纯文件结果和未保存缓冲走相同的路径过滤，结果沿用 Search 的单批上限及 UTF-16 位置口径。 [固定版 Search Editor](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/searchEditor/browser/searchEditor.ts)

## 复测

```powershell
python tools/vscode-parity/parity-src-13-editor-rerun.py E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub --reporter expanded -j 1 test/parity_src_13_editor_rerun_test.dart test/parity_src_12_editor_test.dart test/parity_src_11_quick_text_test.dart test/parity_src_03_test.dart
```

固定版 Windows 桌面以同一 Unicode 夹具通过查询焦点、重搜、手工正文替换、配置复用和侧开。Alula 在 Windows 与 WSL2 各通过 9 项专项测试，以 ripgrep 搜索真实文件，以可阻塞的 Node 子进程验证改词、取消以及旧查询退出。Windows `bash init.sh` 全绿，Flutter 2467 项通过、6 项跳过。未覆盖固定版的进程级取消、原生 macOS、独立 Linux 桌面、全部设置组合以及会话故障恢复。

Windows 上用 Dart AOT 以 500 条记录对比纯文本和反复重搜生成结果，`mem-probe watch --duration 12 --interval 1` 测得进程树 Private Bytes 的峰值 / 稳态分别为 11.9 / 11.9 MiB 和 69.4 / 43.9 MiB。对照 #118 的序列化与读回夹具为 47.4 / 46.4 MiB。完整空窗口的历史基线为 204.7 / 189.9 MiB。三组数据对应各自的负载和采样窗口。 [#118 序列化基线](issue-118-search-editor-file.md) · [空工作区基线](../../baselines/2026-10-26/alula-w2-empty.md)
