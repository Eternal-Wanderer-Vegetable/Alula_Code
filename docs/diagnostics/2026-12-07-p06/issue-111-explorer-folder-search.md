# Issue #111 从 Explorer 限定搜索目录

Explorer 的目录和工作区根菜单新增「在文件夹中查找…」。Shift+Alt+F 在目录行获得焦点时执行相同命令。命令复用 Explorer 的当前多选，先确认目录仍存在，再展开搜索范围并将选中路径写入「要包含的文件」。存在查询文本时立即按新范围搜索。编辑或清除路径后可以继续搜索，清空后恢复全工作区。

单根目录使用相对路径。多根使用根名和相对目录，同名根使用可编辑的绝对路径区分。包含范围以最深的所属根解析，整个根与其后代同选时保留整个根。来自目录名的方括号按字面处理，目录前缀相似的兄弟路径保持独立。

## 复测

```powershell
node tools/vscode-parity/parity-src-08-folders.mjs E:/_alula_vscode_ref_4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e
cargo fmt --check
bash init.sh
node scripts/validate_harness.mjs
cd app
flutter analyze --no-pub
flutter test --no-pub -j 1 test/parity_src_08_folders_test.dart test/parity_src_02_test.dart test/parity_src_02_ignore_test.dart test/parity_fs_10_test.dart test/keybindings_test.dart
```

固定版用其目录范围解析、QueryBuilder 和真实 ripgrep，对照单根、同名根、多根、字面目录、整根以及清空范围六种场景。Alula 工作台夹具从实际 Explorer 多选和右键菜单发起查询，核对两根内外匹配，还测试整根键位和清空后搜索。底层专项单独复验最深所属根及整根包含规则。Windows 全量检查通过，Flutter 2451 项通过、6 项跳过，静态分析无问题。WSL2 搜索、Explorer 和键位回归 75 项通过。

## 覆盖边界

提交覆盖现有 Search 侧栏，采用 Flutter 工作台夹具验证输入与焦点。macOS 实机和固定版桌面输入复验待采证。搜索编辑器模式另见 SRC-12，已更改文件限定另见 #112。 [固定版 Explorer 入口](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/search/browser/searchActionsFind.ts) · [固定版范围解析](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/search/common/queryBuilder.ts)
