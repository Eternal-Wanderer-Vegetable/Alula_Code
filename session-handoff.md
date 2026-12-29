# Session Handoff

Last Updated: 2026-12-29

## Current Objective

P05 / feat-027。[PR #817](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/817) 以 772657f5 为本轮基线。Windows 主侧栏分区与操作、活动栏顺序、状态栏和工作台文字已复测。新会话、旧会话与分组状态分别覆盖，尚未完成跨平台视觉验收。

## Blockers

默认 MSAA 在压力复测中无超时。实验性的 UIA TextPattern 需要在启动前设置 `ALULA_WINDOWS_IACCESSIBLEEX=1`，开启后持有大量文本范围仍会长时间停顿。未验收真实 Narrator 或 NVDA。项目和窄窗对照图为英文，Alula 为中文。其他平台、独立辅助窗口和 N.2 尚未完成。P06 前置仍未闭合，P07、G-P08 与 #564 保留原范围。

## Files and Next Session

- 先核实 PR #817 最新提交及检查结果。按 [Windows 复测](docs/diagnostics/2026-12-28-p05/craft-chrome.md) 对齐显示语言和焦点，复核空窗标题、命令中心、字体边缘和内存峰值。截图差异见 [Craft Anything 计数](docs/diagnostics/2026-12-28-p05/craft-chrome.json)。无焦点样本不能与前台样本混算。
- 工作台接线在 `app/lib/workbench/workbench_page.dart`。分区、图标与主题见同目录的 `explorer_section.dart`、`activity_bar.dart`、`status_bar.dart`、`notification_widgets.dart` 与 `workbench_color_customizations.dart`。优先回归 `app/test/explorer_pane_visibility_test.dart` 和 `connected_editor_header_test.dart`。
- 使用 `tools/vscode-parity/windows-popup-ranges.cpp` 和真实读屏软件复核 [Windows 弹窗兼容性](docs/diagnostics/2026-12-28-p05/windows-popup.md)。保留 MSAA，引擎修复后再测实验模式。
- 原始 P07 工作区保持不变。P09 截至 #709 已合入，#710 另行审查。保留真实发布未验证项，未获授权不得在外部服务测试发布或更改账户授权。

### 上一轮 P09 / feat-031

#611 经 PR #711 合入 main ac52c6e6，已关闭。#612 经 PR #712 合入 main 9f081c28，已关闭。#613 经 PR #713 合入 main 0e84f89a，已关闭。#614 经 PR #714 合入 main 9061d949，已关闭。#615 经 PR #715 合入 main 1dba7f88，已关闭。#616 经 PR #716 合入 main c3f792ab，已关闭。#617 经 PR #717 合入 main 945a9a77，已关闭。#618 经 PR #718 合入 main bcbb60fe，已关闭。#619 经 PR #719 合入 main 426e5276，已关闭。#620 经 PR #720 合入 main 42123426，已关闭。#621 经 PR #721 合入 main 990a4606，已关闭。#622 经 PR #722 合入 main ef14a8b5，已关闭。#623 经 PR #723 合入 main 6c1a6870，已关闭。#624 经 PR #724 合入 main 3f998df7，已关闭。#625 经 PR #725 合入 main 9287208a，已关闭。#626 经 PR #726 合入 main abc15c9a，已关闭。#627 经 PR #727 合入 main 1442f60c，已关闭。#628 经 PR #728 合入 main 792a3660，已关闭。#629 经 PR #729 合入 main 80bab79e，已关闭。#630 经 PR #730 合入 main 13131dbf，已关闭。#631 经 PR #731 合入 main 2da792ec，已关闭。#632 经 PR #732 合入 main 611f968f，已关闭。#633 经 PR #733 合入 main 2d0479c0，已关闭。#634 经 PR #734 合入 main f5d09bde，已关闭。#635 经 PR #735 合入 main 768eceb9，已关闭。#636 经 PR #736 合入 main 51f5a0cf，已关闭。#637 经 PR #737 合入 main 1fac3b0b，已关闭。#638 经 PR #738 合入 main 53127f5e，已关闭。#639 经 PR #739 合入 main 5e85ca87，已关闭。#640 经 PR #740 合入 main ec6d3f09，已关闭。#641 经 PR #741 合入 main 5a41feaa，已关闭。#642 经 PR #742 合入 main 4c58fec2，已关闭。#643 经 PR #743 合入 main a7cfc07e，已关闭。#644 经 PR #744 合入 main bd967107，已关闭。#645 经 PR #745 合入 main 948b7d53，已关闭。#646 经 PR #746 合入 main 8749316d，已关闭。#647 经 PR #747 合入 main 1f4be30b，已关闭。#648 经 PR #748 合入 main c7bd511f，已关闭。#649 经 PR #749 合入 main 78901380，已关闭。#650 经 PR #750 合入 main 74fb982d，已关闭。#651 经 PR #751 合入 main dde930bf，已关闭。#652 经 PR #752 合入 main 939215a8，已关闭。#653 经 PR #753 合入 main d4d4d7b9，已关闭。#654 经 PR #754 合入 main 2d3a9c35，已关闭。#655 经 PR #755 合入 main 44a1705a，已关闭。#656 经 PR #756 合入 main fb5bac18，已关闭。#657 经 PR #764 合入 main 22ef72ae，已关闭。#658 经 PR #765 合入 main fb0c58b6，已关闭。#659 经 PR #766 合入 main 9968a240，已关闭。#660 经 PR #767 合入 main 0a62c258，已关闭。#661 经 PR #768 合入 main 36c00fcb，已关闭。#662 经 PR #769 合入 main 6294814c，已关闭。#663 经 PR #770 合入 main f4af656e，已关闭。#664 经 PR #771 合入 main ab9eca09，已关闭。#665 经 PR #772 合入 main 41210881，已关闭。#666 经 PR #773 合入 main 26344bbe，已关闭。#667 经 PR #774 合入 main 1dac6074，已关闭。#668 经 PR #775 合入 main e8712f90，已关闭。#669 经 PR #776 合入 main d7e1f77a，已关闭。#670 经 PR #777 合入 main 45f108bf，已关闭。#671 经 PR #778 合入 main 46eb58a8，已关闭。#672 经 PR #779 合入 main da2835b0，已关闭。#673 经 PR #780 合入 main b7830519，已关闭。#674 经 PR #781 合入 main cc1eefd1，已关闭。#675 经 PR #782 合入 main 3417f1a3，已关闭。#676 经 PR #783 合入 main 38855c78，已关闭。#677 经 PR #784 合入 main 846456a2，已关闭。#678 经 PR #785 合入 main 1a755052，已关闭。#679 经 PR #786 合入 main 5bbfec47，已关闭。#680 经 PR #787 合入 main 7d82e619，已关闭。#681 经 PR #788 合入 main 44ab065b，已关闭。#682 经 PR #789 合入 main 2f8bbbe6，已关闭。#683 经 PR #790 合入 main be97f892，已关闭。#684 经 PR #791 合入 main 00016617，已关闭。#685 经 PR #792 合入 main 027debfa，已关闭。#686 经 PR #793 合入 main 1a8efcd3，已关闭。#687 经 PR #794 合入 main 286eb6bf，已关闭。#688 经 PR #795 合入 main 00bc4e37，已关闭。#689 经 PR #796 合入 main 23876250，已关闭。#690 经 PR #797 合入 main 1d29ef61，已关闭。#691 经 PR #798 合入 main 9467e021，已关闭。#692 经 PR #799 合入 main a81852a7，已关闭。#693 经 PR #800 合入 main 4b242c92，已关闭。#694 经 PR #801 合入 main 85b0e32d，已关闭。#695 经 PR #802 合入 main f0fd69ad，已关闭。#696 经 PR #803 合入 main e97ee55e，已关闭。#697 经 PR #804 合入 main 43a30f40，已关闭。#698 经 PR #805 合入 main 8f23fbf0，已关闭。#699 经 PR #806 合入 main 6df009f4，已关闭。#700 经 PR #807 合入 main 7e08d430，已关闭。#701 经 PR #808 合入 main f0dcba11，已关闭。#702 经 PR #809 合入 main 095b4c44，已关闭。#703 经 PR #810 合入 main 23acdb1f，已关闭。#704 经 PR #811 合入 main cc654169，已关闭。#705 经 PR #812 合入 main 42c163c9，已关闭。#706 经 PR #813 合入 main f3f9f59d，已关闭。#707 经 PR #814 合入 main 2c17cbb7，已关闭。#708 经 PR #815 合入 main 177fa81a，已关闭。#709 经 PR #816 合入 main 65b90f3a，已关闭。详见[验收记录](docs/diagnostics/2026-12-28-p09/parity-git-19-ghpublish.md)。

### 上一轮 0.4.0 Preview

#### 发布目标

0.4.0 Preview 发布。已集成 #334 与 #602–609。工作台使用 Flutter 3.50.3、Dart 3.14.3 和 window_manager 0.7.2，应用版本为 0.4.0。复测记录见 progress.md，发布说明见 docs/releases/v0.4.0-preview.md。

#### 发布前置

P06、P07 前置及 G-P08 保持原状态。#564 跟踪三平台实机、故障恢复与资源验证。Windows 大小写混合的临时路径可造成已打开文档的部分诊断缺失，见 progress.md。本轮没有完成 Linux/macOS 实机与企业代理验证。

#### 发布复验

- 先核对远端 main 与 v0.4.0-preview 的 Release 工作流、五个归档及 SHA256SUMS.txt。使用 Flutter 3.50.3，运行 Flutter 测试前构建 Rust 核心并安装固定版语言服务。
- 窗口适配见 `app/lib/workbench/desktop_window.dart`、各平台 runner 和 `app/integration_test/desktop_window_test.dart`。Windows x64 原生关闭测试通过。验证预览包时分别查看 Release 和平台测试记录。
- P08 仍为 feat-030 in-progress，保持 #564 的验收边界。

### 0.4.0 预览版准备之前

#### 原目标

P08 / feat-030，[PR #601](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/601) 关联 GitHub #568–579、#581–599 共 31 项已在本地实现并完成专项复测。#580 是已合并的 PR。起点 origin/main bc27e1a1，工作分支 codex/p08-568-599。当前 ABI 117。逐项结果、运行命令与未覆盖条件见 [差异复测](docs/diagnostics/2026-12-12-p08/p08-fixes.md)。

#### 原阻塞项

P06、P07 前置和 G-P08 尚未通过。#564 跟踪三平台原生设备、故障恢复和资源验证。本轮 Windows 原生 MP4 已跑，Linux/macOS 媒体实机、企业代理环境、P11 任务执行及 P13 扩展宿主未验。快速切换模式仍可见 minimap UnknownDoc 提示，沿用 #563 的观察记录。

#### 原工作记录

- Windows 本地 bash init.sh 已通过，526 个 Flutter 文件共 3,370 通过、13 跳过。最后调整的 npm 与工作区监听在同一工作树单独复跑 17/17，flutter analyze 无问题。详见上方复测记录末节。
- #601 首轮 CI 通过，macOS 两架构打包在 Xcode 16.4 下的 AVFoundation 编译步骤失败。应用构建任务已指定 Xcode 26.3。下一轮先核对 [PR 检查与合并记录](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/601)、本地分支及 #564 设备条件。
- 语言服务位于 scripts/html-language-server，跨语言协议在 crates/editor-lsp、crates/editor-core 和 app/lib/bridge，UI 与测试在 app/lib 及 app/test。E:/temp/alula-p08fix/ 存放本机日志。以工作树为准。
- Windows 测试 PATH 包含 E:/flutter/bin/cache/dart-sdk/bin。基线首跑隔离入口未带此目录，三个需要启动 dart.exe 的测试失败；四个相关文件修正环境后复跑 29 项通过。

### 上一轮


[P08 四个随附服务的行为复核（#562）](docs/diagnostics/2026-12-12-p08/p08-provider-behavior.md)。#562 两端实发 30 个差异键，7 项样本有替代，23 项缺少对应服务方法。修复跟踪 #568～579。 P08 / feat-030 仍在进行。

[P08 输入窗口与 Windows 门禁复验（#565）](docs/diagnostics/2026-12-12-p08/p08-stability.md)。#565 修复提取预览的盘符差异和补全重建前的输入窗口错位，隔离建议详情、Problems 翻页和 Quick Open 条件。 P08 / feat-030 仍在进行。

P08 / feat-030 已按 #470 复核 #380 的 89 项功能交付。21 行均有记录。G-P08 尚未通过，阶段保持 in-progress。见[验收账本](docs/diagnostics/2026-12-12-p08/p08-stage-exit.md)及[逐项索引](docs/diagnostics/2026-12-12-p08/p08-delivery.md)。

P08 LNG-21 的 #469 交付内联建议完整、逐词与逐行接受。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-21-accept.md)

- 入口为 `inline_suggestions.dart`、`workbench_inline_suggestions.dart`、`keybindings.dart`、`tools/vscode-parity/lng-21-accept.mjs` 和 `parity_lng_21_accept_workbench_test.dart`。
- #469 已由 [PR #559](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/559) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49775175494) 通过。
- [#468](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/468) 已由 [PR #558](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/558) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49766254940) 通过。

P08 LNG-21 的 #468 交付非 AI 内联建议预览与切换。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-21-ghost.md)

- 入口为 `inline_suggestions.dart`、`workbench_inline_suggestions.dart`、`rust_text_input_field.dart`、`tools/vscode-parity/lng-21-ghost.mjs` 和 `parity_lng_21_ghost_workbench_test.dart`。
- Windows 工作台夹具已测。原生视觉、系统输入法和 macOS 设备未验。核实 #468 合入关闭后继续 #469。
- [#467](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/467) 已由 [PR #557](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/557) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49756591971) 通过。

P08 LNG-20 的 #467 交付引用、调用与类型树命令和菜单。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-20-refmap.md)

- 入口为 workbench_reference_actions.dart、workbench_references_view.dart、workbench_hierarchy_view.dart、call_hierarchy.dart 和 tools/vscode-parity/parity-lng-20-refmap.cjs。
- 快捷键冲突按 preferredLocation 分流，原生跨设备行为待验。合入并核实 #467 关闭后再做 #468。
- [#466](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/466) 已由 [PR #556](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/556) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49742083156) 通过。

P08 LNG-20 的 #466 交付Search Result 语言与搜索编辑器职责。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-20-search.md)

- 入口为 bundled_textmate.rs、search_result_language.dart、workbench_search_result.dart、workbench_page.dart 与 tools/vscode-parity/parity-lng-20-search.cjs。
- 原生设备几何与外部 URI 未验。PR 合入并核实 #466 关闭后继续 #467。
- [#465](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/465) 已由 [PR #555](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/555) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49725236474) 通过。

P08 LNG-20 的 #465 交付配置文件动态补全与调试目标导航。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-20-config.md)

- 入口为 configuration_proposals.dart、workbench_configuration_editing.dart、workbench_page.dart 与 tools/vscode-parity/export-lng-20-config.cjs。
- 桌面几何和真实 GitHub 配置传输未验。PR 合入并确认 #465 关闭后再推进 #466。
- [#464](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/464) 已由 [PR #554](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/554) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49719294501) 通过。

P08 LNG-20 的 #464 交付扩展清单贡献点、本地化导航与诊断。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-20-ext.md)

- 入口为 extension_editing.mjs、json_server.mjs、markdown_server.mjs、export-lng-20-extension-schemas.mjs、生成数据和 parity_lng_20_ext_workbench_test.dart。
- P13 安装管理、原生视觉未验。合并核实关闭后继续 #465，#470 留待单独审查。
- [#463](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/463) 已由 [PR #553](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/553) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49713939862) 通过。

P08 LNG-20 的 #463 交付npm 清单编辑与脚本参数预览。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-20-npm.md)

- 入口为 npm_manifest.dart、workbench_npm.dart、workbench_page.dart、editor_hover.dart 和 parity_lng_20_npm_workbench_test.dart。
- 在线仓库、任务执行、原生视觉未验。合并核实关闭后继续 #464，#470 留待单独审查。
- [#462](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/462) 已由 [PR #552](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/552) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49701034153) 通过。

P08 LNG-19 的 #462 交付真实能力驱动的双向类型层级。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-19-types.md)

- 入口为 workbench_hierarchy_view.dart、workbench_page.dart 和 parity_lng_19_types_workbench_test.dart。
- clangd 仅在本地额外服务夹具显式接入，未新增随包语言服务。原生视觉未验。合入并核实关闭后按 #463 继续，#470 留待单独审查。
- [#461](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/461) 已由 [PR #551](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/551) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49696371354) 通过。

P08 LNG-19 的 #461 交付调用层级侧栏与多调用点。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-19-calls.md)

- 入口为 ffi_tsserver.rs、alula_tsserver_navigation.dart、workbench_hierarchy_view.dart、workbench_page.dart、call_hierarchy.dart 及 parity_lng_19_calls_workbench_test.dart。
- 原生视觉与真实 rust-analyzer 保持未验。合入并核实关闭后按 #462 继续，#470 留待单独审查。
- [#460](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/460) 已由 [PR #550](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/550) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49691055446) 通过。

P08 LNG-19 的 #460 交付References 侧栏和历史。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-19-refview.md)

- 入口为 workbench_references_view.dart、workbench_page.dart、keybindings.dart 及 parity_lng_19_refview_workbench_test.dart。
- 未验原生桌面视觉、跨窗口拖放或独立扩展宿主。合入并核实关闭后按 #461 继续，#470 留待单独审查。
- [#459](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/459) 已由 [PR #549](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/549) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49685366643) 通过。

P08 LNG-18 的 #459 交付诊断关联位置与修复导航。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-18-problemnav.md)

- 入口为 typescript_diagnostics.rs、workbench_diagnostic_actions.dart、workbench_page.dart 和 diagnostic_navigation_peek.dart。
- 未验三平台原生桌面、IME 和视觉。合入并核实关闭后按 #460 继续，#470 留待单独审查。
- [#458](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/458) 已由 [PR #548](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/548) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49676514579) 通过。

P08 LNG-18 的 #458 交付多来源 Problems 分组、排序和刷新。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-18-problems.md)

- 入口为 app/lib/workbench/problems_table.dart、app/lib/workbench/workbench_page.dart、app/test/parity_lng_18_problems_workbench_test.dart。
- 仅对当前装载的诊断排序，三平台原生视觉与跨页全局排序待复验。合入核实关闭后按 #459 继续。
- [#457](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/457) 已由 [PR #547](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/547) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49612451994) 通过。

P08 LNG-17 的 #457 交付Emmet 数值、图片、CSS 同步与命令清单。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-17-math.md)

- 入口为 scripts/html-language-server/emmet_utilities.mjs、app/lib/workbench/workbench_emmet.dart、editor_suggest.dart、crates/editor-core/src/ffi_emmet.rs。
- 不请求远程图片，原生桌面视觉和跨窗场景待验。合入并确认关闭后按 #458 继续。
- [#456](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/456) 已由 [PR #546](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/546) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49602878476) 通过。

P08 LNG-17 的 #456 交付Emmet 平衡选择与编辑点导航。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-17-balance.md)

- 入口为 scripts/html-language-server/emmet_navigation.mjs、app/lib/workbench/workbench_emmet.dart、crates/editor-core/src/ffi_emmet.rs。
- 三平台桌面轨迹和长文档跨窗选区仍待复验。合入并确认关闭后按 #457 继续。
- [#455](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/455) 已由 [PR #545](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/545) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49593204863) 通过。

P08 LNG-17 的 #455 交付Emmet 包裹、拆合与标签变换。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-17-tags.md)

- 入口为 scripts/html-language-server/emmet_tags.mjs、app/lib/workbench/workbench_emmet.dart、crates/editor-core/src/ffi_emmet.rs。
- 包裹预览位于输入框下方，原位预览和三平台原生视觉仍待复验。合入并确认关闭后按 #456 继续。
- [#454](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/454) 已由 [PR #544](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/544) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49577059583) 通过。

P08 LNG-17 的 #454 接通固定版 Emmet 缩写、建议、命令与 Tab，ABI 110。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-17-emmet.md)

- 入口为 scripts/html-language-server/emmet_engine.mjs、emmet_server.mjs、app/lib/workbench/workbench_emmet.dart 和 crates/editor-core/src/ffi_emmet.rs。
- macOS 原生桌面、ARM64 实机与同负载 Release 窗口内存待复验。
- #453 已由 [PR #543](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/543) 合入并关闭。

P08 LNG-16 的 #453 接通 PHP CLI 语法验证，ABI 109。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-16-lint.md)

- 入口为 app/lib/workbench/workbench_php_lint.dart、app/lib/bridge/alula_php_lint.dart、crates/editor-core/src/ffi_php_lint.rs 和 php_validation.rs。
- Linux/macOS 原生桌面的真实 PHP CLI、ARM64 实机和同负载 Release 内存待复验。
- #452 已由 [PR #542](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/542) 合入并关闭。

P08 LNG-16 的 #452 接通 PHP 随附符号资料、补全、悬浮和参数提示，ABI 108。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-16-php.md)

- 入口为 scripts/html-language-server/php_server.mjs、php_symbols.json、app/lib/workbench/workbench_php.dart 和 crates/editor-core/src/ffi_html.rs。
- PHP 验证使用独立路径。macOS 桌面、ARM64 实机与同负载 Release 内存待验证。
- #451 已由 [PR #541](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/541) 合入并关闭。

P08 / LNG-15 的 #451 接通源编辑器的 Markdown 链接、图片、URL 粘贴及拖放。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-15-mdinsert.md)

- 入口为 app/lib/editor/markdown_insert.dart、app/lib/workbench/workbench_markdown_insert.dart，以及现有 paste_as.dart 和 editor_native_text_drag_drop.dart。
- P12 MDK-07 负责资源复制、目标路径选择与预览。真实桌面文件拖放、macOS、ARM64、同负载 Release 内存与像素待复验。
- #450 已由 [PR #540](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/540) 合入并关闭。

P08 / LNG-15 的 #450 接通 Markdown 标题和引用标签改名、预览前的移动链接计算及既有资源事务，ABI 107。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-15-mdrename.md)

- 入口为 scripts/html-language-server/markdown_file_moves.mjs、markdown_server.mjs、app/lib/workbench/workbench_markdown_rename.dart 以及 workbench_typescript_rename.dart 的共享 Explorer 事务。
- Markdown 工作台和上游对拍已采集。macOS 原生桌面、ARM64 实机、同负载 Release 和控件像素待复验。
- #449 已由 [PR #539](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/539) 合入并关闭。

P08 / LNG-15 的 #449 接入 Markdown 路径、图片、标题、引用补全和链接验证，ABI 106。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-15-mdlinks.md)

- 入口为 scripts/html-language-server/markdown_link_options.mjs、markdown_server.mjs、app/lib/workbench/workbench_markdown_links.dart 和 crates/editor-core/src/ffi_html.rs。
- macOS 原生桌面、ARM64 实机、同负载 Release 内存与控件像素待复验。#449 合入后读取 #450 的依赖和验收要求。
- #448 已由 [PR #538](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/538) 合入并关闭。

P08 / LNG-15 的 #448 接入 Markdown 符号、定义、锚点链接与文件引用，ABI 105。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-15-md.md)

- 入口为 scripts/html-language-server/markdown_server.mjs、markdown_workspace.mjs、crates/editor-core/src/ffi_html.rs 和 app/lib/workbench/workbench_page.dart。
- macOS 原生桌面、ARM64 实机、同负载 Release 内存与控件像素对拍待验证。#448 合入后读取 #449 的依赖和验收要求。
- #447 已由 [PR #537](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/537) 合入并关闭。

P08 / LNG-14 的 #447 接通任务、调试和包清单的配置架构。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-14-schemas.md)

- 关键入口为 scripts/html-language-server/configuration_schemas.mjs、tools/vscode-parity/export-lng-14-config-schemas.mjs 和 app/lib/workbench/workbench_json.dart。

P08 / LNG-14 的 #446 将动态设置和多根工作区各段接入原生 JSONC 服务。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-14-settings.md)

- #446 已由 [PR #536](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/536) 合入并关闭。
- 关键入口为 app/lib/workbench/settings_json_schema.dart、app/lib/workbench/workbench_json.dart、app/lib/workbench/profile_extension_inventory.dart 和 scripts/html-language-server/json_server.mjs。

P08 / LNG-14 的 #445 接通远程 JSON schema、下载授权和 Profile 缓存。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-14-remote.md)

- #445 已由 [PR #535](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/535) 合入并关闭。
- 关键入口为 scripts/html-language-server/json_remote_schema.mjs、scripts/html-language-server/json_schema_cache.mjs、scripts/html-language-server/json_server.mjs 和 app/lib/workbench/workbench_json.dart。

P08 / LNG-14 的 #444 接通 JSON、JSONC 和本地 schema。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-14-json.md)

- #444 已由 [PR #534](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/534) 合入并关闭。
- 关键入口为 scripts/html-language-server/json_server.mjs、scripts/html-language-server/json_schema_files.mjs 和 app/lib/workbench/workbench_json.dart。

P08 / LNG-13 的 #443 接通样式格式化和颜色编辑。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-13-cssedit.md)

- #443 已由 [PR #533](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/533) 合入并关闭。

- 关键入口为 scripts/html-language-server/stylesheet_server.mjs、scripts/html-language-server/formatting_edits.mjs 和 app/lib/workbench/workbench_stylesheet.dart。

P08 / LNG-13 的 #442 接通样式定义、引用、链接和重命名。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-13-cssnav.md)

- #442 已由 [PR #532](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/532) 合入并关闭。
- 关键入口为 scripts/html-language-server/stylesheet_navigation.mjs 和 app/lib/workbench/workbench_document_links.dart。

P08 / LNG-13 的 #441 接通 CSS、SCSS、LESS 样式服务，ABI 103。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-13-css.md)

- #441 已由 [PR #531](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/531) 合入并关闭。
- 关键入口为 scripts/html-language-server/stylesheet_server.mjs、app/lib/workbench/workbench_stylesheet.dart 和 crates/editor-core/src/ffi_html.rs。

P08 / LNG-12 的 #440 接通 HTML 内嵌样式与脚本的原文映射、诊断和颜色。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-12-embed.md)

- #440 已由 [PR #530](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/530) 合入并关闭。
- 关键入口为 scripts/html-language-server/server.mjs、embedded_regions.mjs 和 app/lib/workbench/workbench_html.dart。

P08 / LNG-12 的 #439 接通 HTML 配对编辑、闭合与格式化，ABI 102。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-12-htmledit.md)

- #439 已由 [PR #529](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/529) 合入并关闭。
- 关键入口为 app/lib/workbench/workbench_html_editing.dart、crates/editor-lsp/src/html_editing.rs 和 scripts/html-language-server/server.mjs。

P08 / LNG-12 的 #438 接通 HTML 补全、悬浮和文档链接，ABI 101。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-12-html.md)

- #438 已由 [PR #528](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/528) 合入并关闭。
- 关键入口为 app/lib/workbench/workbench_html.dart、crates/editor-core/src/ffi_html.rs 和 scripts/html-language-server/server.mjs。

P08 / LNG-11 的 #437 接通原生格式化与语义装饰，ABI 100。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-11-tsdecor.md)

- #437 已由 [PR #527](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/527) 合入并关闭。
- 关键入口为 app/lib/workbench/workbench_typescript_decorations.dart、app/lib/workbench/workbench_typescript_code_lens.dart 和 crates/editor-core/tests/fixtures/p08_tsserver_decorations.rs。

P08 / LNG-11 的 #436 接通原生 JSX、TSX 和 JSDoc 编辑，ABI 99。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-11-tsx.md)

- #436 已由 [PR #526](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/526) 合入并关闭。
- 关键入口为 app/lib/workbench/workbench_typescript_editing.dart、app/lib/workbench/workbench_typescript_completion.dart 和 crates/editor-core/tests/fixtures/p08_tsserver_jsx_jsdoc.rs。

P08 / LNG-11 的 #435 接通原生快速修复、同类批量修复和提取重构，ABI 98。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-11-tsfix.md)

- #435 已由 [PR #525](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/525) 合入并关闭。
- 关键入口为 app/lib/workbench/workbench_typescript_code_actions.dart、app/lib/bridge/alula_tsserver_code_actions.dart 和 crates/editor-core/tests/fixtures/p08_tsserver_code_actions.rs。

P08 / LNG-11 的 #434 接通符号改名和文件移动时的原生导入编辑，ABI 97。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-11-tsrename.md)

- #434 已由 [PR #524](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/524) 合入并关闭。
- 关键入口为 app/lib/workbench/workbench_typescript_rename.dart、app/lib/bridge/alula_tsserver_rename.dart 和 crates/editor-core/tests/fixtures/p08_tsserver_rename.rs。

P08 / LNG-11 的 #433 接通三个 JS-TS 原生导入动作及保存入口，ABI 96。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-11-tsorganize.md)

- #433 已由 [PR #523](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/523) 合入并关闭。
- 关键入口为 app/lib/workbench/workbench_typescript_organize_imports.dart、app/lib/bridge/alula_tsserver_organize_imports.dart 和 crates/editor-core/tests/fixtures/p08_tsserver_organize_imports.rs。

P08 / LNG-11 的 #432 接通 JS-TS 自动导入和路径补全，ABI 95。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-11-tsimport.md)

- #432 已由 [PR #522](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/522) 合入并关闭。
- 关键入口为 app/lib/bridge/alula_tsserver_completion.dart、app/lib/workbench/workbench_typescript_completion.dart 和 crates/editor-core/tests/fixtures/p08_tsserver_completion.rs。

P08 / LNG-11 的 #431 接通 JS-TS 导航、悬浮和签名，ABI 94。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-11-tsnav.md)

- #431 已由 [PR #521](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/521) 合入并关闭。
- 关键入口为 app/lib/bridge/alula_tsserver_navigation.dart、app/lib/workbench/workbench_typescript_navigation.dart 和 crates/editor-core/tests/fixtures/p08_tsserver_navigation.rs。

P08 / LNG-10 的 #430 接通 JavaScript 自动获取类型，ABI 93。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-10-ata.md)

- #430 已由 [PR #520](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/520) 合入并关闭。
- 关键入口为 crates/editor-tsserver/src/lib.rs、app/lib/workbench/workbench_typescript_sdk.dart 和 crates/editor-core/tests/fixtures/p08_tsserver_ata.rs。

P08 / LNG-10 的 #429 接通 JS-TS 项目诊断和 Problems，ABI 92。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-10-tsdiag.md)

- #429 已由 [PR #519](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/519) 合入并关闭。
- 关键入口为 crates/editor-core/src/typescript_diagnostics.rs、app/lib/workbench/workbench_typescript_diagnostics.dart 和 app/test/parity_lng_10_tsdiag_workbench_test.dart。

P08 / LNG-10 的 #428 接通 SDK 选择、信任、版本握手与回退，ABI 91。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-10-tsversion.md)

- #428 已由 [PR #518](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/518) 合入并关闭。
- 关键入口为 crates/editor-tsserver/src/lib.rs、app/lib/workbench/workbench_typescript_sdk.dart、app/lib/workbench/layout_store.dart 和 scripts/install_tsserver_test_sdk.py。

P08 / LNG-10 的 #427 接通项目归属、配置文件跳转、推断编译选项与按根重载，ABI 90。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-10-project.md)

- #427 已由 [PR #517](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/517) 合入并关闭。
- 关键入口为 crates/editor-tsserver/src/lib.rs、crates/editor-core/src/ffi_tsserver.rs、app/lib/workbench/workbench_typescript_projects.dart 和 crates/editor-core/tests/p08_tsserver.rs。

P08 / LNG-10 的 #426 接通随附 TypeScript 原生协议与生命周期，ABI 89。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-10-ts.md)

- #426 已由 [PR #516](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/516) 合入并关闭。五种发布归档的运行时验证通过；发布预览复现既有语法目录摘要错误。[发布运行](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49248503107)
- 关键入口为 crates/editor-tsserver/src/lib.rs、crates/editor-core/src/ffi_tsserver.rs、app/lib/workbench/workbench_typescript.dart 和 scripts/tsserver-runtime.lock.json。

P08 / LNG-18 的 #425 接通诊断所有者、URI、版本及跨根分页，ABI 88。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-18-markers.md)

- #425 已由 [PR #515](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/515) 合入并关闭。
- 关键入口为 crates/editor-lsp/src/diagnostic_navigation.rs、crates/editor-lsp/src/lib.rs、crates/editor-core/src/ffi.rs 和 app/lib/workbench/workbench_page.dart。

P08 / LNG-09 的 #424 接通文档色块、拾色器及颜色表示，ABI 87。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-09-picker.md)

- #424 已由 [PR #514](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/514) 合入并关闭。
- 关键入口为 crates/editor-lsp/src/document_colors.rs、crates/editor-core/src/ffi_document_colors.rs、app/lib/editor/editor_document_colors.dart 和 app/lib/workbench/workbench_page.dart。

P08 / LNG-09 的 #423 接通语义词元范围和增量，复用主题样式回退与检查器，ABI 86。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-09-semantic.md)

- #423 已由 [PR #513](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/513) 合入并关闭。
- 关键入口为 crates/editor-lsp/src/semantic_tokens.rs、crates/editor-core/src/ffi.rs、app/lib/bridge/alula_core.dart 和 app/lib/workbench/workbench_page.dart。

P08 / LNG-09 的 #422 接通行内类型和参数提示、局部刷新及交互，ABI 85。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-09-inlay.md)

- #422 已由 [PR #512](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/512) 合入并关闭。
- 关键入口为 app/lib/editor/editor_inlay_hints.dart、app/lib/editor/rust_text_input_field.dart、crates/editor-core/src/ffi_inlay_hints.rs 和 crates/editor-lsp/src/inlay_hints.rs。

P08 / LNG-09 的 #421 接通可见范围的 CodeLens 解析及命令，ABI 84。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-09-lens.md)

- #421 已由 [PR #511](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/511) 合入并关闭。
- 关键入口为 app/lib/editor/editor_code_lens.dart、app/lib/editor/rust_text_input_field.dart、crates/editor-core/src/ffi_code_lens.rs 和 crates/editor-lsp/src/code_lens.rs。

P08 / LNG-09 的 #420 接通输入触发格式化和保存参与者，ABI 83。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-09-save.md)

- #420 已由 [PR #510](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/510) 合入并关闭。
- 关键入口为 app/lib/editor/save_participants.dart、app/lib/workbench/workbench_page.dart、crates/editor-core/src/ffi_formatting.rs 和 crates/editor-lsp/src/formatting.rs。

P08 / LNG-09 的 #419 接通文档、选区与默认格式器，ABI 82。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-09-format.md)

- #419 已由 [PR #509](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/509) 合入并关闭。
- 关键入口为 app/lib/workbench/workbench_page.dart、app/lib/editor/language_formatting.dart、crates/editor-core/src/ffi_formatting.rs 和 crates/editor-lsp/src/formatting.rs。

P08 / LNG-08 的 #418 接通快速修复、重构和源代码操作，ABI 81。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-08-action.md)

- #418 已由 [PR #508](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/508) 合入并关闭。
- 关键入口为 app/lib/workbench/workbench_page.dart、crates/editor-core/src/ffi_code_actions.rs 和 crates/editor-lsp/src/code_actions.rs。

P08 / LNG-08 的 #417 接通语义改名准备、输入与跨文件预览和撤销，ABI 80。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-08-rename.md)

- #417 已由 [PR #507](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/507) 合入并关闭。
- 关键入口为 app/lib/workbench/workbench_page.dart、crates/editor-core/src/ffi.rs 和 crates/editor-lsp/src/positions.rs。

P08 / LNG-08 的 #416 接通有序混合资源编辑，记录 Rust 文件移动以撤销重做，ABI 79。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-08-files.md)

- #416 已由 [PR #506](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/506) 合入并关闭。阶段审查见 #470。
- 关键入口为 crates/editor-workspace/src/resource_edit.rs、crates/editor-core/src/ffi.rs、app/lib/editor/workspace_edit.dart 和 app/lib/workbench/workbench_page.dart。

P08 / LNG-08 的 #415 将版本化文本编辑及注解接入 P04 预览与 Rust 原子事务，处理未打开目标和共享视图。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-08-workspace.md)

- #415 已由 [PR #505](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/505) 合入并关闭。
- 关键入口为 app/lib/editor/workspace_edit.dart、app/lib/editor/bulk_edit_preview.dart、app/lib/editor/bulk_edit_preview_surface.dart 和 app/lib/workbench/workbench_page.dart。

P08 / LNG-08 的 #414 接通语义面包屑和双根工作区符号，保留平面容器、按需解析和取消，ABI 78。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-08-symbols.md)

- #414 已由 [PR #504](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/504) 合入并关闭。
- 关键入口为 app/lib/workbench/workbench_page.dart、app/lib/workbench/outline_view_state.dart、crates/editor-lsp/src/document_symbols.rs 和 crates/editor-core/src/ffi.rs。

P08 / LNG-08 的 #413 补齐仅用法、资源分组及大结果导航，显示无法定位的条数，ABI 77。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-08-refs.md)

- #413 已由 [PR #503](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/503) 合入并关闭。
- 关键入口为 app/lib/workbench/definition_peek.dart、app/lib/workbench/workbench_page.dart、crates/editor-lsp/src/positions.rs 和 crates/editor-core/src/ffi.rs。

P08 / LNG-08 的 #412 保留完整目标范围和选中范围，核对四类导航、只读目标及过期位置，ABI 76。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-08-nav.md)

- #412 已由 [PR #502](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/502) 合入并关闭。
- 关键入口为 app/lib/workbench/definition_peek.dart、app/lib/workbench/workbench_page.dart、crates/editor-lsp/src/positions.rs 和 crates/editor-core/src/ffi.rs。

P08 / LNG-07 的 #411 接通参数提示、重载、Markdown 文档与代理对安全的签名标签，ABI 75。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-07-signature.md)

- #411 已由 [PR #501](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/501) 合入并关闭。
- 关键入口为 app/lib/workbench/editor_signature_help.dart、app/lib/workbench/workbench_page.dart、crates/editor-lsp/src/signature_help.rs 及 crates/editor-core/src/ffi.rs。

P08 / LNG-07 的 #410 合并诊断与语言 Hover，接入键盘、固定、Markdown、位置与可信链接，ABI 74。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-07-hover.md)

- #410 已由 [PR #500](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/500) 合入并关闭。
- 关键入口为 app/lib/workbench/editor_hover.dart、app/lib/workbench/workbench_page.dart、crates/editor-lsp/src/hover.rs 及 crates/editor-core/src/ffi.rs。外部链接仍由 P14 实现实际打开。

P08 / LNG-06 的 #409 为选中候选按需读取详情和补全文档，ABI 73 保留服务使用的范围编码及候选数据。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-06-resolve.md)

- 核对 #409 关联 PR、CI、合并和关闭，再开始 #410。阶段审查由 #470 承接。

P08 / LNG-06 的 #408 应用补全范围、附加编辑、提交字符和接受后命令，覆盖初始 UTF-16 版本、片段和撤销。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-06-apply.md)

- #408 已由 [PR #498](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/498) 合入并关闭。

P08 / LNG-06 的 #407 把已打开文档中的单词和片段接入已有建议会话，验证关闭或修改来源后的更新，以及无语言进程的输入、命令与快捷键触发。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-06-words.md)

- #407 已由 [PR #497](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/497) 合入并关闭。

P08 / LNG-06 的 #406 统一建议触发、候选聚合、筛选和排序。ABI 71 保留 LSP 候选元数据，工作台夹具验证输入和取消边界。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-06-suggest.md)

- #406 已由 [PR #496](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/496) 合入并关闭。

P08 / LNG-05 的 #405 按文档所属可信根启动、复用和回收语言进程，ABI 70 提供现有进程的挂接及状态读取。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-05-process.md)

- #405 已由 [PR #495](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/495) 合入并关闭。

P08 / LNG-05 的 #404 隔离过期语义响应并限制在途和发送队列。Windows 协议与工作台夹具验证旧结果、主动超时、背压和停读时保存。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-05-cancel.md)

- #404 已由 [PR #494](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/494) 合入并关闭。

P08 / LNG-05 的 #403 支持 LSP 位置编码协商、逐项增量与全文同步。FFI 坐标继续使用 UTF-16。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-05-sync.md)

- #403 已由 [PR #493](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/493) 合入并关闭。

P08 / LNG-05 的 #402 接入按能力、资源、语言和信任选择 provider 的注册表，并在工作台接入实际层级能力。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-05-registry.md)

- #402 已由 [PR #492](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/492) 合入并关闭。

P08 / LNG-02 的 #401 完成构建、版本控制和搜索结果的 8 条语法对拍，累计覆盖 89 条声明。Git 提交消息末尾内嵌 diff 跨行着色已修复。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-02-color-tools.md)

- #401 已由 [PR #491](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/491) 合入并关闭。

P08 / LNG-02 的 #400 完成托管语言与函数式语言 7 条声明对拍。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-02-color-vm.md)

- #400 已由 [PR #490](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/490) 合入并关闭。

P08 / LNG-02 的 #399 完成脚本与数据分析语法 11 条声明对拍。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-02-color-scripts.md)

- #399 已由 [PR #489](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/489) 合入并关闭。

P08 / LNG-02 的 #398 完成系统语言和着色器 12 条声明对拍。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-02-color-native.md)

- #398 已由 [PR #488](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/488) 合入并关闭。

P08 / LNG-02 的 #397 完成 Markdown、数学与文档语法 15 条声明对拍。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-02-color-docs.md)

- #397 已由 [PR #487](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/487) 合入并关闭。

P08 / LNG-02 的 #396 完成配置与结构化数据 17 条声明对拍。样本与参考生成器覆盖直接引用和注入两类宿主关系。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-02-color-data.md)

- #396 已由 [PR #486](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/486) 合入并关闭。

P08 / LNG-02 的 #395 完成 JavaScript、TypeScript 和 CoffeeScript 八条声明对拍。原文、编辑和撤销的样本入口为 tools/vscode-parity/parity-lng-02-colors.samples.json。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-02-color-js.md)

- #395 已由 [PR #485](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/485) 合入并关闭。

P08 / LNG-02 的 #394 逐项对拍 11 条网页模板和样式语法。入口是 tools/vscode-parity/parity-lng-02-colors.samples.json、Rust TextMate 目录与 HTML 工作台撤销测试。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-02-color-web.md)

- #394 已由 [PR #484](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/484) 合入并关闭。

P08 / LNG-04 的 #393 接入重检命令、快捷键、语言选择及状态提示。入口位于 app/lib/workbench/workbench_page.dart、app/lib/workbench/status_bar.dart 和固定版键位投影。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-04-detectui.md)

- #393 已由 [PR #483](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/483) 合入并关闭。

P08 / LNG-04 的 #392 接入固定版离线模型、按需加载和取消。主要入口为 app/lib/editor/local_language_detection.dart、crates/editor-lang/src/language_detection.rs 和 ABI 69。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-04-detect.md)

- #392 已由 [PR #482](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/482) 合入并关闭。

P08 / LNG-03 的 #391 完成文件模板语言、嵌入光标片段及 Profile 来源复测。工作台入口 app/lib/workbench/workbench_page.dart，Rust ABI 68 点查询位于 crates/editor-core/src/ffi.rs。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-03-snip.md)

- #391 已由 [PR #481](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/481) 合入并关闭。

P08 / LNG-03 的 #390 完成随附词边界、回车、重缩进与折叠入口。主要路径是 app/lib/editor/language_document_rules.dart、工作台编辑命令和 Rust ABI 67。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-03-indent.md)

- #390 已由 PR #480 合入并关闭。

P08 / LNG-03 的 #389 将固定版 75 条语言规则接入注释和括号编辑。主要入口为 app/lib/editor/bundled_language_editing.dart、app/lib/workbench/workbench_page.dart 和 ABI 66。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-03-comments.md)

- #389 已由 PR #479 合入并关闭。原生设备及有界分词差异见验收记录。

P08 / LNG-03 的 #388 接通状态栏、共享语言选择与窗口作用域的文件关联。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-03-lang.md)

- #388 已由 PR #478 合入并关闭。

P08 / LNG-02 的 #387 增加逐声明 colorize 参考、Rust 和 Flutter 采集及差异报告。入口 `tools/vscode-parity/generate-textmate-scope-fixture.mjs --colorize`，证据及平台状态见[验收与复测](diagnostics/2026-12-12-p08/parity-lng-02-colors.md)。

- 下一会话先核对 #387 关联 PR 与检查，再按 #380 的直接前置进入 #388。#394–#401 使用共享工具补采尚未采集的语法。阶段前置及设备缺口见 docs/03。

P08 / LNG-02 的 #386 将当前语言和有界输入窗口接入 TextMate、编辑主题和检查器。入口为 `app/lib/editor/editor_highlight_tokens.dart`、`app/lib/workbench/workbench_page.dart` 和 ABI 65 的 `crates/editor-core/src/lib.rs`。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-02-paint.md)。

- 下一会话先核对 #386 的关联 PR 与 CI，再按 #380 的前置继续下一切片。设备缺口及阶段前置见 docs/03。

P08 / LNG-02 的 #385 接入 HTML 与 Markdown 嵌入注入。Rust 入口为 `crates/editor-lang/src/bundled_textmate.rs`，工作台检查器通过 ABI 64 读取子语言和标准词元类型。[验收及复测](docs/diagnostics/2026-12-12-p08/parity-lng-02-inject.md)。

- 下一会话首步核对 #385 的关联 PR 和平台验证，再按 #380 的前置继续下一切片。
- 阶段出口待补原生桌面和完整矩阵证据。父项状态见 docs/03。

P08 / LNG-02 的 #384 已接入 Rust 与 JSONC 逐行 TextMate 高亮。文档缓存和取消在 editor-core，完整栈对拍和增量验证在 editor-lang。[验收与复跑](docs/diagnostics/2026-12-12-p08/parity-lng-02-token.md)。

- #384 已由 [PR #474](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/474) 合入。

P08 / LNG-02 的 #383 已注册51 个包、89 条声明、84 份离线语法，逐项对账 #252 的 90 条引用并验证缺文件和循环回退。[验收与复跑](docs/diagnostics/2026-12-12-p08/parity-lng-02-grammar.md)。

- 入口为 `app/lib/workbench/bundled_grammars.dart`，随包索引、同源生成器和 `tools/vscode-parity/parity-lng-02-grammar.mjs` 提供逐条来源及回退证据。
- P08 父项仍等待阶段前置。Linux、macOS 原生部署与全量逐词元对拍待补，后续分工见 #380。

P08 / LNG-01 的 #382 已交付文件和首行到语言模式的映射，复跑了 #381 的 74 个夹具。打开、另存为、Explorer 重命名和重开使用同一份随附清单。[识别与复测](docs/diagnostics/2026-12-12-p08/parity-lng-01-assoc.md)

- 涉及 `app/lib/editor/bundled_language_associations.dart`、`app/lib/workbench/workbench_page.dart` 和 `app/test/parity_lng_01_assoc_test.dart`。
- P08 父项仍等待阶段前置，桌面实机对照待补。下一步先核对 #382 的 PR 检查和合入状态，再按 P08 总览和 docs/03 选择下一项。


P07 阶段验收（Issue #267）已完成 27 行、91 个切片的基线复核。[P07 验收账本](docs/diagnostics/2026-12-12-p07/p07-stage-exit.md) 保留原始覆盖、复测和 N.2 记录。P05 前置及跨平台实测缺口仍在，feat-029 保持 in-progress。

- Linux 原生桌面与 macOS 实机补验分别由 #368、#369 跟踪。下一步核对 #368 的 Linux 启动和 X11 系统级快捷键失败，按 #369 登记 macOS 设备证据。
- #370 已补齐 Windows MSAA、关闭生命周期、常驻桌面测试和原生证据；剩余实机与外部服务验收归 #377。[Windows 证据](docs/diagnostics/2026-12-12-p07/windows-native-follow-up.md)
- #371 的逐项处置已登记在 docs/11 的 CFG 与 THM 固定参考差异表。继续验收时按表查阅需要实测的项和原证据，后续归 #378。
- #372 已修复 Windows TEMP 路径与相关测试问题；偶发门禁和环境依赖继续由 #379 跟踪。[路径复验](docs/diagnostics/2026-12-12-p07/windows-temp-paths.md)

字体对齐对应 P05.514 / feat-614，分支 `codex/workbench-fonts`。字体规范 [docs/12-字体规范.md](docs/12-字体规范.md) 是唯一依据，实现位于 `app/lib/theme/workbench_typography.dart`，守护测试 `app/test/workbench_typography_test.dart`。参考实测脚本与数据在 `docs/diagnostics/2026-12-12-fonts/`。后续：macOS/Linux 参考实测、预览类界面（Git 补丁、快照比较、批量编辑、合并、大文件视口、Peek）字号与布局对照、Release 像素复拍、菜单栏溢出折叠、`editor.fontFamily` 设置接入。

- Issue #266 交付面包屑符号排序、种类筛选和配置变化时的回焦。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-cfg-07-breadcrumb-symbol-picker.md)
- 核对 #266 独立 PR 的最终 CI、合并和 issue 关闭，并核对 #200–#266 的 PR 独立性与合并顺序。

- Issue #265 交付面包屑图标、受支持的编辑器类型与复制分隔符。[验收与截图](docs/diagnostics/2026-12-11-p07/parity-cfg-07-breadcrumb-presentation.md)
- #265 已由 [PR #365](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/365) 合入 main，issue 已关闭。

- Issue #264 交付正式面包屑设置、选择器目标和跨组回焦。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-cfg-07-breadcrumb-settings.md)
- #264 已由 [PR #364](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/364) 合入 main，issue 已关闭。

- Issue #263 交付 Open Editors 的正式排序设置、历史会话兼容和 Settings 重置。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-cfg-07-open-editors-sort-setting.md)
- #263 已由 [PR #363](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/363) 合入 main，issue 已关闭。

- Issue #262 交付八项 Zen 设置的进入、热更新和会话恢复。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-cfg-07-zen-mode-settings.md)
- #262 已由 [PR #362](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/362) 合入 main，issue 已关闭。

- Issue #261 交付菜单助记键和 Alt 聚焦的用户配置及桌面复验。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-cfg-07-menu-keyboard-settings.md)
- #261 已由 [PR #361](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/361) 合入 main，issue 已关闭。Windows 本地与 Linux、macOS 桌面用例通过。

- Issue #260 交付窗口标题模板、系统标题、工作区与 Profile 变化复测。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-cfg-07-window-title-templates.md)
- #260 已由 [PR #360](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/360) 合入 main，issue 已关闭。

- Issue #259 交付当前文档的粘贴配置、首选格式和回退、编辑模式及原生双根分屏复测。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-cfg-07-resource-paste-settings.md)
- #259 已由 [PR #359](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/359) 合入 main，issue 已关闭。

- Issue #258 交付当前文档的配置、检测、缩进选择器和原生双根验收。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-cfg-07-document-indentation.md)
- #258 已由 [PR #358](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/358) 合入 main，issue 已关闭。

- Issue #257 由 [PR #357](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/357) 合入 main，issue 已关闭。[五项离线发布验收](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/48765060536) · [验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-10-offline-release-resources.md)

- Issue #256 交付当前主题生成、设置定制诊断与保存读回。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-09-generate-color-theme.md)
- #256 已由 [PR #356](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/356) 合入 main，issue 已关闭。

- Issue #255 交付光标检查面板、规则来源、文档及主题变更验收。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-09-token-scope-inspector.md)
- #255 已由 [PR #355](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/355) 合入 main，issue 已关闭。

- Issue #254 交付语义开关、词法叠加以及版本化的过期响应验收。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-06-semantic-syntax-fallback.md)
- #254 已由 [PR #354](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/354) 合入 main，issue 已关闭。

- Issue #253 交付随包 JSONC grammar 的编辑器着色和 TextMate 用户定制。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-05-editor-textmate-customizations.md)
- #253 已由 [PR #353](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/353) 合入 main，issue 已关闭。

- Issue #252 交付离线语法资产、按 scope 读取的目录及 Release 断网复测。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-10-offline-grammar-assets.md)
- #252 已由 [PR #352](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/352) 合入 main，issue 已关闭，Linux x64 与 arm64 断网复验均通过。

- Issue #251 交付产品图标主题命令、档案本地贡献及字形回退。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-08-product-icon-theme-picker.md)
- #251 已由 [PR #351](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/351) 合入 main，issue 已关闭。

- Issue #250 交付默认产品图标目录、别名、字体覆盖和工作台图标入口。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-08-default-product-icons.md)
- #250 已由 [PR #350](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/350) 合入 main，CI 及五项 Release 打包通过。

- Issue #249 交付文件图标主题选择器、None 以及主辅窗资源标签主题复用。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-07-file-icon-theme-picker.md)
- #249 已由 [PR #349](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/349) 合入 main，issue 已关闭。

- Issue #248 交付 Explorer 根目录、嵌套目录、展开态和图标槽位。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-07-explorer-folder-icons.md)
- #248 已由 [PR #348](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/348) 合入 main，issue 已关闭。

- Issue #247 交付随附图标目录、文件匹配和明暗取样。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-07-file-icon-catalog.md)
- #247 已由 [PR #347](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/347) 合入 main，CI 和五项桌面打包通过。

- Issue #246 交付 legend 结果到语义主题样式、规则热更及禁用回退。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-06-semantic-token-themes.md)
- #246 已由 [PR #346](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/346) 合入 main，issue 已关闭。

- Issue #245 交付 Rust 语法 scope 栈、固定版规则解析和两套内置主题逐词复测。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-05-textmate-scope-themes.md)
- #245 已由 [PR #345](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/345) 合入 main，issue 已关闭。

- Issue #244 交付工作台颜色定制的全局、主题限定和实时应用。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-04-workbench-color-customizations.md)
- #244 已由 [PR #344](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/344) 合入 main，issue 已关闭。

- Issue #243 交付高对比检测优先级、桌面信号与恢复。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-03-system-high-contrast.md)
- #243 已由 [PR #343](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/343) 合入 main，issue 已关闭。

- Issue #242 交付系统明暗检测、首选主题及切换命令。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-03-system-color-theme.md)
- #242 已由 [PR #342](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/342) 合入 main，issue 已关闭。

- Issue #241 交付颜色主题 Quick Pick、预览、取消和配置写入。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-02-color-theme-picker.md)
- #241 已由 [PR #341](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/341) 合入 main，issue 已关闭。

- Issue #240 交付编辑区、标签和辅助窗口颜色。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-01-editor-window-colors.md)
- #240 已由 [PR #340](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/340) 合入 main，issue 已关闭。

- Issue #239 交付主工作台颜色注册表接入与按配置切换。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-01-workbench-colors.md)
- #239 已由 [PR #339](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/339) 合入 main，issue 已关闭。

- Issue #238 交付 19 项随附颜色主题的可查询目录、加载规则与相对 include。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-01-bundled-color-themes.md)
- #238 已由 [PR #338](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/338) 合入 main，issue 已关闭。

- Issue #237 交付档案预览后的 Gist 导出、账号权限验证和分享链接。受控服务验证创建和读回。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-16-profile-export-gist.md)
- #237 已由 [PR #337](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/337) 合入 main，issue 已关闭。

- Issue #236 交付 GitHub Gist 读取及分享标识预览。真实匿名访问与受控故障复测均已记录。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-16-profile-import-gist.md)
- #236 已由 [PR #336](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/336) 合入 main，issue 已关闭。

- Issue #235 交付通用 URL 读取、受控 HTTPS 对照及既有预览和部分导入。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-16-profile-import-url.md)
- #235 已由 [PR #335](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/335) 合入 main，issue 已关闭。

- Issue #234 交付档案导入中断恢复与故障阶段提示。重试保留名称和资源选择。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-16-profile-import-recovery.md)
- #234 已由 [PR #328](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/328) 合入 main，issue 已关闭。

- Issue #233 交付本地档案选择、内容预览、部分导入和命名档案更新。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-16-profile-import.md)
- #233 已由 [PR #327](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/327) 合入 main，issue 已关闭。

- Issue #232 交付档案导出预览、全选或部分导出与固定版读回。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-16-profile-export.md)
- #232 已由 [PR #326](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/326) 合入 main。固定版读回全选和部分导出，Windows 桌面复验只读目标及重试。

- Issue #231 交付本地档案复制预览、六类资源选择及失败回滚。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-14-copy-profile.md)
- #231 已由 [PR #325](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/325) 合入 main。Windows 桌面复验了预览取消、六类资源和切换后生效。

- Issue #230 交付档案扩展清单、按档案启用状态、全档案共享及可移植扩展要求。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-15-profile-extensions.md)
- #230 已由 [PR #324](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/324) 合入 main。Windows Release 用五个独立进程复验扩展选择、共享和取消共享。

- Issue #229 交付可迁移界面状态、各档案保存和默认资源共享，复验两工作区独立恢复。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-15-profile-ui-state.md)
- #229 已由 [PR #323](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/323) 合入 main。Windows 桌面复验两工作区的独立恢复、默认界面状态及共享。

- Issue #228 交付档案片段和任务独立共享、磁盘写入、监听迁移与过期选择保护。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-13-profile-snippets-tasks.md)
- #228 已由 [PR #322](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/322) 合入 main。Windows Release 和桌面集成复验了 A/B、片段与任务资源路由、共享及项目文件。

- Issue #227 交付单项设置共享、设置行来源、JSON 写入和命名档案恢复。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-15-shared-profile-setting.md)
- #227 已由 [PR #321](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/321) 合入 main。Windows 桌面及 Release 复验了单项共享、热更新、进程重启和取消。

- Issue #226 交付档案设置和键位独立共享、活动窗口监听切换、辅助窗口系统注册和原资源恢复。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-15-profile-settings-keybindings.md)
- #226 已由 [PR #320](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/320) 合入 main。Windows Release 复验了设置和快捷键的独立共享、恢复和辅助窗注册。

- Issue #225 交付当前档案的用户任务文件、模板取消和原子初始化、工作区边界与只读保存复测。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-13-user-tasks.md)
- #225 已由 [PR #319](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/319) 合入 main。Windows Release 复验了三种工作区形态和保存。

- Issue #224 交付随附离线片段、语言入口、模板选择器和全文件原生撤销。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-13-bundled-snippets.md)
- #224 已由 [PR #318](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/318) 合入 main。Windows Release 实际核对资源和模板，五个平台打包作业均通过。

- Issue #223 交付全局与工作区片段发现、作用域和文件规则、候选排序及当前根更新。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-13-workspace-snippets.md)
- #223 已由 [PR #317](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/317) 合入 main。Windows Release 复验了同前缀候选、外部更新、移除根及重开。

- Issue #222 交付当前配置档案的语言片段文件、配置与插入选择器、变更读取、占位符和一次撤销。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-13-language-snippets.md)
- #222 已由 [PR #316](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/316) 合入 main。Windows Release 补测用 Tab 跳转两个语言片段的占位符，并用 Ctrl+Z 分别一次撤销。

- Issue #221 交付临时档案新窗、配置隔离、改名、保留和最后一窗清理。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-14-temporary-profiles.md)
- #221 已由 [PR #315](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/315) 合入 main。Windows Release 已复验独立配置、共享档案最后一窗清理和原地保留。

- Issue #220 交付工作区档案关联、另存、默认回退和新窗口档案选择。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-14-workspace-profiles.md)
- #220 已由 [PR #314](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/314) 合入 main。Windows Release 已复验两个工作区、默认回退、同窗重载和独立空窗。

- Issue #219 交付单窗档案切换、活动标记、原生重载路径、用户资源选择和会话选区恢复。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-14-switch-active-profile.md)
- #219 已由 [PR #313](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/313) 合入 main。Windows Release 已复验双向切换、干净退出和脏文档选区恢复。

- Issue #218 交付命名档案编辑和原子登记，覆盖模态及标签路由。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-14-named-profiles.md)
- #218 已由 [PR #312](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/312) 合入 main，关联 issue 已关闭。

- Issue #217 交付默认档案、原地数据解析和 Profiles 首选项入口。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-14-default-profile.md)
- #217 已由 [PR #311](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/311) 合入 main。Windows Release 两次实测旧快捷键与脏正文恢复，空目录启动通过。

- Issue #216 交付主辅窗规则发布、并集注册、单次路由和销毁回收。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-12-multi-window-system-wide-keybindings.md)
- #216 已由 [PR #310](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/310) 合入 main。Windows 双窗原生按键、[Linux X11 和受控 Wayland 回归](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/48384553084/job/148591369685) 通过。

- Issue #215 交付 macOS 系统级键位客户端、Carbon 注册器与托管原生复测。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-12-macos-system-wide-keybindings.md)
- #215 已由 [PR #309](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/309) 合入 main。[托管 macOS 原生专项](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/48377185243/job/148565023910) 通过注册冲突、重载、删除、退出与重启释放。实体 macOS 的后台按键投递与命令效果保留未验证。

- Issue #214 交付 Linux 共享系统级键位客户端、X11 抓取及 Wayland 门户。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-12-linux-system-wide-keybindings.md)
- #214 已由 [PR #308](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/308) 合入 main。[Linux 原生 X11 与受控 Wayland 门户复测](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/48356949239/job/148492694057) 通过。

- Issue #213 交付 Windows 系统级快捷键。实现见 system_wide_keybindings.dart、Windows runner 注册器及工作台热重载入口。[固定参考与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-12-system-wide-keybindings.md)
- #213 已由 [PR #307](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/307) 合入 main，Windows Release 后台分派、前台归属、抢占重试与注销均已复验。

- Issue #212 交付命令面板开关、诊断日志展示、按键及真实分派观测。实现见 keybinding_troubleshooting.dart、keybindings.dart 和 workbench_page.dart。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-12-keybinding-troubleshooting.md)
- #212 已由 [PR #306](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/306) 合入 main。[原生 Linux XKB 诊断](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/48341674758/job/148437558876) 通过。

- Issue #211 交付键位行操作、When 条件、默认复位及配置冲突恢复。实现见 keybinding_editing.dart、keybindings_table.dart 和 workbench_page.dart。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-11-keybinding-row-edits.md)
- #211 已由 [PR #305](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/305) 合入 main。[原生 Linux 键位行编辑](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/48335451022/job/148415135370) 通过。

- Issue #210 交付键位录制、定义保存和系统布局入口。实现位于 keybinding_recording.dart、keyboard_layout_settings.dart、keybindings_table.dart 和 workbench_page.dart。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-11-keybinding-recording.md)
- #210 已由 [PR #304](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/304) 合入 main。两套布局的 [原生 Linux 录制和写盘](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/48328010466/job/148388348709) 通过。

- Issue #209 交付键位表查询、同键候选和优先级排序。实现位于 keybindings_table.dart 和 keybindings.dart。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-11-keybindings-search.md)
- #209 已由 [PR #303](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/303) 合入 main。

- Issue #208 交付图形键位表、首选项路由及保存后刷新。实现位于 keybindings_table.dart、keybindings.dart 和 workbench_page.dart。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-11-keybindings-table.md)
- #208 已由 [PR #302](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/302) 合入 main。

- Issue #207 交付用户键位参数与 runCommands。实现位于 commands.dart、run_commands.dart 和 workbench_page.dart。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-10-run-commands.md)
- #207 已由 [PR #301](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/301) 合入 main。

- Issue #206 交付条件移除、空命令及多条绑定。实现位于 keybindings.dart、context_keys.dart、chord_sequence_progress.dart 和主辅窗。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-10-keybinding-removals.md)
- #206 已由 [PR #300](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/300) 合入 main。

- Issue #205 接通用户键位 JSONC 与重载。实现位于 keybindings.dart、workbench_page.dart 和 auxiliary_window.dart。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-10-keybindings-jsonc-reload.md)
- #205 已由 [PR #299](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/299) 合入 main。

- Issue #204 交付多段键位等待、错误处理和退出。实现位于 `keybindings.dart`、`chord_sequence_progress.dart`、`workbench_page.dart`、`auxiliary_window.dart`。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-09-chord-lifecycle.md)
- #204 已由 [PR #298](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/298) 合入 main。

- Issue #203 处理同键候选和焦点选择。运行时位于 `keybindings.dart`、`workbench_page.dart`、`title_bar.dart` 和 `auxiliary_window.dart`。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-09-keybinding-precedence.md)
- #203 已由 [PR #297](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/297) 合入 main。

- Issue #202 实现 CFG-09 的共享 when 解析和用户键位诊断。更改位于 `context_keys.dart`、`keybindings.dart`、`workbench_page.dart`，专项覆盖帮助菜单、F9 和通知中心。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-09-context-keys.md)
- 当前切片无已知实现阻塞。下次先核对 #202 关联 PR 的最终提交检查及合并状态，合入 main 后再读 #203。

- Issue #201 处理正文、搜索、快速选择器的 AltGr 和 IME 事件。实现位于 `app/lib/workbench/composition_shortcut_guard.dart`、`workbench_page.dart`、`quick_input.dart` 及 `auxiliary_window.dart`。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-08-composition-shortcuts.md)
- #201 已由 [PR #295](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/295) 合入 main。Linux 和 macOS 的原生复验范围见验收记录。

- Issue #200 交付物理键位解析和桌面布局变化。分发与菜单实现见 `app/lib/workbench/keybindings.dart`、`desktop_keyboard_layout.dart`、`workbench_page.dart`、`auxiliary_window.dart` 和 `title_bar.dart`。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-08-keyboard-layout.md)
- #200 已由 [PR #294](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/294) 合入 main。原生设备的剩余复验范围见验收记录。

- Issue #199 实现 CFG-08 三平台默认键位和只读 JSONC 文件。固定版目录在 `app/assets/default_keybindings/`，运行时入口在 `app/lib/workbench/keybindings.dart` 和 `app/lib/workbench/workbench_page.dart`。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-08-default-keybindings.md)
- 下一会话先核对 #199 关联 PR 的检查状态，再按 docs/03 选择下一独立切片。实时键盘布局与物理键由 #200 跟踪，物理 Linux 和 macOS 键盘复验保留。

- Issue #198 接通外部文件的询问、原窗与受限新窗。入口和会话状态在 app/lib/workbench/workbench_page.dart，确认框在 untrusted_file_open.dart，新窗启动与文件批次在 app/lib/main.dart。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-17-untrusted-file-open.md)
- 下一会话先核对 #198 的关联 PR 和最新提交检查，再按 docs/03 从最新 main 选择下一切片。原生平台与视觉证据以验收记录为准。

- Issue #197 已实现 CFG-17 受限配置求值。配置过滤位于 app/lib/configuration/configuration_layers.dart，信任刷新由 app/lib/workbench/workbench_page.dart 和 workspace_trust_editor.dart 接入。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-17-restricted-settings.md)
- 本切片无已知实现阻塞。下一会话先核对 #197 关联 PR 的最新提交和 CI，再从最新 main 按 docs/03 选取下一独立切片。macOS 实机复验保留。

- Issue #196 接通 `workbench.trust.manage`。界面位于 `app/lib/workbench/workspace_trust_editor.dart`，多根一次性更新位于 `workspace_trust.dart`，入口绑定在 `workbench_page.dart`。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-17-manage-workspace-trust.md)

- Issue #195 完成应用级可信目录持久化、父目录继承和多根工作区判定。在工作区的根集合及保存位置变化时，用最新资源集合求值。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-17-workspace-trust.md)

- Issue #194 完成 Explorer 设置的有效值接入。工作台按窗口和根求值，过滤、排序、嵌套与定位分别消费其作用域的结果。[验收与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-07-explorer-settings.md)
- 此切片无已知实现阻塞。下一会话先核对 #194 关联 PR、其提交的 CI 和最新 main，再按 docs/03 选择独立切片。

- Issue #193 实现设置损坏、文件写失败和外部冲突恢复。读盘恢复位于 `app/lib/workbench/settings_file_snapshot.dart`，工作台的 Settings 提示与保存检查位于 `app/lib/workbench/workbench_page.dart`。专项和定版参考见[验收记录](docs/diagnostics/2026-12-09-p07/parity-cfg-07-settings-recovery.md)。
- 本切片无已知实现阻塞。下一会话先核对 #193 关联 PR、其提交的 CI 与最新 main，再按 docs/03 选取下一独立切片。

- Issue #192 完成设置生效时机。实时事件与重启提示位于 `app/lib/workbench/workbench_page.dart`，启动取值及进程重启位于 `app/lib/workbench/window_chrome_configuration.dart` 和 `app/lib/main.dart`。下次先核对关联 PR 与最新 main，再按 docs/03 接续。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-07-setting-activation.md)

- Issue #191 完成设置文件热更新切片。工作台中的读盘队列、作用域与生命周期位于 `app/lib/workbench/workbench_page.dart`，非递归目录监听复用 `app/lib/workspace/workspace_watcher.dart`。[验收和复测](docs/diagnostics/2026-12-09-p07/parity-cfg-07-configuration-reload.md)

- Issue #190 完成 CFG-03 注册筛选。查询和提示位于 `settings_filters.dart`、`settings_search_field.dart`，结果与当前目标求值位于 `settings_editor.dart`。专项位于 `app/test/parity_cfg_03_settings_filters_test.dart`。[验收与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-03-settings-filters.md)
- Draft PR #284 的关闭关系已回读。Windows runner 补验发现并修复搜索框聚焦全选导致提示关闭的问题。下次先核对 PR 最终提交的 CI 和最新 main。平台复验边界见验收记录。

- Issue #189 CFG-03 本地搜索已实现，代码、固定版离线元数据和测试见 [验收与复测](docs/diagnostics/2026-12-08-p07/parity-cfg-03-settings-search.md)。完整 init 的 Flutter 首轮有 5 个跨模块失败，三组定向复跑通过；Rust 门禁、分析与 CFG-02/03 专项通过。
- PR #283 已作为 draft 创建，GitHub 已确认 `Closes #189` 关联；创建时 Rust 两平台与 Flutter 依赖检查仍在运行。本次 handoff 更新推送后，应核验 PR 最新 exact-head CI；保持 draft，不合并。

- Issue #187 实现 Settings 列表、对象和复杂值。集合在 app/lib/workbench/settings_collection_control.dart，目标和返回状态在 settings_editor.dart，JSON 编辑器跳转位于 workbench_page.dart。用例位于 app/test/parity_cfg_02_settings_complex_test.dart。[固定参考与复测](docs/diagnostics/2026-12-08-p07/parity-cfg-02-settings-complex.md)

- Issue #186 实现 Settings 标量与枚举编辑。控件位于 `app/lib/workbench/settings_scalar_control.dart`，目标选择在 `settings_editor.dart`，工作台复用现有 JSONC 写入。回归位于 `app/test/parity_cfg_02_settings_controls_test.dart`。[验收与复测](docs/diagnostics/2026-12-08-p07/parity-cfg-02-settings-controls.md)
- 平台验收边界见记录。下一会话先在 GitHub 核对 #186 关联 PR 和最新 main，再读取 docs/03。

- Issue #185 实现 Settings 标签的入口、目录、列表和作用域切换。窗口入口位于 `app/lib/workbench/workbench_page.dart`，页面与目录分别位于 `app/lib/workbench/settings_editor.dart` 和 `settings_categories.dart`。回归位于 `app/test/parity_cfg_02_settings_editor_test.dart`。[验收与复测](docs/diagnostics/2026-12-08-p07/parity-cfg-02-settings-editor.md)
- Issue #184 接入原生策略输入、配置查询来源和结构化写入锁定。输入位于 `app/lib/configuration/configuration_policy.dart`，求值位于 `configuration_layers.dart`，写入检查位于 `app/lib/workbench/workbench_page.dart`。专项位于 `app/test/parity_cfg_05_policy_test.dart`。[验收与平台覆盖](docs/diagnostics/2026-12-08-p07/parity-cfg-05-policy.md)
- Issue #183 完成单语言和组合语言配置求值，改动位于 app/lib/configuration/configuration_layers.dart，专项位于 app/test/parity_cfg_06_language_overrides_test.dart。 [验收与复测](docs/diagnostics/2026-12-08-p07/parity-cfg-06-language-overrides.md)
- #183 已随 PR #277 合入 main。

## CFG-06 资源归属与设置作用域交接

- Issue #182 的资源归属与设置作用域切片已实现。资源选择位于 app/lib/workbench/workspace_configuration.dart，作用域过滤位于 app/lib/configuration/configuration_layers.dart。 [验收记录](docs/diagnostics/2026-12-08-p07/parity-cfg-06-resource-scopes.md)
- #182 已随 PR #276 合入 main。平台验证范围见验收记录。

## CFG-05 四层设置求值交接

- Issue #181 完成四层设置求值与值来源查询。实现位于 app/lib/configuration/configuration_layers.dart，Explorer 读取入口位于 workbench_page.dart，专项位于 app/test/parity_cfg_05_configuration_layers_test.dart。[验收记录](docs/diagnostics/2026-12-08-p07/parity-cfg-05-layers.md)
- 下次先核对 #181 关联 PR 和最新 main，再按 docs/03 核对 #182 的资源归属和作用域前置。CFG-05 本切片的验证范围与 Windows 基线情况见验收记录。

## CFG-04 设置 JSONC 补全与诊断交接

- Issue #180 完成设置 JSONC 键与值补全，诊断接入标签、Problems 和模态编辑器。投影在 app/lib/workbench/settings_json_schema.dart，位置解析在 settings_jsonc_tree.dart，交互入口在 workbench_page.dart。[验收记录](docs/diagnostics/2026-12-08-p07/parity-cfg-04-settings-schema.md)
- 下一会话从最新 main 核对 #180 关联 PR，再按 docs/03 和 #175 确认下一独立切片及前置。平台验证范围见验收记录。

## CFG-04 设置 JSONC 局部写入交接

- Issue #179 完成设置 JSONC 局部写入。属性定位在 app/lib/workbench/jsonc_edit.dart，工作台写入命令在 app/lib/workbench/workbench_page.dart，专项在 app/test/parity_cfg_04_jsonc_edit_test.dart 和 app/test/parity_cfg_04_settings_json_test.dart。[验收记录](docs/diagnostics/2026-12-08-p07/parity-cfg-04-jsonc-write.md)
- 当前切片无已知实现阻塞。下次先核对 #179 关联 PR 与最新 main，再按 docs/03 和 #175 确认下一独立切片及前置。

## CFG-04 设置 JSON 入口交接

- Issue #178 接通 CFG-04 设置 JSON 入口。路由位于 app/lib/workbench/workbench_page.dart，文档内容位于 settings_json.dart，专项位于 app/test/parity_cfg_04_settings_json_test.dart。[验收记录](docs/diagnostics/2026-12-07-p07/parity-cfg-04-settings-json.md)
- CFG-04 实施已收尾，关联 PR #271 进入评审，合并时关闭 #178。Windows 默认预览查找后的命令面板卡顿由 [#272](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/272) 单独跟踪。下次先核对 #271 的合入状态，再按 docs/03 选择任务。

## CFG-01 默认值交接

- Issue #177 接入固定版产品默认值读取。配置接口位于 `app/lib/configuration/configuration_defaults.dart`，生成器位于 `tools/vscode-parity/cfg-01-defaults.mjs`，回归位于 `app/test/parity_cfg_01_defaults_test.dart`。Explorer 排除和文件嵌套已使用读取接口。[验收记录](docs/diagnostics/2026-12-07-p07/parity-cfg-01-defaults.md)
- macOS 原生注册表待采集。下次从最新 `main` 核对 #177 的合入状态，再按 docs/03 与 #175 核对后续切片的前置。

## CFG-01 清单交接

- Issue #176 完成 CFG-01 的固定版设置清单。入口位于 tools/vscode-parity，附带 manifest 取证、桌面注册表采集及 CI 逐键比对。[验收记录](docs/diagnostics/2026-12-07-p07/parity-cfg-01.md)
- macOS 快照未采集，5 行条件项的证据见验收记录。Windows 本地全量在基线 Git 键盘用例失败。下次先从最新 main 运行清单检查，再依 docs/03 与 #175 核对 #177 的实施前置。

## 上轮阶段交接

- Issue #28 与 #71 的证据账本已回填。P05 的 32 行工作台矩阵见 [P05 验收账本](docs/diagnostics/2026-12-07-p05/p05-stage-exit.md)，P06 的 32 行和 48 个已关闭子 Issue 见 [P06 验收账本](docs/diagnostics/2026-12-07-p06/p06-stage-exit.md)。
- 阶段出口仍有待验项。P05 平台验收跟踪 #155、#173。P06 需按账本复查 Linux watcher overflow、Quick Open 的忽略规则与链接、跨卷拖放、Search Editor 故障恢复及平台视觉和原生交互。docs/03 保持两个父项 in-progress。
- 涉及文件为两份验收账本、docs/03、feature_list.json、progress.md 和本交接。下次先核对最新 main 与两条 Issue 的 GitHub 状态，再按 docs/03 选择一个剩余切片。

## 最近交接记录

Issue #68 / #67 的 Linux X11 辅助窗收尾位于 codex/issue-68-linux-x11-lifecycle。候选宿主修复已消除 shader 清理告警，Hyper-V 来宾按约定完成六态与辅助窗操作复验。首次关闭后的间歇性堆损坏已缩小范围并转入长期留档，待完整 Alula 代码完成后再查。[复测记录](docs/diagnostics/2026-12-06-p05/issue-68-x11/README.md)

- 当前切片没有待解决的本地门禁。来宾堆损坏、物理显示复验、来宾 F 键和两个插件缺陷由 [#173](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/173) 跟踪。来宾六态见[来宾复验](docs/diagnostics/2026-12-07-p05/issue-67-linux-vm/README.md)。
- 下次首步：从最新 `origin/main` 核对 #157 合并与 #67、#68 关闭状态。

Issue #119 对应 P06 SRC-13 / feat-613。查询工具栏位于 `app/lib/search/search_editor_controls.dart`，工作台在提交重搜结果前核对文档和查询归属，并复用现有文档编辑事务。配置按工作区继承。[复测记录](docs/diagnostics/2026-12-07-p06/issue-119-search-editor-rerun.md)

- 当前切片没有待解决的本地门禁。原生 macOS、独立 Linux 桌面和未采证的配置组合保留在复测范围中。
- 从最新 `origin/main` 核对 #119 关联 PR 和关闭关联，按 docs/03 继续下一独立切片。

Issue #118 对应 P06 SRC-12 / feat-612。`app/lib/search/search_editor_document.dart` 读取固定版 `.code-search` 文本格式，工作台复用现有真实文件保存、重开及结果位置检查。[复测记录](docs/diagnostics/2026-12-07-p06/issue-118-search-editor-file.md)

Issue #117 对应 P06 SRC-11 / feat-611。Quick Text Search 在 `app/lib/workbench/workbench_page.dart` 复用 Quick Input、搜索过程及已验证的 UTF-16 打开位置。[复测记录](docs/diagnostics/2026-12-07-p06/issue-117-quick-text-search.md)

- 接续从最新 `main` 核对 #117 合并与关闭状态，再处理 #118 Search Editor 文件保存和重开。

Issue #116 对应 P06 SRC-10 / feat-610。实际写入位于 `app/lib/search/search_replace_transaction.dart`，工作台管理确认计划、逐文件提交、重试和最近一次搜索替换撤销。[复测记录](docs/diagnostics/2026-12-07-p06/issue-116-search-replace-commit.md)

- 接续从最新 `main` 核对 #116 合并与关闭状态，再处理 #117 Quick Text Search。

Issue #115 对应 P06 SRC-09 / feat-609。替换计划由 `app/lib/search/search_replace_plan.dart` 生成，搜索栏通过现有工作区编辑预览核对选中范围。确认输出同一份 WorkspaceEdit 内容。[复测记录](docs/diagnostics/2026-12-07-p06/issue-115-search-replace-preview.md)

- 接续从最新 `main` 核对 #115 合并与关闭状态，再由 #116 将确认计划接入已有文档事务、磁盘版本校验、保存和撤销。

Issue #114 对应 P06 SRC-14 / feat-608。工作台将当前工作区根交给 `app/lib/workbench/quick_open_query.dart`，复用原有有界分页。共享夹具也可用固定版检索服务运行。[复测记录](docs/diagnostics/2026-12-07-p06/issue-114-quick-open-multi-root.md)

- 接续从最新 `main` 核对 #114 合并与关闭状态，再处理 #115 的替换预览。

Issue #113 对应 P06 SRC-14 / feat-607。批次选择和验证位于 `app/lib/search/search_result_page.dart`，续读入口和请求取消位于 `app/lib/workbench/workbench_page.dart`。[复测记录](docs/diagnostics/2026-12-07-p06/issue-113-continue-text-search.md)

- 接续从最新 `main` 核对 #113 合并与关闭状态，再处理 #114 Quick Open 的候选边界。

Issue #112 对应 P06 SRC-08 / feat-606。Search 入口位于 `app/lib/workbench/workbench_page.dart`，变更文件集合与限制在 `app/lib/git/git_cli.dart` 和 `app/lib/search/search_path_filter.dart`。[复测记录](docs/diagnostics/2026-12-07-p06/issue-112-changed-file-search.md)

- 接续从最新 `main` 核对 #112 合并与关闭状态，再处理 #113 的大结果集浏览。

Issue #111 对应 P06 SRC-08 / feat-605。Explorer 入口在 `app/lib/workbench/workbench_page.dart`，条件生成和解析在 `app/lib/search/search_path_filter.dart`。[复测记录](docs/diagnostics/2026-12-07-p06/issue-111-explorer-folder-search.md)

- 接续从最新 `main` 核对 #111 合并与关闭状态，再处理 #112 已更改文件的搜索可达性。

Issue #110 对应 P06 SRC-07 / feat-604。结果视图的导航与复制位于 `app/lib/workbench/workspace_search_results.dart`，工作台回跳及失效反馈位于 `app/lib/workbench/workbench_page.dart`。[复测记录](docs/diagnostics/2026-12-07-p06/issue-110-search-navigation.md)

- 接续从最新 `main` 核对 #110 合并与关闭状态，再处理 #111 Explorer 文件夹内搜索。

Issue #109 对应 P06 SRC-06 / feat-603。结果分组、排序、折叠、移除和键盘焦点位于 `app/lib/workbench/workspace_search_results.dart`。固定版夹具入口为 `tools/vscode-parity/parity-src-06.mjs`。[复测记录](docs/diagnostics/2026-12-07-p06/issue-109-search-result-view.md)

- 接续从最新 `main` 核对 #109 合并与关闭状态，再处理 #110 的命中导航。500 条之后的结果浏览由 #113 跟踪。

Issue #108 对应 P06 SRC-05 / feat-602。生命周期回归在 `app/test/operation_notifications_test.dart`，固定版对照入口为 `tools/vscode-parity/parity-src-05.mjs`。[复测记录](docs/diagnostics/2026-12-07-p06/issue-108-search-lifecycle.md)

- 接续从最新 `main` 核对 #108 合并与关闭状态，再处理 #109 的结果树、列表和统计。

Issue #107 对应 P06 SRC-04 / feat-601。缓冲版本归属与现有搜索任务在 `app/lib/workbench/workbench_page.dart`，命中和上下文投影在 `app/lib/search/search_buffer_results.dart`。[复测与范围](docs/diagnostics/2026-12-07-p06/issue-107-search-open-buffers.md)

- 接续时核对 #107 的关联 PR 和关闭状态，然后从最新 `main` 推进 #108 的增量与取消验证。

Issue #106 对应 P06 SRC-03 / feat-600。搜索配置和参数位于 `app/lib/search/`，结果回跳复用 `app/lib/workbench/workbench_page.dart` 的文件打开入口。固定版及本地验收见[复测记录](docs/diagnostics/2026-12-07-p06/issue-106-search-file-scope.md)。

- 接续时从最新 `main` 核对 #106 合并和关闭关联，再处理 #107 的脏缓冲覆盖。

Issue #105 对应 P06 SRC-02 / feat-599，分支 `codex/issue-105-search-ignore` 基于 `622e4734`。按根合并的忽略和排除配置位于 `app/lib/search/search_path_filter.dart`，子进程参数和流式过滤位于 `app/lib/search/search_service.dart`，临时开关和切根入口位于 `app/lib/workbench/workbench_page.dart`。

- 固定版 Code-OSS 与 Alula 复用规则夹具。Git 回退、原生桌面和 macOS 设备覆盖边界见[验收记录](docs/diagnostics/2026-12-06-p06/issue-105-search-ignore-rules.md)。
- 下次从最新 `main` 核对 #105 关联 PR 和 CI，按 docs/03 接续下一个独立任务。

Platform Availability 的修复位于 `codex/fix-platform-availability`。Windows MSAA 固定夹具在 `.github/workflows/platform-availability.yml`。两个 Explorer 测试分别覆盖桌面测试平台键位，原生 watcher 测试校验工作区外的不失效边界。回看当前 PR 提交对应的 Platform Availability 三端状态。[复验记录](docs/diagnostics/2026-12-06-p06/platform-availability.md)

Issue #104 对应 P06 SRC-02 / feat-598，分支 `codex/issue-104-search-path-filters` 已与 `59df8660` 对齐。路径条件编译位于 `app/lib/search/search_path_filter.dart`，各根流式搜索复用 `app/lib/search/search_service.dart`，筛选输入和结果回跳位于 `app/lib/workbench/workbench_page.dart`。[验收记录](docs/diagnostics/2026-12-06-p06/issue-104-search-path-filters.md)

- 对齐 #153 后，正则、跨行、上下文和多根路径筛选共用搜索。固定版 Windows 参考、Alula Windows 与 WSL2 专项复验见验收记录。系统级桌面输入、macOS 实机和配置化排除项仍待后续验收。
- Next Session 首步：从最新 `origin/main` 核对 #104 关联 PR 与 docs/03，再继续独立的搜索待办。

Issue #103 对应 P06 SRC-01 / feat-597，分支 codex/issue-103-search-options 基于 1d250a07。搜索参数和结果解析位于 app/lib/search/，选项入口与命中选择位于 app/lib/workbench/workbench_page.dart。[复测记录](docs/diagnostics/2026-12-06-p06/issue-103-workspace-search.md)

- 共享夹具复验固定版与 Alula 的 Unicode、LF/CRLF、上下文及错误状态，并验证点击跨行结果后的 Rust 编辑选择。原生桌面窗口与 macOS 实机待复测。
- Next Session 首步：核对 #103 的关联 PR 与 CI，从最新 main 按 docs/03 选择下一独立项。

Issue #102 对应 P06 FS-17 / feat-596，分支 `codex/issue-102-git-timeline` 基于 `99e80781`。历史查询位于 `app/lib/git/git_cli.dart`，提供程序在 `app/lib/workbench/git_timeline.dart`，筛选与预览复用工作台入口。[复测记录](docs/diagnostics/2026-12-06-p06/issue-102-git-timeline.md)

- 已复验 Windows 固定版 Code-OSS 和 Alula 的真实 Git 工作台夹具。Alula 原生窗口、macOS 实机和像素对照留待复测。blame、graph 归 P09。
- Next Session 首步：核对 #102 的关联 PR 与 CI，从最新 `main` 按 docs/03 选择下一独立项。

Issue #101 对应 P06 FS-18 / DOC-17 / feat-595，分支 codex/issue-101-deleted-file-history 基于 71c6bd80。路径选择、快照预览和比较位于 `app/lib/workbench/workbench_page.dart`，索引位于 `local_history_store.dart`，恢复经 ABI 62 接入 `editor-doc` 原子写入。[验收记录](docs/diagnostics/2026-12-06-p06/issue-101-deleted-local-history.md)

- 已验证 Windows 固定版 Code-OSS 与 Alula Flutter/Rust。Alula 原生窗口、macOS 实机和像素对照仍待采证。
- Next Session 首步：核对 #101 的关联 PR 和 CI，从最新 main 按 docs/03 选择下一独立项。

Issue #100 对应 P06 FS-17 / FS-18 / DOC-17 / feat-594。隔离分支 `codex/issue-100-history-management` 基于同时包含 #99 的 `00c3d82c`。Timeline 动作通过 `app/lib/workbench/workbench_page.dart` 与 `timeline_view.dart` 进入，管理复用 `local_history_store.dart`，恢复复用 `crates/editor-doc` 的原子保存。[复测与覆盖边界](docs/diagnostics/2026-12-06-p06/issue-100-local-history-management.md)

- Blockers：已删除文件的索引查询、比较与空路径恢复由 #101 验收。产品原生窗口交互与 macOS 实机仍缺专项采证。
- Next Session 首步：从最新 `origin/main` 核对 #100 的关联 PR 与验收记录，再按 docs/03 推进 #101。

Issue #99 对应 P06 FS-17 / DOC-17 / feat-593，隔离分支 codex/issue-99-local-history 基于 f20f392e。产品文件为 app/lib/workbench/local_history_store.dart、local_history_timeline.dart、timeline_view.dart 和 workbench_page.dart。[复验与未覆盖状态](docs/diagnostics/2026-12-06-p06/issue-99-local-history.md)

- Blockers：历史条目管理、比较与恢复由 #100 验收，已删文件恢复由 FS-18 后续切片验收。
- Next Session 首步：从 origin/main 核对 #99 的关联 PR 和 CI。待依赖合入后按 docs/03 推进下一切片。

Issue #27 已按 Reims-Go 虚拟机补测范围结案。P05.513 / feat-592 的剩余物理 Mac 验收由 #155 跟进。取得解锁的物理 Mac 后补跑系统菜单、键盘、跨应用拖放和 Quit，分别记录应用与 open -W 包装进程的退出状态。[Reims-Go 复验](docs/diagnostics/2026-12-06-p05/issue-27-macos-reims/README.md) · [实机跟进](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/155)
Issue #98 / P06 FS-17 / feat-591 已在分支 `codex/issue-98-timeline` 实现，基于 `origin/main` `9c827d309ff1aeeee5902dc41a7699160068cf6c`。Draft [PR #147](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/147) closes #98；exact-head `b6502b728665c67940ac9b879f1fa6606d4e6805` 的 CI run [47544891692](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/47544891692) 全绿。Timeline host 和 provider paging 位于 `app/lib/workbench/timeline_view.dart`，从 `workbench_page.dart` 挂载，测试在 `app/test/timeline_view_test.dart`。验收记录：[Timeline](docs/diagnostics/2026-12-05-p06/issue-98-timeline.md)。完整 `bash init.sh` 通过（Flutter 2,390 passed / 4 skipped），专项 6/6、analyze 通过。P06 保持进行中，Git 与 Local History provider 留给各自切片。下一步从最新 `main` 选 P06 下一项。

Issue #97 对应 P06 FS-08 / feat-590，分支 `codex/issue-97-explorer-compare` 基于 `origin/main` `982a9a57`。Explorer Compare 入口位于 `app/lib/workbench/workbench_page.dart`；无效重选会清除旧来源。固定 Code-OSS 对照和本地覆盖边界见 [复验记录](docs/diagnostics/2026-12-05-p06/issue-97-explorer-compare-identity.md)。全量 Flutter 为 2,371 passed / 6 skipped / 11 failed，包含缺少 LSP fixture 可执行文件的无关失败。下一步核对 #97 关联 PR 与 exact-head CI，再从最新 `main` 选择下一项。

Issue #96 对应 P06 FS-08 / feat-590，分支 `codex/issue-96-path-actions` 基于 `origin/main` `e0f48f89`。入口与共享剪贴板路由位于 `app/lib/workbench/workbench_page.dart`，系统定位位于 `app/lib/workbench/path_actions.dart`。夹具、复测命令和平台边界见 [FS-08 验收记录](docs/diagnostics/2026-12-05-p06/fs-08-path-actions.md)。P10 接入终端宿主并验证真实进程。

Issue #95 对应 P06 FS-07 / feat-589，分支 `codex/issue-95-explorer-open-with` 基于 `origin/main` `1b34901b`。Explorer 和标签的 Open With、side open、reopen default 及 dirty buffer 复用位于 `app/lib/workbench/workbench_page.dart`；专项测试为 `app/test/parity_fs_07_open_with_test.dart`，fixture 为 `tools/vscode-parity/fixtures/fs-07/open-with.json`。实现、覆盖边界和验证结果见 [记录](docs/diagnostics/2026-12-05-p06/fs-07-explorer-open-with.md)。下一步检查此 PR 的 exact-head CI 与关联 issue。

Issue #94 对应 P06 FS-07 / feat-588，分支 `codex/issue-94-explorer-decorations` 基于 `origin/main` `97020f9d`。行渲染、Git 状态与 Explorer 元数据刷新位于 `app/lib/workbench/workbench_page.dart`；FS-07 共用 fixture 位于 `tools/vscode-parity/fixtures/fs-07/decorations.json`，固定版行状态采样脚本位于 `tools/vscode-parity/parity-fs-07.py`。Windows Rust/Flutter DoD 通过；全量 Flutter 2,750 passed / 6 skipped。[实现与复测边界](docs/diagnostics/2026-12-05-p06/fs-07-explorer-decorations.md)。当前 PR 等待 hosted CI 与审阅；下一步查询该 PR 的 CI，再从最新 `main` 核对 P06 下一项。

Issue #93 对应 P06 FS-06 / feat-587，基线为 `c3321c1e`。活动资源定位与手动命令位于 `app/lib/workbench/workbench_page.dart`，排除规则位于 `app/lib/workbench/explorer_view_rules.dart`。本地与固定版共用 `tools/vscode-parity/fixtures/fs-06/auto-reveal.json`。[复测与覆盖边界](docs/diagnostics/2026-12-05-p06/fs-06-explorer-auto-reveal.md)。

Issue #92 对应 P06 FS-06 / feat-586，基线为 `edc65087`。规则和排序位于 `app/lib/workbench/explorer_view_rules.dart`，设置读取、文件监听与树行投影位于 `app/lib/workbench/workbench_page.dart`。本地多根夹具、固定版差异和未覆盖平台见[复测记录](docs/diagnostics/2026-12-05-p06/fs-06-explorer-filter-sort.md)。下一会话从最新 `main` 按 docs/03 核对 P06 待办。

Issue #91 对应 P06 FS-06 / feat-585，基线为 `cac328e7`。规则位于 `app/lib/workbench/explorer_file_nesting.dart`，设置和树行投影位于 `app/lib/workbench/workbench_page.dart`。[共享夹具、复测及覆盖边界](docs/diagnostics/2026-12-05-p06/fs-06-explorer-file-nesting.md)。下一会话从最新 `main` 核对 docs/03 和 P06 下一项待办。

Issue #90 对应 P06 FS-06 / feat-584，基线 `cea692c3`。紧凑投影及键鼠、菜单和设置入口位于 `app/lib/workbench/workbench_page.dart`，共享夹具位于 `tools/vscode-parity/fixtures/fs-06/compact-folders.json`。[平台复测及覆盖边界](docs/diagnostics/2026-12-05-p06/fs-06-explorer-compact-folders.md)。下一会话从最新 `main` 核对 docs/03 的下一项 P06 待办。

Issue #89 对应 P06 FS-05 / feat-583，基线 `4f9fe42b`。焦点、多选、展开态和刷新位于 `app/lib/workbench/workbench_page.dart`，共享数据位于 `tools/vscode-parity/fixtures/fs-05/navigation.json`。固定版对照、专项与未覆盖平台登记在[验收记录](docs/diagnostics/2026-12-05-p06/fs-05-explorer-navigation.md)。下一会话从最新 `main` 核对 docs/03 的下一项 P06 待办。

Issue #88 对应 P06 FS-04 / feat-582，基线 `4d685667`。落点和确认在 `app/lib/workbench/workbench_page.dart`，原生事件在 `explorer_native_drop.dart`，辅助窗资源由 `auxiliary_window.dart` 提供。[固定版、桌面复测和未覆盖状态](docs/diagnostics/2026-12-05-p06/fs-04-native-import.md)。下一会话从最新 `main` 核对 docs/03 及 P06 下一独立切片。

Issue #87 对应 P06 FS-04 / feat-581，基线 `e93c9976`。资源拖放和确认在 `app/lib/workbench/workbench_page.dart`，拖动交互与失败还原在 `explorer_drag.dart`。跨卷、跨窗和系统导入的验收边界及共享夹具命令见[复测记录](docs/diagnostics/2026-12-05-p06/fs-04-explorer-drag-drop.md)。下一会话从最新 `main` 读取 docs/03 并核对 P06 下一独立切片。

Issue #86 对应 P06 FS-03 / feat-580，基线 `ad536816`。Explorer 剪切、粘贴和撤销位于 `app/lib/workbench/workbench_page.dart`，排他移动位于 `crates/editor-workspace/src/lib.rs`，Rust 与 Dart ABI 60 同步。[复测和覆盖边界](docs/diagnostics/2026-12-05-p06/fs-03-explorer-cut.md)。下一会话从最新 `main` 核对 docs/03 和下一个独立切片。

Issue #85 对应 P06 FS-03 / feat-579，基线为 `bfdb9a7a`。工作台入口位于 `app/lib/workbench/workbench_page.dart`，后台调用位于 `app/lib/workbench/explorer_copy.dart`，ABI 59 和排他发布在 Rust 文件服务。复测及未覆盖状态见[验收记录](docs/diagnostics/2026-12-05-p06/fs-03-explorer-copy.md)。下一会话从最新 `main` 依 docs/03 选择下一独立切片。

Issue #84 对应 P06 FS-02 / feat-578，基于 `a5f69508`。工作台入口在 `app/lib/workbench/workbench_page.dart`，Rust 删除及恢复在 `crates/editor-workspace/src/delete.rs`。ABI 58、原生恢复及复测命令见[验收记录](docs/diagnostics/2026-12-05-p06/fs-02-explorer-delete.md)。下次从最新 main 和 docs/03 选择下一独立切片。macOS 实机 Trash、网络卷和原生窗口键鼠待覆盖。

Issue #83 对应 P06 FS-01 / feat-577，分支 `codex/issue-83-explorer-rename` 基于 main 的 `5f3e5004`。Explorer 命令与文档身份迁移位于 `app/lib/workbench/workbench_page.dart`，排他重命名位于 `crates/editor-workspace/src/lib.rs`，FFI ABI 57 由 Rust 和 Dart 同步。

Windows 和 WSL2 对照与专项已通过。macOS、网络卷和原生键鼠保留范围见[验收记录](docs/diagnostics/2026-12-05-p06/fs-01-explorer-rename.md)。下次从最新 main 核对 docs/03 与下一个独立待办。

Issue #82 对应 P06 FS-01 / feat-576，基线 8c375f96。Explorer 入口位于 app/lib/workbench/workbench_page.dart，排他创建在 crates/editor-workspace/src/lib.rs，ABI 56 由 Rust 和 Dart 同步。[共享夹具和复测](docs/diagnostics/2026-12-05-p06/fs-01-explorer-create.md)。

覆盖边界为 macOS、原生窗口键鼠和网络卷。下次从最新 main 和 docs/03 核对下一个独立 P06 切片。

Issue #81 对应 P06 FS-12 / feat-575，基线 ae26c82c。根路径失效的订阅恢复在 app/lib/workspace/workspace_watcher.dart，脏缓冲保留和工作区切换在 app/lib/workbench/workbench_page.dart。[复测和覆盖边界](docs/diagnostics/2026-12-04-p06/fs-12-workspace-recovery.md)。

Issue #80 对应 P06 FS-11 / feat-574，基线 1a881de0。配置重定位在 app/lib/workbench/workspace_file.dart，另存命令在 app/lib/workbench/workbench_page.dart。固定版共享夹具、工作台专项和覆盖边界见[验收记录](docs/diagnostics/2026-12-04-p06/fs-11-workspace-save-as.md)。

Issue #79 对应 P06 FS-11 / feat-573，基线 `f0af49bf`。JSONC 与配置读取位于 `app/lib/workbench/jsonc.dart` 和 `workspace_file.dart`。工作台先验证配置再切换会话，最近项目和会话按配置文件路径重新打开。[复测和限制](docs/diagnostics/2026-12-04-p06/fs-11-workspace-file.md)。

Issue #78 对应 P06 FS-10 / feat-572，基线 `70678f3c`。根顺序和显示名由 `app/lib/workbench/workspace_state.dart` 管理，Explorer 拖放、根选择器和会话读回位于 `app/lib/workbench/workbench_page.dart`。固定版、Windows 和 WSL2 Linux 专项见[验收记录](docs/diagnostics/2026-12-04-p06/fs-10-workspace-root-labels.md)。原生窗口和 macOS 仍有待验收项。

Issue #77 对应 P06 FS-10 / feat-571，基线 `cad4b7be`。有序根状态在 `app/lib/workbench/workspace_state.dart`，命令、Explorer 和会话恢复位于 `app/lib/workbench/workbench_page.dart`。固定版与工作台验收见[记录](docs/diagnostics/2026-12-04-p06/fs-10-workspace-roots.md)。

Issue #76 对应 P06 FS-09 / feat-570，基线 `0aec51a8`。窗口决策在 `app/lib/workbench/window_open_routing.dart`，独立启动和最近项目分别在 `app/lib/main.dart` 与 `app/lib/workbench/recent_history_store.dart`。固定版、Windows 发布构建启动、WSL2 Linux X11 原生操作和覆盖边界见[验收记录](docs/diagnostics/2026-12-04-p06/fs-09-window-routing.md)。下个会话从最新 `main` 和 docs/03 核对下一项 P06 待办。

Issue #75 对应 P06 FS-16 / feat-569，基线 `030de840`。监听恢复位于 `app/lib/workspace/workspace_watcher.dart`，工作台沿用 FS-15 路径刷新并报告状态。注入、原生 Windows 溢出、WSL2 Linux 权限恢复及固定版对照见[验收记录](docs/diagnostics/2026-12-04-p06/fs-16-watcher-recovery.md)。剩余平台覆盖包括 macOS、网络卷和运行时未上报的 Linux 内核溢出。

Issue #74 的 FS-15 / feat-568 由分支 `codex/issue-74-recursive-watch` 交付。监听与路径合批位于 `app/lib/workspace/workspace_watcher.dart`，工作台更新在 `app/lib/workbench/workbench_page.dart`。两平台实测、复测命令与覆盖边界见[验收记录](docs/diagnostics/2026-12-04-p06/fs-15-recursive-watcher.md)。

Issue #73 的 FS-14 / feat-567 完成本地文件 stat 与错误契约。Rust 入口在 `crates/editor-workspace/src/lib.rs`、`crates/editor-doc/src/lib.rs`，ABI 55 同步了 Dart bridge。复用了 `app/lib/workspace/workspace_watcher.dart`，原子保存触发监听已由真实目录复验。[平台、复测命令与覆盖边界](docs/diagnostics/2026-12-04-p06/fs-14-local-file-service.md)。

Issue #72 的 FS-13 / feat-566 已完成独立切片。转换位于 `app/lib/workspace/local_file_uri.dart`，Rust 握手 URI 位于 `crates/editor-lsp/src/lib.rs`，文件枚举与链接保存位于 `crates/editor-workspace`、`crates/editor-doc`。平台夹具和未覆盖状态见[验收记录](docs/diagnostics/2026-12-04-p06/fs-13-local-file-uri.md)。

0.1.0 开发预览（feat-565）已发布。标签 `v0.1.0-preview` 指向 `641dddbb`。两端归档和 Rust 核心通过解包启动检查，下载回读的 SHA-256 一致。[GitHub Release](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/releases/tag/v0.1.0-preview) · [发布运行](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/47249480698)

同一预览版已补发 macOS Apple Silicon 与 Intel 包。从原标签构建的两份归档通过解包启动、随包核心加载与下载校验，并附 `SHA256SUMS-macos.txt`。[补发运行](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/47255040536) · [发布流程 PR](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/70)

发布入口位于 `.github/workflows/release.yml`，维护步骤见[发布指南](docs/releases/README.md)。macOS 预览包使用临时签名，Developer ID 签名与 Apple 公证后续验收。

Issue #26 对应 P05.512 / feat-564 和 PR #66。[补充复验](docs/diagnostics/2026-12-03-p05/issue-26-visual/closeout/README.md)记录两端发布构建与窗口操作，[最终排字复验](docs/diagnostics/2026-12-03-p05/issue-26-visual/typography/README.md)记录中文 Explorer 标题、标签和正文基线。排字实现位于 `app/lib/workbench/editor_presentation.dart` 和 `workbench_page.dart`，Explorer 的窄窗、键盘和系统字号覆盖位于 `app/test/workbench_explorer_header_test.dart`。

Dependabot 版本更新配置位于 `.github/dependabot.yml`，分支 `codex/enable-dependabot`。验证证据见启用 PR。后续从最新 `main` 接续产品待办。配置合入后可在 GitHub 的 Dependabot 页面核对 Cargo、Pub 和 GitHub Actions 的首次更新任务。

Issue #25 对应 P05.511 / feat-563，分支 `codex/issue-25-editor-links` 基于 `27bcff5a`。Rust 链接检测器与 ABI 54 返回绝对 UTF-16 范围，主工作台共用命令、修饰键点击和悬停路由。新增回归位于 `app/test/web_link_test.dart`。[验收记录](docs/diagnostics/2026-12-03-p05/p05.511-editor-link-routing.md)。

Issue #24 对应 P05.510 / feat-562 Problems 跨页筛选与诊断刷新，分支 `codex/issue-24-problems` 基于 `b9aea541`。实现位于 `app/lib/workbench/workbench_page.dart` 与 `problems_table.dart`，回归位于 `app/test/workbench_paged_problems_test.dart`。下次从最新 `main` 选择待办。语言服务提供程序归 P08，macOS 设备验收保留。[验收记录](docs/diagnostics/2026-12-03-p05/p05.510-paged-problems.md)。

Issue #23 对应 P05.509 / feat-561，分支 `codex/issue-23-hierarchy` 基于 `cb8772c9`。层级树展开和选区定位在 `app/lib/workbench/workbench_page.dart`，工作台矩阵在 `app/test/call_hierarchy_test.dart`。Linux 全量门禁、真实 rust-analyzer 与 clangd 的 Release 验收已完成。[验收记录](docs/diagnostics/2026-12-03-p05/p05.509-symbol-hierarchy.md)

Issue #22 对应 P05.508 / feat-560，基于 `1036d01f` 的分支 `codex/issue-22-peek-navigation`。语义请求归属和 Peek 行为在 `app/lib/workbench/workbench_page.dart`，取消在 Dart bridge，历史选区在 `app/lib/editor/navigation_history.dart`。

Windows 完整门禁、Linux 专项和 Release 桌面、固定版 Code-OSS 及两端真实 rust-analyzer 协议对照已完成。其他语言归 P08，macOS 实机与像素对照保留验收。下次从最新 `main` 查看待办 issue。[验收记录](docs/diagnostics/2026-12-03-p05/p05.508-semantic-navigation.md)

Issue #21 对应 P05.507 / feat-559，已完成。分支 `codex/issue-21-symbol-pickers` 基于 `main` 的 `dad08eb5`。文档符号选择器、工作区请求归属和 Quick Input 焦点刷新在 `app/lib/workbench/workbench_page.dart` 与 `quick_input.dart`。Windows 全量门禁、两端 Release 真实 rust-analyzer 和 Windows 系统 Ctrl+Shift+O 已复验。 [验收记录](docs/diagnostics/2026-12-03-p05/p05.507-symbol-pickers.md)

Issue #20 对应 P05.506 / feat-558，已完成。分支 `codex/issue-20-quick-open` 基于 `main` 的 `094a0adb`。主要改动在 `app/lib/workbench/workbench_page.dart`、`quick_input.dart`、`goto_position.dart`。实测与固定参考见[验收记录](docs/diagnostics/2026-12-03-p05/p05.506-quick-open-position.md)。macOS 实机与视觉对照保留验收。接续从最新 `main` 和 docs/03 核对下一独立 issue。

Issue #19 对应 P05.505 / feat-557，完成 Quick Access 的主窗口提供程序与命令贡献切片。分支 codex/issue-19-quick-access 基于 main 的 466dedce。主要改动位于 app/lib/workbench/workbench_page.dart、commands.dart、keybindings.dart、quick_input.dart。

Windows 完整门禁 Flutter 2,254 项通过、3 项跳过，专项 125 项通过，Windows Release 独立桌面夹具 16 个检查点。Search、Tasks、Debug 等后续宿主与 macOS 实机及像素对照的待验收项见[验收记录](docs/diagnostics/2026-12-03-p05/p05.505-quick-access-contributions.md)。接续从最新 main 和 docs/03 核对下一独立项。

Issue #18 对应 P05.504 / feat-556，已完成该验收切片。工作分支 codex/issue-18-native-drop-focus 基于 main 的 b452e9b3。主窗落点修改位于 app/lib/workbench/auxiliary_tab_drop_target.dart、app/lib/workbench/workbench_page.dart 和 app/lib/editor/editor_native_text_drag_drop.dart。菜单回焦位于 app/lib/workbench/title_bar.dart。

Linux 完整门禁 2,250 项通过、3 项跳过。Windows 专项 40 项通过，全量初跑三项失败均通过独立复跑。两端原生检查各 19 项。macOS 原生交互与完整像素黄金图待验收。下一会话从最新 main 和 docs/03 核对下一独立项。[验收记录](docs/diagnostics/2026-12-03-p05/p05.504-native-resource-drop-focus.md)

Issue #17 对应 P05.503 / feat-555，已完成。分支 `codex/issue-17-welcome` 基于 `main` 的 `1bf4e7fb`。实现位于 `app/lib/main.dart`、`app/lib/workbench/welcome_page.dart` 与 `app/lib/workbench/workbench_page.dart`。Windows/Linux 完整门禁和两端各 20 个原生检查点通过。[验收与后续业务归属](docs/diagnostics/2026-12-03-p05/p05.503-welcome-startup.md)。

macOS 原生交互与像素对照待验收。下次从最新 `main` 核对待办 issue 与 docs/03，再启动下一独立项。

Issue #16 对应 P05.502 / feat-554，已完成。分支 `codex/issue-16-notification-progress` 基于 `main` 的 `a855f003`。搜索进程退出、通知取消、重复错误、重试和工作区任务清理经过回归。Linux 完整门禁 Flutter 2,246 项通过、3 项跳过。Linux 专项 43 项、Windows 专项 53 项通过。[验收记录](docs/diagnostics/2026-12-03-p05/p05.502-notification-progress.md)。

实现位于 `app/lib/search/search_service.dart` 和 `app/lib/workbench/workbench_page.dart`，专项为 `app/test/operation_notifications_test.dart`。Windows 全量一处 Open Recent 临时目录文件占用，专项复跑通过。P14 追踪信任横幅和 ACC-02，macOS 原生与像素对照待验收。

Issue #15 对应 P05.501 / feat-553，已完成。分支 `codex/issue-15-quickinput` 基于 `main` 的 `b3b6e8c9`。Windows 完整门禁 Flutter 2,239 项通过、3 项跳过，专项 133 项通过，Linux X11 原生键盘跑完 24 个检查点。[验收记录](docs/diagnostics/2026-12-03-p05/p05.501-quick-input-steps.md)。

实现位于 `app/lib/workbench/quick_input.dart` 和 `app/lib/workbench/workbench_page.dart`。请求清理及失序由工作区符号测试覆盖。原生键盘记录来自 Linux X11，Windows 和 macOS 键位另有组件测试。下次从最新 `main` 核对下一独立 issue 与 docs/03。

Issue #14 对应 P05.500 / feat-552，已完成。同一路径按暂存侧与工作区侧区分行、刷新及比较目标。真实 Git 验证 index 与工作区不同字节。PR 原分支的 Windows SCM 专项 44 项通过，Linux 完整门禁 Flutter 2,226 项通过、3 项跳过。实现涉及 `app/lib/git/git_changes_list.dart` 和 `app/lib/workbench/workbench_page.dart`，验证见 `app/test/git_changes_list_test.dart` 与 `app/test/git_integration_test.dart`。批量 Git 操作归 P09。

Issue #13 (LAY-16) verified native Problems resizing, restart, and context-menu copy on Windows and Linux with 27 + 5 + 18 checkpoints per host. The Windows full-suite run used the test baseline fix from PR #40. Probe entry points are in `app/tool/problems_host_native_probe.dart` and `tools/vscode-parity/`. See the [host matrix](docs/diagnostics/2026-12-02-p05/issue-13-host-interactions/matrix.json) for widget coverage and platform limits.

Issue #12 对应 P05.498 / feat-550，已完成。分支 `codex/issue-12-modal-editor` 基于 `main` 的 `8d660657`。固定版 15 个入口状态、Linux X11 发布构建六个路由、Windows 和 Linux 新增专项各 7 项通过。Linux 完整门禁 Flutter 2,231 项通过、3 项跳过。[验收记录](docs/diagnostics/2026-12-02-p05/p05.498-preference-modal-routes.md)

涉及 `app/lib/workbench/workbench_page.dart` 和 `app/test/workbench_preference_modal_routes_test.dart`。图形设置、键位和 Profiles 由 P07 提供，Extensions 由 P13 提供，Workspace Trust 由 P14 提供。下一会话从最新 `main` 核对下一个独立 issue 与 `docs/03`。

Issue #11 对应 P05.497 / feat-549，已完成。分支 `codex/issue-11-auxiliary-editors` 基于 `main` 的 `c75d58ed`。Windows 原生 Debug、Linux X11 Release 与 Windows 专项 90 项通过。Linux 完整门禁通过，Flutter 2,224 项通过、3 项跳过。[验收记录](docs/diagnostics/2026-12-02-p05/p05.497-auxiliary-editor-handoff.md)。

交接文件集中于辅助窗和主工作台的文档消息、Rust ABI 53 引用计数、组件测试和原生夹具。Windows 基线已有 Flutter 全量失败，Linux Release 通过多引擎关闭和回读。Linux Debug Impeller 的 X11/GLX 路径仍有图形错误，macOS实机和像素验收保留。接续时从最新 `main` 核对下一独立 issue。

Issue #10 对应 P05.496 / feat-548，已完成。分支 `codex/issue-10-outline` 基于 `main` 的 `3db33ca1`。Linux Flutter 2,222 项通过、3 项跳过，Windows 专项 135 项通过。 ABI 52 的文档符号 transport、引用焦点回归、Windows 与 Linux 真实提供程序快照见 [P05.496](docs/diagnostics/2026-12-02-p05/p05.496-outline-snapshots.md)。

本项主要涉及 `crates/editor-lsp/src/document_symbols.rs`、`crates/editor-core/src/ffi.rs`、Dart bridge、`app/lib/workbench/outline_view_state.dart` 和 Outline 宿主。接续时从最新 `main` 查看下一个独立 issue。其他随附语言提供程序归 P08，macOS 实机及跨平台像素黄金图保留验收。

Issue #9 对应 P05.495 / feat-547，已完成。独立分支 `codex/issue-9-breadcrumbs` 基于 `main` 的 `583b8a2f`。Linux 完整门禁 Flutter 2,220 项通过、2 项跳过，Windows 专项 81 项通过。 固定版和 Linux 发布夹具的切换、侧开、取消与焦点证据见 [P05.495](docs/diagnostics/2026-12-02-p05/p05.495-breadcrumb-picker-state.md)。P07 保留正式设置，macOS 原生与像素黄金图未验收。

下个会话从最新 `main` 读取待办 issue 与 docs/03，再按接续项启动。主要改动在 `app/lib/workbench/breadcrumb_navigation.dart`、`app/lib/workbench/workbench_page.dart` 和两个面包屑专项测试文件。

Issue #8 对应 P05.494 / feat-546，已完成。独立分支 `codex/issue-8-open-editors` 基于 `main` 的 `5e09bc02`。菜单作用域、空组、保存进行中、取消焦点及磁盘取证见 [P05.494](docs/diagnostics/2026-12-02-p05/p05.494-open-editors-row-group-menus.md)。

### P05 主线交接背景

完成草稿 PR #3 的全部范围内任务，再向用户汇报。按 docs/03 一次推进一个 P05 子项。P05.123 / feat-175 规范命令已完成。P05.124 / feat-176 的 Windows 实机自定义和默认组合键均已验收。P05.125 / feat-177 默认通知主操作键已完成限定验证。P05.126 / feat-178 通知中心滚动条已完成限定验收。P05.127 / feat-179 QuickInput 分页与首尾导航已完成限定验收。P05.128 / feat-180 默认视口与行密度已完成，P05.129 / feat-181 分组跳转已完成，P05.130 / feat-182 多选批量控制已完成，P05.131 / feat-183 编辑器组尺寸重置与最大化恢复已完成，P05.132 / feat-184 整组方向移动与复制已完成，P05.133 / feat-185 编辑器组锁定已完成，P05.134 / feat-186 编辑器组扩展已完成，P05.135 / feat-187 同组文本编辑器拆分与合并已完成，P05.136 / feat-188 同组标签多选与批量关闭已完成，P05.137 / feat-189 最近使用编辑器快速切换已完成，P05.138 / feat-190 同组多选标签批量排序已完成，P05.139 / feat-191 跨组已选标签批量移动已完成，P05.140 / feat-192 跨组已选标签批量复制已完成，P05.141 / feat-193 固定标签尺寸已完成，P05.142 / feat-194 固定标签水平停靠已完成，P05.143 / feat-195 固定标签关闭保护已完成，P05.144 / feat-196 内置视图移入面板已完成，P05.145 / feat-197 面板内置视图拖回侧栏已完成，P05.146 / feat-198 侧栏内置视图拖到面板标题区已完成，P05.147 / feat-199 活动栏视图拖入面板正文分组已完成，P05.148 / feat-200 分组视图拖回侧栏的独立入口已完成，P05.149 / feat-201 分组面板视图拖入主侧栏正文已完成，P05.150 / feat-202 分组面板视图拖入次侧栏正文已完成，P05.151 / feat-203 侧栏分组视图分隔线调整已完成，P05.152 / feat-204 侧栏分组分隔线双击复位已完成，P05.153 / feat-205 侧栏分组窗格折叠和展开已完成，P05.154 / feat-206 侧栏分组标题拖动排序已完成，P05.155 / feat-207 标准面板分隔线调整已完成，P05.156 / feat-208 标准面板分组分隔线双击复位已完成，P05.157 / feat-209 标准面板分组窗格折叠和展开已完成，P05.158 / feat-210 标准面板分组标题排序已完成，P05.159 / feat-211 侧栏分组窗格标题拖入面板正文已完成，P05.160 / feat-212 既有面板分组按目标窗格接收侧栏视图已完成，P05.161 / feat-213 既有侧栏分组按目标窗格接收面板视图已完成，P05.162 / feat-214 分组侧栏成员标题直接拖入另一侧栏正文已完成，P05.163 / feat-215 分组侧栏成员拖入面板标题区已完成，P05.164 / feat-216 分组侧栏成员拖至对侧独立视图入口已完成，P05.165 / feat-217 侧栏分组成员拖到同侧独立入口已完成，P05.166 / feat-218 搜索侧栏显示命令与输入焦点已完成，P05.167 / feat-219 移动已有分组的整个主侧栏容器已完成，P05.168 / feat-220 次侧栏分组容器拖回活动栏已完成，P05.169 / feat-221 活动栏落点插入已完成，P05.170 / feat-222 分组主侧栏容器拖入面板标题区已完成，P05.171 / feat-223 独立面板分组容器拖回活动栏已完成，P05.172 / feat-224 独立面板分组容器拖至次侧栏标题已完成，P05.173 / feat-225 次侧栏分组容器拖入面板标题区已完成，P05.174 / feat-226 主窗标签拖入既有辅助编辑器窗的原生交换验收已完成，P05.175 / feat-227 辅助编辑器窗紧凑模式验收已完成，P05.176 / feat-228 Linux xfwm4 关闭回归已完成，P05.177 / feat-229 普通辅助窗活动标签的 Windows 实机、Linux xfwm4、本地和托管验证已完成，P05.178 / feat-230 辅助窗活动文本标签拖回主窗已有组已完成，P05.179 / feat-231 辅助窗标签回拖边缘建组已完成，P05.180 / feat-232 正常关闭辅助窗的未保存文档确认交接已完成，P05.181 / feat-233 Windows 实机和 Linux 回归完成，P05.182 / feat-234 辅助窗紧凑模式命令通过，P05.183 / feat-235 主窗规范命令面板入口通过，P05.184 / feat-236 命令历史清除通过，P05.185 / feat-237 快速访问帮助通过，P05.186 / feat-238 Quick Open 文件侧开通过，P05.187 / feat-239 空查询与结果分组通过，P05.188 / feat-240 Quick Open 直接前缀通过，P05.189 / feat-241 继续编辑前缀切换通过，P05.190 / feat-242 Quick Open 最近文件优先呈现通过，P05.191 / feat-243 原位移除最近文件通过，P05.192 / feat-244 未保存状态通过，P05.193 / feat-245 文件位置与区间通过，P05.194 / feat-246 位置后缀复用候选通过，P05.195 / feat-247 托管和原生侧开通过，P05.196 / feat-248 原生鼠标修饰键侧开通过，P05.197 / feat-249 右方向键后台打开通过，P05.198 / feat-250 中键后台打开通过，P05.199 / feat-251 规范命令和默认键位通过，P05.200 / feat-252 文件选择器键盘循环通过，P05.201 / feat-253 多词文件查询通过，P05.202 / feat-254 引号词项连续匹配通过，P05.203 / feat-255 查询修饰符规范化通过，P05.204 / feat-256 文件行目录描述通过，P05.205 / feat-257 文件匹配高亮通过，P05.206 / feat-258 文件名与前缀排序通过，P05.207 / feat-259 分页最近文件快照通过，P05.208 / feat-260 Go to Offset 命令和帮助入口通过，P05.209 / feat-261 位置选择器 Alt+Enter 侧开通过，P05.210 / feat-262 无活动文本编辑器时的位置提示通过，P05.211 / feat-263 主修饰键侧开与保留右侧标签通过，P05.212 / feat-264 空工作台 Quick Open 前台确认焦点通过，P05.213 / feat-265 空工作台文档符号指引通过限定验证，P05.214 / feat-266 连续键入跨快速访问提供程序已通过，P05.215 / feat-267 文档符号侧开快捷键和保留标签已通过，P05.216 / feat-268 文档符号全局类别分组和计数已通过，P05.217 / feat-269 文档符号总数和空态提示已通过，P05.218 / feat-270 文档符号名称模糊匹配和排序已通过，P05.219 / feat-271 文档符号名称命中高亮已通过，P05.220 / feat-272 文档符号名称与容器组合查询已通过，P05.221 / feat-273 文档符号光标初选已通过，P05.222 / feat-274 工作区符号空态与焦点已通过，P05.223 / feat-275 工作区符号确认定位与侧开已通过，P05.224 / feat-276 工作区符号空查询即时呈现已通过，P05.225 / feat-277 工作区符号名称、容器与路径查询已通过，P05.226 / feat-278 工作区符号后台打开已通过，P05.227 / feat-279 工作区符号路径写法与同分排序已通过，P05.228 / feat-280 无活动编辑器时搜索工作区符号已通过，P05.229 / feat-281 面包屑显示开关与键盘恢复已通过，P05.230 / feat-282 所选段锚点已通过，P05.231 / feat-283 横向展开及边界已通过，P05.232 / feat-284 打开选择器期间的段切换已通过，P05.233 / feat-285 文件段同级项和初选已通过，P05.234 / feat-286 目录段同级项和初选已通过，P05.235 / feat-287 路径同级项排序已通过，P05.236 / feat-288 路径选择器内目录展开已通过，P05.237 / feat-289 路径选择器默认排除项已通过，P05.238 / feat-290 符号选择器初选已通过，P05.239 / feat-291 符号选择器临时预览已通过，P05.240 / feat-292 符号选择器树形层级已通过，P05.241 / feat-293 符号树 Space 与递归折叠已通过，P05.242 / feat-294 面包屑选择器键入定位已通过，P05.243 / feat-295 定义多目标与 LocationLink 传输已通过，P05.244 / feat-296 定义 Peek 与多目标导航已通过，P05.245 / feat-297 历史导航恢复编辑器焦点已通过，P05.246 / feat-298 真实 References 查询传输已通过，P05.247 / feat-299 转到引用与速览引用已通过，P05.248 / feat-300 引用速览按文件结果树已通过，P05.249 / feat-301 引用速览结果导航已通过，P05.250 / feat-302 速览树与只读预览焦点切换已通过，P05.251 / feat-303 Windows 只读速览字符和快捷键投递已通过，P05.252 / feat-304 速览初次选中最近结果已通过，P05.253 / feat-305 定义速览结果树与循环导航已通过，P05.254 / feat-306 速览循环定位复用预览标签已通过，P05.255 / feat-307 显式接受速览结果时保留目标标签已通过，P05.256 / feat-308 速览结果树默认键位侧开已通过，P05.257 / feat-309 速览侧开命令注册与重绑已通过，P05.258 / feat-310 速览结果树鼠标侧开已通过，P05.259 / feat-311 速览预览内容双击打开已通过。

## Current State

- P05.491 的 Linux 完整门禁为 2,174 项 Flutter 测试通过、2 项跳过。新矩阵在 Windows 和 Linux 各 30 项通过，覆盖 24 条入口路线及分组、取消、复位、排序和重启。Windows 前台原生复验通过分组与独立入口的移动、分隔比例、折叠、重启和复位。
- P05.490 / feat-542 已实现。File、Edit、Selection、View、Go、Help 共享命令、实际键位和上下文。macOS Window 角色经组件测试核对。详见 [菜单验收记录](docs/diagnostics/2026-12-02-p05/p05.490-main-window-menus.md)。
- P05.489 / feat-541 完成。打开的编辑器跨组多选时，另存为按列表顺序处理文档，路径和覆盖取消会停止后续询问。已写副本保留，当前编辑器焦点恢复。固定版 8 个状态，Windows 26 个、Linux 26 个原生状态，专题 373 项通过，Flutter 2,161 项通过、2 项跳过。产品 dbc920f 的 CI 46651442124 四项及 Platform Availability 46651427244 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.489-open-editors-save-as.md。
- P05.488 / feat-540 完成。另存为使用 workbench.action.files.saveAs，旧标识可执行、移除和重绑。文件菜单显示实际键位，保存副本时保留原文件内容。固定版 7 个状态，Windows 29 个、Linux 29 个原生状态，专题 363 项通过，Flutter 2,160 项通过、2 项跳过。产品 36e439d 的 CI 46644987716 四项及 Platform Availability 46644975870 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.488-canonical-save-as.md。
- P05.487 / feat-539 完成。命令面板保存所有文件时写入主窗各组已有文件，共享文件去重。保留未命名草稿的内容和焦点，只剩草稿时执行为空操作。固定版 4 个状态，Windows 23 个、Linux 23 个原生状态，专题 361 项通过，Flutter 2,158 项通过、2 项跳过。产品 a37f89e 的 CI 46638139249 四项及 Platform Availability 46638133427 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.487-save-files.md。
- P05.486 / feat-538 完成。组标题菜单和命令面板共用组内全部保存。普通入口保存目标组。列表跨组选区包含各选中组的全部脏文档。先写已有文件，取消草稿路径选择后保留草稿和外部组内容。固定版 12 个状态，Windows 60 个、Linux 60 个原生状态，专题 360 项通过，Flutter 2,157 项通过、2 项跳过。产品 d0d4800 的 CI 46631545991 四项及 Platform Availability 46631540073 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.486-group-save-all.md。
- P05.485 / feat-537 完成。文件菜单、打开的编辑器工具栏、命令面板及平台键位可保存主窗各组脏文档。已命名文件先写入，共享文档去重。草稿按组和标签最近活动顺序询问路径，取消保留未保存草稿。固定版 9 个状态，Windows 44 个、Linux 39 个原生状态，专题 357 项通过，Flutter 2,154 项通过、2 项跳过。产品 be2b54c 的 CI 46624131678 四项及 Platform Availability 46624123193 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.485-save-all.md。
- P05.484 / feat-536 完成。保存命令统一为 workbench.action.files.save。file.save 旧配置仍可执行、移除和重绑。文件菜单提示和可编辑保存对照采用实际配置。固定版 2 个状态，Windows/Linux 各 43 个原生状态，专题 354 项通过，Flutter 2,151 项通过、2 项跳过。产品 4b66214 的 CI 46616396536 四项及 Platform Availability 46616388297 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.484-canonical-save-command.md。
- P05.483 / feat-535 完成。列表获焦时，焦点在选区内便保存选中项。焦点移到选区外时仅保存获焦行。草稿按显示顺序询问路径，编辑区保存活动文件。固定版 8 个状态，Windows/Linux 各 38 个原生状态，专题 338 项通过，Flutter 2,149 项通过、2 项跳过。产品 c5e039d 的 CI 46606030611 四项及 Platform Availability 46606023819 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.483-open-editors-save-keys.md。
- P05.482 / feat-534 完成。未命名行可从保存菜单选择路径。混合选区先写入已有文件，再从点选的未命名文档开始逐个确认。取消保留草稿和原目标文件，停止后续草稿并恢复编辑焦点。固定版 5 个状态，Windows/Linux 各 28 个原生状态，专题 336 项通过，Flutter 2,147 项通过、2 项跳过。产品 aa02524 的 CI 46599547915 四项及 Platform Availability 46599540578 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.482-open-editors-untitled-save.md。
- P05.481 / feat-533 完成。文件行保存已有路径，跨组同一文档只处理一次，选区外的未保存项保留。磁盘冲突取消保留两份内容，实测只读失败保留缓冲区。固定版 7 个状态，Windows/Linux 各 35 个原生状态，专题 334 项通过，Flutter 2,145 项通过、2 项跳过。产品 20a9c0b 的 CI 46593362850 四项及 Platform Availability 46593358226 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.481-open-editors-row-save.md。
- P05.480 / feat-532 完成。行菜单按选区涉及的组执行关闭其他、关闭已保存和全部关闭。保留固定标签，关闭其他也保留选中的视图并固定保留的预览标签。取消保留未保存的编辑，目标组之外的视图保持打开。固定版 11 个状态，Windows/Linux 各 29 个原生状态，专题 332 项通过，Flutter 2,143 项通过、2 项跳过。产品 7344238 的 CI 46587637259 四项及 Platform Availability 46587629132 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.480-open-editors-group-row-close.md。
- P05.479 / feat-531 完成。文件行菜单关闭单条或选区内的视图，跨组保留未选中的共享视图及其未保存内容。取消保留所有目标，选区外的关闭项禁用。固定版 15 个状态，Windows/Linux 各 26 个原生状态，专题 330 项通过，Flutter 2,141 项通过、2 项跳过。产品 b085ddb 的 CI 46582968212 四项及 Platform Availability 46582963680 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.479-open-editors-multi-close.md。
- P05.478 / feat-530 完成。列表支持鼠标增减选择、范围选择、键盘扩展与清除，保留活动文档。批量路径按目标置首和列表顺序写入，忽略无文件路径的行，专用活动文件组合键仍输出单条。固定版 13 个状态，Windows/Linux 各 21 个原生状态，专题 324 项通过，Flutter 2,139 项通过、2 项跳过。产品 99d4ac9 的 CI 46577126540 四项及 Platform Availability 46577118963 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.478-open-editors-multi-selection.md。
- P05.477 / feat-529 完成。Ctrl/Cmd+K 后按 P 复制活动文件的绝对路径。列表焦点维持在原行，普通复制键继续使用获焦文件。未命名文档保持剪贴板。命令面板保留两个路径入口。固定版键位表 1 个状态，Windows/Linux 原生各 17 个状态，专题 322 项通过，Flutter 2,137 项通过、2 项跳过。产品 1441c48 的 CI 46571699652 四项及 Platform Availability 46571689665 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.477-active-path-chord.md。
- P05.476 / feat-528 完成。主窗编辑器输入焦点下复制活动文件路径，命令面板提供绝对与相对路径命令。打开的编辑器列表键位继续使用获焦文件行，未命名文档保留剪贴板。固定版 2 个面板状态，Windows 21 个、Linux 23 个原生状态，专题 320 项通过，Flutter 2,135 项通过、2 项跳过。产品 38b9013 的 CI 46567179869 四项及 Platform Availability 46567172354 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.476-active-file-path.md。
- P05.475 / feat-527 完成。文件行获焦时支持复制路径和复制相对路径，菜单显示当前键位。跨组行复制保留活动文档和代码选区，支持重绑和移除。默认提示和菜单标签同排显示。固定版菜单 3 个状态，Windows 30 个、Linux 29 个原生状态。专题 319 项通过，Flutter 2,134 项通过、2 项跳过。产品 53e93de 的 CI 46559118430 四项及 Platform Availability 46559112472 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.475-open-editors-path-keys.md。
- P05.474 / feat-526 完成。文件行菜单提供复制绝对和相对路径，工作区外回退到绝对路径。取消、Welcome 和未命名输入保留原剪贴板内容。固定版 3 个状态，Windows 原生菜单和平台消息及 Linux 原生菜单与系统剪贴板各 12 个状态，专题 316 项通过，Flutter 2,131 项通过、2 项跳过。产品 f91b54a 的 CI 46544834094 四项及 Platform Availability 46544829395 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.474-open-editors-relative-path.md。
- P05.473 / feat-525 完成。列表获焦时 PageUp 和 PageDown 先到当前视口的完全可见边缘，连续按键按实际视口高度翻页，首尾停止。该操作保留活动文件与代码光标。固定版两组共 26 个记录状态，Windows/Linux 发布构建各 16 个状态，专题 302 项通过，Flutter 2,130 项通过、2 项跳过。产品 b9814ba 的 CI 46538580587 四项及 Platform Availability 46538574577 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.473-open-editors-page-nav.md。
- P05.472 / feat-524 完成。规范命令和 Ctrl/Cmd+K 后按 E 公开列表并聚焦。上下方向键与 Home/End 在组和行中移动并揭示视口外目标，Enter 激活目标。同一编辑器状态下重开列表恢复上一行。外部切换活动编辑器后自动以新活动行为目标。固定版两组记录 25 个状态，Windows/Linux 发布构建各 26 个状态，专题 297 项通过，Flutter 2,130 项通过、2 项跳过。产品 14761a0 的 CI 46532147534 四项及 Platform Availability 46532141830 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.472-open-editors-keyboard.md。
- P05.471 / feat-523 完成。欢迎页与引导在所属组显示列表行，并可用鼠标和键盘激活。两种关闭入口保留原有文本编辑及另组副本。三种排序继续使用同一套标签顺序与排序规则。固定版 15 个状态，Windows/Linux 发布构建各 21 个状态，专题 243 项通过，Flutter 2,127 项通过、2 项跳过。产品 49281b1 的 CI 46522922868 四项及 Platform Availability 46522914325 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.471-welcome-open-editors.md。
- P05.470 / feat-522 完成。Welcome 与引导支持四向拆分。规范入口按资源复用原有输入，移动到目标组并收拢拆分副本。锁定组可复用已打开输入，其余情况沿用可用组规则。固定版 33 个记录状态，Windows/Linux 发布构建各 44 个状态，专题 303/303，Flutter 2,125 项通过、2 项跳过。产品 56cacbb 的 CI 46514266023 四项及 Platform Availability 46514251281 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.470-welcome-group-routing.md。
- P05.469 / feat-521 完成。同组 Welcome 与引导共用常规编辑器标签，打开文件与切换时保留标签。重启恢复标签位置和活动态，关闭后恢复文本编辑器焦点。固定版 14 个状态，Windows/Linux 发布构建各 20 个状态，专题 282/282，Flutter 2,123 项通过、2 项跳过。产品 1c32fd8 的 CI 46507082336 四项及 Platform Availability 46507070136 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.469-welcome-editor-tab.md。
- P05.468 / feat-520 完成。F1 与帮助菜单经规范命令打开欢迎页，重复调用保留欢迎页或已有引导步骤。独立引导选择器与旧自定义键位通过复验。固定版 9 个状态，Windows/Linux 发布构建各 23 个状态，专题 241/241，Flutter 2,121 项通过、2 项跳过。产品 b32c7f8 的 CI 46497673910 四项及 Platform Availability 46497661243 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.468-welcome-route.md。
- P05.467 / feat-519 完成。普通大纲标签提示按鼠标横坐标定位，距指针 10 逻辑像素，窗口边缘有边界约束。验证模块和函数两组悬停位置、行尾空白和退出。固定版 3 个位置状态，Windows/Linux 发布构建各 22 个状态，专题 514/514，Flutter 2,120 项通过、2 项跳过。产品 4cd4a2b 的 CI 46491579284 四项及 Platform Availability 46491568360 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.467-outline-tooltip-anchor.md。
- P05.466 / feat-518 完成。悬停大纲符号标签会显示名称和标准类型。Windows/Linux 默认延迟 500 毫秒，键盘焦点、图标和行尾空白不触发。点击后关闭，离开标签并重新进入后可以再次显示。固定版 11 个标签状态，Windows/Linux 发布构建各 22 个状态，专题 513/513，Flutter 2,119 项通过、2 项跳过。产品 f6662b5 的 CI 46485096984 四项及 Platform Availability 46485084904 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.466-outline-symbol-tooltip.md。
- P05.465 / feat-517 完成。普通大纲行悬停使用 #2B2C2D。活动键盘焦点和选中配色优先，编辑器获焦时保留失焦选中色。指针移到行间留白或离开后清除悬停底色。固定版 10 个状态，Windows/Linux 发布构建各 27 个状态，专题 512/512，Flutter 2,118 项通过、2 项跳过。产品 ea69830 的 CI 46476359220 四项及 Platform Availability 46476339167 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.465-outline-row-hover.md。
- P05.464 / feat-516 完成。大纲普通行两侧各留 4 逻辑像素，圆角半径为 4。列表背景使用 #191A1B。焦点、选中、失焦与查找保持对应的行轮廓，保留 22 像素行高和相对列位置。固定版 8 个状态，Windows/Linux 发布构建各 18 个状态，专题 511/511，Flutter 2,117 项通过、2 项跳过。产品 384f3da 的 CI 46469426980 四项及 Platform Availability 46469414902 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.464-outline-row-surface.md。
- P05.463 / feat-515 完成。大纲键盘焦点用灰底和一物理像素内描边。活动树的选中行保留灰底，切到查找或编辑器时使用失焦选中底色。焦点和选中可落在不同行，恢复焦点不移动源光标。固定版 8 个状态，Windows/Linux 发布构建各 18 个状态，专题 510/510，Flutter 2,116 项通过、2 项跳过。产品 eeca055 的 CI 46462036791 四项及 Platform Availability 46462021363 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-12-01-p05/p05.463-outline-row-focus.md。
- P05.462 / feat-514 完成。大纲按当前文档版本和 UTF-16 范围显示直接错误、警告数量及祖先聚合标记。十条直接诊断显示 +9，提示保留准确数量。折叠、筛选与选中继承已复验。固定版 6 个状态，Windows 和 Linux 发布构建分别通过 15 和 15 个状态。专题 509/509，Flutter 2,115 项通过、2 项跳过。产品 ac2af4c 的 CI 46454272575 四项及 Platform Availability 46454258604 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.462-outline-problems.md。
- P05.461 / feat-513 完成。大纲现有十种 Rust 符号改用固定版图标字体，保留 22 像素槽位和 16 像素图标。固定版 16 个符号，Windows 和 Linux 发布构建分别通过 13 和 13 个状态。专题 507/507，Flutter 2,113 项通过、2 项跳过。产品 2dedace 的 CI 46443501163 四项及 Platform Availability 46443489876 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.461-outline-symbol-icons.md。
- P05.460 / feat-512 完成。默认大纲树悬停时显示分支引导线，移出后保留焦点与选中分支。展开分支跟随自身，折叠分支与叶子跟随所属父级。固定版 11 个状态，Windows 发布构建 19 个状态、Linux 发布构建 19 个状态通过。专题 506/506，Flutter 2,112 项通过、2 项跳过。产品 419fd7a 的 CI 46433274661 四项及 Platform Availability 46433266485 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.460-outline-indent-guides.md。
- P05.459 / feat-511 完成。大纲层级按 8 逻辑像素缩进，折叠按钮移到行首。三级标签在 52、60、68 逻辑像素处起排，点击折叠后焦点仍在该符号。Windows 发布构建 18 个状态，Linux 发布构建 18 个状态通过。专题 505/505，Flutter 2,111 项通过、2 项跳过。产品 8afc6f8 的 CI 46425996187 四项及 Platform Availability 46425985528 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.459-outline-indent-and-toggle.md。
- P05.458 / feat-510 完成。大纲默认行高由 56 调为 22 逻辑像素，标签调整为单行 13。普通、焦点、折叠和筛选四种状态的几何与固定版吻合。Windows 发布构建 17 个状态，Linux 发布构建 17 个状态通过。专题 504/504，Flutter 2,110 项通过、2 项跳过。产品 80395fa 的 CI 46416897717 四项及 Platform Availability 46416889714 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.458-outline-default-row-density.md。
- P05.457 / feat-509 完成。双击普通大纲行选中 Rust 提供的完整 UTF-16 符号范围并聚焦编辑器，覆盖分支和查找结果。固定版 8 个状态，Windows 发布构建 12 个状态，Linux 发布构建 12 个状态通过。专题 503/503，Flutter 2,109 项通过、2 项跳过。产品 3e67d32 的 CI 46411034384 四项及 Platform Availability 46411027209 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.457-outline-double-reveal.md。
- P05.456 / feat-508 完成。单击大纲普通行会选择该行并定位源符号，大纲继续接收键盘输入，退出筛选恢复此前列表选择和焦点。固定版 9 个状态，Windows 发布构建 13 个状态，Linux 发布构建 13 个状态通过。专题 502/502，Flutter 2,108 项通过、2 项跳过。产品 e6321ad 的 CI 46403844389 四项及 Platform Availability 46405829892 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.456-outline-pointer-reveal.md。
- P05.455 / feat-507 完成。滚动大纲时固定当前展开分支的祖先行，支持分支末端推离、点击揭示原行和 PageUp 可见边界。固定版 12 个状态，Windows 发布构建 27 个状态，Linux 发布构建 24 个状态通过。专题 501/501，Flutter 2,107 项通过、2 项跳过。产品 7d7ff5d 的 CI 46398306629 四项及 Platform Availability 46398299161 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.455-outline-sticky-scroll.md。
- P05.454 / feat-506 完成。大纲树按 800 ms 键入前缀定位可见符号，支持大小写、超时、回绕和查找结果，保持源光标和选中状态。固定版 31 个状态，Windows/Linux 发布构建各 27 个状态通过。专题 500/500，Flutter 2,106 项通过、2 项跳过。产品 879e899 的 CI 46391848534 四项及 Platform Availability 46391839268 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.454-outline-type-navigation.md。
- P05.453 / feat-505 完成。大纲 PageUp/PageDown 先聚焦当前视口边缘，到达边缘后按实际视口高度翻页，首尾停住。筛选结果可分页，源光标和选中状态保持。固定版 20 个状态，Windows/Linux 发布构建各 18 个状态通过。专题 499/499，Flutter 2,105 项通过、2 项跳过。产品 ba14451 的 CI 46386661482 四项及 Platform Availability 46386653042 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.453-outline-page-navigation.md。
- P05.452 / feat-504 完成。大纲查找支持 Up/Down 浏览、恢复草稿、F3 重选并提升当前查询，Enter 或最新项处 Down 交接结果树。复用 100 条有界去重历史。固定版 30 个状态，Windows/Linux 发布构建各 34 个状态通过。专题 494/494，Flutter 2,104 项通过、2 项跳过。产品 3d85097 的 CI 46381213634 四项及 Platform Availability 46381206433 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.452-outline-find-history.md。
- P05.451 / feat-503 完成。大纲查找定位匹配行。输入框用 Down 或 Enter 交接结果树焦点，查找继续打开，空结果同样可接收焦点。筛选关闭恢复原行，高亮关闭保留当前行，运行中切换模式的焦点恢复已验证。固定版 32 个适用状态，Windows/Linux 发布构建各 39 个状态通过。专题 478/478，Flutter 2,103 项通过、2 项跳过。产品 2e116b3 的 CI 46375995489 四项及 Platform Availability 46375989736 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.451-outline-find-focus.md。
- P05.450 / feat-502 完成。大纲方向键和 Home/End 移动行焦点，左右方向遵循树层级和折叠状态。Space 定位并保留树焦点，Enter 定位并聚焦编辑器。长列表可揭示此前未构建的行。固定版 24 个适用状态，Windows/Linux 发布构建各 28 个状态通过。专题 476/476，Flutter 2,101 项通过、2 项跳过。产品 dbca9e5 的 CI 46371182768 四项及 Platform Availability 46371177795 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.450-outline-keyboard.md。
- P05.449 / feat-501 完成。大纲获得焦点后可用 F3 或 Ctrl+Alt+F 查找。默认筛选，支持高亮、模糊或连续匹配、关闭后恢复折叠与焦点，以及按工作区恢复模式。固定版 30 个树或输入状态及 7 个菜单快照，Windows/Linux 发布构建各 39 个状态通过。专题 474/474，Flutter 2,099 项通过、2 项跳过。产品 e059455 的 CI 46366797439 四项及 Platform Availability 46366787722 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.449-outline-find.md。
- P05.448 / feat-500 完成。大纲默认关闭跟随光标。启用后揭示当前符号，新光标位置可展开祖先并滚动到实际符号。关闭后保留选中项和视口，符号视图的选项按工作区恢复，冷空视图的切换作用于当前会话。固定版 11 个树状态，Windows/Linux 发布构建各 57 个状态通过。专题 445/445，Flutter 2,097 项通过、2 项跳过。产品 1b9e901 的 CI 46361085350 四项和 Platform Availability 46361080542 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.448-outline-follow-cursor.md。
- P05.447 / feat-499 完成。三种规范命令由大纲排序菜单触发，勾选与实际排序同步。名称按本机数字排序规则比较，类别优先采用标准符号类别顺序，子级在各自父级内排序。同工作区重启恢复选项，不同工作区独立采用默认位置排序。固定版 13 个树状态，Windows/Linux 发布构建各 33 个状态通过。专题 439/439，Flutter 2,096 项通过、2 项跳过。产品 58a4981 的 CI 46356307468 四项和 Platform Availability 46356302470 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.447-outline-settings.md。
- P05.446 / feat-498 完成。标题动作按根分支状态切换折叠全部和展开全部，递归覆盖嵌套分支。两个规范命令用于标题条，F1 中不列出。首次显示空工作区、叶节点与关闭编辑器后的空态均已核对。固定版 17 个状态，Windows/Linux 发布构建各 30 个状态通过。专题 419/419，Flutter 2,095 项通过、2 项跳过。产品 8f340ea 的 CI 46350405097 四项和 Platform Availability 46350401204 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.446-outline-tree-actions.md。
- P05.445 / feat-497 完成。outline.focus 首次展开大纲并保留来源焦点。符号树就绪后可反复聚焦，隐藏侧栏重新显示时恢复树焦点。无符号和无编辑器时继续保留来源焦点。既有大纲显示入口继续切换。固定版 10 个状态，Windows/Linux 发布构建各 22 个状态通过。专题 417/417，Flutter 2,093 项通过、2 项跳过。产品 a90f93e 的 CI 46345801935 四项和 Platform Availability 46345797040 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.445-outline-focus.md。
- P05.444 / feat-496 完成。默认单行多标签区的标签行及分隔线共 32 逻辑像素，面包屑 22，标题区共 54。70 像素高的组为正文保留 16 像素，复验活动组、非活动组、面板和标题菜单。固定版 4 个组状态，Windows/Linux 发布构建各 6 个状态通过。专题 359/359，Flutter 2,092 项通过、2 项跳过。产品 00613d4 的 CI 46342227885 四项和 Platform Availability 46342223234 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.444-default-tab-header.md。
- P05.443 / feat-495 完成。编辑器组达到 70 逻辑像素时，按可用高度收缩正文上下留白，保留代码和行号视口。扩高后验证正常留白、行号与正文对齐和选区保持。固定版 14 个状态，Windows/Linux 发布构建各 4 个状态通过。专题 342/342，Flutter 2,091 项通过、2 项跳过。产品 d2ea210 的 CI 46338545584 四项和 Platform Availability 46338541544 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.443-short-editor-viewport.md。
- P05.442 / feat-494 完成。第 2 至 8 组支持平台默认主修饰键和数字键。按组序聚焦主窗与所属辅助窗的现存组，末组在主窗时可创建紧邻下一组。覆盖跳号、跨窗和关闭后的组序，以及面板隐藏行为。范围内固定版 56 个状态，Windows/Linux 发布构建各 35 个状态通过。专题 252/252，Flutter 2,090 项通过、2 项跳过。产品 3f4dcaf 的 CI 46334071339 四项和 Platform Availability 46334063571 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.442-numbered-editor-group.md。
- P05.441 / feat-493 完成。主窗四向命令创建并选择空编辑器组，保留原文档、选区和外部区域焦点。覆盖已有空组、最大化、标准隐藏和顶部面板四种对齐。主窗固定版 28 个状态，Windows/Linux 发布构建各 124 个状态通过。专题 243/243，Flutter 2,086 项通过、2 项跳过。产品 3262aa2 的 CI 46329849642 四项和 Platform Availability 46329844471 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.441-new-editor-group.md。
- P05.440 / feat-492 完成。前后编辑器组命令按主窗视觉顺序和辅助窗创建顺序双向循环。覆盖空组、最大化、编辑区隐藏、两个辅助窗、关闭及回绕。固定版 70 个状态，Windows/Linux 发布构建各 115 个状态通过。专题 227/227，Flutter 2,084 项通过、2 项跳过。产品 30ac1ce 的 CI 46325553652 四项和 Platform Availability 46325550090 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.440-cycle-editor-group-focus.md。
- P05.439 / feat-491 完成。首尾编辑器组命令按实际组序路由，首组支持平台默认主修饰键加数字 1。主窗及两个辅助窗、空组、隐藏与最大化路径均已复验。固定版 62 个状态，Windows/Linux 发布构建各 73 个状态通过。专题 225/225，Flutter 2,082 项通过、2 项跳过。产品 301ac9c 的 CI 46321152896 四项和 Platform Availability 46321144673 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.439-edge-editor-group-focus.md。
- P05.438 / feat-490 完成。四向焦点命令与平台默认组合键按共享边界选择相邻组。同边候选按最近激活顺序，起点贴窗口边缘时支持回绕。固定版 72 个状态，Windows/Linux 发布构建各 66 个状态通过。专题 222/222，Flutter 2,079 项通过、2 项跳过。产品 382e7eb 的 CI 46317318195 四项和 Platform Availability 46317314235 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.438-directional-editor-group-focus.md。
- P05.437 / feat-489 完成。主窗和辅助窗命令面板支持活动编辑器组回焦。主窗覆盖原选区、空组和编辑区隐藏行为。固定版 36 个状态，Windows/Linux 发布构建各 92 个状态通过。专题 169/169，Flutter 2,076 项通过、2 项跳过。产品 53a3255 的 CI 46313463807 四项和 Platform Availability 46313459512 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.437-active-editor-group-focus.md。
- P05.436 / feat-488 完成。当前视图尺寸规范命令按调出命令面板前的真实焦点路由，覆盖主次侧栏、面板四向、编辑器双轴和分组最大化。状态栏、活动栏及最大化面板保持尺寸。Windows/Linux 发布构建各 88 个状态通过，固定版的双轴命令变化最大差值 0.400 逻辑像素。专题 158/158，Flutter 2,074 项通过、2 项跳过。产品 0c4aa97 的 CI 46309576196 四项和 Platform Availability 46309569931 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.436-current-view-size-commands.md。
- P05.435 / feat-487 完成。编辑器宽度规范命令优先调整活动横向分组，其余可用空间按固定版的停靠范围、面板优先级和侧栏物理顺序分配。覆盖上下四种对齐、左右面板、两侧栏镜像、可恢复的最大化及布局读回。Windows/Linux 发布构建各 168 个状态通过，固定版宽度变化差最大 0.400 逻辑像素。专题 154/154，Flutter 2,073 项通过、2 项跳过。产品 d0f1bdd 的 CI 46306080074 四项和 Platform Availability 46306076598 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.435-editor-width-commands.md。
- P05.434 / feat-486 完成。编辑器高度规范命令优先调整活动纵向分组，按最小尺寸限位，未发生组尺寸变化时可调整外层停靠尺寸。覆盖上下和右侧面板、隐藏态、并排与嵌套分组、两个最大化场景及布局恢复。Windows/Linux 发布构建各 57 个状态通过，固定版两次命令的高度变化差最大 0.400 逻辑像素。专题 153/153，Flutter 2,072 项通过、2 项跳过。产品 c17a049 的 CI 46302608925 四项和 Platform Availability 46302605217 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.434-editor-height-commands.md。
- P05.433 / feat-485 完成。主侧栏显隐使用规范命令和平台默认键位，保留旧 ID。左右停靠均复验焦点，禅模式显式展开可在退出后保留。Windows/Linux 发布构建各 26 个状态通过。专题 197/197，Flutter 2,071 项通过、2 项跳过。产品 60d4ac6 的 CI 46299025766 四项和 Platform Availability 46299021315 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.433-primary-sidebar-toggle.md。
- P05.432 / feat-484 完成。底部通知锚点在状态栏显示时距底边 36 逻辑像素，隐藏或处于默认禅模式时为 32。三处位置完成对照。Windows/Linux 发布构建各 70 个状态通过。专题 212/212，Flutter 2,071 项通过、2 项跳过。产品 e40a320 的 CI 46295050975 四项和 Platform Availability 46295047452 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.432-notification-statusbar-anchors.md。
- P05.431 / feat-483 完成。禅模式静默普通信息和警告弹窗，显示错误并保留通知中心。退出恢复常规过滤，并尊重已有勿扰和显式修改。Windows/Linux 发布构建各 61 个状态通过。专题 211/211，Flutter 2,070 项通过、2 项跳过。产品 96f87ba 的 CI 46292294183 四项和 Platform Availability 46292287630 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.431-zen-notification-silence.md。
- P05.430 / feat-482 完成。禅模式拥有独立的多标签、单标签和隐藏标签偏好，三个专属命令按模式展示，退出后恢复常规设置。Windows/Linux 发布构建各 30 个状态通过。专题 176/176，Flutter 2,069 项通过、2 项跳过。产品 f2f6595 的 CI 46289325341 四项和 Platform Availability 46289321774 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.430-zen-editor-tab-modes.md。
- P05.429 / feat-481 完成。三种常规标签显示模式使用固定版命令 ID。F1 仅提供其他模式，保留 View 菜单的选中标记和旧 ID 键位。Windows/Linux 发布构建各 23 个状态通过。专题 144/144，Flutter 2,068 项通过、2 项跳过。产品 ebfb785 的 CI 46286420453 四项和 Platform Availability 46286416650 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.429-editor-tab-mode-commands.md。
- P05.428 / feat-480 完成。固定版独立行命令在多标签模式可用，单标签或不显示标签时隐藏。旧命令 ID 的自定义键位继续有效，切换模式与重启保留偏好。Windows/Linux 发布构建各 20 个状态通过。专题 125/125，Flutter 2,068 项通过、2 项跳过。产品 917c0f5 的 CI 46283476971 四项和 Platform Availability 46283473100 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.428-separate-pinned-tabs.md。
- P05.427 / feat-479 完成。顶部面板左、右和两端非居中布局可隐藏编辑器并重分配侧栏空间。同命令、关闭面板和布局变更提供恢复路径，保留文本、选区和会话分割。Windows/Linux 发布构建各 50 个状态通过。专题 158/158，Flutter 2,068 项通过、2 项跳过。产品 ce548e2 的 CI 46280424361 四项和 Platform Availability 46280420854 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.427-top-editor-area-visibility.md。
- P05.426 / feat-478 完成。编辑器区域显隐命令覆盖底部和顶部居中、左侧与右侧面板的可恢复布局。原文件、选区与布局通过双平台复验。顶部非居中恢复单列后续差异。Windows/Linux 发布构建各 32 个状态通过。专题 138/138，Flutter 2,067 项通过、2 项跳过。产品 16fa0ef 的 CI 46276881368 四项和 Platform Availability 46276875375 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.426-editor-area-visibility.md。
- P05.425 / feat-477 完成。仅当前聚焦的内置视图接受位置复位。跨区域或同区域分组均可回到默认容器，保留查询、焦点及其他成员；编辑器与命令面板失焦时不可触发。Windows/Linux 发布构建各 63 个状态通过。专题 132/132，Flutter 2,066 项通过、2 项跳过。产品 3a65530 的 CI 46272919412 四项和 Platform Availability 46272915888 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.425-reset-focused-view.md。
- P05.424 / feat-476 完成。面板和次侧栏可通过四条命令沿已显示的顶层视图循环，回绕时焦点跟随。隐藏或空区域保留当前焦点，单项保持打开，分组保持其成员和折叠。Windows/Linux 发布构建各 58 个状态通过。专题 131/131，Flutter 2,065 项通过、2 项跳过。产品 e16be39 的 CI 46269897439 四项和 Platform Availability 46269893163 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.424-cycle-composite-views.md。
- P05.423 / feat-475 完成。主窗面板、主侧栏与次侧栏仅在可见时显示隐藏命令，执行后回到当前编辑器。重开保留已选视图，Zen 退出恢复进入前状态。Windows/Linux 发布构建各 52 个检查通过。专题 130/130，Flutter 2,064 项通过、2 项跳过。产品 a6aba35 的 CI 46265949656 四项和 Platform Availability 46265946361 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.423-close-layout-regions.md。
- P05.422 / feat-474 完成。辅助窗命令面板可将焦点移到状态栏或从打开面板前的区域切换。F6 与 Shift+F6 关闭选择器并返回本窗编辑器，紧凑模式保持编辑器。Windows 40、Linux 40 个发布构建状态通过。辅助窗专题 39/39、键位 77/77、布局 127/127、专题 471/471，Flutter 2,063 项通过、2 项跳过。产品 d038b52 的 CI 46262990628 四项和 Platform Availability 46262986790 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.422-auxiliary-palette-focus.md。
- P05.421 / feat-473 完成。常规辅助窗显示实际光标行列并保留滚动锁定状态项。F6 与 Shift+F6 在编辑器和状态栏间切换。紧凑模式隐藏状态栏并保留本窗编辑器焦点。Windows 17、Linux 17 个发布构建状态通过。辅助窗专题 38/38、键位 76/76、布局 126/126、专题 470/470，Flutter 2,062 项通过、2 项跳过。产品 be69d64 的 CI 46259735515 四项和 Platform Availability 46259732050 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.421-auxiliary-focus-cycle.md。
- P05.420 / feat-472 完成。命令面板、文件快速打开和行列输入打开时，F6 与 Shift+F6 关闭选择器并返回编辑器。行列预览恢复原选区，从状态栏唤出选择器时以编辑器为回焦目标。Windows 21、Linux 21 个发布构建状态通过。键位 75/75、栏组件 34/34、标题栏组合 106/106、布局 125/125、专题 469/469，Flutter 2,061 项通过、2 项跳过。产品 0b17e5c 的 CI 46256714181 四项和 Platform Availability 46256710159 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.420-quick-input-focus-cycle.md。
- P05.419 / feat-471 完成。主窗 F6 与 Shift+F6 双向移动焦点。命令面板以打开前的区域为起点。隐藏区域跳过，顶部和底部活动栏纳入主侧栏。空次侧栏可见时保留当前焦点，禅模式可回到编辑器。Windows 81、Linux 81 个发布构建状态通过。键位 74/74、栏组件 33/33、标题栏组合 106/106、布局 124/124、专题 468/468，Flutter 2,060 项通过、2 项跳过。产品 f75267d 的 CI 46252897707 四项和 Platform Availability 46252893829 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.419-main-workbench-focus-cycle.md。
- P05.418 / feat-470 完成。命令面板聚焦可见状态栏，或恢复最近键盘选中的条目。方向键在可用动作间循环，Home/End 聚焦首尾，Escape 逐级返回编辑器。状态栏隐藏或在默认禅模式下，命令保留编辑器焦点。Windows 29、Linux 29 个发布构建状态通过。键位 73/73、栏组件 32/32、标题栏组合 106/106、布局 123/123、专题 467/467，Flutter 2,059 项通过、2 项跳过。产品 31e7e7b 的 CI 46249630966 四项和 Platform Availability 46249627827 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.418-focus-status-bar.md。
- P05.417 / feat-469 完成。命令面板可以显示次侧栏并聚焦当前视图。空态保留编辑器焦点。搜索复验覆盖隐藏和恢复、左右位置及退出禅模式。Windows 30、Linux 30 个发布构建状态通过。键位 71/71、活动栏 30/30、标题栏组合 106/106、布局 122/122、专题 466/466，Flutter 2,058 项通过、2 项跳过。产品 f05b8ad 的 CI 46246612884 四项和 Platform Availability 46246609609 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.417-focus-secondary-sidebar.md。
- P05.416 / feat-468 完成。命令面板可打开并聚焦当前面板。Problems 进入已挂载的结果区，保留树或表格模式。现有搜索输入或面板标签接收相应焦点，禅模式显式显示后保留可见。Windows 42、Linux 42 个发布构建状态通过。键位 71/71、活动栏 30/30、标题栏组合 106/106、布局 121/121、专题 465/465，Flutter 2,057 项通过、2 项跳过。产品 c816664 的 CI 46243885078 四项和 Platform Availability 46243882076 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.416-focus-panel.md。
- P05.415 / feat-467 完成。主侧栏焦点命令支持命令面板和平台默认的主修饰键加数字 0。恢复主侧栏时聚焦当前文件树、搜索框或空侧栏，禅模式显式显示后保留可见。Windows 44、Linux 44 个发布构建状态通过。键位 71/71、活动栏 30/30、标题栏组合 106/106、布局 120/120、专题 464/464，Flutter 2,056 项通过、2 项跳过。产品 2fd1df8 的 CI 46241013217 四项和 Platform Availability 46241009971 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.415-focus-primary-sidebar.md。
- P05.414 / feat-466 完成。顶部和底部活动栏随主侧栏折叠并将原列空间释放给编辑器。恢复保留栏位、当前视图及原几何，侧边活动栏能独立显示。Windows/Linux 发布构建各检查 44 个状态。分隔条 23/23、标题栏组合 106/106、布局 120/120、键位 68/68、专题 461/461，Flutter 2,053 项通过、2 项跳过。产品 d689122 的 CI 46238087191 四项和 Platform Availability 46238080790 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.414-horizontal-activity-visibility.md。
- P05.413 / feat-465 完成。活动栏焦点命令进入命令面板。可聚焦现有视图并按原位置恢复隐藏栏。主侧栏隐藏时，顶部和底部命令保留编辑器焦点。禅模式可唤出侧边活动栏并在退出时恢复布局。Windows/Linux 发布构建各检查 69 个状态。活动栏 27/27、标题栏组合 106/106、布局 119/119、键位 68/68、专题 460/460，Flutter 2,052 项通过、2 项跳过。产品 39a7f6e 的 CI 46235188980 四项和 Platform Availability 46235184710 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.413-focus-activity-bar.md。
- P05.412 / feat-464 完成。左、右停靠的面板最大化时覆盖原面板与编辑区，两侧栏、活动栏和状态栏仍可见。还原后恢复原尺寸和编辑器选区、滚动，最大化保持为临时状态。Windows/Linux 发布构建每端 25 个状态通过，分隔条 22/22、标题栏组合 106/106、布局 119/119、键位 68/68、专题 459/459，Flutter 2,051 项通过、2 项跳过。产品 82a53ad 的 CI 46232106753 四项及 Platform Availability 46232103610 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.412-vertical-panel-max.md。
- P05.411 / feat-463 完成。左右停靠的面板位于编辑区旁，并保持外侧栏位置和已保存的根布局表示。左右换位、侧栏显隐、两种密度、分组和面板分隔条均已复验。Windows/Linux 发布构建每端 27 个状态通过，分隔条 21/21、标题栏组合 106/106、布局 118/118、键位 68/68、专题 458/458，Flutter 2,050 项通过、2 项跳过。产品 f7c26f5 的 CI 46229343869 四项及 Platform Availability 46229340968 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.411-vertical-panel-docking.md。
- P05.410 / feat-462 完成。最大化居中顶部或底部面板时保留主次侧栏、活动栏和状态栏，面板覆盖编辑区，编辑器状态保持挂载。还原恢复面板尺寸及编辑器选区和滚动位置，最大化保持为临时状态。Windows/Linux 发布构建每端 13 个状态通过，分隔条 20/20、标题栏组合 106/106、布局 117/117、键位 68/68、专题 457/457，Flutter 2,049 项通过、2 项跳过。产品 48b1fde 的 CI 46226742164 四项及 Platform Availability 46226739602 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.410-horizontal-panel-max.md。
- P05.409 / feat-461 完成。普通密度在主窗左右边缘各保留 4 个逻辑像素，侧边活动栏保留原网格占用。紧凑密度回收留白。主、次侧栏、活动栏位置、面板和禅模式均通过复验。Windows/Linux 发布构建每端 28 个状态通过，分隔条 20/20、标题栏组合 106/106、布局 117/117、键位 68/68、专题 457/457，Flutter 2,049 项通过、2 项跳过。产品 0254a0a 的 CI 46224303636 四项及 Platform Availability 46224301251 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.409-side-gutter.md。
- P05.408 / feat-460 完成。主窗普通密度在状态栏或窗口底边前保留 4 个逻辑像素，紧凑密度回收这段空间。面板位置、最大化与禅模式均使用同一底部边界。Windows/Linux 发布构建每端 19 个状态通过，分隔条 20/20、标题栏组合 105/105、布局 117/117、键位 68/68、专题 456/456，Flutter 2,048 项通过、2 项跳过。产品 707d66d 的 CI 46220898530 四项及 Platform Availability 46220895918 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.408-bottom-gutter.md。
- P05.407 / feat-459 完成。紧凑密度下主窗区域贴合，分隔条维持 4 个逻辑像素命中宽度。普通和紧凑模式下拖曳方向跟随鼠标，编辑器组内部布局和分隔条重置可用。Windows/Linux 发布构建每端 13 个状态通过，分隔条 20/20、标题栏组合 104/104、布局 117/117、键位 68/68、专题 455/455，Flutter 2,047 项通过、2 项跳过。产品 bf09168 的 CI 46217678751 四项及 Platform Availability 46217676237 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.407-compact-shell-spacing.md。
- P05.406 / feat-458 完成。选择器标题可一次恢复活动栏、侧栏、面板对齐、状态栏、菜单栏、快速输入和密度。纵向面板移到底部并显示，Top 运行时位置及隐藏状态保留。Windows/Linux 发布构建每端 19 个状态通过，栏目组件 26/26、标题栏组合 104/104、布局 116/116、键位 68/68、专题 454/454，Flutter 2,046 项通过、2 项跳过。产品 220f62b 的 CI 46214962933 四项及 Platform Availability 46214960230 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.406-restore-layout-defaults.md。
- P05.405 / feat-457 完成。自定义布局和外观菜单切换默认或紧凑密度，保留独立活动栏大小及布局树。主窗侧边活动栏与状态栏即时收缩，布局密度保存后可重启恢复。Windows/Linux 发布构建每端 13 个状态通过，栏组件 26/26、标题栏组合 102/102、布局 116/116、键位 68/68、专题 452/452，Flutter 2,044 项通过、2 项跳过。产品 d1fc3f8 的 CI 46212277624 四项及 Platform Availability 46212274089 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.405-layout-density.md。
- P05.404 / feat-456 完成。默认自绘菜单栏可通过命令面板、外观菜单及自定义布局切换。紧凑模式复用既有菜单，跟随活动栏位置，经典模式全屏可用 Alt/Alt+F 临时唤出。Windows/Linux 发布构建通过，活动栏 22/22、标题栏组合 101/101、布局 116/116、键位 68/68、专题 451/451，Flutter 2,043 项通过、2 项跳过。产品 18660a1 的 CI 46209552897 四项及 Platform Availability 46209549840 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.404-menu-bar-visibility.md。
- P05.403 / feat-455 完成。状态栏显隐接入命令面板、外观菜单和自定义布局。隐藏释放状态栏高度，独立偏好可重启读回，禅模式根据实际显隐处理显式显示。两端原生通过，状态栏 3/3、标题栏组合 99/99、布局 116/116、键位 68/68、专题 449/449，Flutter 2,041 项通过、2 项跳过。产品 fbea780 的 CI 46206471380 四项及 Platform Availability 46206468137 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.403-status-bar-visibility.md。
- P05.402 / feat-454 完成。选择器可切换活动栏，显示时恢复原侧边、顶部或底部及当前视图。隐藏保留布局树位置，禅模式内可改配置并在退出后应用。两端原生通过，活动栏 37/37、标题栏组合 98/98、布局 116/116、键位 68/68、专题 448/448，Flutter 2,040 项通过、2 项跳过。产品 ab323b7 的 CI 46204028484 四项及 Platform Availability 46204023121 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.402-activity-bar-visibility.md。
- P05.401 / feat-453 完成。主窗自定义布局可即时选择快速输入顶部和居中，打开期间随窗口高度更新。主窗八个入口沿用同一预设，保留查询和回焦，布局存储可重启读回。两端原生通过，标题栏组合 97/97、布局 116/116、键位 68/68、专题 447/447，Flutter 2,039 项通过、2 项跳过。产品 90d81a4 的 CI 46201383419 四项及 Platform Availability 46201377338 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.401-customize-quick-input-position.md。
- P05.400 / feat-452 完成。自定义布局的三个模式随主窗实际全屏、禅模式和居中状态更新。全屏规范命令支持 F11、外观菜单与命令面板，禅模式退出保留原有全屏。两端原生通过，标题栏组合 96/96、布局 116/116、键位 68/68、专题 446/446，Flutter 2,038 项通过、2 项跳过。产品 8bbffb4 的 CI 46198751035 四项及 Platform Availability 46198747897 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.400-customize-modes.md。
- P05.399 / feat-451 完成。自定义布局复用现有左、右、居中、两端对齐命令与布局存储。四种状态即时同步，键盘可恢复居中，短窗可滚动，选择器关闭后面板保持显示。两端原生通过，标题栏组合 95/95、布局 116/116、键位 68/68、专题 445/445，Flutter 2,037 项通过、2 项跳过。产品 758f5c7 的 CI 46196023922 四项及 Platform Availability 46196018831 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.399-customize-panel-alignment.md。
- P05.398 / feat-450 完成。自定义布局可直接选择主侧栏在左或右，选中状态和标题栏镜像即时同步。重复选择保持几何，键盘可切回并保留选择器，位置写入原布局存储。两端原生通过，标题栏组合 94/94、布局 116/116、键位 68/68、专题 444/444，Flutter 2,036 项通过、2 项跳过。产品 d3db3e5 的 CI 46193114013 四项及 Platform Availability 46193111137 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.398-customize-sidebar-position.md。
- P05.397 / feat-449 完成。默认自绘标题栏直接打开自定义布局。宽窗二次点击关闭，窄窗可用 Escape。保留搜索、导航和三区域按钮，小于 600 逻辑像素时保留紧凑菜单。两端原生通过，标题栏组合 93/93、布局 116/116、键位 68/68、专题 443/443，Flutter 2,035 项通过、2 项跳过。产品 abcbe98 的 CI 46190186696 四项及 Platform Availability 46190183501 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.397-customize-layout-titlebar.md。
- P05.396 / feat-448 完成。规范命令和布局菜单打开无输入框的非模态选择器，主侧栏、次侧栏和面板的状态随实际区域更新。切换后保留选择器，焦点移到编辑器或面板后，可用 Escape 关闭并保留当前焦点。两端原生通过，标题栏组合 92/92、布局 116/116、键位 68/68、专题 442/442，Flutter 2,034 项通过、2 项跳过。产品 4498687 的 CI 46187652222 四项及 Platform Availability 46187646747 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.396-customize-layout-visibility.md。
- P05.395 / feat-447 完成。面板显隐注册为 workbench.action.togglePanel，旧 ID、现有绑定、移除和历史仍可用。命令面板只列一项，旧绑定 F7 经两端原生键盘事件打开和关闭。键位与命令定向 68/68、标题栏组合 91/91、布局定向 116/116、专题 441/441，Flutter 2,033 项通过、2 项跳过。产品 6276acb 的 CI 46184514165 四项及 Platform Availability 46184510026 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.395-panel-command-alias.md。
- P05.394 / feat-446 完成。通用面板打开时聚焦当前面板，关闭后回到编辑器。保留选中的面板，Zen 内可显隐，退出恢复面板时保留编辑器焦点。两端原生验证通过，标题栏组合 91/91、布局定向 116/116、专题 441/441，Flutter 2,031 项通过、2 项跳过。产品 604a7a9 的 CI 46181532869 四项及 Platform Availability 46181529058 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.394-panel-toggle-focus.md。
- P05.393 / feat-445 完成。自绘标题栏右侧可切换主侧栏、面板与次侧栏，显示状态随对应区域和快捷键更新。主侧栏移到右侧时交换两侧按钮，窄窗保留搜索和导航，Zen 内可临时展开对应区域。两端原生验证通过，标题栏组合 90/90、布局定向 116/116、专题 440/440，Flutter 2,030 项通过、2 项跳过。产品 c855f60 的 CI 46178635591 四项及 Platform Availability 46178632417 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.393-title-layout-controls.md。
- P05.392 / feat-444 完成。自绘标题栏的后退和前进沿用现有历史，并随可用路径更新。窄窗与 Zen 仍可点击导航。关闭全部编辑器后可以重开历史文件，恢复光标与焦点。Windows/Linux 原生回执通过。定向 136/136、组合 89/89、专题 439/439，Flutter 2,029 项通过、2 项跳过。产品 48957e8 的 CI 46175267344 四项及 Platform Availability 46175263915 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.392-title-navigation-controls.md。
- P05.391 / feat-443 完成。确认跨行位置后可后退及前进。同一行内移动保留前进路径，新的跨行确认从当前位置建立分支。取消预览与无效输入维持原路径。两端各验证 19 个光标及焦点观测点，文件字节一致。定向 47/47、组合 88/88、专题 438/438，Flutter 2,028 项通过、2 项跳过。产品 445ddc2 的 CI 46172225136 四项及 Platform Availability 46172221416 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.391-position-navigation-history.md。
- P05.390 / feat-442 完成。主窗自绘标题栏下，文件、命令、符号、帮助和位置输入统一使用顶部 6 逻辑像素。两端各验证 33 个窗口状态与提供程序组合，测量开放期间改宽、Zen、查询及焦点。定向 150/150、组合 88/88、专题 438/438，Flutter 2,028 项通过、2 项跳过。产品 5a88bf7 的 CI 46169323057 四项及 Platform Availability 46169319561 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.390-quick-access-placement.md。
- P05.389 / feat-441 完成。标题栏打开快速访问时展示文件、命令、文档符号与更多模式，转到文件默认聚焦。清空查询和提供程序前缀恢复模式。键盘普通文件入口与显式转到文件使用文件列表。Windows/Linux 验证选择、文件历史、Zen 和退出焦点。定向 106/106、组合 87/87、专题 437/437，Flutter 2,027 项通过、2 项跳过。产品 ff351a4 的 CI 46166442816 四项及 Platform Availability 46166438782 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.389-command-center-help.md。
- P05.388 / feat-440 完成。普通拖动调整两侧，Alt 在可用空间内调整单侧，保留编辑器焦点。任一分隔线双击复位。边距比例随窗口宽度变换，同一配置档重开与切换工作区可恢复。两端各四次发布构建启动及文件字节通过。定向 54/54，组合 86/86，专题 436/436，Flutter 2,026 项通过、2 项跳过。产品 7dcdd2a 的 CI 46163462719 四项及 Platform Availability 46163458838 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-29-p05/p05.388-centered-margin-sashes.md。
- P05.387 / feat-439 完成。普通窗口可通过外观菜单或命令请求居中，工作区独立保存。横向分组临时展开，单组、纵向组和最大化组恢复留白。Windows/Linux 各验证四次进程启动、全屏恢复和文件字节。定向 84/84，专题 433/433，Flutter 2,023 项通过、2 项跳过。产品 85d0114 的 CI 46160334534 四项及 Platform Availability 46160330690 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.387-centered-layout.md。
- P05.386 / feat-438 完成。自绘标题栏的命令中心随窗口布置，窄窗保留菜单、控件和拖动区。点击、Enter 和 Space 触发现有快速文件搜索，保留前缀模式及焦点恢复。两端发布构建验证正常、窄窗和 Zen，源文件字节一致。定向 82/82，专题 371/371，Flutter 2,021 项通过、2 项跳过。产品 636d2d6 的 CI 46156839204 四项及 Platform Availability 46156834958 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.386-command-center.md。
- P05.385 / feat-437 完成。普通文本的 Zen 居中按可用编辑器宽度计算。并排时取消侧边留白，最大化、关闭多余组或上下堆叠时重新居中。两端发布验证（逻辑宽度/单边留白）Windows 2048/390、Linux 1920 1920/366、Linux 1280 1280/244，还原组几何及退出原生全屏通过，文件字节一致。定向 24/24，专题 281/281，Flutter 2,020 项通过、2 项跳过。产品 525bc55 的 CI 46151540561 四项及 Platform Availability 46151537543 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.385-zen-centered-layout.md。
- P05.384 / feat-436 完成。默认组更多操作可以锁定点击组，以及最大化和还原该组。锁定保留原活动组，最大化激活目标组，还原位置与尺寸偏差为 0 逻辑像素。Windows 发布构建验证菜单路由，Linux 验证真实键鼠，两端关窗正常且文件字节一致。定向 10/10，专题 280/280，Flutter 2,019 项通过、2 项跳过。产品 ff7457f 的 CI 46148779284 四项及 Platform Availability 46148776325 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.384-group-menu-state.md。
- P05.383 / feat-435 完成。默认多标签模式的更多操作提供「显示已打开的编辑器」「全部关闭」「关闭已保存」，按点击组处理。取消列表恢复原活动组，共享、固定及未保存的文档按现有规则保护。Windows 发布构建通过菜单路由和原生 Escape，Linux 通过完整键鼠路径，均正常关窗且文件字节一致。定向 9/9，专题 279/279，Flutter 2,018 项通过、2 项跳过。产品 58b6e9b 的 CI 46145963791 四项及 Platform Availability 46145959371 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.383-group-more-actions.md。
- P05.382 / feat-434 完成。默认多标签模式仅活动组显示拆分按钮。普通点击向右，按住 Alt 点击向下。Windows 发布构建实测鼠标和 Alt，Linux 验证 X11 完整键鼠路径。两端系统关窗均正常退出，文件字节一致。定向 23/23，专题 253/253，Flutter 2,016 项通过、2 项跳过。产品 0db66fd 的 CI 46142329742 四项及 Platform Availability 46142325017 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-28-p05/p05.382-group-split-toolbar.md。
- P05.381 / feat-433 完成。默认自定义标题栏在普通、Zen、退出及会话恢复时可见，顶部为 0、高度为 35 逻辑像素。命令中心能打开可聚焦的命令面板，Zen 保持隐藏状态栏。Windows 和 Linux 共四次系统关窗均退出 0。定向 21/21，专题 228/228，Flutter 2,014 项通过、2 项跳过。产品 7c90d0b 的 CI 46139494124 四项及 Platform Availability 46139491101 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.381-zen-titlebar.md。
- P05.380 / feat-432 完成。默认主窗命令面板在普通、Zen 和退出后三阶段距顶部 6 逻辑像素，水平居中且输入可聚焦。Windows 和 Linux 原生复验通过，两次系统关窗退出码为 0。定向 20/20，专题 201/201，Flutter 2,013 项通过、2 项跳过。产品 3b670fc 的 CI 46137056796 四项及 Platform Availability 46137053375 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.380-zen-command-palette.md。
- P05.379 / feat-431 完成。主窗普通文本编辑器在 Zen 隐藏行号，含两个编辑组与 Zen 中新建的编辑器。退出后行号恢复，Rust 折叠标记继续显示。Windows 与 Linux 的原生四阶段和系统退出通过。定向 19/19，专题 103/103，Flutter 2,012 项通过、2 项跳过。产品 21398aa 的 CI 46134495861 四项及 Platform Availability 46134490616 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.379-zen-line-numbers.md。
- P05.378 / feat-430 完成。活动栏、两侧栏和面板各自恢复进入前的显隐。正常关停并重启后仍可还原。双端四个场景和八次原生退出通过，可见区域几何最大偏差 0 逻辑像素。定向 18/18，专题 170/170，Flutter 2,011 项通过、2 项跳过。产品 2f3778e 的 CI 46132042681 四项及 Platform Availability 46132039692 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.378-zen-layout.md。
- P05.377 / feat-429 完成。默认两次 Escape 退出。重复按键可完成组合，按错键或超时可重试。查找与快速打开先关闭，焦点回到原编辑器。Windows 和 Linux 发布构建各通过 23 个阶段，原文件字节一致。定向 60/60，专题 187/187，Flutter 2,006 项通过、2 项跳过。产品 39c6989 的 CI 46129408987 四项及 Platform Availability 46129403126 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.377-zen-escape.md。
- P05.376 / feat-428 完成。默认 Zen 进入原生全屏，退出恢复原生窗口范围，已有全屏保留。外部离开 Zen 触发的全屏时恢复普通工作台。Windows 和 Linux 的 Zen 内正常关停及重启读回均通过。定向 8/8，专题 135/135，Flutter 2,001 项通过、2 项跳过。产品 b9f33e6 的 CI 46125295425 四项及 Platform Availability 46125289981 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.376-native-zen.md。
- P05.375 / feat-427 完成。Windows 和 Linux 的正常关停及会话写入失败重试均通过。模态草稿重启后精确恢复，原件保留 BOM、CRLF 和全部字节。定向 15/15，专题 121/121，Flutter 1,996 项通过、2 项跳过。产品 ba15b29 的 CI 46121692160 四项及 Platform Availability 46121689464 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.375-modal-window-recovery.md。
- P05.374 / feat-426 完成。模态文档的 Emoji 编辑和 Rust 全文一致。Escape、外点与关闭按钮显示未保存确认，取消保留正文与焦点，保存失败可重试，移回标签保留同一 Rust 文档。Windows 和 Linux 各通过三个入口及 BOM/CRLF 字节验证。定向 13/13，专题 92/92，Flutter 1,994 项通过、2 项跳过。产品 499ef3f 的 CI 46119007607 四项及 Platform Availability 46119005387 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.374-dirty-modal-close.md。
- P05.373 / feat-425 完成。固定版与 Alula 在 Windows 125% DPI 下对照。滚动锁定入口移至编码与行尾格式之前，通知铃铛在开关前后位置一致。Windows 和 Linux 的显隐、点击关闭及几何通过。定向 27/27，Flutter 1,990 项通过、2 项跳过。产品 26d0311 的 CI 46116127507 四项及 Platform Availability 46116120872 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.373-locked-scroll-visual.md。
- P05.372 / feat-424 完成。主窗在辅助窗移交、原生退出及会话写入后关闭。Windows 和 Linux 四次正常退出及两次移交冲突通过，定向 48/48、专题 143/143，Flutter 1,990 项通过、2 项跳过。产品 5026e00 的 CI 46113509983 四项及 Platform Availability 46113506964 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.372-main-close-with-auxiliary.md。
- P05.371 / feat-423 完成。共用 Hold 键位在失焦后恢复常驻开关，按住切窗的重复键不再触发反转。Windows 和 Linux 的单键及组合键各通过 17 项，专题 215/215，Flutter 1,989 项通过、2 项跳过。产品 28f447f 的 CI 46109080964 四项及 Platform Availability 46109078191 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.371-cross-window-hold-repeat.md。
- P05.370 / feat-422 完成限定验收。辅助窗限定键位可临时反转共享锁定，键释放、失焦和关闭均恢复。Windows 与 Linux 的单键和组合键各通过 19 项，专题 218/218，Flutter 1,986 项通过、2 项跳过。产品 ff52992 的 CI 46105313832 四项及 Platform Availability 46105312940 Windows/Linux 通过。X11 切换到同样绑定 Hold 的窗口时会重触发，保留复现并继续处理。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.370-auxiliary-scroll-hold.md。
- P05.369 / feat-421 完成。按各编辑器起点同步主辅窗口两轴位移，覆盖三窗传递、短文档限位和回转、解除锁定。Windows 与 Linux 各通过 18 项，专题 216/216，Flutter 1,984 项通过、2 项跳过。产品 7ac8499 的 CI 46100774360 四项及 Platform Availability 46100770432 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.369-cross-window-scroll.md。
- P05.368 / feat-420 完成。主辅窗口共用滚动锁定状态。辅助窗支持状态栏点击和命令面板切换，紧凑模式隐藏状态项。Windows 与 Linux 各通过 16 项，专题 214/214，Flutter 1,982 项通过、2 项跳过。产品 4bf59e4 的 CI 46097220975 四项及 Platform Availability 46097215444 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.368-auxiliary-lock-status.md。
- P05.367 / feat-419 完成。滚动锁定生效时显示可点击的状态栏入口，点击关闭。Toggle 与 Hold 的显隐及会话开关通过。Windows 与 Linux 各通过 11 项，专题 183/183，Flutter 1,982 项通过、2 项跳过。产品 2b22642 的 CI 46094325305 四项及 Platform Availability 46094322690 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.367-lock-scroll-status.md。
- P05.366 / feat-418 完成。修复大文件混合字体时行号逐行漂移。12,500 行样本在跳转、深滚动和窗口切换后逐行对齐。Windows 247 行最大差 0.4 逻辑像素，Linux 246 行坐标重合。专题 162/162，Flutter 1,982 项通过、2 项跳过。产品 9ad4d7f 的 CI 46091528730 四项和 Platform Availability 46091525632 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.366-long-gutter-alignment.md。
- P05.365 / feat-417 完成。自定义 Hold 键位可临时反转同窗锁定，释放和原生失焦后恢复常驻开关。Windows 单键 19 项、Linux 单键 19 项和组合键 22 项通过，专题 363/363，Flutter 1,981 项通过、2 项跳过。产品 d1efa17 的 CI 46088579317 四项及 Platform Availability 46088576279 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.365-locked-scroll-hold.md。
- P05.364 / feat-416 完成。锁定后按各可见视图起始位置同步横纵两轴，拆分、合并和范围回转通过。Windows 与 Linux 各通过 17 项原生检查，专题 272/272，Flutter 1,978 项通过、2 项跳过。产品 d7c8dfe 的 CI 46085021722 四项和 Platform Availability 46085017863 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.364-locked-scroll-horizontal.md。
- P05.363 / feat-415 完成。锁定后按可见视图起始位置同步纵向位移，拆分、合并与越界返回通过。Windows 与 Linux 各通过 16 项原生检查，专题 242/242，Flutter 1,976 项通过、2 项跳过。产品 ea4aa75 的 CI 46081981014 四项和 Platform Availability 46081976626 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.363-locked-scroll-origin.md。
- P05.362 / feat-414 完成。两种相对文件 URI 从源文件目录定位，含父目录和编码路径。Windows 与 Linux 各通过 14 项原生检查，专题 186/186，Flutter 1,975 项通过、2 项跳过。产品 e61899c 的 CI 46078677276 四项及 Platform Availability 46078674329 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.362-relative-file-link.md。
- P05.361 / feat-413 完成。真实空行后无可用空白或连续空行时，F8 详情留出空间，键鼠落点与行号保持一致。Windows 与 Linux 各通过 22 项原生检查，固定版两种场景均通过。专题 300/300，Flutter 1,974 项通过、2 项跳过。产品 4574b0c 的 CI 46075659983 四项和 Platform Availability 46075649662 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.361-diagnostic-empty-separator.md。
- P05.360 / feat-412 完成。本地文件 URI 的行列和区间通过命令、点击、悬停提示及侧开定位。Windows 和 Linux 各通过 12 项原生检查，专题 177/177，Flutter 1,966 项通过、2 项跳过。产品 c368d40 的 CI 46070717736 四项及 Platform Availability 46070711541 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-28-p05/p05.360-file-link-location.md。
- P05.359 / feat-411 完成。本地链接普通悬停显示打开操作和平台修饰键，鼠标移入后可直接点击。Windows 和 Linux 各通过 10 项原生检查，专题 127/127，Flutter 1,965 项通过、2 项跳过。产品 02b8f9b1 的 CI 46066055812 四项及 Platform Availability 46066051456 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-28-p05/p05.359-link-hint.md。
- P05.358 / feat-410 完成。按住 Ctrl/Cmd 悬停在本地链接时显示手形光标和范围下划线，松键或离开时清除。Windows 和 Linux 各通过 13 项原生检查，专题 124/124，Flutter 1,962 项通过、2 项跳过。产品 716da953 的 CI 46062460886 四项及 Platform Availability 46062455967 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-28-p05/p05.358-link-hover.md。
- P05.357 / feat-409 完成。Ctrl/Cmd 点击本地链接打开，附加 Alt 可侧开并复用已有右侧组。Windows 与 Linux 各通过 10 项原生检查，专题 92/92，Flutter 1,959 项通过、2 项跳过。产品 b9cfbdb3 的 CI 46058776187 四项及 Platform Availability 46058770298 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-28-p05/p05.357-link-pointer.md。
- P05.356 / feat-408 完成。打开链接命令识别光标下的本地 file URI，目标编辑器接收键盘焦点。Windows 与 Linux 各通过 8 项原生检查，专题 131/131，Flutter 1,956 项通过、2 项跳过。产品 e8dad314 的 CI 46054693322 四项和 Platform Availability 46054687988 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-28-p05/p05.356-local-file-link.md。
- P05.355 / feat-407 完成。通用面板隐藏后恢复活动编辑器或工作台快捷键焦点。Windows 与 Linux 各通过 17 项原生检查，专题 177/177，Flutter 1,955 项通过、2 项跳过。产品 c5c94581 的 CI 46048247247 四项与 Platform Availability 46048236828 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-28-p05/p05.355-panel-keyboard-focus.md。
- P05.354 / feat-406 完成。标题栏在 640、520 和 1024 逻辑像素下保持控件可达，放宽后命令中心恢复至 240 像素。Windows 与 Linux 各通过 22 项原生检查，专题 173/173，Flutter 1,951 项通过、2 项跳过。产品 3991f5dc 的 CI 46043740838 四项与 Platform Availability 46043735909 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-28-p05/p05.354-narrow-titlebar.md。
- P05.353 / feat-405 完成。状态栏箭头随通用面板展开与隐藏同步更新。Windows 与 Linux 各通过 10 项原生检查，专题 171/171，Flutter 1,949 项通过、2 项跳过。产品 f1c515f7 的 CI 46038852549 四项与 Platform Availability 46038846942 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-28-p05/p05.353-panel-status-sync.md。
- P05.352 / feat-404 完成。最后一个挂接编辑器关闭后，迟到诊断通过版本化订阅自动更新状态栏和 Problems。Windows 与 Linux 各通过 18 项原生检查，专题 143/143，Flutter 1,949 项通过、2 项跳过。产品 758e7eb7 的 CI 46032966666 四项与 Platform Availability 46032961585 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-28-p05/p05.352-problems-idle-publications.md。
- P05.351 / feat-403 完成。中间空行后紧接非缩进代码且首个可视行包含空格或 Tab 时，详情在空行和代码之间占位。Windows 与 Linux 各通过 20 项原生检查及固定版对照。专题 292/292，Flutter 1,949 项通过、2 项跳过。产品 b899d754 的 CI 46026259681 四项与 Platform Availability 46026251031 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.351-diagnostic-interior-whitespace.md。
- P05.350 / feat-402 完成。中间空行后紧接空格或 Tab 缩进的代码时，详情占据行间空间，空行光标与后续代码位置可复验。Windows 与 Linux 各通过 20 项原生检查及固定版对照。专题 280/280，Flutter 1,937 项通过、2 项跳过。产品 23d5debd 的 CI 46021124849 四项与 Platform Availability 46021117030 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.350-diagnostic-interior-blank.md。
- P05.349 / feat-401 完成。诊断位于最后一个换行符前时，详情占据行间空间，末尾空行和行号移至详情之后。Windows 与 Linux 各通过 10 项原生检查及固定版对照。专题 272/272，Flutter 1,929 项通过、2 项跳过。产品 f93eddc4 的 CI 46015873957 四项与 Platform Availability 46015867782 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.349-diagnostic-trailing-break.md。
- P05.348 / feat-400 完成。关闭最后一个挂接语言服务的编辑器时更新 Problems 工作区诊断，支持面板重开和原文件定位。Windows 与 Linux 各通过 10 项原生检查。专题 188/188，Flutter 1,923 项通过、2 项跳过。产品 0ac80899 的 CI 46009720250 四项与 Platform Availability 46009712308 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.348-problems-last-editor.md。
- P05.347 / feat-399 完成。Problems 未打开文件组支持独立鼠标与键盘折叠、当前页折叠全部及状态保留。Windows 与 Linux 各通过 14 项原生检查。专题 187/187，Flutter 1,922 项通过、2 项跳过。产品 209f689a 的 CI 46005033363 四项与 Platform Availability 46005025752 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.347-problems-unopened-groups.md。
- P05.346 / feat-398 完成。Problems 行可单击预览、Enter 打开或双击固定未打开文件。匹配当前文档版本后选区，并按入口保留或转移焦点。Windows 与 Linux 各通过 11 项原生检查。专题 187/187，Flutter 1,922 项通过、2 项跳过。产品 32d4725e 的 CI 46000369135 四项与 Platform Availability 46000364045 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.346-problems-open-unopened.md。
- P05.345 / feat-397 完成。Problems 可按规范 URI 显示未打开文件的诊断，当前页有界，路径与活动文件筛选继续生效。Windows 与 Linux 各通过 12 项原生检查，Linux 另通过 131 条实际诊断的 7 项分页检查。专题 186/186，Flutter 1,921 项通过、2 项跳过。产品 49bcbcce 的 CI 45996017353 四项与 Platform Availability 45996008641 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.345-problems-unopened-list.md。
- P05.344 / feat-396 完成。Problems 诊断行和文件分组使用规范文件 URI，路径筛选按原路径匹配。Windows 与 Linux 各通过 11 项真实 rust-analyzer 检查，复现同名同内容资源分组、筛选及范围定位。专题 186/186，Flutter 1,921 项通过、2 项跳过。产品 eb80f248 的 CI 45989592318 四项与 Platform Availability 45989581903 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.344-problems-resource-identity.md。
- P05.343 / feat-395 完成。状态栏和 Problems 标签徽标包含未打开文件的错误、警告和信息。Windows 与 Linux 各通过 13 项真实 rust-analyzer 检查。专题 185/185，Flutter 1,920 项通过、2 项跳过。产品 e58e7661 的 CI 45985332395 四项与 Platform Availability 45985324428 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.343-problems-workspace-summary.md。
- P05.342 / feat-394 完成。ABI 49 提供未打开文件诊断的分级计数、有界页和快照游标。Windows 与 Linux 真实 rust-analyzer 验证了同名文件 URI、跨页范围、重复查询与游标失效。专题 185/185，Flutter 1,920 项通过、2 项跳过。产品 ece7066f 的 CI 45981177371 四项与 Platform Availability 45981171695 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.342-problems-snapshot-transport.md。
- P05.341 / feat-393 完成。F8 系列详情合并当前版本的已打开诊断与未打开文件缓存计数，正确显示序号与总数。Windows 与 Linux 各通过 16 项原生检查及固定版对照。专题 185/185，Flutter 1,920 项通过、2 项跳过。产品 51ad53e2 的 CI 45976377860 四项与 Platform Availability 45976370139 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.341-diagnostic-workspace-count.md。
- P05.340 / feat-392 完成。F8 和 Shift+F8 可打开未打开的目标文件，保留语言服务 URI，等当前版本诊断后选区和显示详情。Windows 与 Linux 各通过 12 项原生检查，覆盖原光标历史、限制本文件、回绕和源字节。专题 185/185，Flutter 1,920 项通过、2 项跳过。产品 22aa66b6 的 CI 45971547595 四项与 Platform Availability 45971543029 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.340-diagnostic-open-navigation.md。
- P05.339 / feat-391 完成。Rust 和 Dart ABI 47 可从实时工作区缓存按方向读取一条未打开文件的诊断候选，保留服务端版本口径。Windows 和 Linux 的真实 rust-analyzer 与原生库复验通过。专题 96/96，Flutter 1,919 项通过、2 项跳过。产品 8bb56da1 的 CI 45965955233 四项与 Platform Availability 45965945390 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.339-diagnostic-unopened-transport.md。
- P05.338 / feat-390 完成。诊断范围变化时跟随仍覆盖原锚点的唯一兼容标记。范围移开后显示过期，恢复时原位更新。Windows 与 Linux 各通过 10 项原生检查及固定版对照。专题 234/234，Flutter 1,918 项通过、2 项跳过。产品 2cee5f0e 的 CI 45961335971 四项与 Platform Availability 45961331480 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.338-diagnostic-anchor-refresh.md。
- P05.337 / feat-389 完成。普通末行和末尾空行可原位显示诊断详情，关闭后回收临时滚动范围。Windows 与 Linux 各通过 22 项原生检查及固定版末行对照。专题 266/266，Flutter 1,912 项通过、2 项跳过。产品 15db24a3 的 CI 45958124739 四项与 Platform Availability 45958119533 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.337-diagnostic-terminal.md。
- P05.336 / feat-388 完成。同一诊断重新发布后更新详情和稳定占位，撤回后标记过期，恢复时清除过期标记。Windows 与 Linux 各通过 14 项原生检查及固定版对照。专题 224/224，Flutter 1,908 项通过、2 项跳过。产品 622e7f84 的 CI 45953667653 四项与 Platform Availability 45953661705 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.336-diagnostic-refresh.md。
- P05.335 / feat-387 完成。诊断详情占位按消息行数与视口高度计算，反向导航恢复对应高度。Windows 与 Linux 各通过 28 项原生检查及固定版高度对照。专题 219/219，Flutter 1,903 项通过、2 项跳过。产品 b2fb5b47 的 CI 45950638451 四项与 Platform Availability 45950632895 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.335-diagnostic-inline-height.md。
- P05.334 / feat-386 完成。后续代码行以 Tab 开头时支持诊断详情行内占位，保留制表符、缩进宽度和横向光标坐标。Windows 与 Linux 各通过 24 项原生检查。专题 217/217，Flutter 1,901 项通过、2 项跳过。产品 dd3e60b8 的 CI 45947957446 四项与 Platform Availability 45947951728 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.334-diagnostic-inline-tabs.md。
- P05.333 / feat-385 完成。诊断详情在普通标记行后留出空间，代码和行号同步移动，关闭后回到原坐标。Windows 与 Linux 各通过 24 项原生检查，LF/CRLF 及换行开关的四项组件回归通过。专题 213/213，Flutter 1,897 项通过、2 项跳过。产品 777a1df8 的 CI 45941207035 四项与 Platform Availability 45941201677 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.333-diagnostic-inline-space.md。
- P05.332 / feat-384 完成。诊断详情按标记起点或范围内光标定位，导航自动滚动到视野外的锚点。固定版 5 项锚点对照通过，Windows 与 Linux 各通过 21 项原生检查。专题 209/209，Flutter 1,893 项通过、2 项跳过。产品 2e385d93 的 CI 45937681280 四项与 Platform Availability 45937676318 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.332-diagnostic-navigation-anchor.md。
- P05.331 / feat-383 完成。F8 系列导航显示光标旁的诊断详情，支持跨已打开文件和本文件循环。关闭保留焦点与选区，编辑与移动会关闭过期详情。Windows 与 Linux 各通过 18 项原生检查。专题 189/189，Flutter 1,893 项通过、2 项跳过。产品 5d64aaaa 的 CI 45934519362 四项与 Platform Availability 45934510494 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.331-diagnostic-navigation-detail.md。
- P05.330 / feat-382 完成。Problems 标签聚焦时，Shift+F10 和菜单键调用同一个徽标菜单，取消与选择后恢复标签焦点。Windows 与 Linux 各通过 24 项原生检查。专题 189/189，Flutter 1,893 项通过、2 项跳过。产品 1a780e64 的 CI 45930823376 四项与 Platform Availability 45930815133 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.330-problems-tab-keyboard-menu.md。
- P05.329 / feat-381 完成。Problems 标签右键菜单切换徽标显隐，布局配置档保存偏好。隐藏时悬停和状态栏继续显示准确数量。Windows 与 Linux 各通过 42 项原生检查。专题 189/189，Flutter 1,893 项通过、2 项跳过。产品 cff3f543 的 CI 45927733285 四项与 Platform Availability 45927725109 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.329-problems-badge-visibility.md。
- P05.328 / feat-380 完成。Problems 标题徽标显示全局错误、警告和信息总数，零值隐藏。悬停与可访问标签保留精确总数和快捷键。Windows 与 Linux 各通过 48 项原生检查。专题 188/188，Flutter 1,892 项通过、2 项跳过。产品 5d7fb4d3 的 CI 45925038660 四项与 Platform Availability 45925033057 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.328-problems-title-badge.md。
- P05.327 / feat-379 完成。Problems 状态栏分别展示错误、警告及非零信息计数，排除 Hint。悬停与可访问标签保留精确数，筛选仅改变视图内结果。Windows 与 Linux 各通过 19 项原生检查。专题 188/188，Flutter 1,892 项通过、2 项跳过。产品 c63ac21a 的 CI 45922186293 四项与 Platform Availability 45922181305 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.327-problems-status-counts.md。
- P05.326 / feat-378 完成。Problems 显示命令保留焦点，切换命令与状态栏诊断计数共用可见性规则。分组时保留相邻窗格。Windows 与 Linux 各通过 51 项原生检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 84582ad8 的 CI 45918937756 四项与 Platform Availability 45918931490 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.326-problems-visibility-commands.md。
- P05.325 / feat-377 完成。Problems 清除按钮、筛选焦点下的 Escape 及用户键位使用同一固定版命令，筛选选项和结果区 Escape 行为保留。筛选焦点下的 Escape 优先于未聚焦的 toast。Windows 与 Linux 各通过 73 项原生检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 eef024d5 的 CI 45915427698 四项与 Platform Availability 45915422265 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.325-problems-clear-filter-text.md。
- P05.324 / feat-376 完成。Problems 全局单行与多行保留默认模式，重新应用时清除逐条覆盖。旧会话默认多行。Windows 与 Linux 各通过 25 项初次启动检查及 5 项重启检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 ab49f657 的 CI 45910902300 四项与 Platform Availability 45910896405 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.324-problems-global-message-lines.md。
- P05.323 / feat-375 完成。Problems 树支持固定版折叠全部命令，标题按钮和键位共用入口。折叠清除选择并聚焦首组。Windows 与 Linux 各通过 28 项原生检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 da2c882a 的 CI 45908041815 四项与 Platform Availability 45908034768 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.323-problems-collapse-all-command.md。
- P05.322 / feat-374 完成。Problems 的错误、警告、信息及仅活动文件使用固定版独立命令。键位和筛选菜单同步，筛选可以组合。Windows 与 Linux 各通过 32 项原生检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 c5ea9fe7 的 CI 45905258788 四项与 Platform Availability 45905249222 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.322-problems-filter-option-commands.md。
- P05.321 / feat-373 完成。Problems 支持固定版树表模式命令及标题按钮。重复命令保持模式，切换保留可见诊断选择、焦点及筛选。Windows 与 Linux 各通过 31 项原生检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 c746d8ad 的 CI 45902357697 四项与 Platform Availability 45902351441 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.321-problems-view-mode-commands.md。
- P05.320 / feat-372 完成。Problems 树悬停显示完整诊断和文件路径，表格按列提示完整消息、代码、路径位置及来源。Windows 与 Linux 各通过 26 项原生检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 0107f185 的 CI 45897688227 四项与 Platform Availability 45897680204 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.320-problems-diagnostic-hover.md。
- P05.319 / feat-371 完成。Problems 树分别标出文件名、逐行消息、来源和代码中的匹配。表格在对应列标出匹配。Windows 与 Linux 各通过 24 项真实诊断检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 7f76f138 的 CI 45893336652 四项与 Platform Availability 45893327178 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.319-problems-match-highlights.md。
- P05.318 / feat-370 完成。Problems 树支持逐条诊断收起和展开消息。单行诊断无需切换，五行诊断可完整展开。筛选、组折叠及树表切换保留各条诊断的行显示状态。Windows 与 Linux 各通过 20 项。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 be5f9c3a 的 CI 45889370217 四项与 Platform Availability 45889363360 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.318-problems-message-lines.md。
- P05.317 / feat-369 完成。固定版对照将 Problems 文件组、两行诊断、表头和表格行校准为 22、44、24、24 逻辑像素。树诊断首行显示来源、代码和位置。Windows 与 Linux 各通过 11 项。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 6b0f9605 的 CI 45885827159 四项与 Platform Availability 45885819195 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.317-problems-row-density.md。
- P05.316 / feat-368 完成。Problems 树、表格或空结果区键入普通字符会聚焦筛选，并按筛选框已有选区插入首字符。已配置的单键和组合键沿用命令路由。Windows、Linux 各通过 27 项真实诊断检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 f2d90924 的 CI 45881599093 四项与 Platform Availability 45881591502 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.316-problems-type-to-filter.md。
- P05.315 / feat-367 完成。Problems 筛选框主键加 Down 恢复结果焦点和选择。无选择时初始化树或表格的诊断焦点，无匹配时聚焦结果消息。Windows、Linux 各通过 31 项真实诊断检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 da76c3d1 的 CI 45877029835 四项与 Platform Availability 45877021466 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.315-problems-filter-entry.md。
- P05.314 / feat-366 完成。Problems 树诊断行单击预览并保留焦点，双击显式打开并固定已有预览标签。Windows、Linux 各通过 20 项真实诊断检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 a7ed06f5 的 CI 45873005067 四项与 Platform Availability 45872997470 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.314-problems-tree-mouse-preview.md。
- P05.313 / feat-365 完成。Problems 树键盘单项选择预览精确诊断范围，并保留树结果焦点。Windows、Linux 各通过 32 项真实诊断检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 1ca25bd4 的 CI 45867472563 四项与 Platform Availability 45869286072 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.313-problems-tree-keyboard-preview.md。
- P05.312 / feat-364 完成。Problems 树在普通键盘导航时更新与焦点匹配的单选，并刷新 Shift 范围锚点。Windows、Linux 各通过 33 项真实诊断检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 a4bc6d41 的 CI 45863284974 四项与 Platform Availability 45863274864 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.312-problems-tree-selection-navigation.md。
- P05.311 / feat-363 完成。Problems 树结果区支持 Escape 收拢多选、清除行焦点并重置范围锚点。Windows、Linux 各通过 34 项真实诊断检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 c807ef48 的 CI 45858875538 四项与 Platform Availability 45858861008 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.311-problems-tree-escape.md。
- P05.310 / feat-362 完成。Problems 树支持分层全选、Shift 调整范围和主键加 Shift+Enter 切换获焦项。Windows、Linux 各通过 29 项真实诊断检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 6a26b212 的 CI 45854554105 四项与 Platform Availability 45854546374 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-27-p05/p05.310-problems-tree-keyboard-selection.md。
- P05.309 / feat-361 完成。Problems 树诊断行和文件组支持主键追加、切换及 Shift 范围选择。Windows、Linux 各通过 21 项真实诊断检查和 3 次系统剪贴板回读。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 de1708c5 的 CI 45849928664 四项与 Platform Availability 45849915711 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.309-problems-tree-selection.md。
- P05.308 / feat-360 完成。Problems 树的文件组与诊断行支持上下文菜单和复制。Windows、Linux 各通过 23 项真实诊断检查和 8 次系统剪贴板回读。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 ad745bb9 的 CI 45845189260 四项与 Platform Availability 45845176864 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.308-problems-tree-copy.md。
- P05.307 / feat-359 完成。Problems 表格可用右键或键盘打开菜单，支持复制诊断和仅复制消息。Windows 和 Linux 各通过 18 项真实诊断检查和 6 次剪贴板回读。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 28b850b5 的 CI 45840262874 四项与 Platform Availability 45840254892 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.307-problems-context-copy.md。
- P05.306 / feat-358 完成。Problems 表格普通单击预览并保留结果焦点，双击打开并固定已有预览标签。Windows 和 Linux 各通过 17 项真实诊断检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 63f56696 的 CI 45834954426 四项与 Platform Availability 45834940305 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.306-problems-mouse-preview.md。
- P05.305 / feat-357 完成。Problems 表格单项键盘选择预览精确范围并保留结果焦点。Windows 和 Linux 各通过 24 项真实诊断检查，含视口外第 82 行和快速取消。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 86cfb706 的 CI 45829401050 四项与 Platform Availability 45829391864 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.305-problems-keyboard-preview.md。
- P05.304 / feat-356 完成。Problems 表格普通键盘导航同步与原焦点重合的单项选择，并更新范围锚点。Windows 和 Linux 各通过 26 项真实诊断检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 68aea4b3 的 CI 45823959170 四项与 Platform Availability 45823951413 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.304-problems-selection-navigation.md。
- P05.303 / feat-355 完成。Problems 表格 Escape 收拢多选、清除单选或行焦点并重置范围锚点。Windows 和 Linux 各通过 28 项真实诊断检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 0e219821 的 CI 45818926199 四项与 Platform Availability 45818914535 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.303-problems-escape-selection.md。
- P05.302 / feat-354 完成。Problems 表格键盘支持 Shift 方向键、主键全选及主键加 Shift 和 Enter 切换当前行。Windows 和 Linux 各通过 25 项真实诊断检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 ce78600a 的 CI 45814052100 四项与 Platform Availability 45814043608 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.302-problems-keyboard-selection.md。
- P05.301 / feat-353 完成。Problems 表格支持平台主修改键鼠标多选和 Shift 点击范围选择。Windows 和 Linux 各通过 24 项真实诊断检查。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 3be63842 的 CI 45809951326 四项与 Platform Availability 45809943449 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.301-problems-table-selection.md。
- P05.300 / feat-352 完成。Problems 树和表格按字符串或整数诊断代码筛选。Windows 和 Linux 各通过 19 个真实 rust-analyzer 检查。Linux 整数协议夹具通过 13 项。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 b8ac1220 的 CI 45804379758 四项与 Platform Availability 45805956616 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.300-problems-code-filter.md。
- P05.299 / feat-351 完成。Problems 表格三个分隔线支持拖动和双击复位，表头与全部已渲染诊断行对齐。Windows 和两档 Linux 窗宽各通过 27 个交互和 5 个重启检查点。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 0e0f1c8a 的 CI 45800476980 四项与 Platform Availability 45800468034 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.299-problems-table-resize.md。
- P05.298 / feat-350 完成。Problems 支持虚拟化诊断表、真实诊断代码与模式恢复。Windows 和 Linux 各通过 16 个交互和 5 个同一会话重启检查点。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 633789c9 的 CI 45794082508 四项与 Platform Availability 45794069459 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.298-problems-table.md。
- P05.297 / feat-349 完成。Problems 支持 Home、End、Page Up 和 Page Down 的首尾及翻页焦点导航，并保留筛选框的文本键位。Windows 和 Linux 各通过 33 个原生检查点。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 9e46f366 的 CI 45787992981 四项与 Platform Availability 45787982708 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.297-problems-list-pages.md。
- P05.296 / feat-348 完成。Problems 在组标题和诊断行之间按可见顺序处理上下方向键，并将目标滚入视口。Windows 和 Linux 各通过 27 个原生检查点。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 92e520cb 的 CI 45776138475 四项与 Platform Availability 45776132784 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.296-problems-vertical-navigation.md。
- P05.295 / feat-347 完成。Problems 的左方向键从诊断行定位并聚焦已移出渲染范围的所属组。Windows 和 Linux 各通过 16 个原生检查点。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 d7b7ec45 的 CI 45771719109 四项与 Platform Availability 45771715172 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.295-problems-offscreen-parent.md。
- P05.294 / feat-346 完成。Problems 的右方向键可从展开组进入首条诊断，左方向键可从诊断返回已渲染的组标题。Windows 和 Linux 各通过 30 个原生检查点。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 44f9a3c6 的 CI 45766920493 四项与 Platform Availability 45766915175 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.294-problems-child-focus.md。
- P05.293 / feat-345 完成。Problems 获焦文件组用左方向键折叠、右方向键展开。Windows 和 Linux 各通过 21 个原生检查点。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 b49c7c23 的 CI 45762648173 四项与 Platform Availability 45762643498 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.293-problems-group-arrows.md。
- P05.292 / feat-344 完成。Problems 标题区可折叠全部文件组，保留查询、计数和隐藏组状态，并聚焦首组。Windows 和 Linux 各通过 18 个原生检查点。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 c10ed73f 的 CI 45756883961 四项与 Platform Availability 45759360367 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.292-problems-collapse-all.md。
- P05.291 / feat-343 完成。Problems 文件组支持鼠标及键盘收起展开，筛选及面板重开保留状态。Windows 和 Linux 各通过 19 个原生检查点。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 d7b79e83 的 CI 45753255875 四项与 Platform Availability 45753251673 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.291-problems-group-toggle.md。
- P05.290 / feat-342 完成。Problems 按文档显示文件名、目录和可见诊断数，同名文件分组独立。Windows 和 Linux 各通过 15 个原生检查点。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 c3ea41be 的 CI 45749684572 四项与 Platform Availability 45749681680 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.290-problems-file-groups.md。
- P05.289 / feat-341 完成。Problems 诊断位置从第 1 行和第 1 列开始显示。Windows 和 Linux 各通过 14 个原生检查点。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 26901998 的 CI 45746036539 四项与 Platform Availability 45746031982 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.289-problems-row-position.md。
- P05.288 / feat-340 完成。Problems 支持文件路径的包含和排除模式，保留文本、来源和活动文件筛选。Windows 和 Linux 各通过 26 个原生检查点。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 04c99521 的 CI 45742059488 四项与 Platform Availability 45742053207 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.288-problems-path-globs.md。
- P05.287 / feat-339 完成。Problems 支持 @source: 和 !@source: 精确筛选诊断来源。Windows 和 Linux 各通过 18 个真实 rust-analyzer 检查点与 17 个多来源协议检查点。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 ffb8153a 的 CI 45737980650 四项与 Platform Availability 45737976717 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.287-problems-source-filter.md。
- P05.286 / feat-338 完成。Problems 支持通过前导 ! 反选已有文本匹配。Windows 和 Linux 各通过 22 个原生检查点。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 0bc8a37f 的 CI 45733973013 四项与 Platform Availability 45733966557 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.286-problems-text-negation.md。
- P05.285 / feat-337 完成。Problems 筛选隐藏诊断时显示匹配数与工作区总数。Windows 和 Linux 各通过 21 个原生检查点。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 f5edd5f5 的 CI 45728723879 四项与 Platform Availability 45728716888 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.285-problems-filter-count.md。
- P05.284 / feat-336 完成。Problems 使用 Ctrl+F 聚焦筛选，Ctrl+↓ 聚焦结果，保留查询和选区。Windows 和 Linux 各通过 20 个原生检查点。专题 185/185，Flutter 1,889 项通过、2 项跳过。产品 6590fa1f 的 CI 45725008755 四项与 Platform Availability 45725003640 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.284-problems-focus-routes.md。
- P05.283 / feat-335 完成。Problems 无匹配时可清除筛选。重置文本与错误、警告、信息级别，保留活动文件范围。Windows 通过 27 个原生检查点，Linux 通过 29 个。专题 184/184，Flutter 1,888 项通过、2 项跳过。产品 7452ea34 的 CI 45719548456 四项与 Platform Availability 45719537632 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.283-problems-clear-filters.md。
- P05.282 / feat-334 完成。Problems 可仅显示活动文件，随编辑器切换更新，同步应用文本和级别筛选。Windows、Linux 各通过 29 个真实 rust-analyzer 检查点。专题 184/184，Flutter 1,888 passed / 2 skipped。产品 25237a38 的 CI 45713333226 四项与 Platform Availability 45713325741 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.282-problems-active-file.md。
- P05.281 / feat-333 完成。Problems 的错误、警告和信息可独立切换，并与文本筛选共同生效。Windows、Linux 各通过协议夹具 21 步和真实 rust-analyzer 8 步。专题 184/184，Flutter 1,888 passed / 2 skipped。产品 737e59ba 的 CI 45707598317 四项与 Platform Availability 45707591586 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.281-problems-severity.md。
- P05.280 / feat-332 完成。Problems 按文件名、消息或来源过滤显示，支持清除与收起后保留查询。Windows 18 步，Linux 18 步，专题 184/184，Flutter 1,888 passed / 2 skipped。产品 46aa3542 的 CI 45701859597 四项与 Platform Availability 45701851430 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.280-problems-text-filter.md。
- P05.279 / feat-331 完成。Problems 可通过默认快捷键、查看菜单和命令面板打开或聚焦。聚焦时用默认快捷键收起并恢复编辑器选区。Windows 19 步，Linux 17 步，专题 206/206，Flutter 1,888 passed / 2 skipped。产品 8ec0f252 的 CI 45695725781 四项与 Platform Availability 45695719346 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.279-problems-panel.md。
- P05.278 / feat-330 完成。Alt+F8 与 Alt+Shift+F8 只遍历活动文档的当前版本诊断。Windows 21 步，Linux 21 步，专题 183/183，Flutter 1,886 passed / 2 skipped。产品 0d54d006 的 CI 45687891122 四项与 Platform Availability 45687880669 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.278-current-file-problems.md。
- P05.277 / feat-329 完成。默认 F8 与 Shift+F8 在已打开文件的当前版本诊断之间正反循环。Windows 16 步，Linux 14 步，专题 183/183。Flutter 1,886 passed / 2 skipped。产品 eca04970 的 CI 45681779214 四项与 Platform Availability 45681769674 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.277-problems-keybindings.md。
- P05.276 / feat-328 完成。Problems 列表打开当前版本诊断并选中 UTF-16 范围。Windows 6 步，Linux 6 步，Linux 协议夹具 13 步。专题 168/168，URI 回归 51/51，Flutter 1,885 passed / 2 skipped。产品 40904f89 的 CI 45674748097 四项与 Platform Availability 45674729462 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.276-problems-navigation.md。
- P05.275 / feat-327 完成。命令面板按实际提供程序显示层级入口，默认调用键位改为按事件实时匹配。Windows 39 步，Linux 39 步，专题 138/138，Flutter 1,885 passed / 2 skipped。产品 77439bfa 的 CI 45666724638 四项与 Platform Availability 45666709135 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.275-hierarchy-availability.md。
- P05.274 / feat-326 完成。编辑器右键菜单按实际语言提供程序能力显示调用及类型层级，并保留标准编辑操作。ABI 46 握手，Windows 与 Linux 各 18 步，专题 137/137，Flutter 1,883 passed / 2 skipped。产品 f22ed229 的 CI 45655062245 四项与 Platform Availability 45655049352 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-26-p05/p05.274-hierarchy-menu.md。
- P05.273 / feat-325 完成。调用和类型层级分别恢复两个方向的展开、分页、选中与滚动。Windows 与 Linux 各 32 步，延迟提供程序夹具 14 步，专题 137/137，Flutter 1,883 passed / 2 skipped。产品 7dfa8ad8 的 CI 45649646513 四项与 Platform Availability 45649641144 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-25-p05/p05.273-hierarchy-views.md。
- P05.272 / feat-324 完成。Shift+Enter 将所选调用或类型作为新的层级根，保留原提供程序、方向与返回历史。Windows 与 Linux 各 24 步，专题 136/136，Flutter 1,882 passed / 2 skipped。产品 29d029ee 的 CI 45643686847 四项与 Platform Availability 45643670635 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-25-p05/p05.272-hierarchy-refocus.md。
- P05.271 / feat-323 完成。调用方向和类型方向在关闭速览时分别保存。Windows 与 Linux 各 23 步，以三次进程验证写入、失败恢复和重启读回。专项 136/136，Flutter 1,882 passed / 2 skipped。产品 a4192810 的 CI 45638398979 四项与 Platform Availability 45638382365 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-25-p05/p05.271-hierarchy-directions.md。
- P05.270 / feat-322 完成。done（本地、两端原生及托管通过）详见 docs/diagnostics/2026-11-24-p05/p05.270-gutter-alignment.md。
- P05.269 / feat-321 完成。类型层级提供速览、父子类型切换、分支导航及 Esc 关闭。Windows 和 Linux 各 18 步，实际 clangd 返回父子类型。专项 192/192，Flutter 1,878 passed / 2 skipped。产品 1ee668d8 的 CI 45351036934 四项与 Platform Availability 45351031826 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.269-type-hierarchy.md。
- P05.268 / feat-320 完成。调用层级补齐懒加载、父子焦点、分支折叠和分页。Windows 与 Linux 各 19 步使用实际 rust-analyzer，55 项按 50 项分页。专项 189/189，Flutter 1,875 passed / 2 skipped。产品 235ecb40 的 CI 45345947769 四项与 Platform Availability 45345943784 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.268-call-hierarchy-tree.md。
- P05.267 / feat-319 完成。调用层级支持 Alt+Shift+H、首层传入及传出、调用点预览、导航和焦点恢复。Windows 与 Linux 各 18 步使用实际 rust-analyzer。专项 188/188，Flutter 1,874 passed / 2 skipped。产品 d67a5b5e 的 CI 45339796125 四项与 Platform Availability 45339789578 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.267-call-hierarchy.md。
- P05.266 / feat-318 完成。ABI 45 接通调用与类型层级的四个方向及准备请求。Windows 与 Linux 的实际 rust-analyzer 调用层级、类型能力缺失、旧 ABI 拒绝和模拟类型双向回传均通过。Flutter 1,870 passed / 2 skipped。产品 446175f8 的 CI 45335926583 四项与 Platform Availability 45335922282 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.266-symbol-hierarchy.md。
- P05.265 / feat-317 完成。定义和侧开采用规范命令 ID 并兼容旧 ID。Windows 与 Linux 各 15 步验证默认组合键、同文件与跨文件侧开、右侧组预览复用、后退和无提供程序。专项 184/184，Flutter 1,870 passed / 2 skipped。产品 7ad209aa 的 CI 45331680195 四项与 Platform Availability 45331670103 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.265-definition-side.md。
- P05.264 / feat-316 完成。只使用语义定义位置。Windows 与 Linux 各 17 步验证正常跳转、速览、同名符号存在时的空结果和无提供程序。专项 181/181，Flutter 1,867 passed / 2 skipped。产品 89365340 的 CI 45328752669 四项与 Platform Availability 45328747101 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.264-empty-definition.md。
- P05.263 / feat-315 完成。声明、实现和类型定义接入 ABI 44 及各自的语言服务器。Windows 与 Linux 各 28 步验证六条命令、跨文件、多结果、UTF-16 和空提供程序。专项 180/180，Flutter 1,866 passed / 2 skipped。产品 1bdfc0b9 的 CI 45326039116 四项和 Platform Availability 45326031761 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.263-symbol-locations.md。
- P05.262 / feat-314 完成。固定速览启用后，默认 Esc、Shift+Esc 和预览普通双击保留速览。Windows 69 步与 Linux 66 步验证侧开、选中结果、关闭按钮及坏档回退。专项 168/168，Flutter 1,864 passed / 2 skipped。产品 29028621 的 CI 45319711345 四项和 Platform Availability 45319703807 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.262-stable-peek.md。
- P05.261 / feat-313 完成。速览高度按编辑器行高调整，横向比例和高度保存到当前布局偏好。Windows 69 步与 Linux 66 步完成原生拖动、焦点和重新启动读回。专项 165/165，Flutter 1,861 passed / 2 skipped。产品 7b9b1e93 的 CI 45313664619 四项和 Platform Availability 45313659772 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.261-peek-height.md。
- P05.260 / feat-312 完成。预览默认占 70%，空间充足时预览和结果树下限为 200 与 100 逻辑像素。Windows 58 步与 Linux 55 步验证双向拖动、保留焦点与同窗重开。专项 163/163，Flutter 1,859 passed / 2 skipped。产品 aca6611c 的 CI 45308330665 四项和 Platform Availability 45308325780 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.260-peek-sash.md。
- P05.259 / feat-311 完成。速览文本双击按点击的 UTF-16 位置打开，修饰双击侧开。单击保留预览。Windows 51 步与 Linux 48 步验证两条双击路径和单击焦点。专项 96/96，Flutter 1,857 passed / 2 skipped。产品 de174fa4 的 CI 45303087629 四项和 Platform Availability 45303080415 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.259-peek-preview-open.md。

- P05.258 / feat-310 完成。速览结果叶项修饰键单击在右侧组打开预览标签，保留来源光标和速览。Windows 47 步与 Linux 44 步覆盖 Ctrl+单击、右侧预览以及键盘接受为常规标签。专项 94/94，Flutter 1,855 passed / 2 skipped。产品 eba4b2cd 的 CI 45297796669 四项和 Platform Availability 45297790088 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.258-peek-pointer-side.md。

- P05.257 / feat-309 完成。侧开命令接入命令注册和用户键位，可移除默认 Ctrl+Enter 并重绑。Windows 45 步与 Linux 42 步通过，确认重绑侧开、文件标题行与原键移除保持源文档和焦点。专项 93/93，Flutter 1,854 passed / 2 skipped。产品 810a2f39 的 CI 45293986109 四项和 Platform Availability 45293975235 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.257-peek-side-binding.md。

- P05.256 / feat-308 完成。速览结果树 Ctrl+Enter 侧开叶项，复用右侧组并保留左侧速览。Windows 43 步与 Linux 40 步覆盖焦点、同文档双视图、UTF-16、普通 F12 与 Esc。专项 91/91，Flutter 1,852 passed / 2 skipped。产品 f7286d4f 的 CI 45289880951 四项和 Platform Availability 45289871384 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.256-peek-open-side.md。

- P05.255 / feat-307 完成。按 Enter 显式接受定义或引用结果时，当前目标预览转为常规标签。Windows 33 步与 Linux 30 步验证默认键位、目标 UTF-16 落点、焦点、保留标签和输入回归。专项 90/90，Flutter 1,851 passed / 2 skipped。产品 7e362fae 的 CI 45285306951 四项和 Platform Availability 45285296565 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.255-peek-accept-tab.md。

- P05.254 / feat-306 完成。定义和引用速览跨文件循环定位用同组干净预览，保留已有固定与未保存标签。Windows 28 步和 Linux 25 步验证替换、实际落点、历史返回、焦点和输入回归。专项 90/90，Flutter 1,851 passed / 2 skipped。产品 031504fa 的 CI 45281689853 四项和 Platform Availability 45281681398 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.254-peek-preview-tabs.md。

- P05.253 / feat-305 完成。定义速览共用按文件结果树与 F4/F12、Shift+F4/Shift+F12 循环定位。Windows 28 步和 Linux 25 步通过，覆盖真实 Rust 提供程序的单条定义、引用速览和退出焦点。专项 82/82，Flutter 1,851 passed / 2 skipped。产品 8fd5edb5 的 CI 45277504965 四项和 Platform Availability 45277491428 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.253-definition-peek-cycle.md。

- P05.252 / feat-304 完成。定义和引用速览按固定版位置规则选中最近结果，展开选中组并保留来源光标。Windows 24 步和 Linux 21 步通过，含单文件平铺、后续导航和输入法回归。专项 81/81，Flutter 1,850 passed / 2 skipped。产品 67fbe9aa 的 CI 45272703801 四项和 Platform Availability 45272692299 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.252-peek-initial-result.md。

- P05.251 / feat-303 完成。定位 Windows 中文输入法将 x 和 F12 转为 VK_PROCESSKEY 的原因，只读速览可继续接收快捷键。Windows 21 步验证原始扫描码和中文组合、提交及撤销，Linux 18 步回归。专项 81/81，Flutter 1,850 passed / 2 skipped。产品 d7967997 的 CI 45268527176 四项和 Platform Availability 45268514735 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.251-windows-peek-input.md。

- P05.250 / feat-302 完成。定义与引用速览能用 Ctrl/Cmd+K F2 在结果树和只读预览间切换。Windows/Linux 各 18 个原生观测点，验证预览焦点跨文件、文字输入及 Esc。专项 81/81，Flutter 1,850 passed / 2 skipped。产品 a1635d2a 的 CI 45263334280 四项和 Platform Availability 45263325177 Windows/Linux 通过。macOS 实机暂缓。 Windows 字母扫描码投递问题已由 P05.251 修复。详见 docs/diagnostics/2026-11-24-p05/p05.250-peek-focus.md。

- P05.249 / feat-301 完成。四个默认快捷键在引用速览内按排序正反循环，跨文件保留速览、展开组和当前焦点。Windows/Linux 各 24 个原生观测点。专项 80/80，Flutter 1,849 passed / 2 skipped。产品 5063e624 的 CI 45257440610 四项和 Platform Availability 45257426726 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.249-reference-navigation.md。

- P05.248 / feat-300 完成。多文件按路径和范围排序并去重，单文件保留平铺。两端复验展开、折叠、行焦点、首行 BOM 坐标和跨文件返回。Windows/Linux 各 20 个原生观测点。专项 78/78，Flutter 1,847 passed / 2 skipped。产品 8b31486f 的 CI 45251073750 四项和 Platform Availability 45251063253 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.248-reference-tree.md。

- P05.247 / feat-299 完成。Shift+F12 多引用进入速览，单引用直跳。显式速览、跨文件落点、Esc 与历史焦点已在两端验证，首行 BOM 坐标已校准。Windows/Linux 各 15 个原生观测点。专项 76/76，Flutter 1,845 passed / 2 skipped。产品 2844fde2 的 CI 45244831736 四项和 Platform Availability 45244820894 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.247-references-peek.md。

- P05.246 / feat-298 完成。通过真实 LSP 查询跨文件引用，ABI 43。Windows/Linux rust-analyzer 均返回两个用法及可选的一处声明，UTF-16 范围一致。专项 63/63，Flutter 1,841 passed / 2 skipped。产品 74fbfad8 的 CI 45235508108 四项及 Platform Availability 45235501209 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.246-references-provider.md。

- P05.245 / feat-297 完成。历史后退、前进与上次编辑位置恢复后聚焦实际编辑视图。Windows 实机和 Linux 原生各 14 个观测点，校验跨文件往返、删除、撤销、磁盘哈希。Linux 默认前进接受 GTK 的 Shift+Minus 事件。专项 93/93，Flutter 1,841 passed / 2 skipped。产品 615bc6cf 的 CI 45226628208 四项及 Platform Availability 45226615787 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.245-navigation-history-focus.md。

- P05.244 / feat-296 完成。F12 多定义与显式 Peek 显示真实候选和只读范围。Windows 实机和 Linux 原生各 13 个观测点，专项 118/118，Flutter 1,840 passed / 2 skipped。产品 ba92c359 的 CI 45218901382 四项及 Platform Availability 45218889524 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.244-definition-peek.md。

- P05.243 / feat-295 完成。ABI 42 保留 Location 与 LocationLink 定义候选及 UTF-16 标识符范围，维持首项入口。Windows 和 Linux 原生 rust-analyzer 均解析到相同跨文件范围及宏的两条目标。本地专项 46/46，Windows 专项 47/47，Flutter 全量 1,837 passed / 2 skipped。产品 623f42d7 的 CI 45210891857 四项及 Platform Availability 45210880747 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-24-p05/p05.243-definition-targets.md。

- P05.242 / feat-294 完成。路径和符号选择器支持 800 毫秒的名称前缀定位，焦点回绕并滚动到命中行。Windows 实机与 Linux 原生各 16 个观测点，专项 323/323，编辑器 29/29，Flutter 1,836 passed / 2 skipped。产品 a593c9ce 的 CI 45182394887 四项及 Platform Availability 45182384536 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-23-p05/p05.242-breadcrumb-type-navigation.md。

- P05.241 / feat-293 完成。Space 切换分支，叶节点保留弹层。Alt 修饰递归切换子树。Windows 实机及 Linux 原生各 14 个观测点，Windows Alt+Space 被窗管截获，隔离 Xfwm 验证按键送达后的递归展开。窄回归 37/37，专项 321/321，编辑器 29/29，Flutter 1,834 passed / 2 skipped。产品 21887513 的 CI 45176695421 四项和 Platform Availability 45176687394 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-23-p05/p05.241-breadcrumb-symbol-space.md。

- P05.240 / feat-292 完成。初选时展开祖先，保留同一弹层内分支折叠，支持父子方向键、展开箭头及符号确认。Windows 实机及 Linux 原生各 14 个观测点，窄回归 36/36，专项 320/320，编辑器 29/29，Flutter 1,833 passed / 2 skipped。产品 4707a876 的 CI 45171848489 四项和 Platform Availability 45171834415 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-23-p05/p05.240-breadcrumb-symbol-tree.md。

- P05.239 / feat-291 完成。符号行焦点临时滚动并高亮范围，窗口外使用一个有界只读视图，取消及确认后恢复源视图。Windows 实机及 Linux 原生各 9 个观测点，专项 319/319，编辑器 29/29，Flutter 1,832 passed / 2 skipped。产品 faa22b67 的 CI 45167340889 四项和 Platform Availability 45167329876 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-23-p05/p05.239-breadcrumb-symbol-preview.md。

- P05.238 / feat-290 完成。符号选择器初选当前版本的所选段，切换段时更新初选。Windows 实机及 Linux 原生各 8 个观测点，窄回归 34/34，专项 318/318，Flutter 1,831 passed / 2 skipped。产品 f0b3c5b1 的 CI 45156593418 四项和 Platform Availability 45156587598 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-23-p05/p05.238-breadcrumb-symbol-initial-focus.md。

- P05.237 / feat-289 完成。工作区内同级项和展开的子项应用六个默认排除项，遵循本地提供程序大小写规则。Windows 实机及 Linux 原生各 8 个观测点，窄回归 34/34，专项 318/318，Flutter 1,831 passed / 2 skipped。产品 eb633dab 的 CI 45152054753 四项和 Platform Availability 45152041961 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-23-p05/p05.237-breadcrumb-default-excludes.md。

- P05.236 / feat-288 完成。目录在原路径选择器中展开、收起，左右键在父子项间导航。Windows 实机及 Linux 原生各 15 个观测点，窄回归 31/31，工作台集成 1/1，专项 315/315，Flutter 1,828 passed / 2 skipped。产品 e0374b7e 的 CI 45148007945 四项和 Platform Availability 45148001540 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-23-p05/p05.236-breadcrumb-inline-tree.md。

- P05.235 / feat-287 完成。目录优先，同类名称按系统 locale 数字排序及 UTF-16 平手消歧。Windows 实机及 Linux 原生各 5 个观测点，窄回归 31/31，专项 315/315，Flutter 1,828 passed / 2 skipped。产品 b5be4783 的 CI 45143211844 四项和 Platform Availability 45143205410 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-23-p05/p05.235-breadcrumb-path-order.md。

- P05.234 / feat-286 完成。目录段在父目录列出同级项并初选自身。Windows 实机及 Linux 原生各 7 个观测点，窄回归 30/30，专项 314/314，Flutter 1,827 passed / 2 skipped。产品 0952cc0a 的 CI 45139866380 四项和 Platform Availability 45139859695 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-23-p05/p05.234-breadcrumb-folder-siblings.md。

- P05.233 / feat-285 完成。文件段显示同级项并初选当前文件，独立符号入口保持。Windows 实机及 Linux 原生各 7 个观测点，窄回归 30/30，专项 314/314，Flutter 1,827 passed / 2 skipped。产品 175486f 的 CI 45135275790 四项和 Platform Availability 45135269711 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-23-p05/p05.233-breadcrumb-file-siblings.md。

- P05.232 / feat-284 完成。WithPicker 相邻段切换更新列表与锚点，保留边界、确认和返回焦点。Windows 实机及 Linux 原生各 10 个观测点，窄回归 29/29，专项 313/313，Flutter 1,826 passed / 2 skipped。产品 d93114e 的 CI 45131907170 四项和 Platform Availability 45131899921 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-23-p05/p05.232-breadcrumb-picker-switch.md。

- P05.231 / feat-283 完成。从所选段左边展开，窗口较窄时贴合右边界。Windows 实机 12 个、Linux 原生 9 个观测点，窄回归 29/29，专项 313/313，Flutter 1,826 passed / 2 skipped。产品 eb1f285 的 CI 45128667090 四项和 Platform Availability 45128662823 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-23-p05/p05.231-breadcrumb-picker-width.md。

- P05.230 / feat-282 完成。选择器跟随所属编辑组已选段，覆盖当前行和横向滚动后的锚点。Windows 实机与 Linux 原生各 6 个观测点，窄回归 28/28，专项 312/312，Flutter 1,825 passed / 2 skipped。产品 69102ad 的 CI 45125210014 四项和 Platform Availability 45125205157 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-23-p05/p05.230-breadcrumb-picker-anchor.md。

- P05.229 / feat-281 完成。外观菜单和命令面板使用同一显示开关，编辑组同步并保存状态。Windows 实机 18 个、Linux 原生 18 个观测点。窄回归 63/63，专项 311/311，Flutter 1,824 passed / 2 skipped。产品 216b7d0 的 CI 45118849730 四项及 Platform Availability 45118846071 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-23-p05/p05.229-breadcrumb-visibility.md。

- P05.228 / feat-280 完成。本地专项 284/284，Flutter 1,823 passed / 2 skipped。Windows 实机 28 个、Linux 原生 44 个观测点通过。关闭全部编辑器后仍可使用活跃工作区服务搜索并定位，退出时回收服务。产品 4d6ce25 的 CI 45111824716 四项、Platform Availability 45111821357 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-23-p05/p05.228-workspace-symbol-no-editor.md。

- P05.227 / feat-279 完成。产品 219f1062c86d3b5f08317369b146d80a705f9873。工作区符号支持两种路径分隔符写法并对齐姓名区域排序及同名类别次序。Windows 实机与 Linux Xvfb + xfwm4 各 12 个原生观测点，专项 291/291，Flutter 1,823 passed / 2 skipped。产品 219f106 的 CI 45108716901 四项及 Platform Availability 45108713550 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.227-workspace-symbol-order.md。

- P05.226 / feat-278 完成。产品 521618c46582be75700108d79a02b23ea544b6fc。工作区符号右方向键和中键可后台接受，保留查询及输入焦点，并按提供程序的文本来源修正 UTF-8 BOM 首行位置。Windows 实机与 Linux Xvfb + xfwm4 各 19 个原生观测点，专项 290/290，Flutter 1,822 passed / 2 skipped。产品 521618c 的 CI 45105686729 四项及 Platform Availability 45105682536 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.226-workspace-symbol-background.md。

- P05.225 / feat-277 完成。产品 97f5533c61b1a88a2f566732983fb2f4a5350520。工作区符号按首词向提供程序查询，按名称、容器和路径筛选、排序并显示命中。Windows 实机与 Linux Xvfb + xfwm4 各 12 个原生观测点，专项 287/287，Flutter 1,819 passed / 2 skipped。产品 97f5533 的 CI 45101852094 四项及 Platform Availability 45101844605 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.225-workspace-symbol-query.md。

- P05.224 / feat-276 完成。产品 292882da0149815480c00b7d66ee0f4d32ae6f86。工作区符号空查询首帧显示指引，清空查询取消旧请求。Windows 实机与 Linux Xvfb + xfwm4 各 19 个原生观测点，专项 286/286，Flutter 1,818 passed / 2 skipped。产品 292882d 的 CI 45099251562 四项及 Platform Availability 45099247494 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.224-workspace-symbol-idle.md。

- P05.223 / feat-275 完成。产品 765e0bdaff8191ec9a63781e318e2abff5dbad59。工作区符号接受定位到已校验的范围起点，三个侧开入口复用右组，保留源状态和目标标签。Windows 实机与 Linux Xvfb + xfwm4 各 19 个原生观测点，专项 285/285，Flutter 1,817 passed / 2 skipped。产品 765e0bd 的 CI 45096895179 四项及 Platform Availability 45096892355 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.223-workspace-symbol-accept.md。

- P05.222 / feat-274 完成。产品 b86cf7cf9c21b9d97e86dae59d6b7f466afb6eee。工作区符号选择器区分无提供程序、输入指引与无匹配，Enter 保留输入。修复文件挂接后验证真实提供程序可跨文件往返。Windows 实机与 Linux Xvfb + xfwm4 各 17 个原生观测点，专项 282/282，Flutter 1,814 passed / 2 skipped。产品 b86cf7c 的 CI 45093615306 四项及 Platform Availability 45093611856 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.222-workspace-symbol-state.md。

- P05.221 / feat-273 完成。产品 9b1cd2f15a3eddaa92f85853680ed50df9de080c。首次无查询打开时选中并滚入光标所在符号。Windows 实机与 Linux Xvfb + xfwm4 各 17 个观测点，专项 282/282，Flutter 1,814 passed / 2 skipped。产品 9b1cd2f 的 CI 45090480668 四项及 Platform Availability 45090477090 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.221-symbol-caret.md。

- P05.220 / feat-272 完成。产品 88d46d6279652bb8c6f0351dbe5dd8382f0f1baf。文档符号支持名称和直接容器组合查询，显示两列实际命中。Windows 实机与 Linux Xvfb + xfwm4 各 27 个观测点，专项 281/281，Flutter 1,813 passed / 2 skipped。产品 88d46d6 的 CI 45088364191 四项及 Platform Availability 45088358155 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.220-symbol-container.md。

- P05.219 / feat-271 完成。产品 2648fe7755c7a9132abcb4add64913852c1f01dd。文档符号名称列显示实际命中，复用文件选择器 Unicode 范围映射。Windows 实机与 Linux Xvfb + xfwm4 各 15 个观测点，专项 281/281，Flutter 1,813 passed / 2 skipped。产品 2648fe7 的 CI 45085917828 四项及 Platform Availability 45085915128 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.219-symbol-highlights.md。

- P05.218 / feat-270 完成。产品 f22a37f7817f322e6345de46999c0c1c361a7657。普通和分组文档符号查询按名称模糊匹配和排序，同分保留文档次序。Windows 实机与 Linux Xvfb + xfwm4 各 15 个观测点，专项 280/280，Flutter 1,812 passed / 2 skipped。产品 f22a37f 的 CI 45083884112 四项及 Platform Availability 45083880244 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.218-symbol-match.md。

- P05.217 / feat-269 完成。产品 676761ae5c02de9ac5ae03895d190a93ef470cbc。普通文档符号查询显示总数，按查询区分无符号与无匹配。Windows 实机与 Linux Xvfb + xfwm4 各 16 个观测点，专项 273/273，Flutter 1,812 passed / 2 skipped。产品 676761a 的 CI 45081543711 四项及 Platform Availability 45081540235 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.217-symbol-result-state.md。

- P05.216 / feat-268 完成。产品 f06971c208ddfae25832b98b2c666bc0d2f40b61。文档符号 @: 模式全局分组并显示当前候选数。Windows 实机与 Linux Xvfb + xfwm4 各 12 个观测点，专项 272/272，Flutter 1,811 passed / 2 skipped。产品 f06971c 的 CI 45079523934 四项及 Platform Availability 45079518857 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.216-symbol-kinds.md。

- P05.215 / feat-267 完成。产品 3ceca5bdd134ec68675536bd2622960ab0f272be。文档符号 Alt+Enter、Ctrl/Cmd+Enter 与行尾按钮侧开，恢复源状态并保留右侧标签。Windows 实机与 Linux Xvfb + xfwm4 各 17 个观测点，专项 271/271，Flutter 1,810 passed / 2 skipped。产品 3ceca5b 的 CI 45077277402 四项及 Platform Availability 45077269288 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.215-document-symbol-aside.md。

- P05.214 / feat-266 完成。产品 c8c8da50f78e31c66a255365e4a2c81882280089。连续键入时保留完整快速访问查询，等待切换期间阻止旧候选接受。Windows 与 Linux 分别复验 12 和 60 毫秒输入节奏，每轮各 36 个观测点。专项 268/268，Flutter 1,807 passed / 2 skipped。产品 c8c8da5 的 CI 45074969186 四项及 Platform Availability 45074964422 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.214-quick-access-stream.md。

- P05.213 / feat-265 完成。产品 9496aa0c680cfda3a65c7a9f3c66e190b2a60c00。空工作台文档符号入口显示指引，Enter 保持指引，Escape 恢复焦点。Windows 应用定向组合键和原生前缀、Linux 原生组合键和前缀各 15 个观测点。专项 268/268，Flutter 1,807 passed / 2 skipped。产品 9496aa0 的 CI 45072628579 四项及 Platform Availability 45072625440 Windows/Linux 通过。Windows 系统 Ctrl+Shift+O 仍待复验，macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.213-symbol-guidance.md。

- P05.212 / feat-264 完成。产品 0da2038cc7a8f8c1b42cf044e78c262fb9254f71。从空工作台普通确认打开的文件获得编辑器焦点，右方向键后台打开保留选择器焦点。Windows 实机与 Linux Xvfb + xfwm4 各 11 个观测点，专项 244/244，Flutter 1,806 passed / 2 skipped。产品 0da2038 的 CI 45070537868 四项及 Platform Availability 45070535077 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.212-quick-open-focus.md。

- P05.211 / feat-263 完成。产品 001150a20994b93dc847e31e297532f1bb1cf50f。固定默认 Ctrl/Cmd+Enter 侧开，右侧标签保留，源标签预览与选区和滚动保持原状态。Windows 实机与 Linux Xvfb + xfwm4 各 15 个观测点，专项 243/243，Flutter 1,805 passed / 2 skipped。产品 001150a 的 CI 45068517830 四项及 Platform Availability 45068515236 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.211-goto-primary-aside.md。

- P05.210 / feat-262 完成。产品 092d8a45b40b0b40788d44c66780a0ac74f0d41c。无文本编辑器时行列和偏移入口展示提示，通过帮助可访问，Enter 保持提示，Escape 恢复焦点。Windows 实机与 Linux Xvfb + xfwm4 各 15 个观测点，专项 241/241，Flutter 1,803 passed / 2 skipped。产品 092d8a4 的 CI 45066688450 四项及 Platform Availability 45066685552 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.210-goto-without-editor.md。

- P05.209 / feat-261 完成。产品 c08280bf71ef01adb0d899865855f8fc34428ed5。Alt+Enter 向右侧提交位置，共享文档并恢复源视图选区与滚动。Windows 实机与 Linux Xvfb + xfwm4 各 15 个观测点，专项 240/240，Flutter 1,802 passed / 2 skipped。产品 c08280b 的 CI 45064387430 四项及 Platform Availability 45064383523 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.209-goto-position-aside.md。

- P05.208 / feat-260 完成。产品 ee165c65281156677b7c5dcba6c71a138a3630ea。规范字符偏移命令和双冒号帮助入口复用位置预览、取消及 UTF-16 定位。Windows 实机与 Linux Xvfb + xfwm4 各 15 个观测点，专项 239/239，Flutter 1,801 passed / 2 skipped。产品 ee165c6 的 CI 45062398477 四项及 Platform Availability 45062394435 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.208-goto-offset-entry.md。

- P05.207 / feat-259 完成。产品 bf73c85cc855e6c16c4243efc8a76fbc374ab67a。同一匹配查询固定分页最近文件，保留后台写入、新查询刷新及显式移除。Windows 实机与 Linux Xvfb + xfwm4 各 12 个观测点，专项 234/234，Flutter 1,801 passed / 2 skipped。产品 bf73c85 的 CI 45060315113 四项及 Platform Availability 45060311941 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.207-quick-open-mru-snapshot.md。

- P05.206 / feat-258 完成。产品 b1849726c3fcf75db737541ad8ed81c98e3b30bf。普通查询结果页按文件名前缀、文件名命中和目录命中排序，保留最近文件与路径定位。Windows 实机与 Linux Xvfb + xfwm4 各 17 个观测点，专项 233/233，Flutter 1,800 passed / 2 skipped。产品 b184972 的 CI 45058076816 四项及 Platform Availability 45058071369 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.206-quick-open-rank.md。

- P05.205 / feat-257 完成。产品 f21fd90326342e9be8d56fd226640b307ade81cd。文件名与可见父目录按查询高亮，保留 UTF-16 边界、文件路径和位置后缀。Windows 实机与 Linux Xvfb + xfwm4 各 14 个观测点，专项 232/232，Flutter 1,799 passed / 2 skipped。产品 f21fd90 的 CI 45055764267 四项及 Platform Availability 45055759185 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.205-quick-open-highlights.md。

- P05.204 / feat-256 完成。产品 4692201bffb020292b45e9714957fe6287cc902c。文件行展示单根工作区相对或外部父目录，保持原文件路径和行列定位。Windows 实机与 Linux Xvfb + xfwm4 各 11 个观测点，专项 228/228，Flutter 1,795 passed / 2 skipped。产品 4692201 的 CI 45052840566 四项及 Platform Availability 45052836970 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.204-quick-open-path-labels.md。

- P05.203 / feat-255 完成。产品 7507e2b919127f60fdf916cedb210cbbbb85fae3。规范化查询修饰符，保留连续匹配、字面精确路径和位置后缀。Windows 实机与 Linux Xvfb + xfwm4 各 12 个观测点，专项 227/227，Flutter 1,794 passed / 2 skipped。产品 7507e2b 的 CI 45050706958 四项及 Platform Availability 45050703609 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.203-quick-open-markers.md。

- P05.202 / feat-254 完成。产品 6d8877d32e28ee5f0603fdd57d30dd257ade0ecb。闭合引号限定连续字符，移除闭合引号恢复模糊匹配，保留文件位置和精确路径。Windows 实机与 Linux Xvfb + xfwm4 各 11 个观测点，专项 226/226，Flutter 1,793 passed / 2 skipped。产品 6d8877d 的 CI 45048316747 四项及 Platform Availability 45048313724 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.202-quick-open-quotes.md。

- P05.201 / feat-253 完成。产品 0ae73dd7fe204c64e724a42a6c53c49b69417b2e。目录和文件名词项全部匹配，保持最近结果和精确路径及位置后缀。Windows 实机与 Linux Xvfb + xfwm4 各 12 个观测点，专项 224/224，Flutter 1,791 passed / 2 skipped。产品 0ae73dd 的 CI 45045808583 四项及 Platform Availability 45045803848 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.201-quick-open-terms.md。

- P05.200 / feat-252 完成。产品 94700673572c860a23d7c920911f072e75c2133d。文件选择器内循环移动，释放主修饰键接受当前文件，首次松键和无结果时保留选择器。Windows 实机与 Linux Xvfb + xfwm4 各 15 个观测点，专项 223/223，Flutter 1,790 passed / 2 skipped。产品 9470067 的 CI 45042952140 四项及 Platform Availability 45042948595 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-23-p05/p05.200-quick-open-key-cycle.md。

- P05.199 / feat-251 完成。产品 e217e682976894ab2487c98bb965e88f0b8c6142。规范命令统一默认键位、起始查询与旧 ID。Windows 实机与 Linux Xvfb + xfwm4 各 18 个观测点，专项 217/217，Flutter 1,787 passed / 2 skipped。产品 e217e68 的 CI 45040365713 四项及 Platform Availability 45040362034 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-22-p05/p05.199-quick-open-action.md。

- P05.198 / feat-250 完成。产品 309e20721894ad324846f92b7c8e90f9cb1ee9dd。普通中键后台固定所点文件，Ctrl/Cmd 和 Alt 侧开用最新位置，保留原活动组并恢复输入焦点。Windows 实机与 Linux Xvfb + xfwm4 各 12 个观测点，专项 146/146，Flutter 1,785 passed / 2 skipped。产品 309e207 的 CI 45037831414 四项及 Platform Availability 45037828431 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-22-p05/p05.198-quick-open-background-middle.md。

- P05.197 / feat-249 完成。产品 e6fc0de84550d27d411213936a8fbcb5ea84b130。右方向键后台固定标签。Ctrl/Cmd 和 Alt 侧开使用最新位置，保留选择器和原活动组。Windows 实机与 Linux Xvfb + xfwm4 各 14 个观测点，专项 145/145，Flutter 1,784 passed / 2 skipped。产品 e6fc0de 的 CI 45035262715 四项及 Platform Availability 45035257942 Windows/Linux 通过。macOS 实机暂缓。macOS 托管仍在运行。详见 docs/diagnostics/2026-11-22-p05/p05.197-quick-open-background-key.md。

- P05.196 / feat-248 完成。产品 35832257d82574dad390ed49961690494c72060c。普通单击保留标签，Ctrl/Cmd 或 Alt 加单击复用侧开并使用最新位置。Windows 实机与 Linux Xvfb + xfwm4 各 16 个原生观测点，专项 142/142，Flutter 1,781 passed / 2 skipped。产品 3583225 的 CI 45032084941 四项及 Platform Availability 45032079768 Windows/Linux 通过。macOS 实机暂缓。本次 macOS 托管仍在运行。详见 docs/diagnostics/2026-11-22-p05/p05.196-quick-open-click-modifiers.md。

- P05.195 / feat-247 完成。产品 31ad891420da9b0535c0f176fade744986fb4e02。普通 Enter 保留编辑器，Ctrl/Cmd+Enter 复用侧开并保留最新位置，Alt+Enter 回归通过。Windows 11 125% DPI 实机和隔离 Linux Xvfb + xfwm4 各 16 个原生观测点。 专项 142/142，Flutter 1,781 passed / 2 skipped。产品 31ad891 的 CI 45022254316 四项及 Platform Availability 45022251085 Windows/Linux 通过。macOS 实机暂缓。macOS 托管通过。详见 docs/diagnostics/2026-11-22-p05/p05.195-quick-open-modifiers.md。

- P05.194 / feat-246 完成。产品 bc84315e2b32d7b3469adb4a19fdccbd604a9d18 已推草稿 PR #3。编辑位置后缀时保留候选、进行中的请求、选择与按钮焦点，使用最新位置接受或侧开。Windows 实机与 Linux Xvfb + xfwm4 各 14 个观测点，专项 128/128，Flutter 1,779 passed / 2 skipped。产品 bc84315 的 CI 45018977348 四项与 Platform Availability 45018974947 Windows/Linux 通过。macOS 实机暂缓。采集时 macOS 托管任务仍在运行。P05.193 证据 CI 45017576242 四项通过。详见 docs/diagnostics/2026-11-22-p05/p05.194-quick-open-reuse.md。

- P05.193 / feat-245 完成。产品 8a8d24e0f5b49ef54a74230cda058883f4b811fc 已推草稿 PR #3。井号、括号、line 字样与混合区间使用 UTF-16 定位，保留代理对边界并支持超长选区和侧开。Windows 实机与 Linux Xvfb + xfwm4 各 17 个观测点，专项 100/100，Flutter 1,777 passed / 2 skipped。产品 8a8d24e 的 CI 45016283145 四项与 Platform Availability 45016279940 Windows/Linux 通过。macOS 实机暂缓。采集时 macOS 托管任务仍在运行。P05.192 证据 CI 45014862927 四项通过。详见 docs/diagnostics/2026-11-22-p05/p05.193-quick-open-location.md。

- P05.192 / feat-244 完成。产品 b47d02ac90b9ce3e4740ebdcc732634486e8a75e 已推草稿 PR #3。未保存文件提供辅助标签，最近条目在非活动行显示圆点，悬停可移除历史并保留未保存的 Rust 编辑。Windows 实机和 Linux Xvfb + xfwm4 各 11 个观测点，专项 123/123，Flutter 1,775 passed / 2 skipped。产品 b47d02a 的 CI 45013967095 四项与 Platform Availability 45013963946 Windows/Linux 通过。macOS 实机暂缓。采集时 macOS 托管任务仍在运行。P05.191 证据 CI 45012816981 四项通过。详见 docs/diagnostics/2026-11-22-p05/p05.192-quick-open-dirty.md。

- P05.191 / feat-243 完成。产品 e3f89b6729c7fea3a3e1ef351eb29c624fdf77f3 已推草稿 PR #3。原位移除时保留查询与输入焦点，文件菜单的「打开最近」仍保留原项，新查询仍可找回磁盘文件。Windows 实机及 Linux Xvfb + xfwm4 各 14 个观测点，专项 74/74，Flutter 1,774 passed / 2 skipped。产品 e3f89b6 的 CI 45011610113 四项与 Platform Availability 45011607544 Windows/Linux 通过。macOS 实机暂缓。采集时 macOS 托管任务仍在运行。P05.190 证据 CI 45010107194 四项通过。详见 docs/diagnostics/2026-11-22-p05/p05.191-remove-quick-open-recent.md。

- P05.190 / feat-242 完成。产品 a0465de9bc86298a910fa70c1f842eac2f9d6b5a 已推草稿 PR #3。先显示可用最近文件，后台结果补齐时保留选中和按钮焦点，拒绝旧查询及关闭后的回包。Windows 实机与 Linux Xvfb + xfwm4 各 10 个观测点，帧记录确认先后顺序。专项 70/70，Flutter 1,772 passed / 2 skipped。产品 a0465de 的 CI 45008935307 四项与 Platform Availability 45008932080 Windows/Linux 通过。macOS 实机暂缓。采集时 macOS 托管任务正在运行。P05.189 证据 CI 45007496004 四项通过。详见 docs/diagnostics/2026-11-22-p05/p05.190-progressive-quick-open.md。

- P05.189 / feat-241 完成。产品 9fc89a27b87e90dc573978ae5c7f9282d33d2b5f 已推草稿 PR #3。替换前缀后继续切换，删除前缀返回文件查询，切换时还原预览并保留原焦点。Windows 实机及 Linux Xvfb + xfwm4 各 17 个观测点，专项 68/68，Flutter 1,770 passed / 2 skipped。产品 9fc89a2 的 CI 45006362843 四项与 Platform Availability 45006359091 Windows/Linux 通过。macOS 实机暂缓。采集时 macOS 托管任务正在运行。P05.188 证据 CI 45005250377 四项通过。详见 docs/diagnostics/2026-11-22-p05/p05.189-quick-access-switch.md。

- P05.188 / feat-240 完成。产品 05cb77fd3583f094eb16f3372a5fbadb415df510 已推草稿 PR #3。Ctrl+P 输入前缀进入现有提供程序，保留查询、预览取消焦点和带行列后缀的文件查询。Windows 实机及 Linux Xvfb + xfwm4 各 22 个观测点，专项 68/68，Flutter 1,770 passed / 2 skipped。产品 05cb77f 的 CI 45004159072 四项与 Platform Availability 45004156553 Windows/Linux 通过。macOS 实机暂缓。采集时 macOS 托管任务正在运行。P05.187 证据 CI 45003007227 四项及产品三平台托管通过。详见 docs/diagnostics/2026-11-22-p05/p05.188-quick-open-prefixes.md。

- P05.187 / feat-239 完成。产品 1b9a4f04e39b074db6f3f04a5f1a6743b797c45e 已推草稿 PR #3。空查询仅显示可用最近文件，输入后分组并去重，方向键跨分组打开文件，成功打开后历史更新。Windows 实机及 Linux Xvfb + xfwm4 各 9 个观测点，专项 62/62，Flutter 1,769 passed / 2 skipped。产品 1b9a4f0 的 CI 45000995564 四项与 Platform Availability 45000992796 Windows/Linux 通过。macOS 实机暂缓。采集时 macOS 托管任务正在运行。P05.186 最终证据 CI 44999213073 四项通过。详见 docs/diagnostics/2026-11-22-p05/p05.187-quick-open-groups.md。

- P05.186 / feat-238 完成。产品 42b8a1f0322cc8f009311e442e03cf045a235d6e 已推草稿 PR #3。Alt+Enter 和结果按钮均可侧开。Windows 11 125% 与隔离 Linux Xvfb + xfwm4 验证右组创建、复用、锁组回避、共享文档、独立选区与后续输入。专项 66/66，全量 Flutter 1,767 passed / 2 skipped。同 SHA CI 44995328273 四项与 Platform Availability 44995326177 Windows/Linux 均通过。P05.185 证据 CI 44993374677 四项通过，Linux 环境已更正为 WSLg。macOS 托管任务通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-22-p05/p05.186-quick-open-side.md。

- P05.185 / feat-237 完成。产品 d1e4bc19264c9455be77021068bf87a7907d98d9 已推草稿 PR #3。Windows 11 125% 与 Linux WSLg 已验证帮助条目、键位、前缀跳转、预览回滚、原编辑焦点与后续输入。专项 42/42，全量 Flutter 1,766 passed / 2 skipped。同 SHA CI 44992322568 四项与 Platform Availability 44992320761 Windows/Linux 均通过。P05.184 证据 CI 44990129011 四项通过。采集时 macOS 托管任务正在运行。macOS 实机暂缓。详见 docs/diagnostics/2026-11-22-p05/p05.185-quick-access-help.md。

- P05.184 / feat-236 完成。产品 b8355eef526924f5682329504b4dc6a54e36b6f3 已推草稿 PR #3。Windows 11 125% 与 Linux xfwm4 验证清除命令、取消保留、确认清空主 journal 与备份、编辑选区及后续输入。Windows 以无效主记录重启后空历史仍成立。专项 18/18，全量 Flutter 1,765 passed / 2 skipped。同 SHA CI 44989174352 四项与 Platform Availability 44989171964 Windows/Linux 通过。P05.183 证据 CI 44988207664 四项全绿。macOS 实机暂缓。详见 docs/diagnostics/2026-11-22-p05/p05.184-clear-palette-history.md。

- P05.183 / feat-235 完成。产品 f6b8e41692d456015e75395736dcd9c1f5cfa7ba 已推草稿 PR #3。主窗 F1 与平台组合键调用 workbench.action.showCommands。旧 ID 覆盖、按键移除与诊断命令仍可用。Windows 实机三组、Linux xfwm4 两组通过，关闭面板后原编辑器恢复焦点，正文、选区及原文件保留。专项 177/177，全量 Flutter 1,762 passed / 2 skipped。同 SHA CI 44987263595 四项及 Platform Availability 44987261037 Windows/Linux 通过。macOS 托管通过，macOS 实机暂缓。详见 docs/diagnostics/2026-11-22-p05/p05.183-main-palette-entry.md。

- P05.182 / feat-234 完成。产品 646a7ca207561dc0cc9c6931a724ff750ba2e31c 已推草稿 PR #3。Windows 11 125% 与 Linux xfwm4 验证辅助窗 F1 和 Ctrl+Shift+P、Escape 与执行后的焦点、标题区启用和退出。主窗命令面板无紧凑命令。保留脏正文、选区及文件字节，Alt+F4 后可在主窗直接继续输入。专项 62/62，Flutter 1,757 passed / 2 skipped。同 SHA CI 44984802808 四项和 Platform Availability 44984800385 Windows/Linux 通过。macOS 托管两轮原生 Quit 观察超时，macOS 实机暂缓。详见 docs/diagnostics/2026-11-22-p05/p05.182-auxiliary-compact-commands.md。

- P05.181 / feat-233 完成。产品 cd8e73cfc0eab8476b53e4512063a5a2e8da1613 已在草稿 PR #3。Windows 11 125% 普通与贴靠主窗 Alt+F4 均先取得主窗原生焦点，接收后保留脏正文、UTF-16 选区并可直接输入。切到主窗后关闭辅助窗，以及非活动测试桌面的外部前台保持与冲突拒收均通过。专项 46/46，Flutter 1,754 passed / 2 skipped，Linux xfwm4 五种场景通过。产品 CI 44981197602 四项及 Platform Availability 44981195018 Windows/Linux 通过。macOS 托管首轮正则替换测试失败，同 SHA 第二轮全通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-22-p05/p05.181-auxiliary-system-close-focus.md。

- P05.180 / feat-232 完成。产品 1119c910bd9bd7a52100e10993c17c5b270f8961 已推草稿 PR #3。Windows 和 Linux 三个辅助窗关闭入口均能交还脏正文和 UTF-16 选区。同路径冲突与主窗不可达保留源窗，超时重试与迟到确认通过回归。Windows 贴靠摆位中一轮系统关闭未自动给主窗焦点，激活标签后可编辑，登记为 P05.181。专项 41/41，Flutter 1,754 passed / 2 skipped，同 SHA CI 44977861786 四项与 Platform Availability 44977859156 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-22-p05/p05.180-auxiliary-close-return.md。

- P05.179 / feat-231 完成。产品 1f3f504fc52fba1ccc89af94524bef341d9ea162 已推草稿 PR #3。Windows 11 125% 实机验证右、下两种相邻建组。Linux xfwm4 验证四向边缘、Alt 中心回退、拒收与 P05.178 回归。修复主窗获得焦点时的合成 Alt 按下引发标题栏抢焦点。专项 47/47，Flutter 1,752 passed / 2 skipped，同 SHA CI 44974007130 四项与 Platform Availability 44974002421 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-22-p05/p05.179-auxiliary-tab-split.md。

- P05.178 / feat-230 完成。产品 d931478aa3af1bf173279d39221d536250211751 已推草稿 PR #3。固定版源码核对正文、标签落点和最后一组关闭。Windows 11 125% 原生拖放和 Linux xfwm4 验证两个落点、未保存文本、UTF-16 选区及后续输入。Windows 非编辑器落点、Linux Escape 取消与同路径冲突均保留源窗。专项 35/35，Flutter 1,751 passed / 2 skipped，同 SHA CI 44970867854 四项及 Platform Availability 44970865584 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-22-p05/p05.178-auxiliary-tab-return.md。

- 产品 f206f3dbe5f80b8daab702c086a4e129599356ae 已推草稿 PR #3。Linux GTK 先隐藏辅助窗再销毁，xfwm4 中两次应用内关闭和一次 Alt+F4 均回收脏文档并可继续输入，Windows 实机回归通过。专项 43/43，Flutter 1,749 passed / 2 skipped。同 SHA CI 44921293006 四项与 Platform Availability 44921288023 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.176-linux-xfwm4-auxiliary-close.md。

- 产品 e18328f1b6a367fcd2b39a2d3f26046431191f03 已推草稿 PR #3。固定版与 Windows 实机、Linux xfwm4 验证辅助窗 35/30 逻辑像素标题行、紧凑与恢复、置顶和文档保留，Windows 关闭回主窗通过。Linux xfwm4 关闭 GLX BadAccess 登记 P05.176。专项 43/43，Flutter 1,749 passed / 2 skipped。同 SHA CI 44916113131 四项与 Platform Availability 44916109760 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.175-auxiliary-compact-native.md。

- 产品 5a592570b0a927aedd58f198011116ad41e34034 已推草稿 PR #3。修复辅助引擎 Rust 文档 ID 冲突、原生窗口位置更新缺失和 Windows 辅助窗关闭崩溃。Windows 实机与 Linux Xvfb 的取消、重叠拒收、交换及关闭回主窗通过，两份脏文本和三个磁盘文件验证通过。专项 43/43，Flutter 1,749 passed / 2 skipped。同 SHA 的 PR CI 44910776052 四项及 Platform Availability 44910771568 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.174-auxiliary-tab-exchange-native.md。

- 产品 0a57370117a4c1fbeda9b037ae37c9d1b59e2935 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对次侧栏组拖到面板标题。整组保留，底部横排、右侧纵排，原次侧栏回到 SCM，Search 保留两处结果。专项 171/171，Flutter 1,746 passed / 2 skipped。同一 SHA 的 PR CI 44904213504 四项及 Platform Availability 44905152176 Windows 和同 SHA 44904209090 Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.173-secondary-container-to-panel.md。

- 产品 781f4da0d97cee2bd19eb158341fff295f2c1c79 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对独立面板整组拖到次侧栏标题。组成员、权重、折叠和两处结果保留，次侧栏原入口仍可切换，诊断页接管面板。专项 169/169，Flutter 1,744 passed / 2 skipped。同一 SHA 的 PR CI 44901980641 四项及 Platform Availability 44901976731 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.172-panel-container-to-secondary.md。

- 产品 32ad1cac134cc990624770e3761230529bb16a9e 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对独立面板整组拖回活动栏。窗格顺序、折叠、权重和两处查询结果保留，候选标准诊断页接管。专项 167/167，Flutter 1,742 passed / 2 skipped。同一 SHA 的 PR CI 44899940303 四项及 Platform Availability 44899938003 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.171-panel-container-to-activity.md。

- 产品 1a5fd3071dcf2e321b5106152d75d055cecf0720 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对主侧栏整组拖到面板标题。底部横排、右侧纵排，成员、折叠、权重和查询结果保留，Search 可从诊断页重新打开并聚焦。专项 164/164，Flutter 1,739 passed / 2 skipped。同一 SHA 的 PR CI 44897680554 四项及 Platform Availability 44897677388 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.170-sidebar-container-to-panel.md。

- 产品 7d0ebad5841e765b23d076dede575af2fb3aec67 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对图标前后及空白处的整组插入。活动栏顺序、组成员、窗格权重和两处搜索结果通过验证。专项 160/160，Flutter 1,735 passed / 2 skipped。同一 SHA 的 PR CI 44894553365 四项及 Platform Availability 44894551436 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.169-activity-container-placement.md。

- 产品 e856deb35f9b00d038cd4a01fd9fb50436232780 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对次侧栏组标题拖回活动栏。窗格顺序、权重、折叠、查询结果及原 SCM 入口保留。活动栏落点排序差异登记 P05.169。专项 156/156，Flutter 1,731 passed / 2 skipped。同一 SHA 的 PR CI 44892334029 四项及 Platform Availability 44892330729 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.168-secondary-sidebar-container-move.md。

- 产品 b7b822c64bf5c469ffe1b164b90ea79ec7284324 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对活动栏分组容器移到次侧栏。窗格顺序、权重、折叠、查询结果及目标原入口保留。专项 155/155，Flutter 1,730 passed / 2 skipped。同一 SHA 的 PR CI 44890433058 四项及 Platform Availability 44890430904 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.167-sidebar-container-move.md。

- 产品 4590fc534e3f5f19223bda70a1a583c67f5499f6 已推草稿 PR #3。固定版、Windows 实机 F6 和 Linux Xvfb 默认 Ctrl+Shift+F 验证两侧栏 Search 的四种打开与聚焦状态。修复前后的 Windows 实机均运行同一命令，实机默认组合键送达限制保留。专项 153/153，Flutter 1,728 passed / 2 skipped。同一 SHA 的 PR CI 44886744177 四项及 Platform Availability 44886738603 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.166-sidebar-search-focus.md。

- 产品 ed26e989333e933221ed2e17bbc8c38723022eff 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对主次侧栏分组成员拖到同侧入口。Search 保留位置、创建独立入口并聚焦，原组 Outline、权重和两个结果保留。专项 122/122，Flutter 1,726 passed / 2 skipped。同一 SHA 的 PR CI 44884037580 四项及 Platform Availability 44884032849 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.165-sidebar-member-detach.md。

- 产品 585a4b8f3c1a1047ef4d7e661a29a6b124b45573 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对分组标题跨侧栏拖至活动栏或次侧栏标题。独立 Search 入口创建并聚焦，原源代码管理与目标 Explorer 入口可达，两处结果保留。专项 119/119，Flutter 1,723 passed / 2 skipped。同一 SHA 的 PR CI 44881993018 四项及 Platform Availability 44881988769 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.164-grouped-sidebar-entry.md。

- 产品 6e2ab28b1bb656c3d2e188a4ae014ea5a39062d7 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对主次侧栏标题拖到面板标题区。Search 独立入口激活并聚焦输入，原侧栏分组保留，反复切换后有两处结果。专项 117/117，Flutter 1,721 passed / 2 skipped。同一 SHA 的 PR CI 44879949427 四项及 Platform Availability 44879945621 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.163-grouped-sidebar-panel-tab.md。

- 产品 10ef145f564053d740a2735add41beca027a469a 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证两个方向的侧栏分组标题直接迁移。Search 按目标 Outline 上半区或 Explorer 下半区插入，原源代码管理容器、目标权重及两个结果保留。专项 115/115，Flutter 1,719 passed / 2 skipped。同一 SHA 的 PR CI 44877241328 四项及 Platform Availability 44878132579 Windows 和同 SHA 44877236768 Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.162-cross-sidebar-group.md。

- 产品 483688212955d46ffce881d4f16fc0f14bb84605 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 核对面板标题至主侧栏 Outline 上半区和次侧栏 Explorer 下半区。两路均在侧栏既有窗格之间插入 Search，保留权重、归属、原面板和两个搜索结果。专项 113/113，Flutter 1,717 passed / 2 skipped。同一 SHA 的 PR CI 44875236741 四项及 Platform Availability 44875230226 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.161-sidebar-group-insertion.md。

- 产品 57ac5330f5d104779baf70547fc5294a3cb76e6a 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 核对活动栏至底部原窗格左半区、次侧栏标题至右侧 Outline 下半区。两路均在既有窗格之间插入 Search，保留权重、归属和两个结果。专项 110/110，Flutter 1,714 passed / 2 skipped。同一 SHA 的 PR CI 44873058519 四项及 Platform Availability 44873055120 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.160-panel-group-insertion.md。

- 产品 4e71b60e7e66f7452c6c5135b85359ebedb3c800 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证主侧栏至底部左半区、次侧栏至右侧下半区。保留 Explorer、Diagnostics 和两个搜索结果，持久化迁移位置。专项 107/107，Flutter 1,711 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44871027179 四项及 Platform Availability 44871023371 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.159-sidebar-group-to-panel.md。

- 产品 `8ba064e1b42809635430cb6dbe968abab41b812b` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证底部和右侧面板的窗格标题排序、半区反馈、折叠、比例、内容和显隐恢复。成员可拖回主侧栏。专项 105/105，Flutter 1,709 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44868880615 四项及 Platform Availability 44868874401 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.158-panel-group-reorder.md。
- 产品 `afb33ec775b9d055e8ae0514d461b106a75e66ca` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证底部和右侧面板的窗格折叠、比例恢复、搜索聚焦、双折叠及显隐和重挂载。专项 102/102，Flutter 1,706 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44866645581 四项及 Platform Availability 44866638620 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.157-panel-group-collapse.md。
- 产品 `0cdf815555b33d238217385fef766349756295fb` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证标准面板分隔线单击保留尺寸、双击等分、保留内容及显隐恢复。固定版切换方向后丢失复位，本产品实测保留复位。专项 99/99，Flutter 1,703 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44864002211 四项及 Platform Availability 44863997717 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.156-panel-sash-reset.md。
- 产品 `5e9cb5b4eef9c7737d632bf71606bacfea482fa6` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证底部和右侧面板分隔线主轴、228 逻辑像素下限、内容、显隐及重挂载。专项 99/99，Flutter 1,703 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44861987749 四项及 Platform Availability 44861984589 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.155-panel-group-sash.md。
- 产品 `a777bc18aee35d6513912ccf69884ba78541344f` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证主次侧栏同组标题拖动排序、上下半区反馈、折叠和尺寸随窗格移动及显隐恢复。专项 91/91，Flutter 1,700 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44859446825 四项及 Platform Availability 44859445195 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.154-sidebar-group-reorder.md。
- 产品 `d043cd9210b8d9e6d796acd577b437a02feeaaac` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证主次侧栏窗格折叠至标题、展开恢复高度、查询与焦点、双窗格折叠及显隐恢复。专项 88/88，Flutter 1,697 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44856874979 四项及 Platform Availability 44856872329 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.153-sidebar-group-collapse.md。
- 产品 `f9b624274c54b3182911d2dc5b1788a74946d32f` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证主次侧栏分隔线单击保留尺寸、双击等分相邻窗格、查询及显隐恢复。专项 85/85，Flutter 1,694 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44854035451 四项及 Platform Availability 44854029976 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.152-sidebar-sash-reset.md。
- 产品 `f6e5a271bfd7a771ec2dc57cbb7ada1e43461db2` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证主次侧栏内分隔线拖动、148 像素下限、保留查询及显隐恢复。专项 85/85，Flutter 1,694 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44851649424 四项及 Platform Availability 44851641315 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.151-sidebar-group-sash.md。
- 产品 `fe5fd41d10e49d7a6dd6d5d00fad862a82452c63` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证次侧栏正文分组的前后落点、原容器、原入口、面板保留、查询与焦点。专项 92/92，Flutter 1,691 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44848080923 四项及 Platform Availability 44848074686 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.150-secondary-view-group.md。
- 产品 `d4773a9d45f66e5762ca0c3e62a27890ebe750de` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证主侧栏正文分组前后顺序、原容器与面板、查询、焦点、重置及主动显示。专项 89/89，Flutter 1,688 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44844469177 四项及 Platform Availability 44844462012 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.149-primary-view-group.md。
- 产品 `233736ae8fc96dcf4e8142fadaf810e973e3c8ba` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证分组标题拖回主次侧栏的独立入口、查询、焦点、其余分组和次侧栏切换。专项 49/49，Flutter 1,685 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44840906126 四项及 Platform Availability 44840896134 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.148-grouped-view-sidebar.md。
- 产品 `cf8b667c3d37646e649cdfce8444c1975c4ceeb4` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证面板正文的四个分组落点、原标签、查询、焦点、重置和显示分组搜索。专项 67/67，Flutter 1,683 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44837281133 四项及 Platform Availability 44837271640 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.147-panel-body-group.md。
- 产品 `16984daf914569f02872360859912b8df85544ff` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证活动栏拖到面板标题区、独立入口、无效释放、查询、焦点与入口往返。专项 35/35，Flutter 1,678 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44832281058 四项及 Platform Availability 44832273110 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.146-sidebar-view-drag.md。
- 产品 `4601bc1bf1eaaa7ef4c3b8d73178f1c1aa20fafb` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证面板入口拖回两个侧栏、无效释放、搜索查询与两处匹配、焦点及悬停提示。专项 25/25，Flutter 1,677 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44828717927 四项及 Platform Availability 44828704542 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.145-panel-view-drag.md。
- 产品 `1e3fa2b601b9be3380de5fcd3dd82bfd7081e70e` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证内置视图面板入口、搜索查询与焦点、次侧栏和重置。专项 23/23，Flutter 1,675 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44825134506 四项及 Platform Availability 44825122656 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.144-view-move-panel.md。
- 产品 `cd588649d3446f1adb82b0dfb95f2ad141d17439` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证四种固定标签关闭保护、编辑器焦点、明确关闭和原有整批取消。专项 32/32，Flutter 1,673 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44819630190 四项及 Platform Availability 44819617013 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.143-pinned-tab-close.md。
- 产品 `d5b629ea426395bf45942379b8eb4a3660027060` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证固定标签停靠、窄宽滚动、范围恢复、换行和焦点。专项 35/35，Flutter 1,668 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44814735539 四项及 Platform Availability 44814716139 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.142-pinned-tab-scroll.md。
- 产品 `de33306a06c5cec10ee815a508863dad5cea7ccd` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证固定标签紧凑 28、收缩 80、两侧命中、普通标签和独立固定行。普通按内容计宽的绝对差异见证据。专项 25/25，Flutter 1,667 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44810999031 四项及 Platform Availability 44810984769 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.141-pinned-tab-sizing.md。
- 产品 `19f79cf421c5a42e077e98c5a6485269059e9761` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证跨组多选复制、重复视图、共享文件及未命名文本、源组和目标活动项。专项 28/28，Flutter 1,665 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44806052076 四项及 Platform Availability 44806033831 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.140-tab-batch-copy.md。
- 产品 `b2e544b5dacbda5cb31e337ce39a64ecb626fe08` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证跨组多选的前后落点、重复文档、未保存内容、源组移空与焦点。专项 8/8，Flutter 1,664 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44801767785 四项及 Platform Availability 44801751972 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.139-tab-batch-cross-group.md。
- 产品 `8160d300a3099c5d80b4425bdbc125ed2d580c83` 已推草稿 PR #3。固定版、Windows 11 实机与 Linux Xvfb 验证同组多选相对顺序、前后落点、固定区与活动视图。专项 34/34，Flutter 1,662 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44796951850 四项及 Platform Availability 44796940311 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.138-tab-batch-reorder.md。
- 产品 `3207d3a4775f0c5044de9b53f5fa2c7b39867e5a` 已推草稿 PR #3。固定版、Windows 11 实机与 Linux Xvfb 验证组内双向循环、修饰键松开、取消、跨组重复文档和焦点。专项 83/83，Flutter 1,660 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44792092379 四项及 Platform Availability 44792079134 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.137-editor-mru.md。
- 产品 `c0c04ed8d4b9e3adeaaf777031d34b2f45aecca3` 已推草稿 PR #3。固定版、Windows 11 实机与 Linux Xvfb 验证组内 Ctrl 增减选择、最近活动回退、Shift 范围、关闭的选择范围以及批量取消和保存。专项 73/73，Flutter 1,659 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44787029079 四项及 Platform Availability 44787011636 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.136-tab-selection.md。
- 产品 `ecbc5fd0b2a3a1d87055ddce04c57801d937d45f` 已推草稿 PR #3。固定版、Windows 11 实机与 Linux Xvfb 验证单标签双视图、两侧文本一致、独立焦点和滚动、方向与分隔条、保留活动视图的合并及文件保存。专项 53/53，Flutter 1,656 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44781172968 四项及 Platform Availability 44781156916 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.135-split-in-group.md。
- 产品 `50caa0718335eeffd9a99875c9527064aec27f9a` 已推草稿 PR #3。固定版、Windows 11 实机和 Linux Xvfb 验证嵌套单轴及两轴扩展、220×70 最小尺寸、均分、同时隐藏两侧栏和视图身份。专项 71/71，Flutter 1,655 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44774272272 四项及 Platform Availability 44774255986 Windows 和同 SHA 44775806212 Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.134-editor-group-expansion.md。
- 产品 `99c8c0cd71d8c37cc5e09937554f9dc5d7c8d821` 已推草稿 PR #3。固定版、Windows 11 实机和 Linux Xvfb 检验锁定后的原文档复用、最近可用组回退、新建邻组和解锁路由。Windows 两次 Release 退出码 0，重启后活动锁组与文档列表一致。专项 38/38，Flutter 1,652 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44769214633 四项及 Platform Availability 44769197746 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.133-editor-group-lock.md。
- 产品 `cbc142c93f119f6ac4ccfb2df0f1cc97267a18b7` 已推草稿 PR #3。固定版、Windows 11 实机和 Linux Xvfb 已验证整组移动与复制、活动文档和视图身份、滚动恢复与实际保存。专项 61/61，Flutter 1,651 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44764891062 四项及 Platform Availability 44764880915 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.132-editor-group-transfer.md。
- 产品 `88d745b475ecfc353145dbbf73a76406e8cde6fd` 已推草稿 PR #3。固定版、Windows 11 实机和 Linux Xvfb 已验证嵌套两轴尺寸重置、最大化、原尺寸与焦点恢复，以及视图身份和布局持久化。专项 92/92，Flutter 1,649 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44759034934 四项及 Platform Availability 44759015365 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.131-editor-group-arrangement.md。
- 产品 `7b7061bc150281deb22b687fd7868e235fa18ca6` 已推草稿 PR #3。固定版、Windows 11 实机鼠标及 Linux Xvfb 已验证筛选批量全选或清除、隐藏条目保留、总计数和确认。分组专项 13/13，Flutter 1,648 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44754987137 四项及 Platform Availability 44754975228 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.130-quick-input-bulk-selection.md。
- 产品 `9713bfe7171b2f5565eea6d4610bac0370c3cfd5` 已推草稿 PR #3。固定版、Windows 11 实机及 Linux Xvfb 已验证分组双向跳转、环回、焦点与接受。过滤后按首尾回退，未构建组首正确滚入视口。专项 126/126，Flutter 1,646 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44750425700 四项及 Platform Availability 44750415925 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.129-quick-input-groups.md。
- 产品 `8b016160e8125931456dae77999ca94bc72a1da8` 已推草稿 PR #3。固定版、Windows 11 125% DPI 和 Linux Xvfb 对照响应式宽高、普通行 22 与 detail 行 44。小窗视口 560×340 调整为 493.52×233，高窗为 551.55×321。专项 124/124，Flutter 1,644 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44746980907 四项及 Platform Availability 44746970668 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.128-quick-input-density.md。
- 产品 `3e79a3bce0f1abe1e2d4243ff8dc217c7be63b7f` 已推草稿 PR #3。固定版与 Linux Xvfb 验证分页、首尾、输入焦点和接受。专项 123/123，Flutter 1,643 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44741974110 四项及 Platform Availability 44741963739 Windows/Linux 通过。Windows 11 125% DPI 的原生键位亦通过，macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.127-quick-input-page.md。
- Windows 11 build 26200、125% DPI 的真实桌面键位已验证。P05.123 Release 的 Ctrl+Shift+F8 与 P05.125 Release 的 Ctrl+Shift+A 均验证最新回退、旧行聚焦优先和仅执行首个主操作。默认键在同一进程内由真实 Narrator 状态门控，未启动与正常退出后均保留通知。两个进程均退出码 0。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.124-windows-notification-keys.md。
- 产品 `d84894e03d512b53e302510a3fd6d81ea7fdd37e` 已推草稿 PR #3。固定版与 Linux Xvfb 验证长列表滚动条显隐、8 像素宽度、按住越界拖动、滚轮和短列表。基线与修复版空闲帧相同。专项 151/151，Flutter 1,641 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44738453249 四项及 Platform Availability 44738442824 Windows/Linux 通过。Windows 11 125% DPI 的实际拖动、滚轮和短列表实机复验通过，macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.126-notification-scrollbar.md。
- 产品 `0befd12e9a8063f692aaacb13ec4be21b281634b` 已推草稿 PR #3。固定版开关条件与 Linux Xvfb 的真实 X11 键位通过，Windows Release 核对两次无屏幕阅读器状态。专项 154/154，Flutter 1,640 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44734835788 四项及 Platform Availability 44734825742 Windows/Linux 通过。Windows 实机自定义键、默认组合键与 Narrator 开关留在 P05.124，macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.125-notification-reader-shortcut.md。
- 产品 `9318a5fb7f433a368d678f40854c87f022f6510d` 已推草稿 PR #3。固定版 Windows 与 Alula Linux Xvfb 核对聚焦优先、最新回退与第一个操作。专项 148/148，Flutter 1,638 passed / 2 skipped，完整本地门禁通过。Windows Release 已构建、启动并通过命令服务调用，Windows 实机键位按 P05.124 继续验收。同一 SHA 的 PR CI 44729917962 四项及 Platform Availability 44729910176 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.123-notification-accept-primary.md。
- 产品 `e5f720cfd978e346f8bff22c5443cf6a73147136` 已推草稿 PR #3。固定版与 Windows 11 125% DPI Release 用 12 个来源复验配置菜单仅显示前十个、按稳定 ID 更新、更多进入完整选择器与全局勿扰。专项 114/114，Flutter 1,636 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44726959456 四项与 Platform Availability 44726947590 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.122-notification-filter-menu.md。
- 产品 `96a2ac6c34b1223454dad9137b0911a08e4f46f8` 已推草稿 PR #3。固定 Code-OSS 与 Windows 11 125% DPI Release 对照。三条通知中心总高 180→172，固定版 172.6。头部恢复 35，18 条通知列表视口恢复 400，工具栏顺序相符且滚轮可到达最旧条目。专项 113/113，Flutter 1,635 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44724309808 四项与 Platform Availability 44724302967 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.121-notification-density.md。
- 产品 `88911fc074decf58535ad35778d3987c06e3f1a3` 已推草稿 PR #3。固定版与 Windows 11 125% DPI Alula Release 复验两个规范命令、旧自定义键和旧历史迁移。清除时保留活动进度，勿扰时错误继续弹出。专项 155/155，Flutter 1,633 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44721822544 四项与 Platform Availability 44721816048 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.120-notification-commands.md。
- 产品 `2d497365eadeacbe310cd45ec9516de534134d1c` 已推草稿 PR #3。固定版与 Windows 11 125% DPI Alula Release 复验未读圆点、后台进度及完成状态、中心展开标记、勿扰与标题栏入口。专项 110/110，Flutter 1,630 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44719347201 四项与 Platform Availability 44719339108 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.119-notification-bell.md。
- 产品 `0e156e85010fcceae3c2cd262c3297227d968286` 已推草稿 PR #3。固定版与 Windows 11 125% DPI Alula Release 复验 toast 和中心主按钮在回调完成前收起原条目，显式保持可继续显示，异步失败同源回报。真实另存为和 journal 重试回归通过。专项 128/128，Flutter 1,629 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44716581302 四项及 Platform Availability 44716570972 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.118-notification-primary.md。
- 产品 `785b5e6a5990e4f8013df8c335142d8c1c235080` 已推草稿 PR #3。固定 Code-OSS 与 Windows 11 125% DPI Alula Release 对照验证通知行展开、折叠、键鼠和错过首个到期后仍保留。折叠后在后续到期收起，中心仍保留条目。专项 141/141，Flutter 1,624 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44713994088 四项及 Platform Availability 44713987929 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.117-notification-disclosure.md。
- 产品 `bcb3dfb57f41d0f0f4ac22223a2d8827f4e3dbe4` 已推草稿 PR #3。固定 Code-OSS 与 Windows 11 125% DPI Alula Release 验证 toast 聚焦命令、上/下、Home/End、PageUp/PageDown、边界、清除后焦点接续和最后一条移除后回到编辑器。Alula 获焦行显示主题描边并经原始像素扫描确认。专项 141/141，Flutter 1,620 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44711232580 四项及 Platform Availability 44711223066 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.116-toast-focus.md。
- 产品 `367dbdb2f83acd53c0ef129aad7ba07428e63251` 已推草稿 PR #3。固定 Code-OSS 与 Windows 11 125% DPI Alula Release 验证组合键打开通知中心、Escape 关闭及恢复编辑器焦点，核对查找与中心、toast 的关闭顺序。专项 144/144，Flutter 1,618 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44707226037 四项及 Platform Availability 44707218155 的 Windows 与 44709013464 的 Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.115-notification-keys.md。
- 产品 `d7d17bdadf5c38d2c846396b1e33f256425da0e1` 已推草稿 PR #3。固定版与 Windows 11 125% DPI Release 实机对照，中心打开时收起旧 toast、新条目直接留在中心且未读为零，关闭后无回放，后续只显示新发的一条。专项 90/90，Flutter 1,610 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44703684119 四项及 Platform Availability 44703675374 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.114-notification-lifecycle.md。
- 产品 `b45cb4a50ead9d98779a38334e33a97dcc1500c7` 已推草稿 PR #3。Windows 11 125% DPI 用编辑器查找输入验证可选 toast 抑制及关闭后恢复，常规与紧急通知照常显示，静默错误留在中心。专项 78/78，Flutter 1,607 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44700895664 四项及 Platform Availability 44700885939 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.113-notification-priority.md。
- 产品 `52748d9b84777f5204079932f53aa84d1fb5f87b` 已推草稿 PR #3。按稳定 ID 设置来源勿扰，固定命令 ID 和单条更多菜单可配置。Windows 11 125% DPI 对同名两来源验证只撤出选定来源普通 toast，已有和新错误保留，中心保留六条，重启恢复。专项 76/76，Flutter 1,605 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库、Dart analyze 通过。同一 SHA 的 PR CI 44697845569 四项及 Platform Availability 44697837635 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.112-notification-source-do-not-disturb.md。
- 产品 `519a826e13fca2db3e8d23f7ecc810c0c258ff20` 已推草稿 PR #3。Windows 11 125% DPI 对照固定 Code-OSS，开启勿扰收起中心和旧 toast，随后只有新错误弹出，中心保留五条样本，Alula 新进程从 journal 恢复勿扰并仅显示两条错误 toast。专项 71/71，完整 Flutter 1,602 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Flutter analyze 通过。同一 SHA 的 PR CI 44694591580 四项及 Platform Availability 44694584435 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.111-notification-do-not-disturb.md。
- 产品 `3ed5f8d244790a5b8db1e0de3ae161216eb2a23d` 已推草稿 PR #3。toast 右键与通知中心键盘菜单实机开启，Escape 关闭。组件层核对含中文、Emoji、CRLF 的原文写入、焦点恢复、Delete 不受影响。专项 69/69，完整 Flutter 1,600 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Flutter analyze 通过。同一 SHA 的 PR CI 44691943586 四项及 Platform Availability 44691935212 Windows/Linux 通过。macOS 实机验收暂缓。证据 docs/diagnostics/2026-11-20-p05/p05.110-notification-copy-text.md。
- 产品 `630f42bbd16e6749e24bd96ce8e019a7f6bdb046` 已推草稿 PR #3。toast 和通知中心共用绑定当前条目的次级操作菜单。Windows 11 125% DPI 实机记录两次选择各一次回调，Escape 取消无回调，Enter 能重开。菜单到期、撤出、错误和进度保护经专项 60/60 验证。完整 Flutter 1,598 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Flutter analyze 通过。同一 SHA 的 PR CI 44688759654 四项及 Platform Availability 44688750790 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.109-notification-secondary-actions.md。
- 产品 `a8ae00621f360db2e6acb0592f798642e09b5be4` 已推 PR #3。Windows 11 125% DPI 同样本对照：三处锚点侧距 8、顶或底距 36，toast 间距 4，外框宽 452 对照固定版 451.6，位置按钮 24 × 24。三种位置的铃铛打开中心、退出码 0。专项 48/48，完整 Flutter 1,595 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Flutter analyze 通过。同一 SHA 的 PR CI 44685832926 四项及 Platform Availability 44685826609 Windows/Linux 通过。中心总高差 7.4，留待中心密度复验；macOS 实机验收暂缓。证据 docs/diagnostics/2026-11-20-p05/p05.108-notification-modern-geometry.md。
- 产品 `9573dd41f5e299d62088f0014a89c0ec4c127a8e` 已推草稿 PR #3。通知 UI 和编辑器绘制定向 39/39，Dart analyze、Rust fmt、完整 bash init.sh 通过，Flutter 1,595 passed / 2 skipped。Windows 11 125% DPI 开着 Rust 编辑器时三种位置的铃铛均可打开中心，修复前共享画布覆盖标题栏。最终精确 SHA 的 PR CI 44683449380 四项及 Platform Availability 44683443277 Windows/Linux 通过。固定版几何差异由 P05.108 跟踪，macOS 实机验收暂缓。证据 docs/diagnostics/2026-11-20-p05/p05.107-notification-position.md。
- 独立 WSL 工作树 `/home/vegetable/.codex/worktrees/pr3-20261119`。推送前 fetch 并检查 PR 分支 `codex/vscode-parity-p05` 可快进。原 Windows 工作区包含既有未提交改动。
- 产品 `91488d11bb6464e9df3afa01d7ae0aef747cb222` 已推 PR #3。在同一 Windows 11 x64 桌面以 125% DPI 复拍固定 Code-OSS、Alula 基线和修复版。中心和 toast 共用宽度与右下锚点，最新 toast 在上，普通消息默认单行，展开状态跨两表面继承，来源与操作同行，进度条移到底部。可见填充宽度由 336.8 / 377.6 统一为 447.2 逻辑像素。通知与键位专项 104/104，本地全量 Flutter 1,591 passed / 2 skipped。精确 SHA 的 CI 44676516275 四项及 Platform Availability 44676509667 Windows/Linux 通过。采集时 macOS 托管 job 仍在 Flutter 测试。macOS 实机验收继续暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.106-notification-visual-parity.md。
- P05.105 收尾 `17d43c8` 的 CI 四项通过。[P05.105 收尾 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/44671559130)
- 跨窗焦点消息按既有约定仅包含窗口、组和修订序号。[P05.99 证据](docs/diagnostics/2026-11-19-p05/p05.99-auxiliary-focus-native-smoke-scope.md)

## Blockers / Limits

- #560 的源清单检查不能替代归档实测。Windows 混合大小写临时目录下的诊断测试差异另行跟踪。

- #447 的 macOS 桌面、ARM64 实机、同负载 Release 内存以及跨根复合调试引用运行待复验。

- #446 的 macOS 额外运行时元数据、原生桌面和同负载 Release 采样待复验。

- #445 的企业代理、macOS 桌面、ARM64 实机和同负载 Release 内存待复验。

- #444 的 macOS 桌面、ARM64 实机及同负载 Release 内存待复验。下一独立切片验证远程 schema 下载与缓存。

- #443 的 macOS 桌面、ARM64 实机、同负载 Release 内存和拾色器视觉对拍待复验。

- #442 的 macOS 桌面、ARM64 实机、同负载 Release 内存及完整 Sass 包链接组合待复验。

- #441 的 macOS 桌面、ARM64 实机、同负载 Release 内存和完整 lint 组合待复验。

- #440 的 macOS 桌面、ARM64 实机、同负载 Release 内存及完整 TypeScript 语义矩阵待复验。

- #439 的 macOS 桌面、ARM64 和同负载 Release 内存待复验。

- #438 的 macOS、ARM64 和同负载 Release 桌面采样待复验。自定义数据本次覆盖磁盘本地来源。

- #437 的旧 SDK 完整设置矩阵、macOS 桌面、ARM64 实机及同负载 Release 内存待复验。

- #436 的多光标自动闭合、macOS 桌面、ARM64 实机及同负载 Release 内存待复验。

- #435 的交互式额外目标、macOS 桌面、ARM64 实机及同负载 Release 内存待复验。

- #434 的跨卷移动、macOS 桌面、ARM64 实机及同负载 Release 内存待复验。

- #433 的 macOS 桌面、ARM64 实机、自定义 Unicode 排序组合及同负载 Release 内存待复验。

- #432 已验证 Windows x64 原生候选和工作台。macOS 和 ARM64 实机、旧工作区 SDK 的偏好矩阵、同负载 Release 内存待复验。

- #425 的 macOS 原生窗口和真实诊断服务的多根长期运行待复测。Windows 已核对双服务夹具和真实 CSS 服务的独立诊断统计。

- #424 的 macOS 原生窗口、触控板及同场景 Release 内存待复测。Windows 验证包括真实 CSS 服务和工作台夹具。

- #409 的 Windows 自动化使用真实模拟语言服务子进程。macOS 实机、触控板与实际服务器的文档样式待复验。

- #408 当前拒绝在多光标状态接受补全，普通输入继续可用。macOS 实机及实际语言服务器的命令组合待复验。

- #407 已完成 Windows x64 定向复测。macOS 实机与 Release 工作台的同场景开销待复验。

- #251 使用已启用的本地扩展声明及原生 TrueType/OpenType 字体。其他封装和损坏字形按默认目录回退。桌面原生复测覆盖 Windows。

- #250 的注册表取自固定版 Windows 桌面默认产品图标和内置视图。原生皮肤验证覆盖含本地图标字体的 Windows runner。

- #249 使用固定版内置文件图标目录。桌面原生取样覆盖 Windows。

- #248 验收 Explorer 根目录及普通目录。#247 的文件关联取样位于主窗口标签。

- #246 的原生逐词样式使用隔离的受控 LSP。内存复验另以真实 rust-analyzer 打开同一份小工作区。语义渲染沿现有版本化词元列表路径。

- #245 的产品语法范围是现有 Rust tree-sitter 捕获。验收夹具来自固定 Code-OSS 的 Rust TextMate grammar。

- #230 在声明式片段上验证档案选择与启用。扩展下载、安装、认证和执行扩展主机由 P13 跟踪。

- #199 三平台 US 默认键位目录和工作台变体已验证。Linux 与 macOS 物理键盘复验保留，布局变化和物理键映射见 #200。

- #196 的平台证据见验收记录。受限配置与外部文件规则分别由 #197、#198 跟踪。

- CFG-05 的 macOS 正向验收需要可部署并撤销管理描述文件的测试端。Windows 本地验证覆盖隔离 HKCU 路径。[平台复测记录](docs/diagnostics/2026-12-08-p07/parity-cfg-05-policy.md)

- FS-11 的 macOS 实机、原生窗口及网络卷覆盖仍待验收。[工作区另存验收记录](docs/diagnostics/2026-12-04-p06/fs-11-workspace-save-as.md)。

- FS-15 的 macOS 实机与网络卷未验收。文件监听超限与原生事件溢出恢复由 P06 后续覆盖。

- [#67 物理 Linux 显示验收](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/67) 等待接入实体显示器。已采集的 Linux 六态来自 WSL2 X11/Xvfb。[#68 Flutter X11 关闭告警](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/68) 绑定 Flutter 3.47.8 和上游 #197516。[补充复验](docs/diagnostics/2026-12-03-p05/issue-26-visual/closeout/README.md)

- P14 / feat-036 接续系统 URI 打开、确认、可信域与允许域持久化，并覆盖三个平台的真实系统行为。P05 已验证源编辑器焦点及本地 file URI 打开。

- P05.507 的多根工作区依赖 P06，其他语言服务提供程序的实测覆盖依赖 P08。macOS 实机输入保留验收。

- P05.502 的 Windows 全量一次 Open Recent 临时目录清理文件占用，复跑通过。macOS 原生交互和像素对照待验收。信任横幅与 ACC-02 由 P14 跟踪。

- P05.494 的正式排序配置归 P07，替代编辑器选择依赖 provider。macOS 实机和系统文件管理器可见选中效果见本项验收记录。
- P05.493 的平台覆盖与图谱分析范围见 [验收记录](docs/diagnostics/2026-12-02-p05/p05.493-editor-group-tab-combinations.md)。
- P05.492 的系统窗口缩放、跨显示器 DPI 热切换及 macOS 原生设备归 P15。图谱流程抽样和各平台验证见 [P05.492](docs/diagnostics/2026-12-02-p05/p05.492-layout-sash-recovery.md)。

- P05.491 的 macOS 实机待验证。标准面板作为现有落点，业务 provider 的归属见 [P05.491](docs/diagnostics/2026-12-02-p05/p05.491-view-container-matrix.md)。
- Issue #4 的 Windows 与 Linux 原生门禁已通过。Windows 全套基线原有测试失败，Linux 承担完整回归。macOS 实机验收继续依赖设备。Run 与 Terminal 各依赖 P11 和 P10。
需要 Windows 实测时先通知用户，再开启 Computer Use。实测结束后退出隔离窗口、结束 Computer Use 会话，并通知用户桌面可正常操作。

P05.184 的 macOS 托管原生 Quit 观察与 P05.182 第二轮相同，在 20 秒上限达到时 app 与 open 仍存活。P05.183 同一托管检查通过。

P05.181 的 macOS 托管首轮 Flutter 正则替换测试失败，Platform Availability 44981195018 第二轮三平台通过。

macOS 实机验收暂缓。固定版实机对照覆盖默认右下与深色样本。三种位置的 Windows 实机验证已完成。P05.108 已校准固定版本的三处锚点和 toast 间距。中心总高、标题栏按钮横向顺序仍有视觉差异。单条更多操作已通过本地、Windows 实机与托管验收。复制文本已通过本地、Windows 菜单与托管验证。全局请勿打扰已通过本地、Windows 固定版对照和托管验证。按来源请勿打扰已通过本地、Windows 实机与托管验证。显式通知优先级已通过本地、Windows 实机与托管验证。中心、toast 与未读生命周期已通过本地、Windows 固定版实机对照与托管验证。通知显隐命令与焦点恢复已通过本地、Windows 固定版实机对照与托管验证。toast 键盘焦点导航和可见描边已通过本地、Windows 固定版实机对照与托管验证。通知展开折叠与持留规则已通过本地、Windows 固定版实机对照与托管验证。通知主操作执行与收起已通过本地、Windows 固定版实机对照、Linux Xvfb 与托管验证。通知铃铛状态、后台进度与可见标记已通过本地、Windows 固定版实机对照、Linux Xvfb 与托管验证。清除全部和全局勿扰固定命令及兼容性已通过本地、Windows 固定版实机对照、Linux Xvfb 与托管验证。通知中心默认密度已通过本地、Windows 固定版实机对照、Linux Xvfb 与托管验证。通知中心勿扰配置菜单已通过本地、Windows 固定版实机对照、Linux Xvfb 与托管验证。P05.123 规范命令验证已完成。P05.125 默认无障碍组合键通过 Linux Xvfb 和 Windows Release 原生状态桥验证。P05.124 已在恢复输入后的 Windows 桌面验证自定义键位及 Narrator 默认键，P05.126 已在固定版、Linux Xvfb 和 Windows 实机验收滚动条。通知无障碍视图按 docs/11 ACC-02 归 P14。

## Files

- #560 涉及 `.github/workflows/{ci,release}.yml`、`tools/vscode-parity/offline-release-resources.py` 和 `app/assets/release_resources/catalog.json`。

- #444 涉及 JSON 原生服务、schema 文件监听、工作台语言入口和 ABI 104。夹具在 crates/editor-core/tests/p08_json_service.rs 和 app/test/parity_lng_14_json_workbench_test.dart。

- #443 涉及工作台格式器注册、样式配置与原生格式化和颜色协议，夹具在 app/test/parity_lng_13_cssedit_workbench_test.dart 和 crates/editor-core/tests/p08_stylesheet_service.rs。

- #409 涉及 `app/lib/workbench/editor_suggest_details.dart`、`app/lib/workbench/workbench_page.dart`、Rust/Dart 解析桥接及 [验收记录](docs/diagnostics/2026-12-12-p08/parity-lng-06-resolve.md)。

- #408 涉及 `app/lib/workbench/editor_completion_edit.dart`、`app/lib/workbench/workbench_page.dart`、Rust/Dart 补全桥接与 [验证记录](docs/diagnostics/2026-12-12-p08/parity-lng-06-apply.md)。

- #407 涉及 `app/lib/workbench/editor_suggest_words.dart`、`app/lib/workbench/editor_suggest.dart`、`app/lib/workbench/workbench_page.dart` 与 [工作台验收记录](docs/diagnostics/2026-12-12-p08/parity-lng-06-words.md)。

- #251 的本地资源和字形回退在 `app/lib/workbench/product_icon_theme.dart`、`app/lib/workbench/product_icon_glyph_coverage.dart`，扩展扫描在 `app/lib/workbench/profile_extension_inventory.dart`，选择器在 `app/lib/workbench/workbench_page.dart`。

- #250 的产品图标解析位于 `app/lib/workbench/product_icons.dart`，固定注册表和字体由 `tools/vscode-parity/generate-product-icons.mjs` 校验。原生复测入口为 `app/integration_test/default_product_icons_desktop_test.dart`。

- #249 的命令和设置写入位于 `app/lib/workbench/workbench_page.dart`，资源行复用 `app/lib/workbench/editor_tab_file_icon.dart`，辅助窗口由 `app/lib/workbench/auxiliary_window.dart` 同步。原生多窗夹具为 `app/tool/parity_thm_07_auxiliary_file_icons.dart`。

- #248 的目录选择器位于 `app/lib/workbench/editor_tab_file_icon.dart`，Explorer 行在 `app/lib/workbench/workbench_page.dart`，对拍夹具为 `app/test/fixtures/folder_icon_themes.json`。

- #247 的文件图标解析和标签入口位于 `app/lib/workbench/editor_tab_file_icon.dart`，随附资源和 CSS 夹具由 `tools/vscode-parity/generate-file-icon-themes.mjs` 生成。

- #246 的语义主题规则在 `app/lib/workbench/semantic_token_theme.dart`，固定版默认探测规则由 `tools/vscode-parity/generate-semantic-token-fixture.mjs` 生成。

- #245 的语法 scope 栈由 `crates/editor-lang/src/lib.rs` 产生，`app/lib/workbench/textmate_theme.dart` 解析并向编辑器与小地图提供样式。夹具由 `tools/vscode-parity/generate-textmate-scope-fixture.mjs` 生成。

- #244 的颜色定制解析位于 `app/lib/workbench/workbench_color_customizations.dart`，缺省注册表由 `tools/vscode-parity/generate-color-themes.mjs` 生成。
- #243 的高对比优先级在 `app/lib/workbench/workbench_page.dart`，macOS AppKit 订阅在 `app/macos/Runner/MainFlutterWindow.swift`。
- #242 的主题配置快照位于 `app/lib/workbench/color_theme_settings.dart`，工作台消费平台亮度，Windows 原生测试入口为 `app/integration_test/system_color_theme_windows_test.dart`。
- #241 的分组和主题条目位于 `app/lib/workbench/color_theme_picker.dart`，预览和写入接入 `app/lib/workbench/workbench_page.dart`。
- #240 的共享编辑区配色位于 `app/lib/workbench/editor_presentation.dart`，辅助窗口主题接收位于 `app/lib/workbench/auxiliary_window.dart`，实际多窗口采样入口为 `app/tool/parity_thm_01_auxiliary_editor_colors.dart`。
- #239 的颜色读取与生成结果位于 `app/lib/workbench/workbench_colors.dart` 和 `workbench_color_values.g.dart`，采样入口为 `app/integration_test/parity_thm_01_workbench_colors_desktop_test.dart`。
- #238 的颜色主题查询和继承位于 `app/lib/workbench/bundled_color_themes.dart`，资源位于 `app/assets/bundled_color_themes/`，生成和固定版探针位于 `tools/vscode-parity/`。

- #237 的 GitHub CLI 会话、权限和创建在 `app/lib/workbench/profile_gist_export.dart`，确认与链接显示在 `profile_gist_export_dialog.dart`，本地预览入口沿用 `profile_export_dialog.dart`。

- #236 的分享标识解析、首文件和 HTTP 错误在 `app/lib/workbench/profile_gist_import.dart`，读取复用 `profile_url_request.dart`。真实 GitHub 可选测试位于 `app/test/parity_cfg_16_profile_gist_request_test.dart`。

- #235 的 URL 读取在 `app/lib/workbench/profile_url_request.dart`，页内输入在 `profile_url_import_picker.dart`，预览复用 `profile_import_dialog.dart`。固定版探针位于 `tools/vscode-parity/parity-cfg-16-pinned-profile-url.mjs`。

- #234 的导入日志和恢复在 `app/lib/workbench/profile_import_files.dart` 与 `user_data_profile_store.dart`，阶段在 `profile_import_progress.dart` 与 `profile_import_dialog.dart`，真实中断复验在 `app/test/parity_cfg_16_profile_import_recovery_test.dart`。

- #233 的解析和资源预览在 `app/lib/workbench/code_profile_import.dart` 与 `profile_import_dialog.dart`，事务在 `user_data_profile_store.dart` 与 `profile_import_files.dart`，固定版样本生成位于 `tools/vscode-parity/parity-cfg-16-pinned-profile-export.mjs`。

- #232 的导出格式位于 `app/lib/workbench/code_profile_export.dart`，界面位于 `profile_export_dialog.dart`，固定版读回探针为 `tools/vscode-parity/parity-cfg-16-profile-reader.mjs`。

- #231 的复制事务在 `app/lib/workbench/user_data_profile_store.dart`，预览在 `user_data_profiles_editor.dart`，验收在 `app/test/parity_cfg_14_profile_copy_test.dart`。

- #230 的扩展清单、范围与启用状态位于 `app/lib/workbench/profile_extension_*.dart`、`profile_extensions_editor.dart` 和 `user_data_profile_store.dart`。片段选择器在 `workbench_page.dart` 读取当前档案，专项用例位于 `app/test/parity_cfg_15_profile_extensions_test.dart`。

- #195 的存储与判定位于 `app/lib/workbench/workspace_trust.dart`，Alula 专项位于 `app/test/parity_cfg_17_workspace_trust_test.dart`，固定参考探针位于 `tools/vscode-parity/parity-cfg-17-workspace-trust.mjs`。

- FS-11 的工作区文件读取位于 `app/lib/workbench/workspace_file.dart`，共享夹具位于 `tools/vscode-parity/fixtures/fs-11/`，工作台回归位于 `app/test/parity_fs_11_test.dart`。

- P05.502 的搜索服务、共享工作台和专项测试见 Current Objective 与[验收记录](docs/diagnostics/2026-12-03-p05/p05.502-notification-progress.md)。

- docs/diagnostics/2026-12-02-p05/p05.494-open-editors-row-group-menus.md
- app/lib/workbench/workbench_page.dart
- app/test/open_editors_view_test.dart
- P05.493 涉及 `app/lib/workbench/workbench_page.dart` 和 `app/test/workbench_directional_editor_group_focus_test.dart`。 [验收记录](docs/diagnostics/2026-12-02-p05/p05.493-editor-group-tab-combinations.md)。

- P05.492 涉及 `layout_grid.dart`、`layout_model.dart`、`layout_controller.dart`、`panel_alignment.dart`、`workbench_page.dart` 和布局、Zen 测试。 [验收证据](docs/diagnostics/2026-12-02-p05/p05.492-layout-sash-recovery.md)。

- P05.491 涉及 app/lib/workbench/sidebar_view_locations.dart、app/lib/workbench/workbench_page.dart 和 app/test/view_container_matrix_test.dart。 [验收证据](docs/diagnostics/2026-12-02-p05/p05.491-view-container-matrix.md)。
- `app/lib/workbench/workbench_page.dart`、`app/lib/workbench/title_bar.dart`、`app/lib/workbench/keybindings.dart` 和 [P05.490 原生回执](docs/diagnostics/2026-12-02-p05/p05.490-native.json)。

[P05.359 本地链接悬停提示与直接打开](docs/diagnostics/2026-11-28-p05/p05.359-link-hint.md)。
[P05.360 本地文件链接行列与区间定位](docs/diagnostics/2026-11-28-p05/p05.360-file-link-location.md)。
[P05.361 真实空行后的诊断详情占位](docs/diagnostics/2026-11-28-p05/p05.361-diagnostic-empty-separator.md)。
[P05.362 相对文件 URI 源目录解析](docs/diagnostics/2026-11-28-p05/p05.362-relative-file-link.md)。
[P05.363 同窗纵向锁定滚动位移](docs/diagnostics/2026-11-28-p05/p05.363-locked-scroll-origin.md)。
[P05.364 同窗横向锁定滚动位移](docs/diagnostics/2026-11-28-p05/p05.364-locked-scroll-horizontal.md)。
[P05.365 同窗 Hold 锁定滚动](docs/diagnostics/2026-11-28-p05/p05.365-locked-scroll-hold.md)。
[P05.366 长文件行号与正文对齐](docs/diagnostics/2026-11-28-p05/p05.366-long-gutter-alignment.md)。
[P05.367 同窗滚动锁定状态栏入口](docs/diagnostics/2026-11-28-p05/p05.367-lock-scroll-status.md)。
[P05.368 辅助窗口滚动锁定状态与切换命令](docs/diagnostics/2026-11-28-p05/p05.368-auxiliary-lock-status.md)。
[P05.369 主辅窗口横纵滚动锁定](docs/diagnostics/2026-11-28-p05/p05.369-cross-window-scroll.md)。
[P05.370 辅助窗口 Hold 锁定滚动键位](docs/diagnostics/2026-11-28-p05/p05.370-auxiliary-scroll-hold.md)。
[P05.371 切窗后抑制 Hold 键自动重触发](docs/diagnostics/2026-11-28-p05/p05.371-cross-window-hold-repeat.md)。
[P05.372 主窗关闭前收尾已打开的辅助窗](docs/diagnostics/2026-11-28-p05/p05.372-main-close-with-auxiliary.md)。
[P05.373 滚动锁定状态栏固定版对照](docs/diagnostics/2026-11-28-p05/p05.373-locked-scroll-visual.md)。
[P05.374 模态编辑单次提交与未保存关闭](docs/diagnostics/2026-11-28-p05/p05.374-dirty-modal-close.md)。
[P05.375 主窗退出保存模态草稿供恢复](docs/diagnostics/2026-11-28-p05/p05.375-modal-window-recovery.md)。
[P05.376 Zen 原生全屏与窗口生命周期](docs/diagnostics/2026-11-28-p05/p05.376-native-zen.md)。
[P05.377 Zen 双 Escape 退出与焦点](docs/diagnostics/2026-11-28-p05/p05.377-zen-escape.md)。
[P05.378 Zen 四个布局区域独立恢复](docs/diagnostics/2026-11-28-p05/p05.378-zen-layout.md)。
[P05.379 Zen 普通文本编辑器行号](docs/diagnostics/2026-11-28-p05/p05.379-zen-line-numbers.md)。
[P05.380 默认命令面板位置](docs/diagnostics/2026-11-28-p05/p05.380-zen-command-palette.md)。
[P05.381 Zen 默认标题栏与命令中心](docs/diagnostics/2026-11-28-p05/p05.381-zen-titlebar.md)。
[P05.382 默认编辑器组拆分工具条](docs/diagnostics/2026-11-28-p05/p05.382-group-split-toolbar.md)。
[P05.383 编辑器组更多操作中的打开与关闭](docs/diagnostics/2026-11-28-p05/p05.383-group-more-actions.md)。
[P05.384 编辑器组更多操作中的锁定与最大化](docs/diagnostics/2026-11-28-p05/p05.384-group-menu-state.md)。
[P05.385 默认 Zen 居中宽度与编辑器列](docs/diagnostics/2026-11-28-p05/p05.385-zen-centered-layout.md)。
[P05.386 自绘标题栏命令中心与文件搜索](docs/diagnostics/2026-11-28-p05/p05.386-command-center.md)。
[P05.387 工作区独立居中布局](docs/diagnostics/2026-11-28-p05/p05.387-centered-layout.md)。
[P05.388 居中编辑区边距分隔线](docs/diagnostics/2026-11-29-p05/p05.388-centered-margin-sashes.md)。
[P05.389 命令中心初始快速访问模式](docs/diagnostics/2026-11-29-p05/p05.389-command-center-help.md)。
[P05.390 快速访问弹出位置](docs/diagnostics/2026-11-29-p05/p05.390-quick-access-placement.md)。
[P05.391 位置跳转接入导航历史](docs/diagnostics/2026-11-29-p05/p05.391-position-navigation-history.md)。
[P05.392 标题栏导航历史按钮](docs/diagnostics/2026-11-29-p05/p05.392-title-navigation-controls.md)。
[P05.393 标题栏三区域可见性按钮](docs/diagnostics/2026-11-29-p05/p05.393-title-layout-controls.md)。
[P05.394 通用面板显隐焦点](docs/diagnostics/2026-11-29-p05/p05.394-panel-toggle-focus.md)。
[P05.395 通用面板规范命令](docs/diagnostics/2026-11-29-p05/p05.395-panel-command-alias.md)。
[P05.396 自定义布局可见性选择器](docs/diagnostics/2026-11-29-p05/p05.396-customize-layout-visibility.md)。
[P05.397 标题栏直达自定义布局](docs/diagnostics/2026-11-29-p05/p05.397-customize-layout-titlebar.md)。
[P05.398 自定义布局主侧栏位置](docs/diagnostics/2026-11-29-p05/p05.398-customize-sidebar-position.md)。
[P05.399 自定义布局面板对齐](docs/diagnostics/2026-11-29-p05/p05.399-customize-panel-alignment.md)。
[P05.400 自定义布局模式](docs/diagnostics/2026-11-29-p05/p05.400-customize-modes.md)。
[P05.401 自定义布局快速输入位置](docs/diagnostics/2026-11-29-p05/p05.401-customize-quick-input-position.md)。
[P05.402 自定义布局活动栏显隐](docs/diagnostics/2026-11-29-p05/p05.402-activity-bar-visibility.md)。
[P05.403 状态栏显隐](docs/diagnostics/2026-11-29-p05/p05.403-status-bar-visibility.md)。
[P05.404 菜单栏及紧凑应用菜单](docs/diagnostics/2026-11-29-p05/p05.404-menu-bar-visibility.md)。
[P05.405 主窗布局密度与栏尺寸](docs/diagnostics/2026-11-29-p05/p05.405-layout-density.md)。
[P05.406 自定义布局恢复默认](docs/diagnostics/2026-11-29-p05/p05.406-restore-layout-defaults.md)。
[P05.407 紧凑分隔缝和拖曳方向](docs/diagnostics/2026-11-29-p05/p05.407-compact-shell-spacing.md)。
[P05.408 主窗底部间距与密度](docs/diagnostics/2026-11-29-p05/p05.408-bottom-gutter.md)。
[P05.409 主窗两侧间距与活动栏](docs/diagnostics/2026-11-29-p05/p05.409-side-gutter.md)。
[P05.410 横向居中面板最大化范围](docs/diagnostics/2026-11-29-p05/p05.410-horizontal-panel-max.md)。
[P05.411 纵向面板与编辑区的停靠顺序](docs/diagnostics/2026-11-29-p05/p05.411-vertical-panel-docking.md)。
[P05.412 纵向面板最大化范围](docs/diagnostics/2026-11-29-p05/p05.412-vertical-panel-max.md)。
[P05.413 活动栏焦点命令](docs/diagnostics/2026-11-29-p05/p05.413-focus-activity-bar.md)。
[P05.414 水平活动栏与主侧栏折叠](docs/diagnostics/2026-11-29-p05/p05.414-horizontal-activity-visibility.md)。
[P05.415 主侧栏焦点命令](docs/diagnostics/2026-11-29-p05/p05.415-focus-primary-sidebar.md)。
[P05.416 当前面板焦点命令](docs/diagnostics/2026-11-29-p05/p05.416-focus-panel.md)。
[P05.417 次侧栏焦点命令](docs/diagnostics/2026-11-29-p05/p05.417-focus-secondary-sidebar.md)。
[P05.418 状态栏键盘焦点](docs/diagnostics/2026-11-29-p05/p05.418-focus-status-bar.md)。
[P05.419 主窗区域循环焦点](docs/diagnostics/2026-11-29-p05/p05.419-main-workbench-focus-cycle.md)。
[P05.420 快速输入区域切换](docs/diagnostics/2026-11-29-p05/p05.420-quick-input-focus-cycle.md)。
[P05.421 辅助窗区域循环焦点](docs/diagnostics/2026-11-29-p05/p05.421-auxiliary-focus-cycle.md)。
[P05.422 辅助窗命令面板焦点](docs/diagnostics/2026-11-29-p05/p05.422-auxiliary-palette-focus.md)。
[P05.423 显式隐藏工作台区域](docs/diagnostics/2026-11-29-p05/p05.423-close-layout-regions.md)。
[P05.424 面板与次侧栏循环视图](docs/diagnostics/2026-11-29-p05/p05.424-cycle-composite-views.md)。
[P05.425 重置聚焦视图位置](docs/diagnostics/2026-11-29-p05/p05.425-reset-focused-view.md)。
[P05.426 编辑器区域显隐](docs/diagnostics/2026-11-29-p05/p05.426-editor-area-visibility.md)。
[P05.427 顶部非居中编辑器显隐恢复](docs/diagnostics/2026-11-29-p05/p05.427-top-editor-area-visibility.md)。
[P05.428 固定标签独立行规范命令](docs/diagnostics/2026-11-30-p05/p05.428-separate-pinned-tabs.md)。
[P05.429 三种标签显示模式规范命令](docs/diagnostics/2026-11-30-p05/p05.429-editor-tab-mode-commands.md)。
[P05.430 禅模式独立标签显示](docs/diagnostics/2026-11-30-p05/p05.430-zen-editor-tab-modes.md)。
[P05.431 禅模式通知静默与恢复](docs/diagnostics/2026-11-30-p05/p05.431-zen-notification-silence.md)。
[P05.432 通知锚点随状态栏显隐](docs/diagnostics/2026-11-30-p05/p05.432-notification-statusbar-anchors.md)。
[P05.433 主侧栏显隐规范命令](docs/diagnostics/2026-11-30-p05/p05.433-primary-sidebar-toggle.md)。
[P05.434 编辑器高度命令](docs/diagnostics/2026-11-30-p05/p05.434-editor-height-commands.md)。
[P05.435 编辑器宽度命令](docs/diagnostics/2026-11-30-p05/p05.435-editor-width-commands.md)。
[P05.436 当前视图尺寸命令](docs/diagnostics/2026-11-30-p05/p05.436-current-view-size-commands.md)。
[P05.437 活动编辑器组焦点命令](docs/diagnostics/2026-11-30-p05/p05.437-active-editor-group-focus.md)。
[P05.438 四向编辑器组焦点命令](docs/diagnostics/2026-11-30-p05/p05.438-directional-editor-group-focus.md)。
[P05.439 首尾编辑器组焦点命令](docs/diagnostics/2026-11-30-p05/p05.439-edge-editor-group-focus.md)。
[P05.440 前后编辑器组焦点命令](docs/diagnostics/2026-11-30-p05/p05.440-cycle-editor-group-focus.md)。
[P05.441 主窗四向新建空编辑器组](docs/diagnostics/2026-11-30-p05/p05.441-new-editor-group.md)。
[P05.442 编号编辑器组聚焦及主窗顺序建组](docs/diagnostics/2026-11-30-p05/p05.442-numbered-editor-group.md)。
[P05.443 矮编辑器组正文视口](docs/diagnostics/2026-11-30-p05/p05.443-short-editor-viewport.md)。
[P05.444 默认单行多标签标题高度](docs/diagnostics/2026-11-30-p05/p05.444-default-tab-header.md)。
[P05.445 大纲聚焦命令](docs/diagnostics/2026-11-30-p05/p05.445-outline-focus.md)。
[P05.446 大纲折叠全部与展开全部](docs/diagnostics/2026-11-30-p05/p05.446-outline-tree-actions.md)。
[P05.447 大纲排序和工作区恢复](docs/diagnostics/2026-11-30-p05/p05.447-outline-settings.md)。
[P05.448 大纲跟随光标与符号揭示](docs/diagnostics/2026-11-30-p05/p05.448-outline-follow-cursor.md)。
[P05.449 大纲树内查找与筛选模式](docs/diagnostics/2026-11-30-p05/p05.449-outline-find.md)。
[P05.450 大纲树键盘导航与定位](docs/diagnostics/2026-11-30-p05/p05.450-outline-keyboard.md)。
[P05.451 大纲查找栏与结果树焦点交接](docs/diagnostics/2026-11-30-p05/p05.451-outline-find-focus.md)。
[P05.452 大纲查找历史](docs/diagnostics/2026-11-30-p05/p05.452-outline-find-history.md)。
[P05.453 大纲树分页导航](docs/diagnostics/2026-11-30-p05/p05.453-outline-page-navigation.md)。
[P05.454 大纲树键入定位](docs/diagnostics/2026-11-30-p05/p05.454-outline-type-navigation.md)。
[P05.455 大纲树滚动固定祖先](docs/diagnostics/2026-11-30-p05/p05.455-outline-sticky-scroll.md)。
[P05.456 大纲单击选择与定位](docs/diagnostics/2026-11-30-p05/p05.456-outline-pointer-reveal.md)。
[P05.457 大纲双击选择符号范围](docs/diagnostics/2026-11-30-p05/p05.457-outline-double-reveal.md)。
[P05.458 大纲默认单行密度](docs/diagnostics/2026-11-30-p05/p05.458-outline-default-row-density.md)。
[P05.459 大纲层级缩进与行首折叠](docs/diagnostics/2026-11-30-p05/p05.459-outline-indent-and-toggle.md)。
[P05.460 大纲默认分支引导线](docs/diagnostics/2026-11-30-p05/p05.460-outline-indent-guides.md)。
[P05.461 大纲默认符号类型图标](docs/diagnostics/2026-11-30-p05/p05.461-outline-symbol-icons.md)。
[P05.462 大纲默认诊断标记](docs/diagnostics/2026-11-30-p05/p05.462-outline-problems.md)。
[P05.463 大纲默认行焦点和选中](docs/diagnostics/2026-12-01-p05/p05.463-outline-row-focus.md)。
[P05.464 大纲默认行留白和圆角](docs/diagnostics/2026-12-01-p05/p05.464-outline-row-surface.md)。
[P05.465 大纲普通行默认悬停配色](docs/diagnostics/2026-12-01-p05/p05.465-outline-row-hover.md)。
[P05.466 大纲符号名称与类型提示](docs/diagnostics/2026-12-01-p05/p05.466-outline-symbol-tooltip.md)。
[P05.467 大纲标签提示鼠标锚定](docs/diagnostics/2026-12-01-p05/p05.467-outline-tooltip-anchor.md)。
[P05.468 帮助菜单与欢迎页规范命令](docs/diagnostics/2026-12-01-p05/p05.468-welcome-route.md)。
[P05.469 Welcome 与引导常规编辑器标签](docs/diagnostics/2026-12-01-p05/p05.469-welcome-editor-tab.md)。
[P05.470 Welcome 跨组打开与四向拆分](docs/diagnostics/2026-12-01-p05/p05.470-welcome-group-routing.md)。
[P05.471 打开的编辑器列出 Welcome 与引导](docs/diagnostics/2026-12-01-p05/p05.471-welcome-open-editors.md)。
[P05.472 打开的编辑器聚焦与键盘导航](docs/diagnostics/2026-12-01-p05/p05.472-open-editors-keyboard.md)。
[P05.473 打开的编辑器按视口翻页](docs/diagnostics/2026-12-01-p05/p05.473-open-editors-page-nav.md)。
[P05.474 打开的编辑器复制相对路径](docs/diagnostics/2026-12-01-p05/p05.474-open-editors-relative-path.md)。
[P05.475 打开的编辑器复制路径键位](docs/diagnostics/2026-12-01-p05/p05.475-open-editors-path-keys.md)。
[P05.476 活动编辑器路径命令](docs/diagnostics/2026-12-01-p05/p05.476-active-file-path.md)。
[P05.477 活动文件绝对路径组合键](docs/diagnostics/2026-12-01-p05/p05.477-active-path-chord.md)。
[P05.478 打开的编辑器多选复制路径](docs/diagnostics/2026-12-01-p05/p05.478-open-editors-multi-selection.md)。
[P05.479 打开的编辑器行菜单关闭](docs/diagnostics/2026-12-01-p05/p05.479-open-editors-multi-close.md)。
[P05.480 打开的编辑器行菜单按组关闭](docs/diagnostics/2026-12-01-p05/p05.480-open-editors-group-row-close.md)。
[P05.481 打开的编辑器行菜单保存已有文件](docs/diagnostics/2026-12-01-p05/p05.481-open-editors-row-save.md)。
[P05.482 打开的编辑器未命名行保存](docs/diagnostics/2026-12-01-p05/p05.482-open-editors-untitled-save.md)。
[P05.483 打开的编辑器列表保存快捷键](docs/diagnostics/2026-12-01-p05/p05.483-open-editors-save-keys.md)。
[P05.484 保存命令规范标识](docs/diagnostics/2026-12-01-p05/p05.484-canonical-save-command.md)。
[P05.485 主窗全部保存](docs/diagnostics/2026-12-01-p05/p05.485-save-all.md)。
[P05.486 组内全部保存](docs/diagnostics/2026-12-01-p05/p05.486-group-save-all.md)。
[P05.487 保存所有文件](docs/diagnostics/2026-12-01-p05/p05.487-save-files.md)。
[P05.488 另存为规范标识](docs/diagnostics/2026-12-01-p05/p05.488-canonical-save-as.md)。
[P05.489 打开的编辑器多选另存为](docs/diagnostics/2026-12-01-p05/p05.489-open-editors-save-as.md)。
[P05.358 本地链接修饰键悬停反馈](docs/diagnostics/2026-11-28-p05/p05.358-link-hover.md)。
[P05.357 本地链接修饰键点击与侧开](docs/diagnostics/2026-11-28-p05/p05.357-link-pointer.md)。
[P05.356 光标下本地文件链接](docs/diagnostics/2026-11-28-p05/p05.356-local-file-link.md)。
[P05.355 隐藏面板后的键盘焦点](docs/diagnostics/2026-11-28-p05/p05.355-panel-keyboard-focus.md)。
[P05.354 窄窗标题栏控件可用性](docs/diagnostics/2026-11-28-p05/p05.354-narrow-titlebar.md)。
[P05.353 通用面板与状态栏同步](docs/diagnostics/2026-11-28-p05/p05.353-panel-status-sync.md)。
[P05.352 空闲工作区诊断自动刷新](docs/diagnostics/2026-11-28-p05/p05.352-problems-idle-publications.md)。
[P05.351 中间空行与后续非缩进代码的诊断详情](docs/diagnostics/2026-11-27-p05/p05.351-diagnostic-interior-whitespace.md)。
[P05.350 中间空行与后续缩进代码的诊断详情](docs/diagnostics/2026-11-27-p05/p05.350-diagnostic-interior-blank.md)。
[P05.349 最后换行符前的诊断详情](docs/diagnostics/2026-11-27-p05/p05.349-diagnostic-trailing-break.md)。
[P05.348 Problems 最后编辑器关闭后的诊断](docs/diagnostics/2026-11-27-p05/p05.348-problems-last-editor.md)。
[P05.347 Problems 未打开文件组折叠](docs/diagnostics/2026-11-27-p05/p05.347-problems-unopened-groups.md)。
[P05.346 Problems 打开未打开文件的诊断](docs/diagnostics/2026-11-27-p05/p05.346-problems-open-unopened.md)。
[P05.345 Problems 未打开文件诊断列表](docs/diagnostics/2026-11-27-p05/p05.345-problems-unopened-list.md)。
[P05.344 Problems 诊断资源 URI 标识](docs/diagnostics/2026-11-27-p05/p05.344-problems-resource-identity.md)。
[P05.343 Problems 未打开文件诊断统计](docs/diagnostics/2026-11-27-p05/p05.343-problems-workspace-summary.md)。
[P05.342 未打开文件诊断分页快照传输](docs/diagnostics/2026-11-27-p05/p05.342-problems-snapshot-transport.md)。
[P05.341 工作区诊断序号与总数](docs/diagnostics/2026-11-27-p05/p05.341-diagnostic-workspace-count.md)。
[P05.340 F8 打开未打开文件的诊断](docs/diagnostics/2026-11-27-p05/p05.340-diagnostic-open-navigation.md)。
[P05.339 未打开文件诊断候选传输](docs/diagnostics/2026-11-27-p05/p05.339-diagnostic-unopened-transport.md)。
[P05.338 锚点内诊断范围变化](docs/diagnostics/2026-11-27-p05/p05.338-diagnostic-anchor-refresh.md)。
[P05.337 文件最后一行诊断占位](docs/diagnostics/2026-11-27-p05/p05.337-diagnostic-terminal.md)。
[P05.336 诊断详情原位更新与过期](docs/diagnostics/2026-11-27-p05/p05.336-diagnostic-refresh.md)。
[P05.335 诊断详情占位高度](docs/diagnostics/2026-11-27-p05/p05.335-diagnostic-inline-height.md)。
[P05.334 诊断详情后续行 Tab 缩进](docs/diagnostics/2026-11-27-p05/p05.334-diagnostic-inline-tabs.md)。
[P05.333 诊断详情编辑器行内占位](docs/diagnostics/2026-11-27-p05/p05.333-diagnostic-inline-space.md)。
[P05.332 诊断详情标记锚点](docs/diagnostics/2026-11-27-p05/p05.332-diagnostic-navigation-anchor.md)。
[P05.331 编辑器内诊断导航详情](docs/diagnostics/2026-11-27-p05/p05.331-diagnostic-navigation-detail.md)。
[P05.330 Problems 显示与切换命令](docs/diagnostics/2026-11-27-p05/p05.330-problems-tab-keyboard-menu.md)。
[P05.329 Problems 显示与切换命令](docs/diagnostics/2026-11-27-p05/p05.329-problems-badge-visibility.md)。
[P05.328 Problems 显示与切换命令](docs/diagnostics/2026-11-27-p05/p05.328-problems-title-badge.md)。
[P05.327 Problems 显示与切换命令](docs/diagnostics/2026-11-27-p05/p05.327-problems-status-counts.md)。
[P05.326 Problems 显示与切换命令](docs/diagnostics/2026-11-27-p05/p05.326-problems-visibility-commands.md)。
[P05.325 Problems 清除筛选文本命令](docs/diagnostics/2026-11-27-p05/p05.325-problems-clear-filter-text.md)。
[P05.324 Problems 全局消息行显示命令](docs/diagnostics/2026-11-27-p05/p05.324-problems-global-message-lines.md)。
[P05.323 Problems 折叠全部命令](docs/diagnostics/2026-11-27-p05/p05.323-problems-collapse-all-command.md)。
[P05.322 Problems 筛选选项命令](docs/diagnostics/2026-11-27-p05/p05.322-problems-filter-option-commands.md)。
[P05.321 Problems 树表模式命令](docs/diagnostics/2026-11-27-p05/p05.321-problems-view-mode-commands.md)。
[P05.320 Problems 诊断悬停状态](docs/diagnostics/2026-11-27-p05/p05.320-problems-diagnostic-hover.md)。
[P05.319 Problems 结果筛选匹配高亮](docs/diagnostics/2026-11-27-p05/p05.319-problems-match-highlights.md)。
[P05.318 Problems 树诊断消息行显示切换](docs/diagnostics/2026-11-27-p05/p05.318-problems-message-lines.md)。
[P05.317 Problems 树与表格视觉对照](docs/diagnostics/2026-11-27-p05/p05.317-problems-row-density.md)。
[P05.316 Problems 结果区键入聚焦筛选](docs/diagnostics/2026-11-27-p05/p05.316-problems-type-to-filter.md)。
[P05.315 Problems 筛选框进入结果区的焦点目标](docs/diagnostics/2026-11-27-p05/p05.315-problems-filter-entry.md)。
[P05.314 Problems 树鼠标单击预览与双击打开](docs/diagnostics/2026-11-27-p05/p05.314-problems-tree-mouse-preview.md)。
[P05.313 Problems 树键盘诊断预览与保留焦点](docs/diagnostics/2026-11-27-p05/p05.313-problems-tree-keyboard-preview.md)。
[P05.312 Problems 树单选跟随普通键盘焦点](docs/diagnostics/2026-11-27-p05/p05.312-problems-tree-selection-navigation.md)。
[P05.311 Problems 树 Escape 选择与焦点恢复](docs/diagnostics/2026-11-27-p05/p05.311-problems-tree-escape.md)。
[P05.310 Problems 树键盘全选与范围调整](docs/diagnostics/2026-11-27-p05/p05.310-problems-tree-keyboard-selection.md)。
[P05.309 Problems 树诊断行追加选择与范围选择](docs/diagnostics/2026-11-26-p05/p05.309-problems-tree-selection.md)。
[P05.308 Problems 树上下文菜单与文件组复制](docs/diagnostics/2026-11-26-p05/p05.308-problems-tree-copy.md)。
[P05.307 Problems 表格上下文菜单与诊断复制](docs/diagnostics/2026-11-26-p05/p05.307-problems-context-copy.md)。
[P05.306 Problems 表格鼠标单击预览与双击打开](docs/diagnostics/2026-11-26-p05/p05.306-problems-mouse-preview.md)。
[P05.305 Problems 表格键盘诊断预览与保留焦点](docs/diagnostics/2026-11-26-p05/p05.305-problems-keyboard-preview.md)。
[P05.304 Problems 表格单选随焦点导航](docs/diagnostics/2026-11-26-p05/p05.304-problems-selection-navigation.md)。
[P05.303 Problems 表格 Escape 清除选择](docs/diagnostics/2026-11-26-p05/p05.303-problems-escape-selection.md)。
[P05.302 Problems 表格键盘选择](docs/diagnostics/2026-11-26-p05/p05.302-problems-keyboard-selection.md)。
[P05.301 Problems 表格鼠标多选与范围选择](docs/diagnostics/2026-11-26-p05/p05.301-problems-table-selection.md)。
[P05.300 Problems 诊断代码筛选](docs/diagnostics/2026-11-26-p05/p05.300-problems-code-filter.md)。
[P05.299 Problems 表格列宽拖动与复位](docs/diagnostics/2026-11-26-p05/p05.299-problems-table-resize.md)。
[P05.298 Problems 表格模式与诊断列](docs/diagnostics/2026-11-26-p05/p05.298-problems-table.md)。
[P05.297 Problems 结果列表首尾与翻页导航](docs/diagnostics/2026-11-26-p05/p05.297-problems-list-pages.md)。
[P05.296 Problems 结果列表上下方向键](docs/diagnostics/2026-11-26-p05/p05.296-problems-vertical-navigation.md)。
[P05.295 Problems 跨视口返回所属文件组](docs/diagnostics/2026-11-26-p05/p05.295-problems-offscreen-parent.md)。
[P05.294 Problems 组标题与诊断行左右键焦点](docs/diagnostics/2026-11-26-p05/p05.294-problems-child-focus.md)。
[P05.293 Problems 文件组左右方向键](docs/diagnostics/2026-11-26-p05/p05.293-problems-group-arrows.md)。
[P05.292 Problems 折叠全部文件组](docs/diagnostics/2026-11-26-p05/p05.292-problems-collapse-all.md)。
[P05.291 Problems 文件组收起和展开](docs/diagnostics/2026-11-26-p05/p05.291-problems-group-toggle.md)。
[P05.290 Problems 按文件分组呈现](docs/diagnostics/2026-11-26-p05/p05.290-problems-file-groups.md)。
[P05.289 Problems 行列显示](docs/diagnostics/2026-11-26-p05/p05.289-problems-row-position.md)。
[P05.288 Problems 文件路径模式筛选](docs/diagnostics/2026-11-26-p05/p05.288-problems-path-globs.md)。
[P05.287 Problems 来源筛选](docs/diagnostics/2026-11-26-p05/p05.287-problems-source-filter.md)。
[P05.286 Problems 文本反选筛选](docs/diagnostics/2026-11-26-p05/p05.286-problems-text-negation.md)。
[P05.285 Problems 筛选计数](docs/diagnostics/2026-11-26-p05/p05.285-problems-filter-count.md)。
[P05.284 Problems 筛选与结果焦点切换](docs/diagnostics/2026-11-26-p05/p05.284-problems-focus-routes.md)。
[P05.283 Problems 清除筛选](docs/diagnostics/2026-11-26-p05/p05.283-problems-clear-filters.md)。
[P05.282 Problems 仅显示活动文件](docs/diagnostics/2026-11-26-p05/p05.282-problems-active-file.md)。
[P05.281 Problems 严重级别过滤](docs/diagnostics/2026-11-26-p05/p05.281-problems-severity.md)。
[P05.280 Problems 文本过滤](docs/diagnostics/2026-11-26-p05/p05.280-problems-text-filter.md)。
[P05.279 Problems 面板打开、聚焦与收起](docs/diagnostics/2026-11-26-p05/p05.279-problems-panel.md)。
[P05.278 当前文件诊断快捷键](docs/diagnostics/2026-11-26-p05/p05.278-current-file-problems.md)。
[P05.277 跨文件诊断快捷键](docs/diagnostics/2026-11-26-p05/p05.277-problems-keybindings.md)。
[P05.276 Problems 列表打开诊断范围](docs/diagnostics/2026-11-26-p05/p05.276-problems-navigation.md)。
[P05.275 命令面板和默认键位的层级提供程序条件](docs/diagnostics/2026-11-26-p05/p05.275-hierarchy-availability.md)。
[P05.274 编辑器右键打开调用与类型层级](docs/diagnostics/2026-11-26-p05/p05.274-hierarchy-menu.md)。
[P05.273 调用与类型层级分方向树状态](docs/diagnostics/2026-11-25-p05/p05.273-hierarchy-views.md)。
[P05.272 调用与类型层级重定位](docs/diagnostics/2026-11-25-p05/p05.272-hierarchy-refocus.md)。
[P05.271 调用与类型层级方向持久化](docs/diagnostics/2026-11-25-p05/p05.271-hierarchy-directions.md)。
[P05.270 主编辑器正文与行号对齐](docs/diagnostics/2026-11-24-p05/p05.270-gutter-alignment.md)。
[P05.269 类型层级速览、方向与导航](docs/diagnostics/2026-11-24-p05/p05.269-type-hierarchy.md)。
[P05.268 调用层级子节点、焦点与分页](docs/diagnostics/2026-11-24-p05/p05.268-call-hierarchy-tree.md)。
[P05.267 调用层级速览和方向切换](docs/diagnostics/2026-11-24-p05/p05.267-call-hierarchy.md)。
[P05.266 调用与类型层级传输](docs/diagnostics/2026-11-24-p05/p05.266-symbol-hierarchy.md)。
[P05.265 定义命令与侧边打开](docs/diagnostics/2026-11-24-p05/p05.265-definition-side.md)。
[P05.264 定义空结果与无提供程序](docs/diagnostics/2026-11-24-p05/p05.264-empty-definition.md)。
[P05.263 声明、实现和类型定义导航](docs/diagnostics/2026-11-24-p05/p05.263-symbol-locations.md)。
[P05.262 固定速览模式](docs/diagnostics/2026-11-24-p05/p05.262-stable-peek.md)。
[P05.261 速览高度拖动与布局恢复](docs/diagnostics/2026-11-24-p05/p05.261-peek-height.md)。
[P05.260 速览横向分隔线](docs/diagnostics/2026-11-24-p05/p05.260-peek-sash.md)。
[P05.259 速览预览内容双击打开](docs/diagnostics/2026-11-24-p05/p05.259-peek-preview-open.md)。

[P05.258 速览结果树鼠标侧开](docs/diagnostics/2026-11-24-p05/p05.258-peek-pointer-side.md)。

[P05.257 速览侧开命令注册与重绑](docs/diagnostics/2026-11-24-p05/p05.257-peek-side-binding.md)。

[P05.256 速览结果树默认键位侧开](docs/diagnostics/2026-11-24-p05/p05.256-peek-open-side.md)。

[P05.255 显式接受速览结果时保留目标标签](docs/diagnostics/2026-11-24-p05/p05.255-peek-accept-tab.md)。

[P05.254 速览循环定位复用预览标签](docs/diagnostics/2026-11-24-p05/p05.254-peek-preview-tabs.md)。

[P05.253 定义速览结果树与循环导航](docs/diagnostics/2026-11-24-p05/p05.253-definition-peek-cycle.md)。

[P05.252 速览初次选中最近结果](docs/diagnostics/2026-11-24-p05/p05.252-peek-initial-result.md)。

[P05.251 Windows 只读速览字符和快捷键投递](docs/diagnostics/2026-11-24-p05/p05.251-windows-peek-input.md)。

[P05.250 速览树与只读预览焦点切换](docs/diagnostics/2026-11-24-p05/p05.250-peek-focus.md)。

[P05.249 引用速览结果导航](docs/diagnostics/2026-11-24-p05/p05.249-reference-navigation.md)。

[P05.248 引用速览按文件结果树](docs/diagnostics/2026-11-24-p05/p05.248-reference-tree.md)。

[P05.247 转到引用与速览引用](docs/diagnostics/2026-11-24-p05/p05.247-references-peek.md)。

[P05.246 References 查询传输](docs/diagnostics/2026-11-24-p05/p05.246-references-provider.md)。

[P05.245 历史导航恢复编辑器焦点](docs/diagnostics/2026-11-24-p05/p05.245-navigation-history-focus.md)。

[P05.244 定义 Peek 与多目标导航](docs/diagnostics/2026-11-24-p05/p05.244-definition-peek.md)。

[P05.243 定义多目标与 LocationLink 传输](docs/diagnostics/2026-11-24-p05/p05.243-definition-targets.md)。

[P05.242 面包屑选择器键入定位](docs/diagnostics/2026-11-23-p05/p05.242-breadcrumb-type-navigation.md)。

[P05.241 符号树 Space 与递归折叠](docs/diagnostics/2026-11-23-p05/p05.241-breadcrumb-symbol-space.md)。

[P05.240 符号选择器树形层级](docs/diagnostics/2026-11-23-p05/p05.240-breadcrumb-symbol-tree.md)。

[P05.239 符号选择器临时预览](docs/diagnostics/2026-11-23-p05/p05.239-breadcrumb-symbol-preview.md)。

[P05.238 符号选择器初选当前面包屑](docs/diagnostics/2026-11-23-p05/p05.238-breadcrumb-symbol-initial-focus.md)。

[P05.237 路径选择器默认排除项](docs/diagnostics/2026-11-23-p05/p05.237-breadcrumb-default-excludes.md)。

[P05.236 路径选择器内目录展开](docs/diagnostics/2026-11-23-p05/p05.236-breadcrumb-inline-tree.md)。

[P05.235 路径选择器同级项排序](docs/diagnostics/2026-11-23-p05/p05.235-breadcrumb-path-order.md)。

[P05.234 面包屑目录段的同级项和焦点](docs/diagnostics/2026-11-23-p05/p05.234-breadcrumb-folder-siblings.md)。

[P05.233 面包屑文件段的同级项和初始焦点](docs/diagnostics/2026-11-23-p05/p05.233-breadcrumb-file-siblings.md)。

[P05.232 面包屑选择器随所选段切换](docs/diagnostics/2026-11-23-p05/p05.232-breadcrumb-picker-switch.md)。

[P05.231 面包屑选择器横向展开与边界](docs/diagnostics/2026-11-23-p05/p05.231-breadcrumb-picker-width.md)。

[P05.230 面包屑选择器锚点](docs/diagnostics/2026-11-23-p05/p05.230-breadcrumb-picker-anchor.md)。

[P05.229 面包屑显示和恢复](docs/diagnostics/2026-11-23-p05/p05.229-breadcrumb-visibility.md)。

[P05.228 工作区符号原生与托管证据](docs/diagnostics/2026-11-23-p05/p05.228-workspace-symbol-no-editor.md)。

[P05.227 工作区符号排序与路径](docs/diagnostics/2026-11-23-p05/p05.227-workspace-symbol-order.md)。

[P05.226 工作区符号后台打开](docs/diagnostics/2026-11-23-p05/p05.226-workspace-symbol-background.md)。

[P05.225 工作区符号组合查询](docs/diagnostics/2026-11-23-p05/p05.225-workspace-symbol-query.md)。

[P05.224 工作区符号无查询状态](docs/diagnostics/2026-11-23-p05/p05.224-workspace-symbol-idle.md)。

[P05.223 工作区符号确认定位与侧开](docs/diagnostics/2026-11-23-p05/p05.223-workspace-symbol-accept.md)。

[P05.222 工作区符号空态与焦点](docs/diagnostics/2026-11-23-p05/p05.222-workspace-symbol-state.md)。

[P05.221 文档符号光标初选](docs/diagnostics/2026-11-23-p05/p05.221-symbol-caret.md)。

[P05.220 文档符号名称与容器组合查询](docs/diagnostics/2026-11-23-p05/p05.220-symbol-container.md)。

[P05.219 文档符号名称命中高亮](docs/diagnostics/2026-11-23-p05/p05.219-symbol-highlights.md)。

[P05.218 文档符号名称模糊匹配和排序](docs/diagnostics/2026-11-23-p05/p05.218-symbol-match.md)。

[P05.217 文档符号总数和空态提示](docs/diagnostics/2026-11-23-p05/p05.217-symbol-result-state.md)。

[P05.216 文档符号全局类别分组和计数](docs/diagnostics/2026-11-23-p05/p05.216-symbol-kinds.md)。

[P05.215 文档符号侧开快捷键与保留右侧标签](docs/diagnostics/2026-11-23-p05/p05.215-document-symbol-aside.md)。

[P05.214 连续键入时保留完整 Quick Access 查询](docs/diagnostics/2026-11-23-p05/p05.214-quick-access-stream.md)。

[P05.213 空工作台文档符号指引](docs/diagnostics/2026-11-23-p05/p05.213-symbol-guidance.md)。

[P05.212 空工作台 Quick Open 前台确认焦点](docs/diagnostics/2026-11-23-p05/p05.212-quick-open-focus.md)。

[P05.211 位置选择器 Ctrl/Cmd+Enter 与保留侧开标签](docs/diagnostics/2026-11-23-p05/p05.211-goto-primary-aside.md)。

[P05.210 无活动文本编辑器时的位置提示](docs/diagnostics/2026-11-23-p05/p05.210-goto-without-editor.md)。

[P05.209 位置选择器 Alt+Enter 侧开](docs/diagnostics/2026-11-23-p05/p05.209-goto-position-aside.md)。

[P05.208 Go to Offset 命令和帮助入口](docs/diagnostics/2026-11-23-p05/p05.208-goto-offset-entry.md)。

[P05.207 Quick Open 分页最近文件快照](docs/diagnostics/2026-11-23-p05/p05.207-quick-open-mru-snapshot.md)。

[P05.206 Quick Open 文件名与前缀排序](docs/diagnostics/2026-11-23-p05/p05.206-quick-open-rank.md)。

[P05.205 Quick Open 文件匹配高亮](docs/diagnostics/2026-11-23-p05/p05.205-quick-open-highlights.md)。

[P05.204 Quick Open 文件行目录描述](docs/diagnostics/2026-11-23-p05/p05.204-quick-open-path-labels.md)。

[P05.203 Quick Open 查询修饰符规范化](docs/diagnostics/2026-11-23-p05/p05.203-quick-open-markers.md)。

[P05.202 Quick Open 引号词项连续匹配](docs/diagnostics/2026-11-23-p05/p05.202-quick-open-quotes.md)。

[P05.201 Quick Open 多词文件查询](docs/diagnostics/2026-11-23-p05/p05.201-quick-open-terms.md)。

[P05.200 Quick Open 文件选择器键盘循环](docs/diagnostics/2026-11-23-p05/p05.200-quick-open-key-cycle.md)。

[P05.199 Quick Open 规范命令和默认键位](docs/diagnostics/2026-11-22-p05/p05.199-quick-open-action.md)。

[P05.198 Quick Open 中键后台打开](docs/diagnostics/2026-11-22-p05/p05.198-quick-open-background-middle.md)。

[P05.197 Quick Open 右方向键后台打开](docs/diagnostics/2026-11-22-p05/p05.197-quick-open-background-key.md)。

[P05.196 Quick Open 鼠标修饰键侧开](docs/diagnostics/2026-11-22-p05/p05.196-quick-open-click-modifiers.md)。

[P05.195 Quick Open Ctrl/Cmd+Enter 侧开](docs/diagnostics/2026-11-22-p05/p05.195-quick-open-modifiers.md)。

[P05.194 Quick Open 位置后缀复用候选](docs/diagnostics/2026-11-22-p05/p05.194-quick-open-reuse.md)。

[P05.193 Quick Open 文件位置与区间](docs/diagnostics/2026-11-22-p05/p05.193-quick-open-location.md)。

[P05.192 Quick Open 未保存状态](docs/diagnostics/2026-11-22-p05/p05.192-quick-open-dirty.md)。

[P05.191 移除 Quick Open 最近文件](docs/diagnostics/2026-11-22-p05/p05.191-remove-quick-open-recent.md)。

[P05.190 Quick Open 最近文件优先呈现](docs/diagnostics/2026-11-22-p05/p05.190-progressive-quick-open.md)。

[P05.189 Quick Access 前缀切换](docs/diagnostics/2026-11-22-p05/p05.189-quick-access-switch.md)。

[P05.188 Quick Open 直接前缀](docs/diagnostics/2026-11-22-p05/p05.188-quick-open-prefixes.md)。

[P05.187 Quick Open 空查询与结果分组](docs/diagnostics/2026-11-22-p05/p05.187-quick-open-groups.md)。

[P05.186 Quick Open 文件侧开](docs/diagnostics/2026-11-22-p05/p05.186-quick-open-side.md)。

[P05.185 快速访问帮助](docs/diagnostics/2026-11-22-p05/p05.185-quick-access-help.md)。

[P05.184 命令历史清除](docs/diagnostics/2026-11-22-p05/p05.184-clear-palette-history.md)。

[P05.183 主窗命令面板](docs/diagnostics/2026-11-22-p05/p05.183-main-palette-entry.md)。

[P05.182 辅助窗紧凑命令](docs/diagnostics/2026-11-22-p05/p05.182-auxiliary-compact-commands.md)。

[P05.181 焦点交接证据](docs/diagnostics/2026-11-22-p05/p05.181-auxiliary-system-close-focus.md)。

[P05.180 关闭交接原生验证](docs/diagnostics/2026-11-22-p05/p05.180-auxiliary-close-return.md)。

[P05.179 边缘建组与键鼠证据](docs/diagnostics/2026-11-22-p05/p05.179-auxiliary-tab-split.md)。当前 LAY-12 回拖涉及 `app/lib/workbench/auxiliary_tab_drop_target.dart`、`app/lib/workbench/auxiliary_window.dart`、`app/lib/workbench/auxiliary_window_transfer.dart`、`app/lib/workbench/workbench_page.dart` 和 [P05.178 证据](docs/diagnostics/2026-11-22-p05/p05.178-auxiliary-tab-return.md)。

`app/lib/workbench/notification_widgets.dart`、`app/lib/workbench/notifications.dart`、`app/lib/workbench/workbench_page.dart`、`app/lib/workbench/keybindings.dart` 和 [P05.122 证据](docs/diagnostics/2026-11-20-p05/p05.122-notification-filter-menu.md)。

## Next Session First Step

- 查看 #560 关联 PR 最新提交的 CI 和 Release。核对五个目标的解包、离线资源与启动证据。PR 预览不发布版本。

- 核对 #454 的关联 PR 与同一提交的检查。按用户约定在 #454 合入后暂停本批目标。恢复后从最新 main 读取 #455 的依赖与验收。

- 核对 #453 的关联 PR、提交检查及合入。等 #453 关闭后从最新 main 读取 #454 的依赖、固定版 Emmet 贡献与验收要求。

- 核对 #452 的关联 PR、提交检查、合入及 issue 关闭后从最新 main 核对 #453 的范围和前置条件。

- 核对 #451 关联 PR 的合入、issue 关闭及最终提交检查，再从最新 main 核对 #452 的直接依赖与验收要求。

- 核对 #450 关联 PR 的合入、issue 关闭及最终提交检查，再从最新 main 核对 #451 的直接依赖与验收要求。

- 核对 #447 的关联 PR 与最终提交 CI，合入后从最新 main 核对 #448 的直接前置。

- 核对 #409 的关联 PR 与提交，确认合并及 issue 关闭后从最新 main 开始 #410。

- 核对 #383 关联 PR 的提交与检查，再根据 #384 的直接前置和 docs/03 选择下一个独立切片。

- 从最新 `main` 读取 [P07 验收账本](docs/diagnostics/2026-12-12-p07/p07-stage-exit.md)，按 #368 的 Linux 启动和 X11 系统级快捷键余项复验。其他开放验收见 #369、#377、#378、#379。

- 核对 #266 独立 PR 的最终 CI、合并和 issue 关闭，并核对 #200–#266 的 PR 独立性与合并顺序。

- 核对 #199 关联 PR 的最新提交和 GitHub 检查，再从最新 `main` 按 docs/03 与 issue 前置选择下一切片。

- 核对 #196 的关联 PR、最终提交 CI 和最新 `main`，再按 docs/03 与 issue 前置选择下一切片。

- 从最新 main 核对 #191 的关联 PR 与最终 CI，再按 docs/03 核对下一项独立交付。

从最新 `main` 核对 #188 的关联 PR、合入状态与平台证据，再按 docs/03 及 #175 核对下一独立切片和前置。

从最新 `main` 按 `docs/03` 选择下一个 P06 独立切片。文件剪切与移动沿 #85 的工作区复制边界另行验收。

从最新 `main` 核对 Issue #81 的关联 PR 和合入状态，再按总 Issue #71 与 docs/03 的依赖顺序选择下一项。P06 阶段入口仍跟踪 #28。

从最新 `main` 接续。物理 Linux 显示设备和 Flutter 更新具备后，按 #67 和 #68 的验收项复测。

核对 Issue #25 的关联 PR 与[验收记录](docs/diagnostics/2026-12-03-p05/p05.511-editor-link-routing.md)。此后从最新 `main` 按 docs/03 选择下一独立任务。
