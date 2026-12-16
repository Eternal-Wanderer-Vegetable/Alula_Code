# parity-lng-19-types · 按能力启用类型层级

2026-12-16，#462，P08 / feat-030。固定参考为 [Code-OSS 4bda7217 的 types 贡献](https://github.com/microsoft/vscode/tree/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/references-view/src/types) 与 [类型层级编辑器命令](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/typeHierarchy/browser/typeHierarchy.contribution.ts)。复用 [#23 的宿主](../2026-12-03-p05/p05.509-symbol-hierarchy.md) 及 #461 的侧栏。

## 提供程序实测

Windows x64 本地证据在 `E:/temp/alula462/`。对各 LSP 服务发送 initialize，客户端声明 textDocument.typeHierarchy.dynamicRegistration 为 false，检查返回的 capabilities.typeHierarchyProvider。下表的缺失均指本次版本和配置。对于 TS 直接列出随包 SDK 的 ts.server.protocol.CommandTypes 中包含 Hierarchy 的命令。

| 服务与来源 | 实测 | 证据 |
| --- | --- | --- |
| Rust 标准服务，环境提供 rust-analyzer 1.97.1，8bab26f4 | 缺失。提供 callHierarchyProvider 与 typeDefinitionProvider，两者都不能替代类型层级 | ra-init.json |
| 内置 TS 6.0.3，覆盖 JS、JSX、TS、TSX | 只有 prepareCallHierarchy 与提供传入、传出调用的两条命令 | 下方命令 |
| 内置 HTML | 缺失 | server-init.json |
| 内置 CSS、SCSS、Less | 缺失 | stylesheet_server-init.json |
| 内置 JSON、JSONC | 缺失 | json_server-init.json |
| 内置 Markdown | 缺失 | markdown_server-init.json |
| 内置 PHP | 缺失 | php_server-init.json |
| Emmet 辅助服务 | 缺失 | emmet_server-init.json |
| **额外服务** clangd 20.1.8，LLVM 87f0227c | 声明支持。实测 prepareTypeHierarchy、subtypes 和 supertypes | focus.log、regressions.log |

本地已有 clangd 位于 `E:/temp/alula-clangd-20.1.8/clangd.exe`，SHA-256 为 `695B84DE39702B15F1BA10AE2DB7ED67D287D235C78796ED22E8D5C4AF4E6EDB`。由测试通过通用 LSP 桥显式接入 C++ 文档。产品只有在受信任文件已连接且提供程序实际声明能力时才显示侧栏命令。没有新增 clangd 分发、自动启动或用户配置项。其他仅有语法、片段和文本支持的语言没有独立层级提供程序。

## 工作台操作与结果

[工作台夹具](../../../app/test/parity_lng_19_types_workbench_test.dart) 使用 1540 × 1120、DPR 1 测试窗口，left、right 两个工作区根共享 compile_commands.json，三份源文件均为 UTF-8、BOM 和 CRLF。Service 继承 Base 和抽象接口 Interface，west 与 east 命名空间下各有一个 Twin，east::Twin 还有一个 Leaf 子类。测试等待后台索引就绪。

| 贡献 | 操作与预期 | Windows 实测 |
| --- | --- | --- |
| references-view.showTypeHierarchy、editor.showTypeHierarchy | 服务接入前检查侧栏、方向和移除命令，显式调用 Peek | 四个侧栏命令禁用。Peek 显示没有可用的类型层级提供程序，关闭后光标不变 |
| prepareTypeHierarchy、references-view.showSubtypes | 定位 Service，启动额外服务，初次打开侧栏 | 子类型优先。两行 Twin 分别标明 west.cpp 和 east.cpp，展开第二项出现 Leaf |
| references-view.showSupertypes、typeHierarchyMode | 切父类型，再切回子类型 | 按声明位置返回 Interface、Base。模式为 supertypes，切回后 Leaf 仍展开，光标未移动 |
| references-view.removeTypeItem | 删除西侧同名节点 | 只剩东侧 Twin 和 Leaf，确认子项后跨根选择 Emoji 后的 Twin，范围与源文档 UTF-16 列一致 |
| editor.refocusTypeHierarchy、关闭、后退 | 重开后以首个子项为根 | 西侧 Twin 为新根，关闭后退回 Service 原选区。临时移除不修改源文件 |
| editor.showSupertypes 与 editor.closeTypeHierarchy | Peek 改方向后重新打开侧栏，再停止服务 | 方向恢复为父类型。服务关闭后入口禁用，三份磁盘内容逐字节不变 |

双工作区根由真实 clangd 覆盖。单次准备返回两个根节点、切方向后旧结果晚到、取消报文和第二根焦点由 [模拟 LSP 回归](../../../app/test/call_hierarchy_test.dart) 单独覆盖。未将协议夹具计为默认服务支持。不同根内文件同名且类型名相同的完整路径视觉区分、三平台原生交互、压力、IME 和像素差未验。

## 复测

```bash
app/native/tsserver/node -e "const ts=require('./app/native/tsserver/typescript/lib/typescript.js'); console.log(ts.version,Object.values(ts.server.protocol.CommandTypes).filter(s=>/Hierarchy/i.test(s)))"
cargo fmt --check
cargo build -p editor-core --bin async_completion_fake_lsp
bash scripts/build_core.sh
export ALULA_TEST_CLANGD='E:/temp/alula-clangd-20.1.8/clangd.exe'
(cd app && flutter analyze && flutter test test/parity_lng_19_types_workbench_test.dart test/call_hierarchy_test.dart)
bash init.sh
```

未设置环境变量或文件缺失时，额外 clangd 场景跳过。Windows 本地 focus.log 两项通过，regressions.log 共 70 项通过，含真实 clangd。mem-probe 对夹具中的 clangd 进程树采样 29 次，私有内存峰值 162.2 MiB，退出残留 0，见 memory.json 与 memory-unique.json。与[空窗基线](../../baselines/2026-10-26/alula-w2-empty.md)测量对象不同。沿用既有层级会话节点预算，未增加常驻服务。

Windows x64 通过 cargo fmt、Rust 工作区测试、Clippy、build_core、Flutter analyze 和 bash init.sh。499 个 Flutter 文件中 TS 修复 4 个变体独立执行，其余 498 文件分四组，3232 通过、9 跳过，日志已确认 clangd 20.1.8 启动。见 final.log、analyze-final.log、remaining0.log 至 remaining3.log、harness.log（100/100）及 GitNexus graph.json。
