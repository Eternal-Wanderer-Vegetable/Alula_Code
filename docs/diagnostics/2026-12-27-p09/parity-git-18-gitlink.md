# #686 · 显示子模块差异并跟踪更新结果

Windows x64，Git 2.56.0.windows.3，Flutter 3.50.3。将 `$ref` 指向 [Code-OSS 固定版](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e)，使用 app/native 内的 TypeScript。从仓库根运行下列复测。

~~~powershell
node tools/vscode-parity/fixtures/git-18/gitlink.cjs $ref
cargo test -p editor-git --test gitlink_stage
bash scripts/build_core.sh
Set-Location app
flutter test --no-pub test/parity_git_18_gitlink_test.dart test/parity_git_18_gitlink_ui_test.dart test/parity_git_18_submodule_discovery_test.dart test/parity_git_18_submodule_status_test.dart test/parity_git_18_submodule_ui_test.dart test/parity_git_03_batch_test.dart test/parity_git_03_file_test.dart test/parity_git_03_special_test.dart test/parity_git_03_hunk_test.dart test/parity_git_03_lines_test.dart test/parity_git_03_unlines_test.dart test/parity_git_04_discard_test.dart test/parity_git_04_clean_test.dart test/parity_git_06_diff_test.dart test/parity_git_07_multidiff_test.dart test/parity_git_17_delete_ui_test.dart test/parity_git_20_runner_test.dart test/git_changes_list_test.dart test/text_diff_test.dart
~~~

## 对照入口及结果

[固定版夹具](../../../tools/vscode-parity/fixtures/git-18/gitlink.cjs)核对提交、扩展清单和标题，提取原版 TypeScript，替代宿主、已打开的仓库集合、对话框和调度器。子仓和父仓均为临时真实仓库。Windows 执行通过。

| 固定版 extensions/git 入口 | 固定版预期与实测 | Alula 实现和实测 |
| --- | --- | --- |
| package.json 2484–2486、2544–2546，src/repository.ts 518–553、580–587、659–671，src/uri.ts 39–48，src/fileSystemProvider.ts 197–216 | 默认点击资源或选择 git.openChange 打开单份 UTF-8 的 git 资源。路径加 .diff，查询包含实际路径、submoduleOf 和 ref（wt 或 index）。关闭 git.openDiffOnClick 后点击走文件入口。 | [预览](../../../app/lib/git/git_change_preview.dart)使用父仓生成的只读补丁。工作区、暂存区各自保留一个资源，不能把目录当成源文件编辑或选择部分行暂存。[多文件比较](../../../app/lib/git/git_multi_diff.dart)在 SCM 分组中读同一来源。 |
| src/git.ts 1802–1809、1832–1839 | diffWithHEAD 实际执行 `git diff -- <路径>`，从父仓索引比较到子仓工作树。diffIndexWithHEAD 执行 `git diff --cached -- <路径>`，从父仓 HEAD 比较到索引。 | [Git 客户端](../../../app/lib/git/git_gitlink.dart)按字面路径取同一条命令的原始模式和短格式补丁，拒绝普通文件替换、多条记录和错误路径。父仓 HEAD=A、索引=B、子仓 HEAD=C 且有修改时，两个比较分别为 A→B 和 B→C-dirty。只有内容改动时两侧提交相同。 |
| package.json 2392–2399，src/commands.ts 2192–2244、2258–2325、5753–5784，src/model.ts 982–999，src/repository.ts 1570–1629，src/git.ts 3465–3470 | 工作区“放弃更改”、全部放弃和放弃全部已跟踪更改经确认后按父仓分组。普通文件与子模块分开，后者执行 `git submodule update -- <路径>`。取消不写。已暂存的 B 保留，干净子仓从 C 切换到 B 并分离 HEAD。 | [放弃对话框](../../../app/lib/git/git_discard.dart)列出子仓当前提交、目标提交和分离 HEAD 提示。[工作台](../../../app/lib/workbench/workbench_page.dart)复用原命令，检查信任、草稿、写入占用、当前根及声明。没有新增独立更新命令或快捷键。 |
| 同上，另用原生 Git 在工作台外执行更新 | 仅脏文件且提交相同时 Git 可成功退出并保留脏状态。目标不可取或存在冲突编辑时更新失败。固定版遇到未打开的子仓时可跳过过期行，直接运行外部命令也可能退出 0 并提示未初始化。 | [执行器](../../../crates/editor-git/src/runner.rs)对现有请求通道识别受限的检查与更新操作。[写入保护](../../../crates/editor-git/src/write_guard/gitlink/update.rs)在确认前、写入前检查状态。只在本地对子仓检出父索引给定的提交，成功后核实目标、分离状态及父仓记录。未初始化、有本地改动、目标不可用、确认过期分别反馈。 |

