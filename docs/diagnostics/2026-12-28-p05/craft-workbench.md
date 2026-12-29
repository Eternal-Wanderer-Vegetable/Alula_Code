# Windows 工作台与固定版的视觉复测

P05 / feat-027。本轮修复标题栏菜单被遮挡、命令中心偏移、活动栏图标间距、文件树起点和空编辑区的布局。保留 Alula 的命令、编辑器工具栏和状态信息。对照结果只覆盖下列三个场景。

## 固定输入

- Code-OSS 1.145.0，`4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。使用仓库已留存的[中文空窗](../2026-12-03-p05/issue-26-visual/typography/windows/empty.zh-cn.code-oss.png)、[英文项目](../2026-12-03-p05/issue-26-visual/windows/project.code-oss.png)和[英文窄窗](../2026-12-03-p05/issue-26-visual/windows/narrow.code-oss.png)。已按原始采集记录核对图片和两个夹具文件的 SHA-256。
- Alula 以 `65b90f3a` 为基线，使用 Flutter 3.50.3 构建 Windows x64 Release。两次运行都用独立配置目录，指定 Dark Modern、`workbench.startupEditor = none`，未改产品默认主题。项目场景打开 `visual-fixture/sample.txt`，同级另有 `notes.txt`。Alula 界面为中文。
- Windows 11，120 DPI。客户区为 1200 × 760 或 680 × 600 逻辑像素。原生桌面截取在同一个基线程序上也出现空白，因此两版 Alula 都从相同的临时入口调用原 `main`，待布局稳定后按实际物理尺寸导出 Flutter 场景。采集入口未进入产品。桌面合成效果仍待复核。
- 使用 [Craft Anything 0.7.0](https://github.com/storytold/craft-anything/releases/tag/v0.7.0) 的 Windows x64 便携版。每次先检查两图同尺寸，再用以下命令对比。整图不遮罩，不改尺寸，不排除抗锯齿差异。另按[数据记录](craft-workbench.json)里的物理像素矩形 `[x, y, width, height]` 对两图取相同区域独立比较。诊断截图按仓库约定保留在本地。

```powershell
$params = @{
  before = @{path = $referencePng}
  after = @{path = $alulaPng}
  common_area = $true
  tolerance = 0
} | ConvertTo-Json -Compress
craft-anything-cli.exe --clean-room web-pixels-compare --json $params
```

## 整图和控件测量

差异像素按每个 Alula 版本分别对比固定图。SSIM 采用工具返回的 `perceptual_similarity`，越高越接近。语言、活动入口、焦点、字形和状态提示均计入差异。

| 场景 | 物理像素总数 | 差异像素，修改前 → 修改后 | SSIM，修改前 → 修改后 | 标题栏 SSIM |
| --- | ---: | ---: | ---: | ---: |
| 空窗 | 1,425,000 | 181,225 → 122,283 | 0.8530 → 0.9247 | 0.5140 → 0.8152 |
| 项目 | 1,425,000 | 125,086 → 119,004 | 0.8791 → 0.8998 | 0.4421 → 0.6644 |
| 窄窗 | 637,500 | 91,074 → 82,532 | 0.8240 → 0.8593 | 0.4808 → 0.7808 |

以命令中心底色定位，在物理行 21 横向扫描外框，坐标除以 1.25，区间右端不含。宽窗横向范围由 `422.4–881.6` 变为 `396.8–855.2`，固定图为 `397.6–855.2`。窄窗由 `315.2–407.2` 变为 `172.0–422.4`，固定图为 `172.8–422.4`。顶边相差 1 个物理像素，底边一致。该控件在这些尺寸下各边误差均不超过 0.8 逻辑像素。

## 交互和限制

- 在 Windows 采集构建点击空窗的“打开文件夹”后取消，点击宽窗“…”可见“转到”和“帮助”。缩窄项目窗口后，汉堡菜单列出六项，Alt+F 展开文件菜单，Esc 关闭后的整帧 SHA-256 和打开前一致。临时文件内容哈希保持一致。
- 组件测试覆盖连续 Alt 助记键、菜单展开时调整窗口宽度、Esc 还焦、键帽改绑、Ctrl+Space 语义、活动栏状态、分区折叠和文件夹选择。窄窗的标签尺寸测试也通过溢出菜单操作。
- 空窗的最近项目与键帽取决于实际历史和绑定。保留 Alula 的“打开的编辑器”、额外命令、品牌图标和状态栏，未模拟固定图里的扩展宿主错误。项目图的英文文字及编辑器工具、标签、选区等差异仍在。未完成 Linux、macOS 实机视觉复测和 N.2 所有场景验收。
- 标准入口的两版 Release 用 `tools/mem-probe` 各采样 45 秒，每秒一次。空窗进程树 Private Bytes 峰值为 233.8 → 233.0 MiB，尾段 40% 的中位数为 219.7 → 218.9 MiB。[历史 MVP 空窗](../../baselines/2026-10-26/alula-mvp-empty.md)为 179.2 MiB。单次采样不用于推断长期内存变化。

2026-12-29 本地验证通过 `cargo fmt --check`、`flutter analyze --no-pub`、`bash init.sh` 和 `node scripts/validate_harness.mjs`。完整脚本包含 Rust 工作区测试、Clippy、构建核心库和 Flutter 测试，Flutter 4,103 项通过、14 项跳过。标准 Windows Release 构建成功，构建日志仍有既存的 AppData 路径和 media_kit 提示。
