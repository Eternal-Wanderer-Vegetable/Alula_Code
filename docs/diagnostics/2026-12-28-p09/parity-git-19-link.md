# #708 · 复制文件或选区链接并从历史打开 GitHub

Windows x64，Flutter 3.50.3，Git for Windows 2.56.0.windows.3，Node v24.22.1。固定参考为 [Code-OSS 4bda7217](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/github)。`$ref` 指向该提交的独立检出。

## 固定版入口、预期与观测

[对照夹具](../../../tools/vscode-parity/fixtures/git-19/link.cjs)从固定版抽取 commands.ts、links.ts 和 util.ts 的函数。编辑器、分支数据、剪贴板、确认框与浏览器用替身。菜单和命令注册按 package.json 及 commands.ts 189–232 对照。没有新增快捷键或配置。

| 固定版入口 | 预期和实测 |
| --- | --- |
| file/share · github.copyVscodeDevLinkFile | useSelection 为 false，链接到 blob/分支，不附加文件名或行号。 |
| editor/context/share、editor/lineNumber/context · github.copyVscodeDevLink | 取文件及主选区。单行和光标为 #L2，跨行从首行第 3 列到第三行第 1 列为 #L1-L3。列号不进地址。右键行首在选区外时只取该行。 |
| explorer/context/share、editor/title/context/share · github.copyVscodeDevLinkWithoutRange | 包含所指文件但没有片段。 |
| github.openOnVscodeDev · commands.ts 24–34 | 返回文件 URI，不附加行号，不要求分支已发布。以上命令均以当前分支名优先，游离 HEAD 取提交 ID。稳定版为 vscode.dev/github，Insiders 由应用名选择子域。 |
| github.graph.openOnGitHub、github.timeline.openOnGitHub · commands.ts 156–176 | 按所选提交查询远端分支，从包含该提交的 GitHub 远端中优先取 upstream，其次 origin，最后取首个匹配项。链接指向 github.com 的 commit/完整提交号，无合适远端时提示。 |
| links.ts 132–176、211 起，util.ts 74–78 | 文件按跟踪远端优先，其次首个匹配的 fetch URL。分支和路径逐段编码。未发布时取消不复制。有本地提交、落后上游或文件更改时分别提示推送、拉取或提交。 |

## Alula 实现与复测

[工作台入口](../../../app/lib/workbench/workbench_git_github_links.dart)通过“文件 → 共享”、编辑器及行号右键、资源管理器和编辑器标签右键提供相应操作。Graph 和 Timeline 选择实际提交后使用“在 GitHub 上打开”。[链接生成](../../../app/lib/git/git_github_links.dart)只采用不带凭据的 github.com HTTPS 或 git@github.com 地址。远端目录内的不可用项不参与选择，不读 push URL。选区用 Rust UTF-16 文档行边界，保持方向无关。外部打开前显示完整地址供确认。

- [Rust 监督器](../../../crates/editor-git/src/runner.rs)仅新增一组只读 for-each-ref 参数。要求 40 或 64 位十六进制提交号、固定命名空间和输出模板。最多使用 1,024 条远端引用，第 1,025 条触发拒绝。文件读取最多取 10,000 条状态，截断时提示检查。无新常驻缓存或轮询。
- [测试](../../../app/test/parity_git_19_link_test.dart)在临时仓库提交带 BOM、CRLF 和 😀 的 `中文 #.txt`。为本地分支 `feat/分支` 设置 origin 跟踪引用，同时设置 upstream 和含模拟凭据的无效远端。仅更新本地引用，不连接这些仓库。选区反向，复制结果和固定版均为 `https://vscode.dev/github/Fork/Repo/blob/feat/%E5%88%86%E6%94%AF/%E4%B8%AD%E6%96%87%20%23.txt#L1-L3`。无范围去掉片段，分支命令止于分支，右键首行仅保留 #L1。
- 两个历史入口均得到 `https://github.com/Source/Repo/commit/<完整 ID>`。移除 upstream 引用后退到 Fork。验证祖先提交、尚未推送的提交、游离 HEAD、未提交更改、仓库之外路径及无匹配远端。工作台确认取消未调用启动器，启动器返回失败显示通知。取消发布和移除可用远端后剪贴板未新增写入，文件和 HEAD 保持不变。

```powershell
node tools/vscode-parity/fixtures/git-19/link.cjs $ref
cargo test -p editor-git graph_refs_requires_a_bounded_read_only_projection
bash scripts/build_core.sh
Push-Location app
flutter test --no-pub test/parity_git_19_link_test.dart test/parity_git_07_details_test.dart test/parity_git_08_timeline_test.dart test/text_diff_test.dart test/parity_git_19_picker_test.dart test/parity_git_06_gutter_test.dart test/rust_text_input_field_test.dart
Pop-Location
```

定向测试合计 41 项通过。在隔离 Windows 桌面，以独立 Release 取证入口调用工作台已注册的打开命令。查看[确认地址](git-link/link.png)，点击[取消返回](git-link/cancelled.png)，没有启动外部进程打开网页，Git 状态仍干净。标准版、取证版和 app/native 的核心库及 Askpass 程序 SHA-256 分别一致。[标准版空窗采样](git-link/708-after.json)每秒一次，共 30 个样本。进程树私有字节峰值 233.5 MiB，尾段中位数 218.3 MiB，比[上项](git-picker/707-after.json)低 0.3 MiB、比[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 39.1 MiB。该采样未覆盖历史查询期间的峰值。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 430 项通过、31 项忽略，Clippy 零警告，Flutter 4,087 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 18 个文件、41 个符号、4 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险中等。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- Alula 为稳定版。菜单按现有布局接入，打开命令直接显示外部确认框，未实现 Continue Edit Session 或 Notebook。无匹配仓库时提示，不向其他仓库拼接工作区外路径。依赖本地跟踪引用，不能证明远端此刻仍含该提交。
- 需要发布、推送、拉取时先提示，交给原有 Git 命令，重新读取状态后才复制。本项没有执行联网发布、推送或拉取。失败和取消由测试替身验证，未实际启动浏览器、读取系统剪贴板或检查目标站网页。范围不含 PR 业务。
- 未运行完整 Code-OSS、Insiders、Linux/macOS 原生桌面、逐像素比较、完整 IME、多视图和故障注入矩阵。