[原生测试](../../../crates/editor-git/tests/gitlink_stage.rs)覆盖父仓索引和子仓身份变化、对象缺失、被忽略文件、嵌套脏状态、自定义更新策略及禁止递归。[客户端测试](../../../app/test/parity_git_18_gitlink_test.dart)使用包含中文、空格、方括号和 Emoji 的路径，核对新增、删除、替换、状态及 Git 输出。输出不记录凭据、补丁或文件正文，仅实际更新成功会通知写入。

## Windows 桌面复测

在独立配置目录启用子模块探测和自动刷新，关闭普通仓库扫描。用 Release 截图入口调用原始应用并捕获 Flutter 图层。主仓 repo 与声明为 alpha 的子仓分别有同名文件“中文 😀.txt”，内容包含 UTF-8 BOM、CRLF 和 Emoji。先在子仓提交 A，在父仓登记 160000 并提交。子仓提交 B 后在父仓运行 `git add -- alpha`，再在子仓提交 C 并编辑文件。用父子仓的 `rev-parse`、`ls-files --stage`、`status --porcelain=v1 -z -uall`、两种 diff 和文件 SHA-256 核对。

| 步骤 | 预期及实测 | 证据 |
| --- | --- | --- |
| 打开父仓的两行 alpha，最大化 Git Diff | 父仓 MM，子仓文件 M。暂存区 ab2ab94→97a25ea，工作区 97a25ea→37a108d-dirty。 | [双仓基线](git-gitlink/baseline.json) · [暂存](git-gitlink/staged-ready.png) · [工作区](git-gitlink/mixed.png) |
| 工作区行点“放弃更改”，再单独在外部运行 `git submodule update -- alpha` | 工作台提示本地修改。外部 Git 因检出会覆盖修改而退出 1。两次均核对双仓与基线一致。 | [拦截](git-gitlink/blocked.png) · [工作台后](git-gitlink/blocked.json) · [外部命令后](git-gitlink/external-blocked.json) |
| 在夹具中撤去上一步的临时编辑，再次放弃并确认 | 对话框标出 37a108d 和目标 97a25ea。子仓分离检出 B，子仓干净，父仓只剩暂存记录，原工作区比较刷新为空。 | [确认](git-gitlink/confirm.png) · [更新后](git-gitlink/updated.png) · [读回](git-gitlink/updated.json) |
| 在外部将子仓切回 child 分支的 C，再从父仓执行外部更新 | 打开的比较自动恢复 B→C，随后回到无差异。外部 Git 退出 0，检出 B。此步骤未点工作台更新。 | [切换](git-gitlink/pointer.json) · [监听变化](git-gitlink/automatic.png) · [外部执行](git-gitlink/external.json) · [刷新](git-gitlink/external.png) |
| 保持子仓 B，仅改内部文件后再次外部更新 | 比较显示 B→B-dirty。外部 Git 退出 0，文件哈希和脏状态不变。 | [修改后](git-gitlink/dirty.json) · [补丁](git-gitlink/dirty.png) · [外部读回](git-gitlink/dirty-external.json) |
| 独立夹具将索引置为本地不存在的 40 个 f，再试放弃和外部更新 | 工作台明确提示本地缺少目标，外部 Git 找不到可用来源，退出 128。两次状态均与原夹具相同。 | [提示](git-gitlink/missing.png) · [状态](git-gitlink/missing.json) · [外部命令](git-gitlink/external-missing.json) |
| 另设未初始化的空目录，改变索引指针，点暂存行并尝试打开子仓 | 父仓可读暂存补丁，无工作区放弃入口。打开提示未初始化或路径已变。外部 Git 给出未初始化警告并退出 0，目录仍未初始化。 | [入口与提示](git-gitlink/unavailable.png) · [外部命令](git-gitlink/external-uninitialized.json) |

