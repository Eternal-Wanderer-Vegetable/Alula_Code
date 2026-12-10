# THM-01 随附颜色主题目录和继承（#238）

固定参考为 Code-OSS `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。生成器读取 P00 清单标记了 `themes` 的随附扩展，从固定 Git 对象读取扩展 manifest、基础英文 NLS 标签和主题文件，通过固定版加载器发现相对 include。19 个主题资源和 MIT 许可证沿用固定 Git 对象的字节。Quiet Light 源文件的三处混合缩进由对应资源路径的 Git 属性处理。目录和资源共 206,020 字节。[P00 随附清单](../../plans/vscode-builtin-manifests.json) · [固定版默认主题 manifest](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/extensions/theme-defaults/package.json)

`ColorThemeCatalog.read()` 打开目录。调用 `loadTheme(id)` 可按 `workbench.colorTheme` 的设置 ID 查询主题、类别、显示名和规则，目录也保留固定版运行时 ID。资源按查询读取，AssetBundle 字符串缓存关闭。相对 include 先应用父规则，再应用子规则。工作台颜色按颜色键覆盖，TextMate 和语义标记规则保持继承顺序，同一语义选择器的属性可由后续规则覆盖。缺失资源、无效 JSONC 或循环 include 的错误包含所选主题 ID 和问题路径。其他条目的读取独立进行。[固定版加载算法](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/themes/common/colorThemeData.ts#L744-L829)

## 打包目录逐项对照

在固定版 Windows 扩展宿主中读取随附扩展的已本地化 manifest，并查询工作台配置默认值。固定版与 Alula 各有 19 项。固定版独有 ID 集合为 ∅，Alula 独有 ID 集合为 ∅。共用 ID 的类别和英文显示名差异均为 ∅。固定版主配置默认值和目录的深色默认值都是 Dark 2026。[固定版类别默认值](https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/services/themes/common/workbenchThemeService.ts#L42-L50)

| 设置 ID | 固定版及 Alula 显示名 | 类别 | 类别默认选项 |
| --- | --- | --- | --- |
| Abyss | Abyss | vs-dark | — |
| Light 2026 | Light 2026 | vs | 默认 |
| Dark 2026 | Dark 2026 | vs-dark | 默认 |
| Dark+ | Dark+ | vs-dark | — |
| Dark Modern | Dark Modern | vs-dark | — |
| Light+ | Light+ | vs | — |
| Light Modern | Light Modern | vs | — |
| Visual Studio Dark | Dark (Visual Studio) | vs-dark | — |
| Visual Studio Light | Light (Visual Studio) | vs | — |
| Default High Contrast | Dark High Contrast | hc-black | 默认 |
| Default High Contrast Light | Light High Contrast | hc-light | 默认 |
| Kimbie Dark | Kimbie Dark | vs-dark | — |
| Monokai Dimmed | Monokai Dimmed | vs-dark | — |
| Monokai | Monokai | vs-dark | — |
| Quiet Light | Quiet Light | vs | — |
| Red | Red | vs-dark | — |
| Solarized Dark | Solarized Dark | vs-dark | — |
| Solarized Light | Solarized Light | vs | — |
| Tomorrow Night Blue | Tomorrow Night Blue | vs-dark | — |

## 规则对照与复测

固定版 `ColorThemeData` 与 Alula 逐项比较实际继承路径、全部工作台颜色、按序的 TextMate 和语义标记规则、语义高亮状态。19 项均一致。例如 Dark 2026 依次包含 Dark Modern、Dark+ 和 Dark (Visual Studio)，最终读取 324 个颜色、118 条 TextMate 规则、8 条语义标记规则。编辑器背景最终为 `#121314`。语义选择器 `newOperator` 的基础及子主题前景分别是 `#d4d4d4` 和 `#c586c0`。Light 2026 同样跨四层，读取 340 个颜色、113 条 TextMate 规则、8 条语义标记规则，编辑器背景为 `#ffffff`。

- 从 Alula 根目录运行 `node tools/vscode-parity/generate-color-themes.mjs <已构建的固定版 checkout> --check --evidence <输出 JSON>`，核对 19 个主题资源和生成目录。该输出由固定版加载器实际读取资源产生。
- 将 `tools/vscode-parity/parity-thm-01-pinned-catalog.cjs` 放到固定版的 `extensions/configuration-editing/out/test/parity-thm-01-pinned-catalog.test.js`。将 `ALULA_THM01_REFERENCE` 设为固定版根目录，`ALULA_THM01_PACKAGED` 设为隔离输出文件，在固定版运行 `npm run test-extension -- -l configuration-editing --grep "parity-thm-01 packaged theme catalog"`。实际扩展宿主探针通过 1 项。
- 在 Alula 的 `app/` 将 `ALULA_THM01_PACKAGED` 指向扩展宿主结果，将 `ALULA_THM01_MATERIALIZED` 指向生成器的证据输出。运行 `flutter test --no-pub test/parity_thm_01_bundled_color_themes_test.dart`，4 项通过。覆盖全部资源、真实继承、两侧目录和所有规则、缺失及损坏的 JSONC 资源和循环 include。
- 在 `app/` 运行 `flutter test --no-pub -d windows --reporter expanded integration_test/bundled_color_themes_desktop_test.dart`，从桌面打包资源读取全部主题，1 项通过。Windows Release 构建通过，包中 21 个目录文件、主题文件和许可证逐个 SHA-256 对照一致。
- 两个工作树的暂存代码和资源补丁 SHA-256 一致。全量 `bash init.sh` 使用仓库 CI 的四分片，401 个测试文件全部执行，Flutter 2,872 项通过、8 项跳过。Rust 格式、Flutter 静态分析和 harness 校验通过。
