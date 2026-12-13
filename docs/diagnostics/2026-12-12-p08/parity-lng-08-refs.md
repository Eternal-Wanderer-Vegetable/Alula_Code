# parity-lng-08-refs · 按语义查找引用并在 Peek 中定位

关联 #413、P08 / feat-030、LNG-08。固定 Code-OSS 将 Go to References 和 Peek References 接入同一语义提供程序，由调用方决定是否包含声明。Peek 按资源分组并用范围显示结果。Alula 沿用现有引用搜索、Peek 与导航历史，另在命令面板提供「速览引用（仅用法）」。独立侧栏历史由 LNG-19 登记。[固定版命令与引用搜索](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/gotoSymbol/browser/goToSymbol.ts) · [固定版结果模型](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/editor/contrib/gotoSymbol/browser/referencesModel.ts) · [LSP References](https://github.com/microsoft/language-server-protocol/blob/gh-pages/_specifications/lsp/3.17/language/references.md)

ABI 77 报告无法转换的条数。源编辑或切换使请求失效，已打开的目标按请求时版本校验，Peek 打开和预览时复核。方向键、Home、End、PageUp、PageDown 可在虚拟化列表内定位，保留原有 F4 循环和侧开。初始打开的干净预览被导航替换后，可按文件状态恢复同一位置。

| 夹具 | 预期与 Windows x64 实测 |
|---|---|
| 跨文件别名、同名文本和遮蔽 | stdio 夹具给出源调用、跨文件别名和可选声明。重复位置合并，注释、同名文件和本地遮蔽均不混入。Peek 展开资源，通过修饰点击侧开并精确选中 UTF-16 范围，历史可回到来源 |
| 声明开关 | 常规 Peek 请求带 `includeDeclaration: true`，仅用法命令发送 false。夹具中的声明组消失，两处用法保留 |
| 未打开文件、删除和编码 | 22 个未预先打开的目标以逆序送达，21 个可读文件按原顺序返回，缺失文件计入无法定位。工作台删除未打开声明后显示两处引用和一处无法定位；UTF-8 转 UTF-16 覆盖 BOM、CRLF 和 emoji |
| 大结果和资源预算 | 2,305 条引用完整通过 Rust、FFI 和 Peek；End 到达最后一条，Enter 跳到该处。超过 16,384 条或 4 MiB URI 的完整响应明确报错。转换非 UTF-16 坐标时读取至多 512 个未打开文件、共 32 MiB、每文件 2 MiB，只保留一个解码缓冲。无法换算的结果显示计数 |
| 过期、取消和重查 | 来源编辑发送 `$/cancelRequest`，晚到结果不打开 Peek，重查返回当前版本的用法。文件内容和未保存编辑保持正确。原有 Peek 跨文件循环回归继续通过 |
| 实际提供程序 | Windows rust-analyzer 1.97.1 的独立 stdio 探测验证跨文件 import、包含声明开关与局部遮蔽的两个独立范围，排除同名文件和注释。此提供程序查询别名时返回 import 和声明，本样本的别名调用行由确定性工作台夹具覆盖 |

## 复跑

```sh
cargo test -p editor-core --test p08_references_extended --test p05_references --test p08_lsp_request_lifecycle
cargo build -p editor-core --bin async_completion_fake_lsp
bash scripts/build_core.sh
(cd app && flutter test --no-pub test/parity_lng_08_references_workbench_test.dart test/workbench_definition_navigation_test.dart)
bash init.sh
```

[工作台夹具](../../../app/test/parity_lng_08_references_workbench_test.dart) · [原生夹具](../../../crates/editor-core/tests/p08_references_extended.rs) · [P05 实际 rust-analyzer 记录](../2026-11-24-p05/p05.246-references-provider.md) · [Release 内存基线](../../baselines/2026-10-26/alula-w2-empty.md)

Windows 的原生引用夹具和子进程按 0.10 秒采样，Private Bytes 峰值 12.3 MiB，结束时无存活进程。历史空工作台 Release 峰值为 204.7 MiB，进程构成不同。原始采样为 `E:/temp/alula-413-refs-memory-final.json`，独立 rust-analyzer 协议采样为 `E:/temp/alula-413-ra.log`。

## N.2 回填

- 第 1–3 条。固定版命令、结果模型和 LSP 契约已核对。Windows 工作台使用独立 stdio 夹具验证完整路径，并单独记录 Windows rust-analyzer 的语义结果。当前实际服务器未接入工作台复测，macOS 实机待复验。
- 第 4 条。ABI 77 双侧同步。覆盖未打开文件、UTF-8 到 UTF-16、BOM、CRLF、emoji、取消和顺序。
- 第 5–7 条。复用虚拟列表和有界协议帧，预览按选中项加载。服务端消息使用完整响应，超预算或无法转换会显示反馈。未打开文件缺少服务端版本标签，文件若被改写且坐标仍有效，客户端无法普遍证明位置仍属于原语义版本。
- 第 8 条。技术设计、里程碑、对照矩阵、功能证据、进度和交接已回填。