[工作台测试](../../../app/test/parity_git_18_gitlink_ui_test.dart)另关闭自动刷新，核对手动刷新、取消、确认后出现本地修改、普通文件与子模块混合放弃。首次断言按字符串读取会解码掉 UTF-8 BOM，改用原始字节和 UTF-8 编码逐字节对拍。上述 Flutter 定向套件 103 项通过，含新增 5 项客户端与 3 项工作台用例。

首次完整运行有 3,822 项通过、14 项跳过。唯一失败是 FS-04 同目录复制重名用例，等待期间 `_DragFixture.snapshot` 递归列举时临时目录 `.alula-copy-*` 已消失。保持代码与测试不变，单独运行 `flutter test --no-pub test/parity_fs_04_test.dart` 的 17 项全部通过。此项未修改 Explorer，不能据此排除原有时序问题。

## 资源和门禁

[标准 Windows Release 空窗](git-gitlink/686-after.json)用 mem-probe 每秒采样一次，共 30 秒。进程树 Private Bytes 峰值 233.3 MiB、尾段中位数 218.4 MiB。中位数较[上项](git-submodule/685-after.json)低 1.9 MiB，较[历史 MVP](../../baselines/2026-10-26/alula-mvp-empty.md)高 39.2 MiB。此值不代表大仓库比较或更新期间的峰值。标准构建、截图构建与 app/native 的核心库 SHA-256 一致。

不增加后台轮询。每次更新仅在操作内保存确认信息，读取和检出沿用执行器的输出、取消和超时限制。单个补丁限 200 万 UTF-16 单元，既有预览集合最多 8 项、合计 800 万单元。

GitNexus 上游分析中，GitCli、GitOutput.begin、_runTracked 和 _refreshGit 风险极高，涉及状态刷新、命令注册、Git 输出和共享读写。执行器、GitChangePreview、GitPreviewSource 风险高，覆盖单文件、分组、区块和行操作。对话框和新文件的未解析项另查入口与实际回调。定向测试同时覆盖普通文件还原、删除、暂存、分组、行操作、子仓探测及文本差异。

Windows 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 和 `bash init.sh` 通过。Rust 354 项通过、31 项忽略，Clippy 零警告，Flutter 3,823 项通过、14 项跳过，Harness 100/100。GitNexus 重建后全量变更分析显示 41 个文件、88 个符号、7 条流程，本次 detect_changes 返回未标记 partial 或 truncated，整体风险为高。建图时流程采样有上限，不能据此排除未收录的调用。单独评估共享工作台与 Git 客户端仍为极高风险。

## 差异和未验证项

- 固定版的 Git 子命令可能尝试获取缺失对象，也可能对已经在目标上的脏子仓原样返回。工作台仅对可确认的干净、已初始化子仓使用本地目标。没有拉取、初始化、强制检出、递归更新或运行自定义更新策略。未保存草稿、未跟踪文件及嵌套脏状态也会阻止操作，提示比上游更保守。
- 补丁固定为短格式并展示完整提交号，不随外部 diff 驱动、个性化颜色或子模块日志设置变化。关闭单击比较时仍按原打开文件路径处理，目录不能作为普通文本打开。历史提交和储藏中的子模块差异未扩展。
- 写入前二次核对与 Git 获锁之间仍存在并发窗口。批量放弃逐项反馈，不能保证整体原子性。未验证所有替换时序、极大对象树、网络源、所有浅克隆与稀疏检出组合、完整上游桌面、像素一致性及 Linux、macOS 原生交互。
