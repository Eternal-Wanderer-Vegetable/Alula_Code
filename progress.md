# progress.md — 项目进度跟踪

> agent 会话状态文件：每完成一项工作就追加记录。任务权威分解在 `docs/03`，
> 功能状态机在 `feature_list.json`，本文件记录「何时、做了什么、证据是什么」。

## Current State（当前状态，2027-01-02 更新）

### P10 / feat-032 · TER-17 终端非 AI 补全请求与筛选（#880）

[#880 终端非 AI 补全请求与筛选](docs/diagnostics/2027-01-02-p10/parity-ter-17-providers.md)。工作台会话按活动输入锚点请求补全，核对受限模式、来源开关、取消、快慢合并和 UTF-16 范围。Windows PowerShell ConPTY 已验，Unix 原生、浮窗实机和 Shell 内联预测未验。生产来源及弹层由 #881–#884 继续。

### P10 / feat-032 · TER-13 终端链接打开与搜索（#879）

[#879 终端链接打开与搜索](docs/diagnostics/2027-01-02-p10/parity-ter-13-openlinks.md)。终端链接通过修饰键或选择器进入主窗校验，复用工作台文件、URI 与 Quick Open。Windows ConPTY 已验同名三候选、行列、失效回退、权限与取消，浏览器使用注入接口。实际外部应用、浮窗独立进程指针及 Unix 原生交互未验。

### P10 / feat-032 · TER-13 终端链接检测与定位（#878）

[#878 终端链接检测与定位](docs/diagnostics/2027-01-02-p10/parity-ter-13-detectlinks.md)。ABI 144 帧携带可见 OSC 8 范围，面板、编辑器和辅助窗接入可取消的链接检测。已核对 Windows ConPTY、UTF-16 命中和模拟辅助窗请求。Unix 实机及独立进程指针未验，打开与权限留给 #879。

### P10 / feat-032 · TER-16 终端 Sticky Scroll 和命令定位（#877）

[#877 终端 Sticky Scroll 和命令定位](docs/diagnostics/2027-01-02-p10/parity-ter-16-sticky.md)。复用命令锚点、样式行和终端网格，ABI 143 同步。已核对 12 个上游场景、3,600 像素背景边界、Windows ConPTY 跳回及设置持久化。物理跨屏、真实辅助窗和 Unix 原生交互未验。

### P10 / feat-032 · TER-16 最近命令与目录选择器（#876）

[#876 最近命令与目录选择器](docs/diagnostics/2027-01-02-p10/parity-ter-16-picker.md)。QuickInput 接通历史分组、筛选、固定、预览、复制、插入、运行、移除和清除。Windows 已验证 ConPTY 字节、PowerShell 与 Git Bash 目录、切窗和失效保护。剪贴板通道与辅助窗交接为模拟，Unix 交互未验。

### P10 / feat-032 · TER-16 最近命令、目录与原生历史（#875）

[#875 最近命令、目录与原生历史](docs/diagnostics/2027-01-02-p10/parity-ter-16-history.md)。ABI 142 分批捕获已完成命令和目录。按 shell 区分命令，同一应用数据目录跨窗、工作区和用户档案共享持久记录。Windows Release 双窗、两根、PowerShell、Git Bash 和重启实测通过。原生文件只读，Unix 实机及远程环境未验。

### P10 / feat-032 · TER-25 命令悬停引导线（#874）

[#874 命令悬停引导线](docs/diagnostics/2027-01-02-p10/parity-ter-25-guide.md)。ABI 141 在已有装饰中传递完整命令的行范围，主窗和辅助窗按设置与主题绘制。Windows 真实 ConPTY、跨屏裁剪、标签切换与悬停离开已验证。Unix 原生交互和辅助窗实机悬停未验。

### P10 / feat-032 · TER-15 命令状态装饰和菜单（#873）

[#873 命令状态装饰和菜单](docs/diagnostics/2027-01-02-p10/parity-ter-15-decorations.md)。ABI 140 按帧提供有界装饰信息，支持悬停、概览标尺、位置开关和按命令操作。Windows 真实 ConPTY 和设置写回、模拟剪贴板、装饰与导航联合专项及 103 文件扩展回归通过。Unix 原生交互与全窗视觉比对未验。

### P10 / feat-032 · TER-15 命令和标记导航（#872）

[#872 命令和标记导航](docs/diagnostics/2027-01-02-p10/parity-ter-15-marks.md)。接入前后命令、扩选命令与行、指定标记定位及三种复制操作。固定版导航和软行输出回放、Windows 真实 ConPTY 与模拟剪贴板验证通过。系统剪贴板未访问，Unix 原生交互仍待验证。

### P10 / feat-032 · TER-15 提示符、命令区间与工作目录（#871）

[#871 提示符、命令区间与工作目录](docs/diagnostics/2027-01-02-p10/parity-ter-15-commands.md)。按会话解析 OSC 633、133 和目录、标记事件，命令和 cwd 独立认证。ABI 139 按内容版本查询有界记录，重排跟随单元格、淘汰失效。Windows ConPTY Bash 和 PowerShell 实测通过，固定版 Bash 录制流 33 个事件坐标与 xterm 一致。Unix PTY、Zsh 和 Fish 仍待实测。

### P10 / feat-032 · TER-14 PowerShell 与 PSReadLine 集成（#870）

[#870 PowerShell 与 PSReadLine 集成](docs/diagnostics/2027-01-02-p10/parity-ter-14-powershell.md)。Windows PowerShell 5.1 / PSReadLine 2.0.0、pwsh 7.6.9 / 2.4.5 已对照手动标记并实测 ConPTY 续行、重启和 Restricted 回退，脚本与许可已纳入离线校验。#868 Zsh、#869 Fish 仅走 Unix 注入，按约定保留待实测。

### P10 / feat-032 · TER-14 Bash 启动与手动集成（#867）

[#867 Bash 启动与手动集成](docs/diagnostics/2027-01-02-p10/parity-ter-14-bash.md)。Windows Git Bash 5.3.15 登录、非登录、手动与重复加载均完成实测，ConPTY 验证命令凭据与输入，已登记脚本来源、许可、变更与离线校验。Linux / macOS 启动和 PTY 未验。

### P10 / feat-032 · TER-14 Shell 集成探测与降级（#866）

[#866 Shell 集成探测与降级](docs/diagnostics/2027-01-02-p10/parity-ter-14-integration.md)。ABI 138，逐会话识别 OSC 633、133 和兼容目录，独立核验命令行、目录与环境，标签提示和活动上下文随握手变化。Windows ConPTY 夹具验证超时、迟到握手、重启和手动集成。各 shell 随附脚本留给 #867–#870，Unix 未实测。

### P10 / feat-032 · TER-10 终端当前屏与历史查找（#865）

[#865 终端当前屏与历史查找](docs/diagnostics/2027-01-02-p10/parity-ter-10-find.md)。ABI 137 按当前内容版本查询软换行、整词与正则，选区预填、计数、全部高亮和循环导航接入当前终端。固定版对拍 11/14 相符，保留完整组合字符及后续有效整词。Rust 专项 5 项、核心 8 项、Flutter 专项 5 项，扩展回归 974 项通过、2 跳过。Unix、macOS、浮窗实机和完整像素对拍未验。

### P10 / feat-032 · TER-12 编辑器运行选区、当前行与活动文件（#864）

[#864 编辑器运行选区、当前行与活动文件](docs/diagnostics/2027-01-02-p10/parity-ter-12-runtext.md)。默认配置创建、会话定位、工作区信任、目标变更取消及运行后焦点。固定版 50 组执行文本和 9 组路径相符，Windows PowerShell 对中文特殊路径执行磁盘文件一次，保留脏编辑和选区。专项 9 项、扩展回归 963 项通过，2 项跳过。辅助缓冲区最终聚焦留给 TER-20，Unix 和 macOS 实机未验。

### P10 / feat-032 · TER-11 终端安全粘贴与多行确认（#863）

[#863 终端安全粘贴与多行确认](docs/diagnostics/2027-01-01-p10/parity-ter-11-paste.md)。普通、括号和 PRIMARY 粘贴共用预览、取消、会话及模式检查。504 组固定版决策与结果一致。parity-ter-03-paste 验证跨块有序背压，Windows ConPTY 宽字符实收重编码后 164217 字节相符。专项 9 项、扩展回归 954 项通过，2 项跳过。Unix、macOS 实机、浮窗弹窗和像素对拍未验。

### P10 / feat-032 · TER-11 终端复制、右键与选择剪贴板（#862）

[#862 终端复制、右键与选择剪贴板](docs/diagnostics/2027-01-01-p10/parity-ter-11-copy.md)。ABI 136 按需提供 UTF-16 样式段。Windows Release 实读 HTML 和纯文本，跨行、矩形、占用失败保留选区及重试通过。Linux PRIMARY 和 macOS 路由平台模拟通过，实机保留。92 文件回归 945 通过、2 跳过。

### P10 / feat-032 · TER-11 终端字符、词、行与矩形选择（#861）

[#861 终端字符、词、行与矩形选择](docs/diagnostics/2027-01-01-p10/parity-ter-11-selection.md)。ABI 135 按网格绝对端点查询保留历史，越界拖动滚动，切屏或缩放后丢弃旧选区。固定版 xterm Unicode 11 独立样本 11 组通过，保留显式尾空格，记录连续操作的上游缓存差异。真实 Windows ConPTY 与扩展回归 936 通过、2 跳过。Unix、浮窗原生操作、物理跨屏和 #911 未验。

### P10 / feat-032 · TER-12 鼠标报告、Alt 点击与 Tab 焦点（#860）

[#860 鼠标报告、Alt 点击与 Tab 焦点](docs/diagnostics/2027-01-01-p10/parity-ter-12-pointer.md)。真实 Windows ConPTY 验证提示符、全屏跟踪、滚轮与恢复，Ctrl+M 和 Tab 焦点往返保持原 PID。7200 项 xterm 协议对拍一致。保留 Unix、硬件与候选窗人工实测。

### P10 / feat-032 · TER-12 终端快捷键与 shell 输入分派（#859）

[#859 终端快捷键与 shell 输入分派](docs/diagnostics/2027-01-01-p10/parity-ter-12-keys.md)。Windows 真实 ConPTY 确认 Ctrl+C 复制与中断、删词、导航、用户覆盖与组合键超时和失焦。384 组 VT 序列与固定 xterm 一致。浮窗沿用本地命令权限，真实 AltGr、死键与 Unix 平台未验。

### P10 / feat-032 · TER-03 本地预回显与真实回显校正（#858）

[#858 本地预回显与真实回显校正](docs/diagnostics/2027-01-01-p10/parity-ter-03-echo.md)。默认关闭的预测只影响活动视口绘制，首字符需真实确认。覆盖延迟阈值、排除标题、样式、分帧退格、预测错误、敏感输入和组合取消。Windows ConPTY 与辅助窗配置测试通过。无提示的原地回显模式切换、真实远程和 Unix 环境未验。

### P10 / feat-032 · TER-03 终端预编辑、死键和 AltGr（#857）

[#857 终端预编辑、死键和 AltGr](docs/diagnostics/2027-01-01-p10/parity-ter-03-ime.md)。Windows 终端按焦点接入 Flutter 文本输入，分开控制键、预编辑和提交，拦截 IMM 取消时的误提交。原生 Release 三次通过，候选锚点与系统插入点一致，ConPTY 回读字节匹配，编辑器选区与撤销通过。真实 AltGr 和死键布局、手动选词、Unix 仍未验。

### P10 / feat-032 · TER-09 终端 GPU 选项与渲染回退（#856）

[#856 终端 GPU 选项与渲染回退](docs/diagnostics/2027-01-01-p10/parity-ter-09-gpu.md)。Windows 引擎查询实际 DXGI 适配器，切换终端字形纹理或直接绘制。三轮独立 Release 验证共 66 次同会话回显，457 张纹理全部释放，末轮差异 43 / 72,000 像素。物理设备丢失、长期显存与 Unix 未验。

### P10 / feat-032 · TER-09 终端主题、最小对比度与光标样式（#855）

[#855 终端主题、最小对比度与光标样式](docs/diagnostics/2027-01-01-p10/parity-ter-09-colors.md)。ABI 134 在帧中标识程序覆盖色。四种主题的 16 个颜色取样点对齐，未遮罩差异 9,810 / 100,800 像素。真实 Windows ConPTY 重置、模拟浮窗回迁和组件闪烁周期分列验证，原生辅助窗配色和 Unix 未验。

### P10 / feat-032 · TER-09 终端字体、连字与网格度量（#854）

[#854 终端字体、连字与网格度量](docs/diagnostics/2027-01-01-p10/parity-ter-09-font.md)。Windows 已接入终端字体设置、缩放、按 DPI 度量和浮窗同步。固定版 xterm 与 Flutter 单元格均为 10×21，未遮罩截图有 2,379 / 33,600 像素差异。真实 ConPTY、模拟浮窗通道和分数 DPI 组件测试分列登记，实体跨屏和 Unix 未验。

### P10 / feat-032 · TER-06 终端编辑器辅助浮窗（#853）

[#853 终端编辑器辅助浮窗](docs/diagnostics/2027-01-01-p10/parity-ter-06-window.md)。Windows 主窗保留 ConPTY 和退出决策，每个终端浮窗使用一个受管渲染进程，规避固定版 Flutter 双引擎 ANGLE 崩溃。定向 27 项、联合 764 项通过，联合跳过 2 项。首次前台 Debug 核实原 PID 回显。最终 Release 在隔离桌面连续 5 轮核实失焦拒绝、回迁、崩溃恢复和退出，最终进程树均为空。真实跨屏不同 DPI、Unix PTY 和 macOS/Linux 设备未验证。

### P10 / feat-032 · TER-06 终端编辑器与面板双向移动（#852）

[#852 终端编辑器与面板双向移动](docs/diagnostics/2026-12-31-p10/parity-ter-06-editor.md)。Windows 通过直接和侧边新建、拆分面板及双组间移动、PID 与行列、子进程确认、关页快捷键及脏文件取消。面板操作显式绑定目标，避免误杀编辑器进程。专项 10 项、组合 677 项通过并跳过 2 项，完整面板 77 项通过，采样结束进程树为空。跨窗与 Unix 原生行为未验证。

### P10 / feat-032 · TER-05 终端标签拖放、排序和合组（#851）

[#851 终端标签拖放、排序和合组](docs/diagnostics/2026-12-31-p10/parity-ter-05-drag.md)。Windows 实测多选整组排序、按窗格半区合组、悬停预览和拆出，复用会话对象、PID 和滚动位置。指针取消、目标外抬起和会话退出无误投。7 项专项、507 项组合通过，67 项面板采样最终进程列表为空。未验证 Unix 原生、物理鼠标和像素或辅助技术对拍。

### main CI · Explorer 重命名后的 Git 读取

[#939 合并后第 10 分片重复失败的诊断与修复](docs/diagnostics/2026-12-31-p10/main-ci-git-move.md)。原夹具在工作台 rev-parse 未完成时启动独立 Git 命令。现等真实刷新和在途读取结束，再核对索引与磁盘状态。Windows 专项连续三轮及整文件五项通过。此次 Linux 日志缺少系统调用证据，未确认具体错误码。#851 仍单独交付。

### P10 / feat-032 · TER-05 固定行列、按内容调宽与尺寸提示（#850）

[#850 固定行列、按内容调宽与尺寸提示](docs/diagnostics/2026-12-31-p10/parity-ter-05-dimensions.md)。Windows 实测 ConPTY 固定尺寸、菜单和 Alt+Z 调宽、拆分隔离、水平滚动、拖动提示更新、非法值和取消、重启及恢复自动布局。ABI 133 增加只读逻辑行宽度查询。组合回归 500 项通过，面板采样 60 项结束后进程列表为空。未验证 Unix 原生、像素和辅助技术。

下一步如再现，保留 Git 原始命令错误。[上一项 #938 的 Linux CI 首轮](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52947984167/job/163930916206) 在 parity_git_17_move_ui_test.dart:366 等待 SCM 刷新时 git rev-parse 失败，未记录底层错误。同提交[失败分片重试](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52947984167/attempts/2)和合并后 main 均通过。

### P10 / feat-032 · TER-05 终端拆分与组内布局（#849）

[#849 终端拆分与组内布局](docs/diagnostics/2026-12-31-p10/parity-ter-05-split.md)。Windows 实测三窗格独立输入与 ConPTY 行列、四边面板、目录策略、组内及跨组焦点、取消拆分和整组终止。回归重启原位替换、确认取消和选择器返回焦点。无 shell 目录探测时 inherited 回退到初始目录。原生像素及 Unix 实机未验证。

### P10 / feat-032 · TER-05 终端标签列表和多选操作（#848）

[#848 终端标签列表和多选操作](docs/diagnostics/2026-12-31-p10/parity-ter-05-tabs.md)。新增可折叠列表、状态图标、焦点导航、稳定选区和逐会话终止确认。Windows 实测同名与已退出会话、宽度阈值、确认期间后台退出及取消保留子进程。当前每组一个会话，原生视觉和 Unix 未验证。

### P10 / feat-032 · TER-22 资源管理器和 SCM 的终端分派（#847）

[#847 资源管理器和 SCM 的终端分派](docs/diagnostics/2026-12-31-p10/parity-ter-22-routes.md)。两个窗口设置独立控制四个命令和菜单顺序，复用 #844 的内置与 #846 的外部启动。Windows 覆盖同名仓库、真实进程目录、选择、重置和失效目标。Linux/macOS 原生、远程与像素未验证。

下一步：#846 合并后的 [main CI 首次运行](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52914910821/attempts/1) 分片 6 在 parity_lng_18_problems_workbench_test.dart:299 删除未打开文件后筛选行已空，诊断总数仍为 4，预期 3。[同提交重跑](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52914910821/attempts/2) 通过，尚未确认根因，后续跟踪重载后的诊断更新。

### P10 / feat-032 · TER-22 打开新的外部终端（#846）

[#846 打开新的外部终端](docs/diagnostics/2026-12-31-p10/parity-ter-22-external.md)。接入命令面板、平台键位、工作目录选择、应用级设置和外部启动错误提示。Windows 真实 cmd.exe、PowerShell 回读目录与哨兵，工作台未创建内置实例。Linux/macOS 仅验证参数结构，原生启动、远程和视觉未验证。

### P10 / feat-032 · TER-08 运行中终端的环境变更（#845）

[#845 运行中终端的环境变更](docs/diagnostics/2026-12-31-p10/parity-ter-08-changes.md)。按工作区记录环境贡献及每个会话的脱敏摘要，支持差异提示、保留任务、确认重启和空闲自动更新。Windows 真实 ConPTY 覆盖快速变更、撤销、拒绝重启和移除根。扩展宿主、远程、视觉与 Unix 未验证。

下一步：#844 的 PR #932 在[首次 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/52885798413/attempts/1) Flutter 分片 3 的 parity_lng_14_remote_workbench_test.dart:192 预期 2 个缓存文件，实际 1。同一提交重跑通过，Windows 独立 3 次通过。用 scripts/html-language-server/json_schema_cache.mjs 的真实缓存，100 个本地地址组合中有 1 组只生成一个槽文件。原日志缺端口，未确认当次原因。后续让远程 JSON 夹具适配有限槽位。

### P10 / feat-032 · TER-08 资源管理器终端工作目录（#844）

[#844 资源管理器终端工作目录](docs/diagnostics/2026-12-31-p10/parity-ter-08-explorer.md)。沿 #96 路径操作创建真实 Windows 终端，已测同名双根、首个重复目录结束批次、活动项、重启、特殊字符、目录移除和受限模式。保留宿主回调，Git 环境租约集成留给 #893，Unix 未验。

### P10 / feat-032 · TER-04 终端菜单、引导与快速访问（#843）

[#843 终端菜单、引导与快速访问](docs/diagnostics/2026-12-31-p10/parity-ter-04-entry.md)。经典、紧凑与平台菜单模型共用命令条件。Welcome、Open View 和 `term ` 连接真实面板实例，已测同名过滤、后台操作、取消与窗口焦点回调。未做 macOS 实机和跨窗口原生焦点对拍。

### P10 / feat-032 · TER-04 终端标题与外观（#842）

[#842 终端标题与外观](docs/diagnostics/2026-12-31-p10/parity-ter-04-identity.md)。面板和切换列表按会话展示标题、详情、产品图标与状态。两个同名 Windows PowerShell 通过 ConPTY 分别更新标题，已核对重命名、取消、恢复、窄面板与退出码 17。模板取启动设置，未验证 Unix、完整视觉和动态 shell 集成。

### P10 / feat-032 · TER-04 终端退出与重启（#841）

[#841 终端退出与重启](docs/diagnostics/2026-12-31-p10/parity-ter-04-lifecycle.md)。Windows 作业查询接入终止与关窗确认，验证取消、等待按键、错误提示开关、失败重试、新进程尺寸与代次隔离。保留 Unix 及原生桌面验收缺口。

### P10 / feat-032 · TER-04 工作台终端面板（#840）

[#840 工作台终端面板](docs/diagnostics/2026-12-31-p10/parity-ter-04-panel.md)。已把真实 ConPTY 接入标准面板，覆盖默认及指定配置、输入隔离、移动、隐藏、启动失败恢复和按 PID 观察释放。Unix 与完整视觉验收仍开放。

### P10 / feat-032 · TER-09 独立终端视口（#839）

[#839 独立终端视口](docs/diagnostics/2026-12-31-p10/parity-ter-09-viewport.md)。Windows ConPTY 与 Flutter 独立宿主已打通。验证增量帧、滚轮、选择、焦点和缩放，保留字体差异、完整工作台及 Unix 实测缺口。

### P10 / feat-032 · TER-08 可信工作区的启动目录与环境（#838）

[#838 可信工作区的启动目录与环境](docs/diagnostics/2026-12-31-p10/parity-ter-08-env.md)。Rust 和 Dart 同步为 ABI 130，传递完整子进程环境。复用 P07 信任与文件夹作用域，按启动重新计算，严格环境只接受显式值。Windows PowerShell 回读目录和 Unicode 数据，cmd 空环境及迟到释放通过。76 项 Dart 定向检查通过。#837 由 #925 合入 5151548b。

### P10 / feat-032 · TER-07 默认终端选择与启动描述（#837）

[#837 默认终端选择与启动描述](docs/diagnostics/2026-12-31-p10/parity-ter-07-profiles.md)。接入工作台默认配置选择器，提供新建菜单数据和临时启动描述。P07 JSONC 写回经 Windows 工作台验证，取消、重开、外部修改、风险路径和参数用例通过，相关回归共 67 项。#836 由 #924 合入 6cedf42f。面板尚未启动真实 shell。

### P10 / feat-032 · TER-07 平台 shell 探测与默认配置（#836）

[#836 平台 shell 探测与默认配置](docs/diagnostics/2026-12-31-p10/parity-ter-07-detect.md)。按需探测、只读 P07 的有效配置，不安全路径返回警告。Windows 真实文件和来源探测、受信任配置覆盖、禁用、超时和重试等 11 项通过，与默认值和终端桥接共 21 项通过。Unix 和 WSL 分发版只用夹具，#835 由 #923 合入 5c89a950。

### P10 / feat-032 · TER-01 终端异步 FFI 桥接（#835）

[#835 终端异步 FFI 桥接](docs/diagnostics/2026-12-31-p10/parity-ter-01-bridge.md)。Rust 与 Dart 同步到 ABI 129。每次启动独立后台 isolate 和原生句柄，按代次丢弃迟到事件，消费后确认。Windows PowerShell 真实动态库交互、局部更新、慢消费恢复、退出与工作区切换 4 轮通过。core_sync、text_diff 和 merge_ffi 共 49 项通过。#834 由 #922 合入 e87f31d4。

### P10 / feat-032 · TER-10 有界滚动历史与重排（#834）

[#834 有界滚动历史与重排](docs/diagnostics/2026-12-31-p10/parity-ter-10-scrollback.md)。默认 1000 行，另限 100000 行和 524288 个历史格。固定版 9 组 38 帧、100 个带宽字符的编号长行及 10 万行压力测试通过。#833 经 #921 合入 f4cb4b98。

### P10 / feat-032 · TER-03 Unicode 列宽与 UTF-16 命中（#833）

[#833 Unicode 列宽与 UTF-16 命中](docs/diagnostics/2026-12-30-p10/parity-ter-03-width.md)。固定版 Unicode 11 作为终端宽度依据，字素单独分段。17 组参考流的 19 帧按 5 种切分对拍通过，另跑 32000 次随机编辑、半格覆盖与缩放检查。#832 由 #920 合入 9a4f62bb。

### P10 / feat-032 · TER-02 主备屏与终端输入模式（#832）

[#832 主备屏与终端输入模式](docs/diagnostics/2026-12-30-p10/parity-ter-02-modes.md)。在 Windows ConPTY 录制 Vim 9.2 启动、改尺寸和退出。12 组固定版用例共 60 帧，四种切分均对齐。测试 1000 次切屏、异常退出恢复和模式隔离。#831 经 #919 合入 90be0a89。

### P10 / feat-032 · TER-02 SGR 样式与 OSC 调色板（#831）

[#831 SGR 样式与 OSC 调色板](docs/diagnostics/2026-12-30-p10/parity-ter-02-rendition.md)。实现单元格样式、终端标题、索引与真彩、查询及主题恢复。固定版浏览器 xterm 在 Edge 实测 10 组，Rust 按 477 种分块场景比较 3816 格。异常、超长、跨会话和响应上限通过。#830 由 #918 合入 06e44d34。

### P10 / feat-032 · TER-02 VT 字节回放与主屏（#830）

[#830 VT 字节回放与主屏](docs/diagnostics/2026-12-30-p10/parity-ter-02-vt.md)。新增无 GUI 的 `editor_terminal::vt::Terminal`。Windows 实录和固定版 headless 共 150 组参考流，每组整块、逐字节、64 种随机分片对齐单元格、行列、光标和换行。16 MiB 超长 CSI 限制与复位测试通过。#829 已由 #917 合入 970099ed。

### P10 / feat-032 · TER-21 终端有界队列与背压（#829）

[#829 终端有界队列与背压](docs/diagnostics/2026-12-30-p10/parity-ter-21-flow.md)。在 `crates/editor-terminal/src/flow.rs` 实现字节批次、累计确认和高低水位，ConPTY 独立读写。二进制对拍 700037 字节，Windows 连续 6 轮按序核对 12000 行，输入饱和时另一会话仍能应答。#828 经 #916 合入 6814d33e。

### P10 / feat-032 · TER-21 Windows 终端进程树监督（#828）

[#828 Windows 终端进程树监督](docs/diagnostics/2026-12-30-p10/parity-ter-21-supervise.md)。`crates/editor-terminal/src/conpty/supervisor.rs` 分配窗口、工作区和宿主额度。复用 editor-process 的进程快照与 Windows Job Object。两个窗口同时运行三代交互夹具，单侧关闭后另一侧仍能应答，原额度可复用。父进程异常退出、拒退、启动中取消和超时均已核对，关闭后 30 秒复查无遗留。此前 #914 与 #915 合入后 main 的 CI 和常规 CodeQL 首轮通过。

### main CI · TS2304 筛选回归

#914 合入 6631f805 后，Windows LSP 回归和六项常规 CodeQL 分析通过。Swift 改在发布时扫描。Flutter 分片 8 在 TS2304 筛选后读到暂时清空的状态栏。用项目重载复现后，先等待匹配行再核对总数与隐藏行，保留原快捷键和导入验证。[复测记录](docs/diagnostics/2026-12-12-p08/parity-lng-18-problemnav.md)。

### main CI · Windows LSP 生命周期夹具

[失败与复跑](docs/diagnostics/2026-12-12-p08/parity-lng-05-process.md)。脱离父控制台时在两个夹具 PID 之外观察到直属 conhost.exe。改用夹具记录的 PID 和父子关系校验，关停后仍检查完整工作区树。三种启动模式及 5 轮并发回归通过。另在全量重跑中发现旧子进程的父 PID 指向新启动的 LSP。Windows 快照和后代回收共用启动时间校验，拒绝不可能的父子关系。CI 工作流不变。

### P10 / feat-032 · TER-01 Windows ConPTY（#827）

[#827 Windows ConPTY](docs/diagnostics/2026-12-30-p10/parity-ter-01-conpty.md)。在 `crates/editor-terminal/src/conpty.rs` 与 `conpty/native.rs` 接通真实伪控制台。cmd 和 Windows PowerShell 的中文目录、TTY、回显、缩放、Ctrl+C 和退出码通过。按相同条件重复开关 12 次无句柄增长。#825 已经由 #912 合入 `5c3887b4`。

### P10 / feat-032 · TER-01 会话契约（#825）

[#825 会话契约与夹具](docs/diagnostics/2026-12-30-p10/parity-ter-01-contract.md)。Rust 会话核对窗口、终端、代次和启动请求，复用进程归属，分别处理读端结束与进程退出。7 项专项通过，Windows 真实终端读取到 80×24、Unicode 路径和回显、退出码 37。Unix PTY #826 留待实机。下一步核实 #825 合并和关闭，再做 #827 Windows ConPTY。P05、P07 和 N.2 的未验项保留。

### 0.5.0 Preview 发布准备

#819 合入 P09 复核并关闭 #610 和 #710，#820 合入项目文档和英文提交规则。本轮从 00647ae2 将应用版本升至 0.5.0，[发布说明](docs/releases/v0.5.0-preview.md)列出 Git 工作流、系统依赖与已知限制。本地发布候选通过 252 项离线资源核对、锁文件约束、格式、核心构建、Clippy、Dart 分析、Harness 100/100 和完整 bash init.sh。Rust 430 通过、31 忽略，Flutter 4,135 通过、14 跳过。发布以 main 上通过 CI 的合入提交为准，五个安装包及校验清单见 [v0.5.0-preview](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/releases/tag/v0.5.0-preview)。核对标签和归档不改变 P09 的阶段结论，后续跟踪 #818。

### 项目文档与协作规则

以 #819 合入的 8fb5a72a 为基线。更新中英文入口、工作台准备步骤及 docs/01–02，区分原型设计与当前实现。统一 AGENTS.md 与 CLAUDE.md，保留字体规范，提交标题和正文统一使用英文。根 LICENSE 为 Apache-2.0，Cargo.toml 仍声明 MIT，下一步单独核实 Rust 包元数据。本次只改文档。

### P09 / feat-031 · Git 与 SCM 阶段复核

[#610 与 #710 的验收记录](docs/diagnostics/2026-12-29-p09/p09-stage-exit.md)核对 99 票、99 个独立合入、1,881 项最终检查。Windows 重跑 Git 725 项通过、1 项跳过，该项在 Ubuntu 分片 8 通过。固定版夹具 52/52。完整门禁 Rust 430 通过、31 忽略，Flutter 4,135 通过、14 跳过，格式、构建、Clippy 和分析通过。40 个观察点有一处光标差异、两项缺端到端验证。

**下一步** 按 [#818](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/818) 保留 P06 依赖、逐行差异、三平台与真实服务复验。另留意 LNG-14 远程 schema 测试第 192 行偶发只读到一个缓存文件，服务端请求齐全。缓存使用 64 个槽位，端口随运行变化，未能确认当次原因。原断言单跑三次和最终全量均通过。

### P05 / feat-027 · 侧栏、活动栏、状态栏与工作台字体

- PR #817 在 `772657f5` 上继续。新会话默认隐藏「打开的编辑器」，兼容已有折叠设置，可通过更多操作或 Ctrl+K E 恢复。资源树标头按悬停或焦点显示可用操作。主侧栏可展开真实大纲，尊重移动与分组。短窗口为各区段分配可用高度。修正默认活动栏顺序、Modern 主题边框与图标、状态栏铃铛和诊断图标、文件树与连体标签文字。
- 重建前后两版 Windows Release，120 DPI、Dark Modern、同一组失焦窗口。Craft Anything 零容差对照 `4bda7217`。空窗、项目、窄窗差异像素分别为 51,432 → 40,759、54,585 → 33,606、52,602 → 33,909。项目窗口资源管理器、活动栏、状态栏分别减少 70.84%、57.44%、49.36%。两版项目和窄窗的编辑区直接比较均为 0 像素差异。[报告](docs/diagnostics/2026-12-28-p05/craft-chrome.md) · [区域与哈希](docs/diagnostics/2026-12-28-p05/craft-chrome.json)。
- [侧栏交互](app/test/explorer_pane_visibility_test.dart) 8 项通过，含旧会话、移动分组、隐藏动作、常显设置、键盘焦点和 125% 窄窗。并行构建时 Git 中断测试一度未在限时内启动钩子，降低 Rust 测试并发后 45 个远程操作用例全部通过，未改代码或超时阈值。
- `cargo fmt --check`、`flutter analyze --no-pub`、Windows Release、`RUST_TEST_THREADS=4 bash init.sh`、`node scripts/validate_harness.mjs` 通过。全量 Flutter 4,135 项通过、14 项跳过。
- 下一步核对同语言前台窗口、空窗焦点框、标题和命令中心文字、不同字体栅格化以及真实命令入口。三轮空窗 Private Bytes 峰值中位数 233.8 → 246.1 MiB，稳态 220.4 → 222.4 MiB，需在独占环境复核。保留 Windows 读屏、其他平台、独立辅助窗口及 N.2 待验收项。

### P05 / feat-027 · Windows 弹窗响应和编辑区对照

- 在 [PR #817](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/817) 的 7261be95 上复现停顿。跳转和菜单各 16 个主线程样本都在 Flutter 的 UIA 文本范围端点调整路径。Windows 默认使用 IAccessible，保留 MSAA。显式开启 `ALULA_WINDOWS_IACCESSIBLEEX=1` 可恢复实验性 TextPattern，同时会再次引入长时间停顿风险。
- [原生复测和兼容性](docs/diagnostics/2026-12-28-p05/windows-popup.md)记录 300 次文本模式请求、鼠标与 Ctrl+G、Esc 和焦点恢复。最终默认配置点击行列和菜单分别在 126 ms、122 ms 观察到画面变化，消息探测均无超时。新增 [Windows 原生回归客户端](tools/vscode-parity/windows-popup-ranges.cpp)。
- 修正 Modern 背景和边框、当前行和光标、纯文本整词标记、窄窗缩略图和概览标尺。短文档按实际视口滚动，分段载入文档保留原边界行为。关闭视图后停止采样。对照 4bda7217 的[原始计数](docs/diagnostics/2026-12-28-p05/craft-popup.json)显示三场景差异像素减少 31.18%、32.92%、24.81%。空窗感知相似度略降。基线和文字层键修正前的候选版各测三次空窗，稳态 Private Bytes 中位数 218.8 → 221.0 MiB。
- 修复代码片段切换选区时输入连接被释放的问题。保留片段镜像、保存和撤销断言，窄分组测试检查点击位置命中可见文字。通过 Windows Release 构建、Flutter 静态分析、Rust 格式检查和 79 项编辑器专项回归。完整 `bash init.sh` 通过，Rust 测试、Clippy 和核心构建均通过，Flutter 4,122 项通过、14 项跳过。仓库状态校验 100/100。
- 下一步用真实读屏软件核对默认模式，待引擎修正后用同一客户端重新评估实验路径。补齐同语言项目、侧栏分区与命令、状态栏、其他平台和 N.2 验收。feat-027 保持 in-progress。

### P05 / feat-027 · 编辑器与状态栏复核

- 在 [PR #817](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/817) 的 049c589c 上继续。对齐 Modern 主题的连接式标签、图标间距、面包屑、行号和文件树选中行。保留非焦点组操作和嵌套文件层级。
- 状态栏显示可点击的行列、选区和诊断计数，资源告警仍可见。验证键盘焦点、关闭操作、跨组移动、Emoji、制表符和 CRLF，恢复编辑器时延后刷新光标标签。
- [Windows 原生对照](docs/diagnostics/2026-12-28-p05/craft-editor.md)覆盖 120 DPI 下三个场景。Craft Anything 对比固定版，空窗、项目、窄窗的整图差异像素分别减少 38.87%、32.59%、16.35%。项目标签栏差异由 40,331 降到 4,200。
- 本地通过 Rust 格式检查、Flutter 静态分析、完整 `bash init.sh` 和 Windows Release 构建。Flutter 4,108 项通过、14 项跳过，仓库状态校验 100/100。两版空窗各测三次，稳态 Private Bytes 中位数 220.9 → 220.3 MiB。
- 下一步复核窄窗缩略图、滚动条、纯文本光标词高亮和同语言项目窗口。原生跳转框和菜单在两版均复现较长停顿，留作 #377 后续取证。其他平台与 N.2 全量验收待补，feat-027 保持 in-progress。

### P05 / feat-027 · 固定版工作台视觉复核

- 从 [PR #816](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/816) 合入的 65b90f3a 单独开分支。#709 已关闭，#710 保留独立审查。
- 解决窄窗下标题菜单遮挡，按可用字宽折叠并恢复助记键与焦点。调整命令中心、布局按钮、活动栏和文件树位置。空窗增加打开文件夹入口和按实际绑定显示的快捷键。
- [Craft Anything 对照与限制](docs/diagnostics/2026-12-28-p05/craft-workbench.md)记录 Windows 125% 下的三个场景。空窗、项目和窄窗的差异像素均减少，命令中心四边误差均在 0.8 逻辑像素内。
- 本地通过 Rust 格式检查、Flutter 静态分析、Windows Release 构建及完整 `bash init.sh`。Flutter 4,103 项通过、14 项跳过。仓库状态校验 100/100。
- 下一步优先复核桌面合成及同语言项目截图。其他平台、编辑器工具栏、选区和状态栏仍有待验证的差异，feat-027 保持 in-progress。

### P09 / feat-031 · 通过 GitHub 发布仓库并核实部分失败（#709）

- #708 的 [PR #815](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/815) 在 5e3ac321 的 19 项检查通过，已合入 177fa81a 并关闭对应 issue。
- 接入账户所有者、名称、可见性、文件选择及初始化，核对 GitHub 仓库标识、首个提交文件清单、上游和返回链接。发布验证仅使用内存 HTTP 夹具与本地裸仓库，未授权真实测试发布。[复测及未验证项](docs/diagnostics/2026-12-28-p09/parity-git-19-ghpublish.md)。

### P09 / feat-031 · 复制文件或选区链接并从历史打开 GitHub（#708）

- #707 的 [PR #814](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/814) 在 f5ddbaa4 的 19 项检查通过，已合入 2c17cbb7 并关闭对应 issue。
- 工作台接入分支、文件和选区链接，以及 Graph 与 Timeline 的 GitHub 提交入口。以本地多远端和固定版夹具核对编码、远端优先级、确认取消和外部打开失败。[复测及未验证项](docs/diagnostics/2026-12-28-p09/parity-git-19-link.md)。

### P09 / feat-031 · 从 GitHub 仓库选择器发起克隆（#707）

- #706 的 [PR #813](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/813) 在 e978751b 的 19 项检查通过，已合入 f3f9f59d 并关闭对应 issue。
- 普通和递归克隆接入 GitHub 仓库列表、搜索和选择确认。按窗口协议偏好生成地址，复查仓库 ID、全名和可见性。只读核对公开仓库并完成 HTTPS 克隆，同名私有仓与异常场景用夹具。[复测及未验证项](docs/diagnostics/2026-12-28-p09/parity-git-19-picker.md)。

### P09 / feat-031 · 按账户授权启用 GitHub 的 Git 集成（#706）

- #705 的 [PR #812](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/812) 在 a64eb072 的 19 项检查通过，已合入 42c163c9 并关闭对应 issue。
- GitHub HTTPS 提示按窗口设置和单次账户授权分派，ABI 128 区分经过核对的 HTTPS 请求。以当前 GitHub CLI 账户只读验证身份和仓库，撤销、过期及拒绝仅采用隔离夹具。[复测及未验证项](docs/diagnostics/2026-12-28-p09/parity-git-19-github.md)。

### P09 / feat-031 · 克隆完成后在当前窗口、新窗口或工作区打开（#705）

- #704 的 [PR #811](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/811) 在 f97b85d4 的 19 项检查通过，已合入 cc654169 并关闭对应 issue。
- 按 git.openAfterClone 决定复用、另开或询问，可追加根或暂不打开。复用前复查目标及未保存编辑，追加后选择克隆仓库。固定版远程继续入口在本地隐藏。[复测及未验证项](docs/diagnostics/2026-12-28-p09/parity-git-16-afterclone.md)。

### P09 / feat-031 · 显示克隆进度并可取消递归克隆（#704）

- #703 的 [PR #810](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/810) 在 3365d06e 的 19 项检查通过，已合入 23acdb1f 并关闭对应 issue。
- 普通与递归克隆使用可取消的进度通知。主仓和子模块分阶段执行，受监督进程树共用时限和取消信号。子模块中断时说明主仓已检出且未移入目标，允许手动重试。[复测及未验证项](docs/diagnostics/2026-12-28-p09/parity-git-16-cloneprogress.md)。

### P09 / feat-031 · 从本地路径或远端 URL 克隆仓库（#703）

- #702 的 [PR #809](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/809) 在 fd5fbc43 的 19 项检查通过，已合入 095b4c44 并关闭对应 issue。
- 命令面板与 SCM 欢迎页支持从本地目录、文件 URL 或受控远端克隆，使用指定父目录和避让重名的子目录。受监督 Git 在独立临时目录检出，成功后独占移入，失败时隐藏原始地址与输出。[复测及未验证项](docs/diagnostics/2026-12-28-p09/parity-git-16-clone.md)。

### P09 / feat-031 · 在所选目录初始化仓库并立即发现（#702）

- #701 的 [PR #808](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/808) 在 11ff34a0 的 19 项检查通过，已合入 f0dcba11 并关闭对应 issue。
- 命令面板与 SCM 欢迎页支持在选定目录初始化仓库，按配置命名初始分支，随后读取未跟踪文件并激活仓库。已有仓库、父仓、无权限和非法名称均停止创建。[复测及未验证项](docs/diagnostics/2026-12-28-p09/parity-git-16-init.md)。

### P09 / feat-031 · 断网或强杀 Git 后恢复仓库的真实状态（#701）

- #700 的 [PR #807](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/807) 在 b557129e 的 19 项检查通过，已合入 7e08d430 并关闭对应 issue。
- 获取、推送前后和写索引中断时回收子进程，复读仓库并保留未知锁。推送确认丢失后只读核对原目标分支，区分匹配、不匹配和未知。显式重试及重开后的未提交编辑已纳入测试。[复测及未验证项](docs/diagnostics/2026-12-28-p09/parity-git-20-interrupt.md)。

### P09 / feat-031 · 同步分支并按设置执行提交后动作（#700）

- #699 的 [PR #806](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/806) 在 392e9e37 的 19 项检查通过，已合入 6df009f4 并关闭对应 issue。
- 按上游先拉取后推送，支持同步确认、变基及附注标签。提交后动作按仓库记忆，提交成功后只执行一次。取消或冲突会停止推送，远端拒绝时保留本地提交和恢复提示。[复测及未验证项](docs/diagnostics/2026-12-28-p09/parity-git-13-sync.md)。

### P09 / feat-031 · 明确确认并删除远端分支或标签（#699）

- #698 的 [PR #805](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/805) 在 4832a989 的 19 项检查通过，已合入 8f23fbf0 并关闭对应 issue。
- 删除远端分支和标签前核对仓库、远端、完整引用和原始对象。分支排除当前上游，确认时提示保护规则。远端变更或拒绝请求时保留新对象并反馈原因。[复测及未验证项](docs/diagnostics/2026-12-28-p09/parity-git-13-delref.md)。

### P09 / feat-031 · 按保护设置确认强制推送（#698）

- #697 的 [PR #804](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/804) 在 2e325630 的 19 项检查通过，已合入 43a30f40 并关闭对应 issue。
- 通过窗口设置控制三种强推入口。按所选目标确认租约、提交和分支保护提示，允许用户取消或记住选择。并发推送和本地未纳入远端提交均有恢复提示，不自动降低保护级别。[复测及未验证项](docs/diagnostics/2026-12-28-p09/parity-git-13-force.md)。

### P09 / feat-031 · 发布当前分支并建立正确的上游关系（#697）

- #696 的 [PR #803](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/803) 在 c53d6ce0 的 19 项检查通过，已合入 e97ee55e 并关闭对应 issue。
- 从命令面板、SCM、仓库、提交图和状态栏发布未跟踪的当前分支。多远端可选目标或新增，无远端时交给可用的发布提供程序。拒绝、取消及上游写入失败独立反馈。核对本地分支配置、对象与跟踪引用后显示成功。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-09-publish.md)。

### P09 / feat-031 · 向上游或指定目标推送分支和标签（#696）

- #695 的 [PR #802](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/802) 在 c6602653 的 19 项检查通过，已合入 f0fd69ad 并关闭对应 issue。
- 从命令面板、SCM、仓库和提交图向上游或指定目标推送，区分所有标签与可达附注标签。核对远端地址、提交、跟踪引用及出站计数。非快进和远端钩子拒绝会明确提示，不改用强制推送。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-13-push.md)。

### P09 / feat-031 · 从上游或指定分支拉取并处理变基与冲突（#695）

- #694 的 [PR #801](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/801) 在 b2696df8 的 19 项检查通过，已合入 85b0e32d 并关闭对应 issue。
- 新增从上游、指定远端分支或提交图拉取和变基入口。拉取前可先获取或自动储藏，冲突标签按确认清单替换，检出前只快进已有跟踪分支。分别显示合并、变基及自动储藏恢复冲突。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-13-pull.md)。

### P09 / feat-031 · 按设置调度并停止后台自动获取（#694）

- #693 的 [PR #800](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/800) 在 24e4bab8 的 19 项检查通过，已合入 4b242c92 并关闭对应 issue。
- 按仓库读取自动获取开关和周期，在前台闲置时静默更新跟踪引用。首次手动成功后按配置提示，认证失败暂停，关闭设置、根或窗口时回收任务。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-13-autofetch.md)。

### P09 / feat-031 · 按远端或引用获取更新并清理失效引用（#693）

- #692 的 [PR #799](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/799) 在 5cc2ee9a 的 19 项检查通过，已合入 a81852a7 并关闭对应 issue。
- 按仓库获取单个远端、全部远端或指定分支，支持显式清理和 git.pruneOnFetch。逐个报告结果，取消或部分失败后也刷新提交图。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-13-fetch.md)。

### P09 / feat-031 · 列出、添加和删除 Git 远端（#692）

- #691 的 [PR #798](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/798) 在 2deafdda 的 19 项检查通过，已合入 9467e021 并关闭对应 issue。
- 从命令面板和 SCM 为目标仓库添加远端、首次获取和选择移除。写入前复查目标与配置锁，地址脱敏。固定版没有独立重命名入口。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-13-remote.md)。

### P09 / feat-031 · 衔接终端中的 Git 认证和提交编辑请求（#691）

- #690 的 [PR #797](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/797) 在 7ef21ec5 的 19 项检查通过，已合入 1d29ef61 并关闭对应 issue。
- 资源管理器的终端回调可按新会话快照取得 Git 环境，助手向所属窗口请求认证或提交编辑。主动放弃清空消息，失去会话则不写入。P10 终端仍待联调。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-14-terminal.md)。

### P09 / feat-031 · 处理 SSH 主机确认和密钥口令提示（#690）

- #689 的 [PR #796](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/796) 在 58fe0035 的 19 项检查通过，已合入 23876250 并关闭对应 issue。
- 接入系统 Git 的 SSH 单分支读取，沿用 SSH 代理和主机校验。按仓库和目标显示指纹与口令提示，区分拒绝、密钥变化、认证错误、断线及取消。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-14-ssh.md)。

### P09 / feat-031 · 处理 HTTPS 凭据助手、拒绝与重新认证（#689）

- #688 的 [PR #795](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/795) 在 eb2b2c16 的 19 项检查通过，已合入 00bc4e37 并关闭对应 issue。
- 增加按分支读取 HTTPS 引用的内部接口，先走 Git 凭据助手，按交互策略向对应窗口询问。拒绝、取消及证书错误立即终止，禁止自动重试，凭据不随诊断导出。Git FFI 版本同步到 126。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-14-https.md)。
- PR #796 首轮 Linux CI 失败后，在相同原生库上定位到 Dart 和 Rust 竞争回收 Git 子进程，已隔离 Unix 测试端点。Ubuntu 26.04.1 用户空间下实际运行两版 Git，均通过 7 项 HTTPS 测试。下一步另行核对正式工作台中长寿命 Dart 子进程与原生进程并存的影响。

### P09 / feat-031 · 将 Git Askpass 请求路由到对应窗口（#688）

- #687 的 [PR #794](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/794) 在 4b85f075 的 19 项检查通过，已合入 286eb6bf 并关闭对应 issue。
- 按 git.useIntegratedAskPass 及工作区信任控制提示。每个命令单独绑定窗口、仓库、进程和请求，凭据遮罩输入，取消、超时和关窗时清空并回收。Git FFI 版本同步到 125。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-14-askpass.md)。

### P09 / feat-031 · 大量变更超过阈值时提示并允许继续操作（#687）

- #686 的 [PR #793](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/793) 在 6d93005e 的 19 项检查通过，已合入 1a8efcd3 并关闭对应 issue。
- 按仓库读取 git.statusLimit。超过上限时保留提示并提供临时加载和恢复，窗口设置单独控制弹窗。超限结果暂停文件事件触发的刷新，批量写入和提交前需要完整列表。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-18-limit.md)。

### P09 / feat-031 · 显示子模块差异并跟踪更新结果（#686）

- #685 的 [PR #792](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/792) 在 dad7b5b0 的 19 项检查通过，已合入 027debfa 并关闭对应 issue。
- 父仓 SCM 分别展示 HEAD 到索引、索引到子仓工作树的只读补丁。放弃更改前确认当前提交和已存在的目标，拒绝脏状态、缺失对象和过期确认，外部 Git 更新后重读。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-18-gitlink.md)。

### P09 / feat-031 · 探测并打开子模块的独立仓库（#685）

- #684 的 [PR #791](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/791) 在 2406703f 的 19 项检查通过，已合入 00016617 并关闭对应 issue。
- 按各父仓的声明顺序、探测开关和上限发现多层子模块。普通目录、手动打开和编辑器入口保持独立。父仓状态可忽略子模块，子仓仍有自己的状态和监听。Windows 真实 Git 和工作台测试覆盖未初始化占位、身份失效、移除父根及单个 gitlink 暂存和取消暂存。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-18-submodule.md)。

### P09 / feat-031 · 同步文件删除、恢复与已打开的 Git 比较（#684）

- #683 的 [PR #790](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/790) 在 5b914894 的 19 项检查通过，已合入 be97f892 并关闭对应 issue。
- git.delete 只接受 Git 状态干净的已跟踪普通文件，保留未保存文档。资源管理器删除复查确认时的磁盘状态，撤销不覆盖同路径新文件。外部删除结束失效比较，保留有效暂存版本。Windows 实测取消、只读、删除、恢复和外部重建。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-17-delete.md)。

### P09 / feat-031 · 同步重命名和跨目录移动后的 Git 状态（#683）

- #682 的 [PR #789](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/789) 在 43ec1097 的 19 项检查通过，已合入 2f8bbbe6 并关闭对应 issue。
- 显式 git.rename 使用受保护的 git mv，携带原暂存版本，重建暂存与工作树比较。资源管理器改名、剪切粘贴保留两端索引，文档和未保存编辑跟随新路径。Windows 实测中文路径跨目录、取消、冲突、仅改大小写和跨仓操作。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-17-move.md)。

### P09 / feat-031 · 从资源操作追加并刷新忽略规则（#682）

- #681 的 [PR #788](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/788) 在 35d579c2 的 19 项检查通过，已合入 44ab065b 并关闭对应 issue。
- git.ignore 从 SCM 文件、目录、多选或命令面板追加仓库根规则，保留未保存文本和重复项。验证 Windows 新建、只读、撤销、特殊名称与自动刷新。修复资源树丢弃字面方括号规则的问题，复测结果与搜索及 git check-ignore 一致。为菜单展开时等值列表刷新补充文件和折叠目录回归，保留真实变更的拦截。Linux 诊断发现规则已落盘而后续 rev-parse 读取失败。仅在追加保存成功后，对临时不可用的状态查询最多重试一次。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-17-ignore.md)。

### P09 / feat-031 · 从提交图拣选提交并处理冲突或中止（#681）

- #680 的 [PR #787](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/787) 在 814bedcd 的 19 项检查通过，已合入 7d82e619 并关闭对应 issue。
- 命令面板和提交图支持拣选。Windows 实测冲突暂存后重开再提交，确认作者、正文、父链、来源分支和无关修改。另验证短哈希、取消、中止、空变更、双亲拒绝及标准 Release 的无冲突路径。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-10-pick.md)。

### P09 / feat-031 · 执行变基并恢复多步冲突现场（#680）

- #679 的 [PR #786](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/786) 在 d2ffe6ee 的 19 项检查通过，已合入 5bbfec47 并关闭对应 issue。
- 命令面板、SCM 与仓库分支菜单可选择变基目标。检查每步操作头、输入方向、提交消息和实际进度，状态不完整时阻止普通提交。Windows 实机验证第一次冲突退出重开、两次选择重放版本后继续、第二次冲突中止及工作树有改动时拒绝。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-10-rebase.md)。

### P09 / feat-031 · 合并指定分支并在冲突后继续或中止（#679）

- #678 的 [PR #785](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/785) 在 67260bb6 的 19 项检查通过，已合入 1a755052 并关闭对应 issue。
- 命令面板、SCM 与仓库分支菜单现可合并指定引用。写前核对目标及当前分支，冲突后可打开三方编辑器、暂存后继续，或中止。工作台实仓测试核对了取消、快进、双亲顺序、索引锁失败重试与无关本地修改。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-10-merge.md)。

### P09 / feat-031 · 识别进行中的 Git 操作并路由继续动作（#678）

- #677 的 [PR #784](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/784) 在 33a7e030 的 19 项检查通过，已合入 846456a2 并关闭对应 issue。
- 按当前工作树的操作头识别合并、变基和拣选，复用提交入口驱动继续动作，按状态提供中止。复查分支和操作对象，保留变基原消息，隔离草稿与旧回调。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-10-operation.md)。

### P09 / feat-031 · 完成合并并核实保存、暂存与未解决状态（#677）

- #676 的 [PR #783](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/783) 在 7e653237 的 19 项检查通过，已合入 38855c78 并关闭对应 issue。
- 编辑器完成命令保存并关闭结果。Git 完成按钮额外核对落盘字节、原始冲突对象及暂存后的第 0 阶段，再刷新 SCM 并报告剩余冲突。取消、写失败、锁定和外部改写均保留实际状态。[复测及未验证项](docs/diagnostics/2026-12-27-p09/parity-git-15-complete.md)。

### P09 / feat-031 · 从真实 Git 索引打开三方合并编辑器（#676）

- #675 的 [PR #782](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/782) 在 73d2b4af 的 19 项检查通过，已合入 3417f1a3 并关闭对应 issue。
- 复用 P04 会话，按 Git 未合并的精确对象和 rebase 方向绑定输入。逐段保留结果原文，保存前再核对索引和磁盘。修改与删除冲突只读比较基线和保留侧，拒绝缺侧、二进制和分离路径的三方写入。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-15-mergeeditor.md)。
- 12 月 27 日，#676 的 PR #783 在 Linux 两轮均卡在检出回归用例。改为等检出命令完成，再刷新提交图并核对两行历史。下一步关注跨分支的图加载时序，日志未确认历史行缺失的根因。

### P09 / feat-031 · 只读比较冲突的当前侧与传入侧（#675）

- #674 的 [PR #781](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/781) 在 66c5533f 的 19 项检查通过，已合入 cc1eefd1 并关闭对应 issue。
- 接通冲突命令和 CodeLens，按配置在当前、旁侧或下方组显示整份只读比较。传入侧定位后保留返回位置，原文有变时标出快照过期。真实冲突、关闭焦点和索引保全已测。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-15-conflictdiff.md)。

### P09 / feat-031 · 采纳当前、传入、双方或选中侧的冲突内容（#674）

- #673 的 [PR #780](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/780) 在 6b18e135 的 19 项检查通过，已合入 b7830519 并关闭对应 issue。
- 按活动端、CodeLens 或整份文档采纳冲突内容，Rust 一次性校验版本并应用，整份文档只占一次撤销。分屏连续撤销重做、旧操作失效、自动跳转、冲突索引与磁盘保全已测。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-15-accept.md)。

### P09 / feat-031 · 识别文本冲突标记并在冲突之间导航（#673）

- #672 的 [PR #779](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/779) 在 8a110404 的 19 项检查通过，已合入 da2835b0 并关闭对应 issue。
- 普通文本与 Git 未合并文件按正文解析标准和 diff3 冲突，接入上下导航、CodeLens、整行装饰与概览。自定义 F9、显示开关、切换和编辑后重算已测，导航保留 dirty、文件字节与索引。采纳、比较分属 #674 和 #675。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-15-markers.md)。

### P09 / feat-031 · 移除指定工作树并保护未提交修改（#672）

- #671 的 [PR #778](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/778) 在 a23ff7e7 的 19 项检查通过，已合入 46eb58a8 并关闭对应 issue。
- 接通主仓库选择器、附加工作树菜单和仓库工作树条目。保护主树、锁定、当前窗口使用中的路径和忽略文件。核对所选树的登记、索引和本地字节，只有明确确认丢弃更改时才允许单次强制移除。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-12-removework.md)。

### P09 / feat-031 · 向指定工作树迁移本地修改（#671）

- #670 的 [PR #777](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/777) 在 7c833fbd 的 19 项检查通过，已合入 45f108bf 并关闭对应 issue。
- 按固定版从已打开的关联工作树迁回当前主仓库。确认前后核对目标冲突、未保存编辑、两端状态和索引，失败保留可恢复的储藏。创建时按匹配忽略项先链接目录再复制文件。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-12-migrate.md)。

### P09 / feat-031 · 发现工作树并在当前窗口或新窗口打开（#670）

- #669 的 [PR #776](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/776) 在 405a4801 的 19 项检查通过，已合入 d7e1f77a 并关闭对应 issue。
- 按资源设置发现主仓库的关联工作树，计入主根并限制数量。浏览全部工作树，复制路径、分支和完整提交哈希，复用工作区打开与独立窗口启动流程。打开前及脏文件确认后校验目标归属。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-12-openwork.md)。

### P09 / feat-031 · 从新分支或已有引用创建 Git 工作树（#669）

- #668 的 [PR #775](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/775) 在 af61ffd3 的 19 项检查通过，已合入 e8712f90 并关闭对应 issue。
- 命令和仓库入口可从已有本地分支、远端引用、标签或从当前 HEAD 创建新分支。写入前验证目录、占用和起点，写后核对登记路径、分支及提交。真实仓库检查源工作树的编辑内容与索引保持独立。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-12-worktree.md)。

### P09 / feat-031 · 确认删除指定储藏或清空储藏列表（#668）

- #667 的 [PR #774](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/774) 在 61faeb44 的 19 项检查通过，已合入 1dac6074 并关闭对应 issue。
- 选择器、仓库行和差异页可确认删除。删除或清空前核对仓库与完整的储藏顺序，遇到锁或确认期间列表变化则停止，避免移除未确认的条目。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-11-drop.md)。

### P09 / feat-031 · 应用或弹出指定储藏并保留冲突现场（#667）

- #666 的 [PR #773](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/773) 在 f8ea9b87 的 19 项检查通过，已合入 26344bbe 并关闭对应 issue。
- 选择、最近、仓库行与差异页共用恢复路径。按对象 ID 重新定位，由 Rust 在写入前核验，Git 自行决定 Pop 是否移除条目。真实仓库覆盖同名插队、过期选择、未跟踪文件同名冲突及索引三阶段。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-11-apply.md)。

### P09 / feat-031 · 浏览储藏列表并查看只读差异（#666）

- #665 的 [PR #772](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/772) 在 a4fa782c 的 19 项检查通过，已合入 41210881 并关闭对应 issue。
- 选择器和仓库列表按储藏对象打开只读多文件差异。已覆盖同名移位、改名、部分暂存、嵌套未跟踪文件、复制名称和分支。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-11-stashview.md)。

### P09 / feat-031 · 储藏本地修改并区分未跟踪和仅暂存模式（#665）

- #664 的 [PR #771](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/771) 在 67bf4a3a 的 19 项检查通过，已合入 ab9eca09 并关闭对应 issue。
- 普通、包含未跟踪与仅暂存储藏共用保存询问和消息输入。真实 Git 验证三类存储内容、部分暂存恢复、锁冲突后重试和已写入储藏但清理失败的提示。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-11-stash.md)。

### P09 / feat-031 · 在指定提交创建和删除本地标签（#664）

- #663 的 [PR #770](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/770) 在 4d6a84bd 的 19 项检查通过，已合入 f4af656e 并关闭对应 issue。
- 接通当前与历史提交的轻量和附注标签，复制与图标指向提交，删除时按原标签对象校验并限制本地引用。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-09-tags.md)。

### P09 / feat-031 · 重命名和删除本地分支（#663）

- #662 的 [PR #769](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/769) 在 3c4e13b6 的 19 项检查通过，已合入 6294814c 并关闭对应 issue。
- 重命名只针对当前本地分支，保留跟踪配置。仓库菜单先确认删除，Git 确认尚未合并时追加确认并重查选中引用、HEAD 和工作树，保护设置在菜单和对话框中标记。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-09-manage.md)。

### P09 / feat-031 · 检出分支、远端引用与游离提交（#662）

- #661 的 [PR #768](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/768) 在 7608ba59 的 19 项检查通过，已合入 36c00fcb 并关闭对应 issue。
- 状态栏、命令、引用和提交图接入受保护的检出。远端优先复用跟踪分支。工作树占用时拒绝，脏缓冲区可取消或保留，开启分支工作集后保存和恢复文件标签。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-09-checkout.md)。

### P09 / feat-031 · 从当前提交或指定引用创建分支（#661）

- #660 的 [PR #767](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/767) 在 d236782f 的 19 项检查通过，已合入 0a62c258 并关闭对应 issue。
- 命令、提交图和引用列表按选定起点创建并切换分支，使用 --no-track。输入框支持前缀、随机建议、替换和校验。写前核对仓库与引用、拒绝同名和父子路径冲突，避免 Git 在分支加锁失败前先更新索引。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-09-branch.md)。

### P09 / feat-031 · 仓库分支与标签选择（#660）

- #659 的 [PR #766](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/766) 在 c99aaf23 的 19 项检查通过，已合入 9968a240 并关闭对应 issue。
- 仓库行与当前分支打开分组列表，检出选择保留仓库、限定名与对象 ID。复制和比较前重新校验引用，Graph 保留右侧所选标签，刷新后旧选择失效。实际检出写操作留给 #662。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-09-refs.md)。

### P09 / feat-031 · 文件 Timeline 的版本选择和比较（#659）

- #658 的 [PR #765](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/765) 在 e69bc387 的 19 项检查通过，已合入 fb0c58b6 并关闭对应 issue。
- 六个 Timeline 命令已接入。选中版本置左，可与改名后版本、索引或未保存缓冲区比较。提交行支持复制完整 ID、消息及查看提交。Windows 专项 21 项和固定版命令夹具通过。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-08-timecompare.md)。

### P09 / feat-031 · 文件 Timeline 的暂存和未提交条目（#658）

- #657 的 [PR #764](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/764) 在 dac6df7b 的 19 项检查通过，已合入 22ef72ae 并关闭对应 issue。
- 首屏合并暂存、可选工作区、本地历史与提交，按设置显示作者和日期。改名分页固定路径和 HEAD。打开前后复核索引，工作区比较读取未保存内容。Windows 专项 30 项与固定版提供程序夹具通过。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-08-timeline.md)。

### P09 / feat-031 · 状态栏与行尾的 Blame 提交详情（#657）

- #656 的 [PR #756](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/756) 在 98e1b664 的 19 项检查通过，已合入 fb5bac18 并关闭对应 issue。
- 状态栏跟随主选区。状态栏和行尾共用提交详情，支持复制完整哈希、定位提交文件和取消过期请求。8 项 Blame 测试通过，Windows Release 核对暂存、未提交、空行及早于 HEAD 的提交，关闭后索引和磁盘哈希不变。[复测及未验证项](docs/diagnostics/2026-12-26-p09/parity-git-08-hover.md)。

### P09 / feat-031 · 在活动行显示 Blame 标注（#656）

- #655 的 [PR #755](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/755) 在 d42d1a8e 首轮 19 项通过，合入 44a1705a，issue 已关闭。
- #656 接入编辑器标注开关、七种模板变量、主题颜色和多选行尾布局。只显示活动文档当前版本的归属，分屏切换和关闭时清理旧标注，标注不参与点击命中。
- [Windows 对照](docs/diagnostics/2026-12-23-p09/parity-git-08-inline.md)记录 13 个场景，含四光标、长行横滚、纵滚、已暂存和工作区行、撤销与外部切分支后刷新。常规 Release 空窗稳态 220.4 MiB。两端日期格式、文案和部分显示时机有差异，未验收跨平台原生交互与像素一致性。
- 新增 Flutter 定向 2 项通过。`cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 单线程 310 通过、31 忽略，Clippy 通过。Flutter 八批覆盖 571 个文件，3,509 通过、13 跳过。
- 下一步核对 #656 的关联 PR、CI、合并与关闭状态。合入关闭后按用户要求暂停，等用户明确恢复再开始 #657。阶段审查留给 #710。

### P09 / feat-031 · 按活动文件版本读取逐行 Blame（#655）

- #654 的 [PR #754](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/754) 在 44369886 首轮 19 项通过，合入 2d3a9c35，issue 已关闭。
- #655 新增受监督的只读 Git 查询和工作台按需订阅。按仓库、提交、路径、状态快照和空白选项保留一份基线，用当前文档区分工作区、已暂存和已提交行。换文件或撤销订阅时取消读取。
- [Windows 对照](docs/diagnostics/2026-12-23-p09/parity-git-08-blame.md)验证两名作者、改名、忽略空白、未保存插行和末行边界。撤销订阅后模拟长查询及其子进程从 2 个降为 0。常规 Release 空窗稳态 217.5 MiB。二进制不提供文本归属，未验收跨平台原生交互和视觉等价。
- 启动时 Emmet SVG 用例首次失败，单测和完整基线复跑通过。editor-git 24 项、Flutter 定向 4 项通过。最终 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 单线程 310 通过、31 忽略，Clippy 通过。Flutter 八批覆盖 570 个文件，3,507 通过、13 跳过。
- 下一步核对 #655 合并与关闭状态，再基于最新 main 处理 #656。阶段审查留给 #710。

### P09 / feat-031 · 提交与 SCM 资源组的 Multi Diff（#654）

- #653 的 [PR #753](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/753) 在 91117243 首轮 19 项通过，合入 d4d4d7b9，issue 已关闭。
- #654 复用 P04 差异行。提交、暂存、工作区、未跟踪分别保留清单与折叠选择，按需读取。工作区编辑沿用 Rust 共享文档，历史和索引只读。打开所有更改在后台打开未删除的工作区和未跟踪文件。
- [Windows 对照](docs/diagnostics/2026-12-23-p09/parity-git-07-multidiff.md)记录 11 个场景。首次导航停在首项，修复后重采，往返和列表刷新保留选择。固定版开启三字节二进制文件，Alula 提示后继续打开其他文件。常规 Release 空窗稳态 224.1 MiB。尚未验收跨平台原生交互、像素和大仓库峰值。
- 导航调整后停止旧门禁，定向 42 项通过，完整复跑 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 单线程 309 通过、31 忽略，Clippy 通过。Flutter 八批覆盖 569 个文件，3,503 通过、13 跳过。
- 下一步核对 #654 合并与关闭状态，再基于最新 main 处理 #655。阶段审查留给 #710。

### P09 / feat-031 · 比较引用、上游和共同祖先（#653）

- #652 的 [PR #752](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/752) 在 e2108076 首轮 19 项通过，合入 939215a8，issue 已关闭。
- #653 通过提交图和工作台命令比较本地分支、远程分支、标签、当前上游及合并基准分支。默认按共同祖先列文件，预览两端快照。也可明确切换为两端比较或共同祖先比较。取消回到提交图。引用失效、无跟踪、无共同祖先均有提示。
- [Windows 对照](docs/diagnostics/2026-12-23-p09/parity-git-07-compare.md)记录 12 组结果，核对完整 ID、文件集合和左右快照。分叉夹具中两端 3 项、共同祖先 2 项。常规 Release 空窗稳态 222.1 MiB。Multi Diff 和仓库视图菜单由后续票接入，未完成跨平台实机与像素验收。
- 首次完整验证随系统重启中断，重启后从头复跑。`cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 单线程 309 通过、31 忽略，Clippy 通过。Flutter 八批覆盖 568 个文件，3,500 通过、13 跳过。
- 下一步核对 #653 合并与关闭状态，再基于最新 main 处理 #654。阶段审查留给 #710。

### P09 / feat-031 · 提交详情与逐文件差异（#652）

- #651 的 [PR #751](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/751) 在 723fd0c2 首轮 19 项通过，合入 dde930bf，issue 已关闭。
- #652 接入查看提交、复制完整 ID 和消息、按父版本查看变更与按需只读快照。初始提交使用空树语义，浅克隆边界单独核对原始父 ID。缺失对象和失效选择给出提示。
- [Windows 对照](docs/diagnostics/2026-12-23-p09/parity-git-07-details.md)覆盖 6 个提交、7 组比较、13 条变更、16 份文件快照。消息、作者时间、路径、文本与 EOL 一致。HEAD、索引树、文件哈希和未提交改动保留。常规 Release 空窗稳态 219.3 MiB。首轮门禁发现快照字体硬编码，改用工作台编辑器字体后 19 项复测通过。多文件布局由 #654 跟进。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 单线程 309 通过、31 忽略，Clippy 通过。Flutter 八批覆盖 567 个文件，3,497 通过、13 跳过。
- 下一步核对 #652 合并与关闭状态，再基于最新 main 处理 #653。阶段审查留给 #710。

### P09 / feat-031 · 提交图引用筛选和当前提交定位（#651）

- #650 的 [PR #750](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/750) 在 4e24a788 首轮 19 项通过，合入 74fb982d，issue 已关闭。
- #651 加入按仓库保存的自动、全部与自选引用，处理删除、同名重建、切仓、刷新、取消和取消后迟到的页。靶心按真实 HEAD 定位。传入和传出更改标记跟随设置，不占用提交分页名额。
- [Windows 验收记录](docs/diagnostics/2026-12-23-p09/parity-git-07-filter.md)包含 12 组等尺寸对照、112 个可见行样本。摘要顺序和图线几何吻合，选择器、字体、焦点框及工具栏仍有差异。常规 Release 空窗稳态 221.8 MiB。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 单线程 309 通过、31 忽略，Clippy 通过。Flutter 八批覆盖 566 个文件，3,493 通过、13 跳过。
- 下一步核对 #651 合并与关闭状态，再从最新 main 处理 #652。阶段审查留给 #710。

### P09 / feat-031 · SCM 提交图和引用标签（#650）

- #649 的 [PR #749](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/749) 在 9ab0fd5b 首轮遇到 LNG-09 本地历史清理超时。单独复测 17 项通过，同一提交重跑后 19 项全部通过，合入 78901380，issue 已关闭。
- #650 接入真实仓库历史。保留跨页分支线、当前节点、引用徽标、按需悬停详情、键盘焦点和选择，支持手动与自动翻页、错误重试、切仓及折叠清理。
- [Windows 画面对照](docs/diagnostics/2026-12-23-p09/parity-git-07-graph.md)记录 11 组等尺寸画面、106 个可见行样本，节点中心、行高和图线区域宽度一致。整图仍有文字、工具栏和悬停差异。首轮 Git 分组用例暴露高窗口布局问题，图高限制为 400 后原用例连续通过三次。常规 Release 空窗稳态 216.3 MiB。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 单线程 308 通过、31 忽略，Clippy 通过。Flutter 八批覆盖 565 个文件，3,487 通过、13 跳过。
- 下一步核对 #650 合并与关闭状态，再从最新 main 处理 #651。阶段审查留给 #710。

### P09 / feat-031 · 为 SCM Graph 分页读取仓库提交历史（#649）

- #648 的 [PR #748](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/748) 在 752847c8 首轮 19 项检查通过，合入 c7bd511f，issue 已关闭。
- #649 按仓库及选定起点读取拓扑序和有序父边，保留完整 ID 与引用。快速请求共用一次读取，引用改写后从头重读，切仓或关闭取消并释放最近一页。单文件时间线仍按路径跟随重命名。
- [Windows 双端对照](docs/diagnostics/2026-12-23-p09/parity-git-07-history.md)覆盖 5 组查询、20 页、54 条记录和 53 条父边，逐页一致。常规 Release 空窗稳态 214.3 MiB。图形视图、真实滚动和完整视觉验收待后续票。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 单线程 308 通过、31 忽略，Clippy 通过。Flutter 八批覆盖 564 个文件，3,483 通过、13 跳过。
- 下一步核对 #649 合并与关闭状态，再从最新 main 处理 #650。阶段审查留给 #710。

### P09 / feat-031 · 撤销最近一次提交并恢复 SCM 输入（#648）

- #647 的 [PR #747](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/747) 在 093a5095 首轮 19 项检查通过，合入 1f4be30b，issue 已关闭。
- #648 接入 git.undoCommit，按旧提交 ID 核对引用，普通及合并撤销保留索引和编辑，首个提交另行检查并按路径取消暂存。回填说明，原草稿进入输入历史。
- [Windows 双仓对照](docs/diagnostics/2026-12-23-p09/parity-git-04-undo.md)覆盖 9 个场景，8 个场景仓库状态及草稿一致。合并确认期间外部推进 HEAD 时，Alula 保留外部提交。普通 Release 空窗稳态 221.3 MiB。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 单线程 308 通过、31 忽略，Clippy 通过。Flutter 八批覆盖 563 个文件，3,479 通过、13 跳过。
- 下一步核对 #648 合并与关闭状态，再从最新 main 处理 #649。阶段审查留给 #710。

### P09 / feat-031 · 安全修订上次提交并保留未选内容（#647）

- #646 的 [PR #746](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/746) 在 53c9c7c9 首轮 19 项检查通过，合入 8749316d，issue 已关闭。
- #647 支持普通、仅暂存、全部及对应的跳过验证修订，按设置复用原消息或打开预填的提交编辑器。确认期间修订目标变化则停止。
- [消息与范围](docs/diagnostics/2026-12-23-p09/parity-git-05-amend.md)和[确认与失败](docs/diagnostics/2026-12-23-p09/parity-git-04-amend.md)登记 Windows 双仓 12 个场景，7 次成功修订的哈希、父链和作者一致。外部推进 HEAD 时 Alula 保留外部提交及草稿。普通 Release 空窗稳态 219.7 MiB。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 单线程 307 通过、31 忽略，Clippy 通过。Flutter 八批覆盖 562 个文件，3,478 通过、13 跳过。
- 下一步核对 #647 合并与关闭状态，再从最新 main 处理 #648。阶段审查留给 #710。

### P09 / feat-031 · 区分空提交、无可提交更改和空消息（#646）

- #645 的 [PR #745](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/745) 在 0abb1c4e 首轮 19 项检查通过，合入 948b7d53，issue 已关闭。
- #646 支持 git.commitEmpty、git.commitEmptyNoVerify 和 git.confirmEmptyCommits。无更改时需显式选择创建。沿用现有索引，不自动暂存，空白说明或确认期间索引变化时保留草稿并停止。
- [Windows 双仓对照](docs/diagnostics/2026-12-23-p09/parity-git-05-empty.md)覆盖 15 个场景。8 次提交哈希一致，6 次共同停止。固定版另接受纯空白生成空消息，Alula 依验收要求拒绝。普通 Release 空窗稳态 219.7 MiB。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 单线程 307 通过、31 忽略，Clippy 通过。Flutter 八批覆盖 561 个文件，3,476 通过、13 跳过。
- 下一步核对 #646 合并与关闭状态，再从最新 main 处理 #647。阶段审查留给 #710。

### P09 / feat-031 · 提交钩子、诊断提示和跳过验证（#645）

- #644 的 [PR #744](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/744) 在 baf5613d 首轮 19 项检查通过，合入 bd967107，issue 已关闭。
- #645 默认隐藏六个跳过验证入口，允许后按设置确认。诊断检查与 Git 钩子分开执行。取消或拒绝保留草稿，普通提交始终遵守 Git 钩子。
- [Windows 双仓复测](docs/diagnostics/2026-12-23-p09/parity-git-05-hooks.md)覆盖 15 个场景和 30 对快照，两端各生成 6 个哈希一致的提交。工作台测试另用非法配置项触发诊断。Alula 隐藏钩子原始输出。普通 Release 空窗稳态 220.4 MiB。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 单线程 307 通过、31 忽略，Clippy 通过。Flutter 八批覆盖 560 个文件，3,474 通过、13 跳过。
- 下一步核对 #645 合并与关闭状态，再从最新 main 处理 #646。阶段审查留给 #710。

### P09 / feat-031 · 按 Git 配置对提交签名并处理取消（#644）

- #643 的 [PR #743](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/743) 在 8e7dea19 首轮 19 项检查通过，合入 a7cfc07e，issue 已关闭。
- #644 读取仓库作用域 git.enableCommitSigning，开启时请求 -S，关闭时保留仓库签名策略。提交页与 SCM 草稿均支持。签名失败和口令提示取消只显示脱敏诊断，失败后状态栏清除上次成功提示。
- [Windows 双仓对照](docs/diagnostics/2026-12-22-p09/parity-git-05-signing.md)记录两端各 5 次 SSH 验签通过、2 次无签名提交。缺工具、缺密钥、模拟口令提示取消及 Alula 120 秒超时均保留 HEAD、输入和索引。超时后 5 个采样 PID 均退出。空窗稳态 221.0 MiB。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 单线程 307 通过、31 忽略，Clippy 通过。Flutter 八批覆盖 559 个文件，3,472 通过、13 跳过。
- 下一步核对 #644 合并与关闭状态，再从最新 main 处理 #645。阶段审查留给 #710。

### P09 / feat-031 · 正确添加 Signed-off-by 提交尾注（#643）

- #642 的 [PR #742](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/742) 在 f3d5638d 首轮 19 项检查通过，合入 4c58fec2，issue 已关闭。
- #643 在命令面板和菜单接入普通、仅暂存和全部更改的尾注命令。按仓库读取 git.alwaysSignOff，交给 Git 按提交者身份生成尾注。重试绑定原始参数，尾注操作不切换提交对象签名。
- [Windows 双仓对照](docs/diagnostics/2026-12-22-p09/parity-git-05-signoff.md)记录 10 个场景、22 对同名快照，8 个提交对象相同。缺少身份和取消操作保留原草稿。固定版与 Alula 的草稿换行和身份提示形式有差异。普通入口空窗稳态 219.6 MiB。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 单线程 306 通过、31 忽略，Clippy 通过。Flutter 八批覆盖 558 个文件，3,471 通过、13 跳过。
- 下一步核对 #643 合并与关闭状态，再从最新 main 处理 #644。阶段审查留给 #710。

### P09 / feat-031 · 在独立编辑器接受或放弃提交消息（#642）

- #641 的 [PR #741](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/741) 在 ddebe56b 首轮 19 项检查通过，合入 5a41feaa，issue 已关闭。
- #642 接通 git.useEditorAsCommitInput、git.verboseCommit 和提交页的接受、放弃命令。Rust 与 Dart 的 ABI 同步升至 124。Git 等待原仓库的编辑结果，保存后仍等待，接受时复核消息文件并交回，放弃时停止等待。
- [Windows 双仓对照](docs/diagnostics/2026-12-22-p09/parity-git-05-editor.md)记录 19 组快照。两端的模板、补丁、提交与树相同，切仓保留右仓草稿。放弃、关闭未修改模板和钩子拒绝均保留暂存内容。保存方式、回焦及诊断显示有差异。普通入口空窗稳态 220.3 MiB。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 单线程 306 通过、31 忽略，Clippy 通过。Flutter 八批覆盖 558 个文件，3,470 通过、13 跳过。
- 下一步核对 #642 合并与关闭状态，再从最新 main 处理 #643。阶段审查留给 #710。

### P09 / feat-031 · 区分全部提交与智能提交的文件范围（#641）

- #640 的 [PR #740](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/740) 在 e0a20f35 首轮 19 项检查通过，合入 ec6d3f09，issue 已关闭。
- #641 接入 git.commitAll 和智能提交。普通提交优先使用索引。只有 all 与 mixed 同时生效时才把未跟踪文件纳入全部提交。始终和从不写用户设置，提示过期或路径属于嵌套仓库时停止。
- [Windows 双仓对照](docs/diagnostics/2026-12-22-p09/parity-git-05-smart.md)记录固定版 30 个和 Alula 32 个快照。固定版直接纳入弹窗期间新增的文件，Alula 要求重新确认后才生成相同提交。另一仓库与忽略文件保持原状。普通入口空窗稳态 220.3 MiB。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 单线程 304 通过、31 忽略，Clippy 零告警。Flutter 八批覆盖 557 个文件，3,468 通过、13 跳过。
- 下一步核对 #641 合并与关闭状态，再从最新 main 处理 #642。阶段审查留给 #710。

### P09 / feat-031 · 按索引提交并核对作者与提交结果（#640）

- #639 的 [PR #739](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/739) 在 6da87fc8 同一提交重跑失败项后 19 项检查通过，合入 5e85ca87，issue 已关闭。
- #640 新增普通提交和明确提交暂存更改两条命令，按仓库读取提交身份要求与保存提示策略。仅提交保留编辑，保存并提交重新暂存涉及的文件。提示期间检查分支、HEAD、索引和输入变化，按仓库阻止重复写入。
- [Windows 对照](docs/diagnostics/2026-12-22-p09/parity-git-05-commit.md)覆盖 16 对快照和五个相同的提交对象。缺身份、锁冲突和取消保留草稿。固定版 Windows 多行草稿用 CRLF，Alula 用 LF，提交消息一致。空窗稳态 220.5 MiB。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 通过。Rust 单线程 304 通过、31 忽略，Clippy 零告警。Flutter 八批覆盖 556 个文件，3,466 通过、13 跳过。
- 下一步核对 #640 合并与关闭状态，再从最新 main 处理 #641。阶段审查留给 #710。

### P09 / feat-031 · 载入和恢复提交模板并浏览输入历史（#639）

- #638 的 [PR #738](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/738) 在 b083c6ae 上 19 项检查通过，合入 53127f5e，issue 已关闭。
- #639 新增精确的模板配置读取，支持自动载入、手动恢复、分仓输入历史与首尾方向键。自动刷新保留编辑，手动读失败不清空。100 条包含当前草稿，历史另有单仓和持久化预算。
- [Windows 双仓对照](docs/diagnostics/2026-12-22-p09/parity-git-05-template.md)覆盖 16 个同名步骤、左仓初值、102 次后退与返回原稿。缺失和目录路径时固定版清空，Alula 保留原文。空窗稳态 215.5 MiB。Git 通知测试再次在异步状态刷新期间超时，将该用例的等待上限改为 300 次，每次 40 ms，保留通知与索引断言。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 全绿。Rust 单线程 303 通过、31 忽略，Clippy 零告警。LNG-09 清理目录时遇到文件占用，已独立分组复测。Flutter 八批覆盖 555 个文件，3,464 通过、13 跳过。
- 下一步核对 #639 合并与关闭状态，再从最新 main 处理 #640。阶段审查留给 #710。

### P09 / feat-031 · 按仓库隔离 SCM 提交输入与消息验证（#638）

- #637 的 [PR #737](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/737) 在 460117e2 上 19 项检查通过，合入 1fac3b0b，issue 已关闭。
- #638 多行提交框按真实仓库路径保留草稿，支持显隐、自动行数、上下输入框焦点命令和 Ctrl/Cmd+Enter。主题和正文的 UTF-16 超长警告可点击选中原文。组词期间和输入框隐藏时不提交。
- [Windows 双仓对照](docs/diagnostics/2026-12-22-p09/parity-git-05-input.md)记录配置热更新、中文组词模拟、Emoji、粘贴、焦点和钩子失败。固定版同时呈现两框，Alula 只显示当前框并对失败原因脱敏。空窗稳态 223.7 MiB。基线两项超时或临时文件占用，原提交复测通过。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 全绿。Rust 单线程 302 通过、31 忽略，Clippy 零告警。Flutter 七批覆盖 554 个文件，3,461 通过、13 跳过。
- 下一步核对 #638 合并与关闭状态，再从最新 main 处理 #639。阶段审查留给 #710。

### P09 / feat-031 · 从 Quick Diff 预览暂存或还原当前块（#637）

- #636 的 [PR #736](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/736) 在 4404f334 上 19 项检查通过，合入 51f5a0cf，issue 已关闭。
- #637 预览按钮绑定工作树块和索引基准，暂存只改目标块，确认还原前后校验版本。取消保留原文和焦点，成功关闭预览并回到编辑器。基线 FS-07 两次未等到 Git 标记，已修正测试的有界等待与路径判断。Emmet 首次清理临时目录遇到文件占用，复测通过。
- [Windows 对照](docs/diagnostics/2026-12-22-p09/parity-git-06-gutter.md)7 步文本、磁盘、索引和活动行一致。还原增加确认，列号与固定版不同。另测取消、外部改索引、撤销后旧按钮。空窗稳态 220.0 MiB。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 全绿。Rust 单线程 302 通过、31 忽略，Clippy 零告警。Flutter 七批覆盖 553 个文件，3,458 通过、13 跳过。
- 下一步核对 #637 合并与关闭状态，再从最新 main 处理 #638。阶段审查留给 #710。

### P09 / feat-031 · 只还原选区或单个差异块（#636）

- #635 的 [PR #735](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/735) 在 8cb16fad 上 19 项检查通过，合入 768eceb9，issue 已关闭。#634 和 #635 的 Linux LNG-09 本地历史清理首次超时，原提交重跑通过，后续独立排查保留运行 [50913485188](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/50913485188) 和 [50927575134](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/50927575134)。
- #636 复用 P04 还原映射和版本检查，工作树快捷键、预览按钮、比较按钮共用单次撤销。异步等待期间文档、视图、索引或选区变化时取消。
- [Windows 实测](docs/diagnostics/2026-12-22-p09/parity-git-04-revert.md)18 组索引不变，17 组非陈旧样本文本和撤销后全文一致。保留跨块多选，不主动写盘。固定版保存时序差异、陈旧输入和未验收项见报告。空窗稳态 218.9 MiB。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 全绿。Rust 单线程 302 通过、31 忽略，Clippy 零告警。Flutter 七批覆盖 552 个文件，3,454 通过、13 跳过。
- 下一步核对 #636 合并与关闭状态，再从最新 main 处理 #637。阶段审查留给 #710。

### P09 / feat-031 · 安全清理未跟踪文件和目录（#635）

- #634 的 [PR #734](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/734) 在 f99ec15f 上 19 项检查通过，合入 f5d09bde，issue 已关闭。首次 CI 中 Windows P08 语言服务进程状态等待、Linux LNG-09 本地历史清理超时，同一提交重跑通过。
- #635 逐一复核未跟踪路径及磁盘内容，区分混合操作、仅还原已跟踪项和只清理未跟踪项。回收失败后另行确认剩余清单，取消不做永久删除。忽略文件、嵌套仓库和链接目标均保留。
- [Windows 实测](docs/diagnostics/2026-12-22-p09/parity-git-04-clean.md)对照回收、永久删除及占用后取消，共 15 步。规范化 Windows 路径后，系统回收站核实两端各有对应的 3 个条目。空窗稳态 219.1 MiB。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 全绿。Rust 单线程 302 通过、31 忽略，Clippy 零告警。Flutter 七批覆盖 551 个文件，3,450 通过、13 跳过。
- 下一步核对 #635 的关联 PR 合并与关闭状态，再从最新 main 继续 #636。#633、#634 均见 P08 Windows 同一测试超时，单独排查时保留并发条件。阶段审查留给 #710。

### P09 / feat-031 · 确认并丢弃已跟踪文件的工作区修改（#634）

- #633 的 [PR #733](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/733) 在 d38d3dde 上 19 项检查通过，合入 2d0479c0，issue 已关闭。
- #634 支持从行内、右键、命令和工作树组确认还原。按路径从索引生成临时副本，复核磁盘、索引和引用后替换。取消、外部改写、只读和部分失败逐项核对，保留暂存与未保存编辑。
- [Windows 实测](docs/diagnostics/2026-12-22-p09/parity-git-04-discard.md)含 MM、MD、双仓库、选择范围与失败清单。固定版在确认后覆盖外部改写及普通只读文件，Alula 拒绝这些写入。固定版额外加锁后其余项仍成功。窄侧栏原有 Ctrl 多选测试暴露点击区域重叠，把操作按钮限制在 24 像素后通过。空窗稳态 217.8 MiB。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 全绿。Rust 单线程 301 通过、31 忽略，Clippy 零告警。Flutter 七批覆盖 550 个文件，3,445 通过、13 跳过。
- 下一步核对 #634 的关联 PR 合并与关闭状态，再从最新 main 继续 #635。阶段审查留给 #710。

### P09 / feat-031 · 从行号栏预览并导航修改（#633）

- #632 的 [PR #732](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/732) 在 aef19933 上 19 项检查通过，合入 611f968f，issue 已关闭。
- #633 行号栏支持点击显示与关闭内嵌比较。Alt+F3 在同一来源内循环，Alt+F5 只跳转，Shift 反向。支持来源切换、键盘回焦与编辑后更新。修复原本干净的文件保存后、Git 尚未刷新时预览提前消失的问题。
- [Windows 实测](docs/diagnostics/2026-12-22-p09/parity-git-06-peek.md)16 个共同步骤的活动行、显隐及打开时的来源和序号一致。仅展示改动行，固定版另有上下文与操作。整行替换的列位置因输入方式不同。普通入口空窗稳态 219.7 MiB。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 全绿。Rust 单线程 300 通过、31 忽略，Clippy 零告警。Flutter 七批覆盖 549 个文件，3,444 通过、13 跳过。
- [首次 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/50888467399) 中 Linux 等待未保存导航超时。将保存测试移至独立仓库，先核对初始编辑器文本和工作台内 Git 列表。Windows Rust 进程生命周期测试也超时，本地并发重测两项通过，未改 Rust。
- 下一步核对 #633 的关联 PR 合并与关闭状态，再从最新 main 继续 #634。阶段审查留给 #710。

### P09 / feat-031 · 编辑器行号栏的 Git 增删改（#632）

- #631 的 [PR #731](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/731) 在 31d4d78f 上 19 项检查通过，合入 2da792ec，issue 已关闭。
- #632 复用现有行号绘制器和 Git 主题颜色，以索引、可选 HEAD 与实时缓冲区比较。按视图合并输入并复用基准，滚动沿用行表。仓库切换取消旧读取，忽略过期结果，关闭装饰清空标记。
- [Windows 实测](docs/diagnostics/2026-12-22-p09/parity-git-06-quick.md)含未保存、撤销、空白变化、分屏、首行删除和空文件。暂存后固定版仍显示旧分类，重开后与 Alula 一致。快速切换为受控异步测试。普通入口空窗稳态 220.4 MiB。
- `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 全绿。Rust 单线程 300 通过、31 忽略，Clippy 零告警。Flutter 七批覆盖 548 个文件，3,441 通过、13 跳过。
- 下一步核对 #632 的关联 PR 合并与关闭状态，再从最新 main 继续 #633。阶段审查留给 #710。

### P09 / feat-031 · 从暂存差异中按选区取消暂存（#631）

- #630 的 [PR #730](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/730) 在 fdf0c20b 上 19 项检查通过，合入 13131dbf，issue 已关闭。
- #631 接入索引侧只读选区和组合快捷键。先定位右侧选区，再反向应用对应的索引补丁。写入前复核 HEAD、两侧内容、补丁和选区，工作树新增编辑保持不变。
- [Windows 对拍](docs/diagnostics/2026-12-22-p09/parity-git-03-unlines.md)中八组索引、工作树和补丁一致。外部暂存后 Alula 拒绝旧选择。固定版采样时仍显示旧文本，Alula 已更新并保持焦点。另验二进制不可用。普通入口空窗稳态 221.0 MiB。
- 首轮字体规范检查发现硬编码字体，改用 WorkbenchFonts.editorText 后重采、重测，18 项专测通过。`cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 全绿。Rust 单线程 300 通过、31 忽略，Clippy 零告警。Flutter 七批覆盖 547 个文件，3,438 通过、13 跳过。
- 下一步核对 #631 关联 PR 合并和关闭状态，再从最新 main 继续 #632。阶段审查留给 #710。

### P09 / feat-031 · 按行和多段选区暂存修改（#630）

- #629 的 [PR #729](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/729) 在 2f3cd83a 上 19 项检查通过，合入 80bab79e，issue 已关闭。
- #630 接入普通编辑器、工作区比较右侧和快捷键，按 UTF-16 选区投影到行。基于索引原文保留已有暂存，重新校验文档、选区与索引后写入，未保存编辑不落盘。
- [固定版和 Windows Release 实测](docs/diagnostics/2026-12-21-p09/parity-git-03-lines.md)中 14 组索引、磁盘、cached 和剩余补丁一致。显式传入旧内容时固定版可暂存，Alula 拒绝等待期间已失效的选区。普通入口空窗稳态 217.6 MiB。
- 前两轮分别遇到文件树标记等待超时、Emmet 清理文件占用和 Git 通知等待超时。第三轮 Flutter 全绿，Rust P08 LSP 进程数断言失败。保留原用例与断言，Rust 设 RUST_TEST_THREADS=1，Flutter 分批降低并发。最终通过 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh`。Rust 300 通过、31 忽略，Clippy 零告警。Flutter 七批覆盖 546 个文件，3,435 通过、13 跳过。
- 下一步核对 #630 的 PR 和关闭状态，再从最新 main 继续 #631。阶段审查留给 #710。

### P09 / feat-031 · 单个差异块暂存和取消暂存（#629）

- #628 的 [PR #728](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/728) 在 2ece0e94 上 19 项检查通过，合入 792a3660，issue 已关闭。
- #629 将面板内联和并排视图的块首行映射回补丁。写入前复核状态、两侧资源和补丁。Rust 监督器限制为索引写入，反向操作保留其他已暂存片段。最终统一按钮列宽度，测试核对相邻行左边缘。
- [固定版与 Windows Release 对照](docs/diagnostics/2026-12-21-p09/parity-git-03-hunk.md)记录七个一致步骤，以及外部改写后拒绝旧操作的差异。仅支持可定位的 Git 文本补丁。普通入口空窗稳态 223.7 MiB。
- 最终完整重跑 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub`、`bash init.sh` 全绿。Rust 300 通过、31 忽略，Clippy 零告警。Flutter 七批覆盖 545 个文件，3,432 通过、13 跳过。
- 下一步核对 #629 的 PR 和关闭状态，再从最新 main 继续 #630。阶段审查留给 #710。

### P09 / feat-031 · Git 比较同步未保存内容与索引变化（#628）

- #627 的 [PR #727](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/727) 在 7c008c5c 上 19 项检查通过，合入 1442f60c，issue 已关闭。
- #628 的工作区比较读取共享文档，按版本和 dirty 更新。Git 快照变化时重读基准，丢弃过期结果。关闭未修改编辑器时保留脏文档、修改路径和比较，暂存后按设置关闭匹配的工作区比较。
- [十步 Windows 对照和截图](docs/diagnostics/2026-12-21-p09/parity-git-06-dirty.md)记录两端文本、选区、dirty、磁盘哈希、索引及分支。失焦刷新与撤销选区存在差异。普通入口空窗稳态 224.6 MiB。
- 改名回归先验证默认设置下暂存后的空差异，再等待改名补丁。修正后完整重跑 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 与 `bash init.sh` 全绿。Rust 299 通过、31 忽略，Clippy 零告警。Flutter 七批覆盖 544 个文件，3,430 通过、13 跳过。
- 下一步核对 #628 的关联 PR 与合并状态，确认关闭后从最新 main 接续 #629。阶段审查留给 #710。

### P09 / feat-031 · Git 差异版本选择（#627）

- #626 的 [PR #726](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/726) 在 93376597 上 19 项检查通过，合入 abc15c9a，issue 已关闭。
- #627 为 SCM 两组资源绑定显式 URI 与版本。补丁面板复用 P04，工作区侧可进入共享文档编辑器。新增、删除与无 HEAD 用单资源展示，关闭 Git 差异时保留这些单资源与普通文件。
- [固定版与 Windows Release 对照](docs/diagnostics/2026-12-21-p09/parity-git-06-diff.md) 记录 13 个场景。工作区行的“打开 HEAD”在 MM 上取索引内容，两端一致。Alula 保留独立 Git 面板和有界预览。普通入口空窗稳态 219.7 MiB。
- 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 与 `bash init.sh` 全部通过。Rust 299 通过、31 忽略，Clippy 零告警。Flutter 分七批覆盖 543 个文件，3,428 通过、13 跳过。
- #627 合并且关闭后继续 #628。P06 与 #710 保留原状态。

### P09 / feat-031 · SCM 重命名和二进制文件（#626）

- #625 的 [PR #725](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/725) 在 4c68cb0e 上 19 项检查通过，合入 9287208a，issue 已关闭。
- #626 在单项和批量路径上按资源侧识别改名，旧新路径在同一条 Git 命令处理，复制和改名后的继续编辑只更新目标。接入 git.similarityThreshold，按 Git 的二进制判定关闭文本行操作。
- [固定版和 Windows Release 对照](docs/diagnostics/2026-12-21-p09/parity-git-03-special.md) 记录路径、对象 ID、零字节替换、目录冲突与仅大小写变化。普通入口空窗稳态 215.5 MiB。
- 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 与 `bash init.sh` 全部通过。Rust 299 通过、31 忽略，Clippy 零告警。Flutter 分七批覆盖 542 个文件，3,425 通过、13 跳过。首次运行中 FS-07 三个平台变体和 Git 失败通知用例超时，未改动的 main 9287208a 在相同负载下复现了四处断言失败。负载回落后原样复测两个文件 11 项全过，再跑完整门禁通过。
- 下一步在 #626 合并且关闭后继续 #627。P06 与 #710 保留原状态。

### P09 / feat-031 · SCM 多选与分组暂存（#625）

- #624 的 [PR #724](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/724) 在 e466f18e 上首次 CI 的 LNG-18 过滤断言失败。独立复测通过，原提交重跑失败任务后 19 项检查通过，合入 3f998df7，issue 已关闭。
- #625 复用 SCM 选择和单仓写入锁，按资源侧区分选中、全部、已跟踪、未跟踪、已解决冲突与取消暂存。读回状态并显示失败路径，允许单独处理。
- [固定版和 Windows Release 复测](docs/diagnostics/2026-12-21-p09/parity-git-03-batch.md) 记录跨组同名项、右键未选行、剩余选择、索引与部分失败。普通入口空窗稳态 212.3 MiB。
- 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 与 `bash init.sh` 全部通过。Rust 299 通过、31 忽略，Clippy 零告警。Flutter 分七批覆盖 541 个文件，3,422 通过、13 跳过。
- 下一步在 #625 合并且关闭后继续 #626。P06 与 #710 保留原状态。

### P09 / feat-031 · SCM 单文件暂存和取消暂存（#624）

- #623 的 [PR #723](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/723) 在 316d6264 上 19 项检查通过，合入 6c1a6870，issue 已关闭。
- #624 在单仓写入期间复核 HEAD、分组、路径和状态，拦截目录替换和旧控件。对注入的 Git 执行器也使用字面路径。保留单路径 reset 对空仓和部分暂存的恢复行为。
- [固定版和 Windows Release 复测](docs/diagnostics/2026-12-21-p09/parity-git-03-file.md) 记录索引 blob、工作树字节、同名双组和邻近文件。普通入口空窗稳态 219.5 MiB。
- 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 与 `bash init.sh` 全部通过。Rust 299 通过、31 忽略，Clippy 零告警。Flutter 分七批覆盖 540 个文件，3,417 通过、13 跳过。
- 下一步在 #624 合并且关闭后继续 #625。P06 与 #710 保留原状态。

### P09 / feat-031 · SCM 打开文件和定位（#623）

- #622 的 [PR #722](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/722) 在 6ae643c8 上 19 项检查通过，合入 ef14a8b5，issue 已关闭。
- #623 增加 Git 文件命令、行内操作与上下文菜单。多选按根与资源组识别，跳过删除项，工作区和暂存区同路径只打开一次。复用当前编辑器组、脏文档、文件树与系统文件管理器。
- [固定版和 Windows Release 复测](docs/diagnostics/2026-12-21-p09/parity-git-02-reveal.md) 记录跨仓库同名文件、键盘、选区、外部移动与两类定位。普通入口空窗稳态 220.7 MiB。
- 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 与 `bash init.sh` 全部通过。Rust 298 通过、31 忽略，Clippy 零告警。Flutter 分七批覆盖 539 个文件，3,413 通过、13 跳过。首次全量时 FS-07 三个变体未等到未跟踪标记，原断言下独立与整套复测都通过。
- 下一步在 #623 合并且关闭后继续 #624。P06 与 #710 保留原状态。

### P09 / feat-031 · SCM 操作按钮和状态栏（#622）

- #621 的 [PR #721](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/721) 在 7b474021 上 19 项检查通过，合入 990a4606，issue 已关闭。
- #622 从活动仓库快照选择提交、发布分支或同步更改，显示分支名、修改标记和上下行计数。已暂存的普通提交复用原写入路径。未交付的签出、发布、修改上次提交和同步仍禁用。
- [固定版和 Windows Release 对照](docs/diagnostics/2026-12-21-p09/parity-git-02-actions.md) 覆盖空仓、游离 HEAD、上游和分叉等十种状态，另测切仓、设置、键盘焦点与旧进度。普通入口空窗稳态 219.5 MiB。
- 本地 `cargo fmt --check`、`bash scripts/build_core.sh`、`flutter analyze --no-pub` 与 `bash init.sh` 全部通过。Rust 298 通过、31 忽略，Clippy 零告警。Flutter 分七批覆盖 538 个文件，3,408 通过、13 跳过。
- 下一步在 #622 合并且关闭后继续 #623。P06 与 #710 保留原状态。

### P09 / feat-031 · SCM 徽章和文件装饰（#621）

- #620 的 [PR #720](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/720) 在 208ae987 上 19 项检查通过，合入 42123426，issue 已关闭。
- #621 按 Git 资源组与可见仓库汇总活动栏数量，Explorer、编辑器标签和 SCM 资源行按主题显示。忽略文件只有灰色，目录汇总跳过删除。仓库关闭、设置热切或外部清空后清理状态。
- [固定版和 Windows Release 对照](docs/diagnostics/2026-12-21-p09/parity-git-02-badge.md) 覆盖双仓八组计数和 61 处状态颜色，验证仅显示左仓、恢复双仓和关闭右仓。普通入口空窗稳态 218.7 MiB。
- 本地全量门禁通过，Rust 297 通过、31 忽略，Flutter 537 个文件共 3,405 通过、13 跳过。
- 下一步在 #621 合并且关闭后继续 #622。P06 与 #710 保留原状态。

### P09 / feat-031 · SCM 树、紧凑目录和排序（#620）

- #619 的 [PR #719](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/719) 在 670d6087 上 19 项检查通过，合入 426e5276，issue 已关闭。
- #620 在 SCM 视图菜单中提供列表、树及名称、路径和状态排序。按工作区恢复选择的模式和列表排序，按仓库与组保留折叠路径。选择、键盘定位及菜单核对资源身份，排序后旧菜单失效。
- [固定版和 Windows Release 证据](docs/diagnostics/2026-12-21-p09/parity-git-02-tree.md) 覆盖七次视图顺序对照共 68 行，另测分组折叠、范围选择、跨组移动、真实 Git 刷新及配置。普通入口空窗稳态 221.7 MiB。
- 本地全量门禁通过，Rust 296 通过、31 忽略，Flutter 536 个文件共 3,403 通过、13 跳过。
- 下一步在 #620 合并且关闭后继续 #621。P06 与 #710 保留原状态。

### P09 / feat-031 · SCM 资源分组（#619）

- #618 的 [PR #718](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/718) 在 5f6f44cb 上 19 项检查通过，合并到 bcbb60fe，issue 已关闭。首轮 LNG-09 在删除测试目录前等待本地历史写入失败，该文件本地单跑 17 项通过，原提交重跑失败作业通过。
- #619 对齐四组顺序、七种冲突码、资源状态标记、删除线、重命名路径及空组规则。按仓库落实 git.untrackedChanges 和 git.alwaysShowStagedChangesResourceGroup，关闭自动刷新时仍响应显式设置变化。冲突行暂存需确认，移除混合资源一侧不向另一侧转移选择。
- [固定版及 Windows Release 复测](docs/diagnostics/2026-12-20-p09/parity-git-02-groups.md) 对照八种状态和 21 次资源行出现，另用双根和真实 Git 验证多选锚点、旧动作失效及 MM 两侧操作。普通入口空窗稳态 214.1 MiB。
- 本地全量门禁通过，Rust 296 通过、31 忽略，Flutter 535 个文件共 3,399 通过、13 跳过。
- 下一步在 #619 合并且关闭后继续 #620。P06 和 #710 保持原状态。

### P09 / feat-031 · Git 写入失败恢复（#618）

- #617 的 [PR #717](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/717) 在 68881e28 上重跑后 19 项通过，合并到 945a9a77，issue 已关闭。首轮 LNG-09 清理临时本地历史时失败。
- #618 增加索引锁、引用锁、引用变化、权限和空间分类。失败后重读原根，保留只读刷新。仅当写入前后状态可核对且一致时提供一次显式重试。Git 在引用锁失败时仍可能重建 TREE，因此提交按暂存条目比对。ABI 两端同步到 123。
- [固定版、复测与证据](docs/diagnostics/2026-12-20-p09/parity-git-20-lock.md) 记录 Windows Release 独立仓库、ACL 和外部锁，以及工作台测试中的模拟 ENOSPC 和未保存编辑。普通空窗稳态 218.7 MiB。跨平台设备及完整视觉验收仍待补。
- 全量门禁通过，Rust 296 通过、31 忽略，Flutter 534 个文件共 3,394 通过、13 跳过。初测发现 TREE 缓存变化、BOM 被解码跳过及输出行需滚动，已修正并回归。
- 下一步在 #618 合并且关闭后继续 #619。P06 和 #710 保持原状态。

### P09 / feat-031 · 仓库状态刷新（#617）

- #616 的 [PR #716](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/716) 在 492d9c82 上重跑失败作业后 19 项通过，合并到 c3f792ab，issue 已关闭。首轮 Windows 运行时文件占用，SRC-08 在 SCM 就绪时筛选被清空。后者本地四次单跑通过，根因未确认。
- #617 按物理根记录版本、HEAD、分支和双列状态，合并文件与 Git 元数据变化，按窗口读取 git.autorefresh。手动刷新可替换首次慢读，旧结果不回写。中断或拒绝的 Git 读取保留搜索上次可用范围。
- [固定版、复测步骤与证据](docs/diagnostics/2026-12-20-p09/parity-git-01-refresh.md) 记录 Windows Release 和临时 Git 夹具。普通入口空窗稳定态 216.7 MiB。固定版窗口失焦时等待焦点，自动刷新时序和跨平台设备仍有验收缺口。
- 修正键盘测试固定延时，HTML 重命名临时目录文件占用在单跑及再跑全量时未复现。最终 Rust 294 通过、31 忽略，Flutter 533 个文件共 3,392 通过、13 跳过。格式、核心构建、Clippy、静态检查、bash init.sh 通过。
- 下一步在 #617 合并且关闭后继续 #618。P06 和 #710 保持原状态。

### P09 / feat-031 · 仓库选择与重开（#616）

- #615 的 [PR #715](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/715) 在 13cf2d8e 上 19 项检查通过，已合并到 1dba7f88，issue 已关闭。
- #616 接通 SCM 仓库列表、打开、关闭当前或其他仓库及重新打开。按物理根区分同名仓库，分开维护键盘焦点、活动目标和可见集合。切换后旧视图的操作失效。
- [固定版和 Windows 实测](docs/diagnostics/2026-12-20-p09/parity-git-01-repos.md) 记录双根、外部仓库、退出重启、空态和草稿。Windows Release 关闭其他仓库后重启保留 right 及其输入，重开 left 恢复原草稿。五份文件 SHA-256 不变。空窗稳定态 217.1 MiB。多仓库采用标签切换，像素和跨平台实机仍待验。
- 最终 Rust 294 通过、31 忽略，Flutter 532 个文件共 3,388 通过、13 跳过。格式、核心构建、Clippy、静态检查、bash init.sh 通过。GitNexus 覆盖 11 个文件，风险中等。
- 下一步在 #616 合并且关闭后继续 #617。P06 和 #710 保持原状态。

### P09 / feat-031 · 父仓库与所有权授权（#615）

- #614 的 [PR #714](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/714) 在 0d192498 上 19 项检查通过，已合并到 9061d949，issue 已关闭。
- #615 区分工作区外的父仓库和 Git 的所有权拒绝。父仓库只记忆明确选择的路径。写入 Git 例外前确认完整路径，Rust 重新核对目标。ABI 122。两项操作均不授予工作区信任。
- [固定版、夹具与验收](docs/diagnostics/2026-12-20-p09/parity-git-01-trust.md) 记录普通开发窗口的跨进程记忆与扩展测试模式的差异。Windows Release 初始及取消后均为 1 个父仓库候选、2 个所有权异常候选，确认后重启只打开父仓库和 alpha。beta 仍被拦截。空窗稳定态 218.5 MiB。
- 首轮 CFG-07 的父仓库前提需显式授权。补充授权前后断言后全量复测通过。Rust 工作区 294 通过、31 忽略，Flutter 覆盖 531 个文件，3,386 通过、13 跳过。格式、构建、Clippy、静态检查、bash init.sh 通过。GitNexus 全范围分析 20 个文件，风险中等。
- #615 首个 PR 提交在 Ubuntu 的 SRC-08 两次未等到预期搜索结果。补齐 SCM 就绪、选中与焦点检查，保留匹配断言。LNG-18 在原提交复跑通过。修改后本地全量复测通过，计数同上。
- 下一步在 #615 合并且关闭后继续 #616。P06 和 #710 保持原状态。

### P09 / feat-031 · 多根仓库发现（#614）

- #613 的 [PR #713](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/713) 在 d7bd3556 上 19 项检查通过，包括此前失败的 Ubuntu 探测测试，已合并到 0e84f89a，issue 已关闭。
- #614 接通多根、活动文件和目录扫描选项。Rust 有界遍历，Git 验证真实工作树，ABI 121。更新设置、移除根和切换编辑器会淘汰旧结果。修复了打开同一仓库文件打断慢查询的问题。
- [夹具与验收](docs/diagnostics/2026-12-20-p09/parity-git-01-discover.md) 记录固定版和 Alula 对照。原生窗口仓库数随配置和根变化依次为 3、4、3、1，6 个样本文件及工作区清单哈希不变。按固定版实测修正 openEditors 对已有归属文件的处理。空窗稳定态 221.5 MiB。
- Rust 工作区 293 通过、31 忽略，Flutter 全部 530 个文件共 3,384 通过、13 跳过。cargo fmt、构建核心、Clippy、flutter analyze、bash init.sh 和项目校验通过。
- 下一步在 #614 合并且关闭后继续 #615，处理父目录和不安全仓库授权。P06 和 #710 保持原状态。

### P09 / feat-031 · Git 输出与诊断（#613）

- #612 的 [PR #712](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/712) 在 348a7d41 上 19 项检查通过，合并到 9f081c28，issue 已关闭。Linux SRC-08 等待匹配曾超时，同一提交复跑通过，原因尚未确定。
- #613 接入 git.showOutput、git.commandsToLog、进度、取消读查询和按仓库刷新。Rust 只向诊断层提供分类和受限摘要，ABI 120。日志与 JSON 共用记录，写操作不自动重放。
- [夹具与验收](docs/diagnostics/2026-12-20-p09/parity-git-20-output.md) 记录固定版与工作台截图、两个同名仓库交错执行、失败、取消、焦点、历史淘汰、通知、重试和导出。Windows 空窗 Private Bytes 稳定态 220.6 MiB。
- 首轮全量测试发现输出组件硬编码字体。改用工作台等宽字体后，cargo fmt、构建核心、Rust 工作区、Clippy、flutter analyze 与 bash init.sh 全绿。Flutter 共 529 个文件，3,382 通过、13 跳过。GitNexus 变更分析为 CRITICAL，覆盖 ABI 握手和共享 Git 调用路径。
- PR #713 首轮 Ubuntu Git 探测测试两次在不同步骤返回 Unusable。为可能并发启动进程的三个 Unix 单元测试加互斥保护，保留原始断言、超时和产品行为。
- 下一步在 #613 合并且关闭后继续 #614。P06 前置仍保留，阶段审查留到 #710。

### P09 / feat-031 · 受监督的 Git 请求（#612）

- 从 #611 的 [PR #711](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/711) 合并提交 ac52c6e6 继续。上票 19 项 CI 通过，已关闭。本票 GitCli 接入 Rust 进程监督，ABI 119。同一刷新序号内查询，切根、关窗、设置变化取消旧读。已开始的写入不因登记失败被终止，结果不明时重新读取当前仓库。
- [夹具与验收](docs/diagnostics/2026-12-20-p09/parity-git-20-runner.md) 覆盖真实 Git 仓库、限额、带后代的慢进程、编辑保存、切根和退出。原生窗口关闭先等到 14.58 秒超时，移到原生关闭前取消后复测耗时 168 ms，父子 PID 在 73 ms 内退出。空窗 Private Bytes 稳定态 216.8 MiB。
- cargo fmt、flutter analyze、bash init.sh 和仓库校验通过。Rust 288 通过 / 31 忽略。Flutter 全部 528 个文件首轮 3,378 通过 / 13 跳过。GitNexus 完整分析为 CRITICAL，涉及 ABI 版本，复跑流程数有波动。
- PR #712 首轮 CI 两个搜索分片失败。GitRunFailure 恢复 ProcessException 兼容性，并用失效工作目录回归。Windows 进程树断言按实际夹具父子身份核对。修复后完整门禁 3,379 通过 / 13 跳过，原生关窗复测 215 ms。
- 下一步在 #612 合并后继续 #613。P06 与平台验收缺口仍保留，阶段审查留到 #710。

### P09 / feat-031 · Git 工具探测（#611）

- Rust editor-git 通过 ABI 118 返回位置、版本、能力与错误分类。SCM、Timeline 和搜索应用同一可执行文件和资源开关。[固定版对照、复测与证据](docs/diagnostics/2026-12-20-p09/parity-git-01-probe.md)
- Windows x64 Release 验证关闭 Git、失效工具、设置热更新和慢子进程取消。原仓库 HEAD、索引和修改文件保持一致。空窗进程树 30 秒稳定态 221.6 → 215.8 MiB。首次全量遇到目录占用与延迟启动 Git 遗留计时器，增加后台预检后原用例和新增测试所在串行组 54 项通过。最终 cargo fmt、Flutter analyze、bash init.sh 全绿，Rust 285 通过 / 31 忽略，Flutter 527 文件 3,376 通过 / 13 跳过。
- 下一步在 #611 合入后按序处理 #612。P06 缺口和跨设备验收仍保留，阶段复核留到 #710。

### Alula Code 0.4.0 Preview

- #608 和 #609 分别更新 flutter_svg 2.6.0 和 markdown 7.4.0。更新后的清单通过 `flutter pub get --enforce-lockfile`、静态分析与 Markdown、SVG 等 41 项专项测试。
- 迁移后的 Windows 本地分组复测覆盖 526 个 Flutter 测试文件，合计 3,370 项通过、13 项跳过。首次全量中的 CSS 快速修复用例在弹窗动画结束前断言，补充等待和关闭断言后重跑全部 16 个语言服务测试文件通过。Rust 符号定位取消用例首轮失败，单独及完整工作区重跑均通过。
- 合并全部依赖的 0.4.0 候选树再次完整执行 `bash init.sh`，Rust 281 项通过、31 项忽略，Clippy 和核心库构建通过，Flutter 526 个文件共 3,370 项通过、13 项跳过。PHP 进程数量断言在并发运行时曾失败，最终全量运行将该文件与 Git 状态测试分别串行执行。格式与 Flutter 静态分析通过。
- 应用版本 0.4.0。发布说明、平台包及验证限制见 `docs/releases/v0.4.0-preview.md`。发布结果以 GitHub 上对应标签及 Release 工作流为准。

### 0.4.0 Preview 准备 · Flutter 3.50.3 与桌面窗口迁移

- 合入 #602–607 后，在 #334 同步 Flutter 3.50.3、Dart 3.14.3 和 window_manager 0.7.2。切换到独立的 Material 库，更新三平台窗口绑定、构建依赖、离线字体目录和声明。主窗口与辅助窗口按引擎绑定，Windows 原生关闭请求进入工作台的确认流程。
- Windows x64 上两次执行 `flutter test -d windows --no-pub integration_test/desktop_window_test.dart` 通过，覆盖窗口标题、插件关闭请求与 WM_CLOSE。Release 可执行文件离线资源探针验证 252 项，本机未禁用网络。自动化打包与隔离网络检查另看 Release 工作流。
- Flutter 测试保留既有断言。更新独立 Material 提示查找，区分悬停提示与筛选器的 Esc，卸载后等待本地历史与工作区信任文件关闭。以全小写测试临时目录复验，Problems 面板显示 133 条诊断。
- 下一步跟踪 Windows 路径大小写。相同数据放在包含大写字母的临时目录时，面板显示 132 条，少了 JSON 诊断。核对已打开文档版本表与语言服务的 URI 大小写约定。#564 及 G-P08 保持原状态。

### P08 / feat-030 差异复测

- #601 首轮 Windows、Linux x64/arm64 打包通过，macOS x64/arm64 在 Xcode 16.4 编译 AVFoundation 时失败。两个应用构建工作流均指定 Xcode 26.3，保留架构选择和依赖锁。[后续检查](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/601/checks)。
- Windows 隔离分组 `bash init.sh` 全绿。Rust 281 通过，另跑 P08 集成 29/29。Flutter 526 个文件共 3,370 通过、13 跳过，最终 npm 复跑 17/17，静态分析无问题。详见[复测记录](docs/diagnostics/2026-12-12-p08/p08-fixes.md)。
- #568–579 和 #581–599 共 31 项完成本地实现和专项复测。#580 为已合并 PR。#601 已关联全部 31 项。下列计数按各自命令统计，部分用例重复，不相加。
- 下一步按 #564 继续跨平台设备、视觉对照、资源和故障恢复验收。快速切换时 minimap 偶发 UnknownDoc 提示另跟踪。P06/P07 依赖未满足，G-P08 保持未通过。
- #599 ZWJ 部分接受兼容通知 5、实际 UTF-16 7，3 个样本 19 步和 16 次部分通知对照。
- #598 内联工具栏悬停与设置持久化，鼠标、键盘、跳转和关闭 5/5。
- #597 行内、分段与显式替换，三种模式、焦点、版本及撤销联合 32/32。
- #596 npm 脚本树、缓存、清单监听、折叠与信任降级，联合 17/17。
- #595 CSS 颜色装饰与浮层测宽修复，10/10 可见，快速修复、撤销和旧回调等共 23/23。
- #594 ABI 117 Problems 树表全局排序、未打开导航与游标，固定端 260 条，Rust 3/3、工作台 9/9。
- #593 Emmet 内联默认关闭，首项精确匹配和片段停靠，普通补全及内联合跑 34/34。
- #592 Emmet 图片根内绝对路径与逐次批准回环，双端 10 组 3 轮，服务 40/40、工作台 2/2。
- #591 Emmet 包围原位预览，含多选、取消和撤销，工作台 12/12。
- #590 JSON 网络双端各 14 场景 3 轮，补回环直连；服务 5/5、工作台 1/1。
- #589 CSS/LESS 安全改名各 2 处，拒绝固定端会导致引用合并的同名目标，联合 2/2。
- #588 按真实事件顺序闭合 JSX/TSX 多光标，触发点 15，含非 BMP 标签与撤销重做 14/14。
- #587 TS Move to file 目标选择与新文件编辑、冲突、撤销和取消 6/6，TS 回归 13/13。
- #586 Rust CodeLens 声明本地 showReferences，真实 RA 默认/引用/扩展 0/2/6，FFI 2，工作台 6/6，未声明运行调试。
- #585 窗口和编辑器焦点切换执行 always 源操作，延时只保存一次，联合 20/20。
- #584 词元精度区分尾空白，跨行字符串、正则、未知区间和光标，保存回归 15/15。
- #583 真实 rust-analyzer 模块改名冲突自动回滚，实服 2/2、回归 5/5。
- #582 跨页括号与折叠，Rust 4/4、工作台 27/27。
- #581 74 模式打开与恢复 8/8，72 个直接语法入口和 2848 词元双端对照，主题回归 20/20。
- #579 Markdown 双根 Ctrl+T、未打开与脏缓冲、回收和 2000 限额，Rust 6 轮与工作台 17/17。
- #578 Markdown 媒体悬浮与网络阴性通过，Rust 2/2、工作台 6/6、Windows MP4 原生 1/1。
- #577 Markdown 链接定义整理，固定样本 2 处编辑，Rust 1/1、手动与保存工作台 3/3。
- #576 snippets 全局及用户选择器与两套 schema，诊断、切换、格式和保存双端及 Rust 3/3、工作台 3/3。
- #575 JSON 和 JSONC schema 颜色、局部引用双端对照，Rust 1/1、工作台 2/2。
- #574 三方言 quickfix 双端各 3 项，Rust 4/4、工作台 5/5。
- #573 四服务选择范围同输入对照通过，ABI 116 多光标与回退、工作台 6/6。
- #572 ABI 115 服务折叠，四服务 2/1/1/2、工作台与回退 17/17。
- #571 HTML、样式、JSON 文档符号 7/2/7 及层级对照通过，大纲和快捷键 4/4。
- #570 HTML 语义改名，双端对照及 F2、联动编辑、高亮 8/8 通过。
- #569 文档高亮按语义来源、语言和配置刷新。ABI 114，真实服务工作台 3/3、FFI 取消和过期、两端协议对照通过。
- #568 HTML 内嵌脚本定义、引用、参数提示。随包 Node 的协议及行为复核通过。真实服务工作台测试验证三组按键、未保存编辑、UTF-16、单次撤销和磁盘字节。[逐项证据](docs/diagnostics/2026-12-12-p08/p08-fixes.md)

### P08 工作台行为与固定版复核（#563）

- #562 已由 #580 合入 87511fe6 并关闭。#563 在相同产品代码上重放 74 个模式、9 例嵌入注入、6 组边界与保存、导航。外接 rust-analyzer 同时返回两处文本和一次文件改名，在核心层验证显式回滚。固定端首次 ZWJ 通知 5、增量 7，FFI 仍使用 UTF-16。未改变产品实现。
- 19 个独立跟踪项 #581～599 对应工作台着色、超限、保存、重构、诊断和建议等差异。#380 按交付项收尾，#564 保持长期开放。Windows 首轮 3,290 通过、9 跳过、FS-07 两个模拟平台变体失败。完整隔离分组复跑 `bash init.sh`，508/508 文件，3,292 通过、9 跳过。Rust 272 通过、22 忽略。FS-07 失败原因待查。
- 下一步按 docs/03 核对前置和分票。三轮快速关闭标签各有 61 条 minimap UnknownDoc 日志，单列排查关闭后的过期查询。#562 默认 Windows 并发首轮的保存、TS 整理、配置及调用层级失败仍需复查，不与 #565 的三个原问题合计。

[P08 工作台行为与固定版复核（#563）](docs/diagnostics/2026-12-12-p08/p08-behavior-review.md)

### P08 四个随附服务的行为复核（#562）

- #565 已由 #567 合入 ab13e137 并关闭。复核 HTML、样式、JSON、Markdown 的 27 个固定端独有键和 3 个 Alula 独有键。7 项有样本替代路径，23 项缺少对应服务方法，另有 snippets 选择器缺口。分拆 #568～579。
- 重跑静态与行为探针并严格比较结果，验证 Handlebars、三种样式、JSON/JSONC、snippets 与五个 Markdown 参与模式。Windows 默认 Flutter 首轮 3,271 通过、9 跳过、4 失败。相同代码按文件清单隔离分组，完整复跑 `bash init.sh` 通过，506/506 文件，3,275 通过、9 跳过。Rust 272 通过、22 忽略。
- 下一步按 #563 核对具体编辑和建议行为。#564 保持长期开放。

[P08 四个随附服务的行为复核（#562）](docs/diagnostics/2026-12-12-p08/p08-provider-behavior.md)

### P08 输入窗口与 Windows 门禁复验（#565）

- 默认基线 3,271 通过、12 跳过，TS 提取 1 失败。同一路径 E/e 对照分离两个盘符问题。真实自动导入在下一帧前复现 Rust 版本 4、输入窗口版本 1，修复后正文、焦点、队列与两次撤销一致。#409、#458 的历史时序无法唯一重建，已补事件边界断言。
- 串行相关用例 53/53，三个原始 CI 分组重放通过。默认并发完整门禁通过，Rust 272 通过、22 忽略，Flutter 3,275 通过、9 跳过。
- 下一步按 #562 复核静态声明与真实返回，再处理 #563。#564 按设备条件长期跟踪。

[P08 输入窗口与 Windows 门禁复验（#565）](docs/diagnostics/2026-12-12-p08/p08-stability.md)

### P08 / feat-030 语言能力与 Problems 阶段复核（#470、#380）

- [验收账本](docs/diagnostics/2026-12-12-p08/p08-stage-exit.md) 和 [逐项索引](docs/diagnostics/2026-12-12-p08/p08-delivery.md) 覆盖 LNG-01～21。89 个功能项分别由独立 PR 关闭，89 个 head 的 CI 通过，27 个有 Release 任务的 head 中 24 个失败。#561 合并树上的五种打包组合通过，按历史分别记账。
- 在 main 60f513b9 复跑固定参考，识别 74/74，原文和编辑后各 89/89 条声明通过。Windows 真实服务 20 项、文件与进程 7 项、工作台 21 项、Debug 桌面 2 项、Node 42 项通过。补充[能力探针](tools/vscode-parity/p08-provider-capabilities.mjs)与[逐键结果](docs/diagnostics/2026-12-12-p08/p08-provider-capabilities.json)。HTML、样式、JSON 和 Markdown 的静态 provider 共有键分别为 7/16、9/15、5/11、5/11。
- 阶段进入 in-progress。P04 已完成，P06/P07 仍在进行，三平台完整行 0/21。Windows 初次基线 3 项失败，三个文件共 7 项隔离复测通过。两次全量分组各失败 1 项。隔离目录后从头执行 `bash init.sh` 通过，Rust 272 通过、22 忽略，Flutter 506 个文件共 3,275 通过、9 跳过。格式、Clippy、构建、Flutter 分析通过，Harness 100/100。各轮配置与失败记录见账本 N.2。
- 下一步按 #562、#563、#564、#565 分别跟踪服务声明差异、固定版行为、原生桌面与恢复、Windows 并发稳定性。

### GitHub Actions / feat-029 THM-10 离线资源回归（Issue #560）

- `9b713217` 为六个 scope 登记 `captureOnlyIncludes`。用 Code OSS `4bda7217` 运行 `generate-bundled-grammars.mjs --check`，核对 89 条声明和 4 份 notice。用相同检出和 Flutter 3.47.8 执行 `offline-release-resources.py generate` 后仅语法目录摘要变化，复跑 `generate --check` 通过。
- CI 与 Release 预检运行 `python tools/vscode-parity/offline-release-resources.py check`。252 个源资源通过。临时副本中把语法目录换成 CRLF 仍通过，仅追加换行时报告该文件摘要差异并退出 1。归档解包、渲染和启动验证仍由 Release 执行。
- 本地执行工作流的分片命令，12 片各 42–43 个测试文件，506 个文件无重漏。两份工作流通过 actionlint。预览和用时对照见关联 PR。
- 下一步单独复查 Windows 的混合大小写临时目录。基线的代码操作、标记、分页和未打开文件诊断共 7 项在 `E:\AlulaTmp` 失败，换到 `E:\temp\alula560` 后 7 项通过。此处未改诊断逻辑。

### P08 LNG-21 / feat-030 内联建议完整、逐词与逐行接受（Issue #469）

- 复用版本化补全事务，按上下文分流 Tab 和逐词快捷键。固定版对照 19 步，逐项复测已接受范围、剩余候选、光标、回调、撤销与保存。首次 ZWJ 回调按 UTF-16 报告 7，固定版为 5。取消后复制和保存不含剩余预览。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-21-accept.md)
- [#468](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/468) 已由 [PR #558](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/558) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49766254940) 通过。

### P08 LNG-21 / feat-030 非 AI 内联建议预览与切换（Issue #468）

- 基于可取消的行末插入协议复放六个候选，固定版 Code-OSS 两种模式 12/12 校验。覆盖单行、多行、切换、禁用、焦点、IME、普通建议和过期结果。默认无提供方，预览保持版本、选区、dirty 和磁盘字节不变。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-21-ghost.md)
- [#467](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/467) 已由 [PR #557](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/557) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49756591971) 通过。

### P08 LNG-20 / feat-030 引用、调用与类型树命令和菜单（Issue #467）

- 固定版清单 21 条命令、40 个菜单条件、4 个键位逐项核对，桌面入口实测 23 / 24 条注册。补齐历史定位、设置驱动的位置输入、层级树菜单与前后导航，真实 TS 和 clangd 双根验证。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-20-refmap.md)
- [#466](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/466) 已由 [PR #556](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/556) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49742083156) 通过。

### P08 LNG-20 / feat-030 Search Result 语言与搜索编辑器职责（Issue #466）

- 固定版入口实测四项独占提供器、零独立命令。启用 text.searchResult 语法、前缀样式、行号默认值、补全、链接、符号和定义导航。复用 #118 与 #119 的保存、重开和重搜，验证多行 Unicode、无效路径、结果过期和空结果恢复。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-20-search.md)
- [#465](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/465) 已由 [PR #555](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/555) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49725236474) 通过。

### P08 LNG-20 / feat-030 配置文件动态补全与调试目标导航（Issue #465）

- 执行固定版配置辅助包并记录七项补全、Launch Targets 与 GitHub 配置处理器。按语言、文件名及 JSON 路径组合变量、上下文键和扩展清单，与现有 Schema 合并去重。空窗及双根验证写入、撤销和同名文件。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-20-config.md)
- [#464](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/464) 已由 [PR #554](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/554) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49719294501) 通过。

### P08 LNG-20 / feat-030 扩展清单贡献点、本地化导航与诊断（Issue #464）

- 固定版桌面入口实测六个提供器注册。接入五类文件 Schema、贡献点验证、隐式事件修复、语言覆盖补全、NLS 定义与引用以及 README / CHANGELOG 图片检查。编辑与撤销通过，未运行第三方扩展。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-20-ext.md)
- [#463](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/463) 已由 [PR #553](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/553) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49713939862) 通过。

### P08 LNG-20 / feat-030 npm 清单编辑与脚本参数预览（Issue #463）

- 映射 8 个静态、3 个运行时命令，双根验证脚本定位、依赖悬停与离线版本插入，锁文件与覆盖项对拍固定版函数。任务、安装和调试仅预览参数，执行归 P11。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-20-npm.md)
- [#462](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/462) 已由 [PR #552](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/552) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49701034153) 通过。
- #462 以及 #463 首轮 CI 的 TS 导入测试偶发重复匹配。Windows 延迟详情探针确认一个控件被标题和副标题重复命中，改按 ListTile 标题查找，仍断言唯一候选。详见 #463 记录。

### P08 LNG-19 / feat-030 真实能力驱动的双向类型层级（Issue #462）

- 逐个检查默认服务，未发现类型层级声明。额外 clangd 20.1.8 在受信任双根工作区验证父类、接口、同名子类型、跨文件 UTF-16 选区与重定位，协议夹具另验多根和晚到。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-19-types.md)
- [#461](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/461) 已由 [PR #551](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/551) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49696371354) 通过。

### P08 LNG-19 / feat-030 调用层级侧栏与多调用点（Issue #461）

- TS 3.8+ 调用层级接入侧栏与 Peek，保留 Rust LSP。实测传入与传出、跨文件多调用点、递归、分页、移除与重定位。协议夹具另验迟到响应与取消。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-19-calls.md)
- [#460](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/460) 已由 [PR #550](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/550) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49691055446) 通过。

### P08 LNG-19 / feat-030 References 侧栏和历史（Issue #460）

- Shift+Alt+F12 在主侧栏分组展示引用，实现查询和历史重查复用版本校验，支持复制、移除、清空与 F4。真实 TS 跨文件 4 处引用与 1 处实现通过，另验取消、无结果、512 条滚动、文件移除和工作区隔离。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-19-refview.md)
- [#459](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/459) 已由 [PR #549](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/549) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49685366643) 通过。

### P08 LNG-18 / feat-030 诊断关联位置与修复导航（Issue #459）

- 跨文件 TS 诊断的关联位置保留 UTF-16 范围，Problems、F8 与行内装饰共享版本校验。实测项目刷新淘汰旧操作，磁盘只读可定位，导入和修改字段后两个视图同步清除错误，计数 2 → 1 → 0。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-18-problemnav.md)
- [#458](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/458) 已由 [PR #548](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/548) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49676514579) 通过。

### P08 LNG-18 / feat-030 多来源 Problems 分组、排序和刷新（Issue #458）

- 按固定版区分树分组与表格严重性排序，读取默认视图并区分双根同名文件。实测 JS、TS、JSON 共 133 条诊断，分页、键盘复制、折叠、修复和删除后重算通过。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-18-problems.md)
- [#457](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/457) 已由 [PR #547](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/547) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49612451994) 通过。

### P08 LNG-17 / feat-030 Emmet 数值、图片、CSS 同步与命令清单（Issue #457）

- ABI 113 增加表达式、相对路径与内嵌图片尺寸、同规则 CSS 值同步，核对六种步长、23 条扩展命令及四种语言的原生与 Emmet 建议。固定版 13 组全文对拍通过。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-17-math.md)
- [#456](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/456) 已由 [PR #546](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/546) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49602878476) 通过。

### P08 LNG-17 / feat-030 Emmet 平衡选择与编辑点导航（Issue #456）

- ABI 112 保留选区方向，接入七项导航命令。固定版 10 组 139 个检查点通过，Windows 复验选区回退、历史重置、继续编辑和撤销。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-17-balance.md)
- [#455](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/455) 已由 [PR #545](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/545) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49593204863) 通过。

### P08 LNG-17 / feat-030 Emmet 包裹、拆合与标签变换（Issue #455）

- ABI 111 接入六项命令。固定版 65 组首次编辑全文一致，Windows 实测预览取消、多光标、一次撤销与工作区关闭。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-17-tags.md)
- 下一步单独跟踪 #544 的 Release 离线校验。五个打包任务均报 `assets/bundled_grammars/catalog.json` 摘要不符，#455 保持语法目录及发布证据不变。
- [#454](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/454) 已由 [PR #544](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/544) 合入并关闭。[对应提交 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49577059583) 通过。

### P08 LNG-17 / feat-030 Emmet 缩写、建议与语言映射（Issue #454）

- ABI 110 接入固定版 Emmet 引擎、命令、Tab 和现有片段事务。六组固定版对照，Windows 验证候选、语言映射、快捷键优先级、多光标、撤销和工作区进程回收。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-17-emmet.md)

- [PR #543](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/543) 已合入并关闭 #453。[精确提交主 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49559337481) 的 11 项检查通过，合入树与本地验收树一致。

### P08 LNG-16 / feat-030 PHP CLI 语法验证（Issue #453）

- ABI 109 按信任状态和 PHP 验证设置调度语法检查。Windows PHP 8.6.0 覆盖 Unicode 路径、打开、保存、输入、Problems 范围和修复清空。Rust 与工作台夹具验证超时、取消及进程树回收。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-16-lint.md)

- [PR #542](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/542) 已合入并关闭 #452。[同一提交主 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49539303308) 的 11 项检查通过，合入树与本地完整测试的文件树一致。[发布预检](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49539303220) 的五个平台通过 PHP 模块验证后均遇到现有 bundled grammar catalog 哈希不一致。

### P08 LNG-16 / feat-030 PHP 随附补全、悬浮与参数提示（Issue #452）

- ABI 108 将固定版 PHP 符号资料接入补全、悬浮和签名面板。独立对照 18 组。工作台验证配置热更新、缺解释器、相对 UTF-16 范围、参数高亮与进程回收。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-16-php.md)

- [PR #541](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/541) 已合入并关闭 #451。[同一提交主 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49506400277) 的 11 项检查通过，合入树与本地完整测试的文件树一致。

### P08 LNG-15 / feat-030 Markdown 源文件插入、粘贴与拖放（Issue #451）

- 复用 EDT-11 的粘贴选项、选区版本和撤销，接通工作区链接与图片多选命令、智能 URL 粘贴、Explorer 和系统文件拖放。验证同名文件存在、只读、取消、连续切换格式、相对路径和 Emoji 文本。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-15-mdinsert.md)

- [PR #540](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/540) 已合入并关闭 #450。[同一提交主 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49495297883) 的 11 项检查全部通过，Linux 工作台三种策略通过。独立发布预览五个平台通过 Markdown 模块验证后重现语法目录资源摘要问题。[独立发布预览](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49495297932)

### P08 LNG-15 / feat-030 Markdown 改名与移动链接（Issue #450）

- 原生标题、引用标签改名和图片、目录移动更新经 ABI 107 与工作区资源事务接入。固定版服务器四组、14 处编辑逐字段一致；工作台复测选择性应用、冲突、并发变化、取消、撤销和未保存内容。夹具供 P12 MDK-07 共用。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-15-mdrename.md)

- [PR #539](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/539) 已合入并关闭 #449。[同一提交主 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49485619297/attempts/2) 的 11 项检查通过。首轮 Ubuntu 的既有停读压力测试超时，同提交定向复跑与托管重跑均通过。独立发布预览五个平台通过 Markdown 模块校验后，重现既有语法目录资源摘要错误。[独立发布预览](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49485619282)

### P08 LNG-15 / feat-030 Markdown 路径补全与链接验证（Issue #449）

- 接通随附 Markdown provider 的路径、图片、锚点和引用补全，接受目录后继续请求下级候选。文件增删、未保存目标和每根设置热更新后重算标记。八种补全及十一条诊断与独立运行的固定版服务器一致。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-15-mdlinks.md)

- [PR #538](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/538) 已合入并关闭 #448。[同一提交主 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49477010176) 首轮全部 11 项通过。独立发布预览五个平台加载解包 Markdown 模块后，重现既有语法目录资源摘要不匹配。[独立发布预览](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49477010324)

### P08 LNG-15 / feat-030 Markdown 符号、定义与文件引用（Issue #448）

- 固定版服务接通 Outline、标题与引用定义跳转、链接和文件引用。核对双根重名、跨根相对路径、UTF-16、未打开文件、取消和关根；Windows 原生工作进程峰值 85.5 MiB，收尾为零进程。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-15-md.md)

- [PR #537](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/537) 已合入并关闭 #447。[同一提交主 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49468272748) 首轮全部 11 项通过。独立发布预览五个平台记录解包 JSON 模块加载后复现语法目录资源摘要不匹配。[独立发布预览](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49468272802)

### P08 LNG-14 / feat-030 任务、调试与包清单架构（Issue #447）

- 固定版任务、调试与包清单匹配已接入原生 JSON 服务。验证工作区和用户任务、平台覆盖、档案贡献的启停、包清单字段、悬浮、格式化与保存。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-14-schemas.md)

### P08 LNG-14 / feat-030 动态 Settings 和多根 JSONC（Issue #446）

- 原生 JSONC 验证各设置作用域、档案配置贡献、工作区兄弟段、类型范围、诊断去重与编码保持。检查切换工作区根和 Profile 后的架构刷新。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-14-settings.md)
- [PR #536](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/536) 已合入并关闭 #446。[同一提交主 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49461047601) 首轮全部 11 项通过。独立发布预览的 Windows、Linux x64、Linux ARM64 和 macOS x64 日志记录解包 JSON 模块加载后复现既有语法目录摘要不匹配。[独立发布预览](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49461047657)

### P08 LNG-14 / feat-030 远程 JSON schema（Issue #445）

- 验证工作区信任、下载设置、重定向相对引用、有界下载、ETag 更新、Profile 清理、故障诊断及暂扣响应期间保存。公开 JSON Schema 2020-12 元架构已实测。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-14-remote.md)
- [PR #535](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/535) 已合入并关闭 #445。[同一提交主 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49452052296) 首轮全部 11 项通过。独立发布预览的五个平台通过解包 JSON 模块加载，随后重现语法目录资源摘要不匹配。[独立发布预览](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49452052285)

### P08 LNG-14 / feat-030 JSON、JSONC 和本地 schema（Issue #444）

- ABI 104 验证方言切换、多个本地关联、循环与缺失引用、后台诊断刷新、双根范围及编码保持。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-14-json.md)
- [PR #534](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/534) 已合入并关闭 #444。[同一提交主 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49441866003) 复跑通过全部 11 项。首轮失败出现在已有的 TypeScript 自动导入夹具。[独立发布预览](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49441865971) 的已取日志重现语法目录资源摘要不匹配。

### P08 LNG-13 / feat-030 样式格式化和颜色编辑（Issue #443）

- 逐方言验证文档与选区格式化、透明颜色、原生表示、资源设置、过期响应、一次撤销与保存字节。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-13-cssedit.md)
- [PR #533](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/533) 已合入并关闭 #443，[同一提交主 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49432629827) 首轮全部 11 项通过。五个独立发布预览平台重现既有语法目录资源摘要不匹配。[发布预览](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49432630117)

### P08 LNG-13 / feat-030 样式定义、引用和重命名（Issue #442）

- 接通原生三方言定义、引用和链接，验证作用域、无目标空态、冲突改名与撤销。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-13-cssnav.md)
- [PR #532](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/532) 已合入并关闭 #442。[同一提交主 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49423053315)复跑通过全部 11 项。首轮失败出现在已有的补全详情面板夹具。
- #442 的独立发布预览在 Windows x64、Linux x64 和 Linux ARM64 的语法目录资源摘要处复现既有失败。[发布预览](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49423053396)

### P08 LNG-13 / feat-030 CSS、SCSS、LESS 样式服务（Issue #441）

- ABI 103 核对三方言原生补全、悬浮、规则诊断和双根数据。验证配置切换、无效数据回退、同根复用和关根回收。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-13-css.md)

### P08 LNG-12 / feat-030 HTML 内嵌脚本、样式诊断与颜色（Issue #440）

- 接通原生 CSS 和 JS 的内嵌补全、验证和颜色，核对样式与脚本开关、路径位置和删除后清理。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-12-embed.md)
- 相邻发布问题。#439 的独立发布预览在 Windows x64、Linux x64 和 Linux ARM64 确认 HTML 服务从解包目录加载，随后在既有语法目录资源摘要校验处失败。主 CI 全部通过。

### P08 LNG-12 / feat-030 HTML 配对编辑与格式化（Issue #439）

- ABI 102 核对原生标签配对、粘贴、自动闭合、整篇和选区格式化，验证过期响应、选区和撤销。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-12-htmledit.md)

### P08 LNG-12 / feat-030 HTML 标签、属性和链接语言服务（Issue #438）

- ABI 101 接入锁定的 HTML 语言服务，核对标准和自定义标签、属性及值、片段、悬浮、相对链接、数据刷新和进程回收。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-12-html.md)

### P08 LNG-11 / feat-030 JS-TS 格式化与语义装饰（Issue #437）

- ABI 100 接通原生格式编辑、语义词元、CodeLens 和行内提示，复验资源设置、项目切换、点击定位和编辑后刷新。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-11-tsdecor.md)
- 工作区关闭时同步取消 tsserver 项目请求的轮询，复验工作台退出、装饰及重命名共 8 项。
- 下一步的相邻问题。Windows 的临时目录使用大写盘符时，#435 提取重构会以原生编辑 URI 查找小写盘符的文档快照，导致命名框未出现。上一版 main 同样复现，临时目录使用小写盘符后全量覆盖通过。

### P08 LNG-11 / feat-030 JSX、TSX 和 JSDoc 编辑（Issue #436）

- ABI 99 接通原生闭合标签和 JSDoc 模板，核对属性补全设置、泛型歧义、语言切换、模板跳位、撤销和保存重开。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-11-tsx.md)

### P08 LNG-11 / feat-030 JS-TS 快速修复与重构（Issue #435）

- ABI 98 接通真实诊断修复和重构。复验原生拒绝原因、提取前命名、预览取消、版本失效和一次撤销。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-11-tsfix.md)

### P08 LNG-11 / feat-030 JS-TS 符号改名与移动时更新导入（Issue #434）

- ABI 97 接通原生符号和路径编辑。复验别名、重导出、未保存文档、三种移动策略、并发改动、冲突、保存和关联撤销。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-11-tsrename.md)

### P08 LNG-11 / feat-030 JS-TS 整理导入与保存操作（Issue #433）

- ABI 96 接通三个原生导入动作及保存入口。复验 JS 和 TS 逐字输出、源操作选择器、选区、撤销、只读和超时。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-11-tsorganize.md)

### P08 LNG-11 / feat-030 JS-TS 自动导入与路径补全（Issue #432）

- ABI 95 接通真实候选和详情，验证重名来源、相对路径、别名、包导出、已有 import、类型导入、函数调用片段和单次撤销。关闭自动导入或继续编辑后复验无重复编辑。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-11-tsimport.md)

### P08 LNG-11 / feat-030 JS-TS 导航、悬浮和签名（Issue #431）

- ABI 94 接通 tsserver 的位置与符号请求。复验路径别名、未保存调用、项目切换、焦点与返回历史，以及源定义降级。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-11-tsnav.md)

### P08 LNG-10 / feat-030 JavaScript 自动获取类型（Issue #430）

- ABI 93 启用原生 JS 类型获取，并复验项目设置、排除、缓存、工具缺失和安装过程中关闭工作区。npm 请求与缓存复用由隔离夹具复验。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-10-ata.md)

### P08 LNG-10 / feat-030 JS-TS 项目诊断（Issue #429）

- ABI 92 接通原生语法、语义、建议和配置诊断。复验默认打开范围、项目范围、连续编辑、移除根、配置修复和关闭验证后的导航。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-10-tsdiag.md)

### P08 LNG-10 / feat-030 TypeScript SDK 选择与回退（Issue #428）

- ABI 91 接通版本选择、状态栏和原生版本握手。真实 6.0.3 与 5.3.3 验证配置能力差异、持久化、按根重载和失败进程回收。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-10-tsversion.md)

### P08 LNG-10 / feat-030 配置项目与推断工程（Issue #427）

- ABI 90 接通 tsconfig、jsconfig、推断编译选项、项目跳转和工作区根重载。真实双根夹具验证路径映射、配置创建删除修改、未保存文本与可定位错误。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-10-project.md)

### P08 LNG-10 / feat-030 随附运行时与原生 tsserver（Issue #426）

- ABI 89 锁定 TypeScript 6.0.3 和 Node.js 24.22.1；Windows 核对四种脚本、Unicode 原生编辑、请求取消、崩溃恢复、重启、日志和回收。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-10-ts.md)

### P08 LNG-18 / feat-030 多来源诊断与版本（Issue #425）

- ABI 88 合并两个来源的文档及跨文件诊断。Windows 核对 300 条分页、清空、重命名、关根与重启，真实 CSS 服务验证两个来源的统计。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-18-markers.md)

### P08 LNG-09 / feat-030 文档色块与颜色表示（Issue #424）

- ABI 87 接通文档颜色与表示，核对半透明、相邻同色、附加编辑和一次撤销。验证禁用、过期、只读和多视图刷新，真实 CSS 服务返回八种表示。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-09-picker.md)

### P08 LNG-09 / feat-030 语义词元范围、增量与回退（Issue #423）

- ABI 86 补齐范围和增量结果，验证错误 delta 后重取整篇、主题和用户覆盖、检查器、禁用、退出与文档缓存隔离。真实 rust-analyzer 验证整篇和范围。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-09-semantic.md)

### P08 LNG-09 / feat-030 行内提示与局部刷新（Issue #422）

- ABI 85 接入可见范围的类型、参数提示和按需解析。Windows 夹具核对长行、缩放和原文位置，验证复制、跳转、编辑、撤销、迟到结果与关闭。rust-analyzer 类型提示的实际编辑通过临时项目编译。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-09-inlay.md)

### P08 LNG-09 / feat-030 可见范围的 CodeLens（Issue #421）

- ABI 84 在工作台接入范围、按需命令解析和版本化执行。Windows 夹具核对 1,600 行的视口请求、折叠、键鼠、刷新、开关与释放，真实 rust-analyzer 接受列表请求并返回空结果。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-09-lens.md)

### P08 LNG-09 / feat-030 输入格式化与保存参与者（Issue #420）

- ABI 83 接入输入触发、保存代码操作和格式化。Windows 夹具验证手动、延时和失焦、Git 改动行、哈希、dirty、超时、继续输入及单次撤销。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-09-save.md)

### P08 LNG-09 / feat-030 文档和选区格式化（Issue #419）

- 格式化按资源和语言选择实现，支持一次选择及语言默认值。Windows 夹具验证多选区、制表符、BOM/CRLF、光标、过期编辑和撤销，真实 rust-analyzer 验证整篇格式化，ABI 82。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-09-format.md)

### P08 LNG-08 / feat-030 快速修复与重构（Issue #418）

- 工作台、UTF-8 协议夹具及真实 Rust 提供程序验证诊断、按需解析、弹窗入口、命令顺序、失败和取消，ABI 81。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-08-action.md)

### P08 LNG-08 / feat-030 语义改名（Issue #417）

- F2 准备、校验及预览通过 Windows 工作台与 UTF-8 协议夹具。验证别名、遮蔽、跨文件单次撤销、Unicode、过期和不落盘。另实测 rust-analyzer 的版本化编辑及别名拒绝，ABI 80。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-08-rename.md)

### P08 LNG-08 / feat-030 工作区文件编辑（Issue #416）

- Windows 原生与双根工作台验证创建、改名、删除与编辑交错、覆盖跳过、拒绝、失败回滚和撤销重做。重命名保留现有标签 ID 和未保存草稿，ABI 79。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-08-files.md)

### P08 LNG-08 / feat-030 多文档 WorkspaceEdit（Issue #415）

- 复用 P04 预览及原子提交。Windows 夹具核对版本、注解确认、跨根未打开文件、未保存草稿、共享视图、撤销重做和磁盘 SHA-256。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-08-workspace.md)

### P08 LNG-08 / feat-030 语义符号导航（Issue #414）

- Windows 双根工作台验证层级和容器、作用域与当前版本、按需解析和取消，保留面包屑种类设置。实际 rust-analyzer 复测 UTF-16 改名范围和还焦。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-08-symbols.md)

### P08 LNG-08 / feat-030 语义引用与 Peek（Issue #413）

- Windows 原生和工作台验证别名、作用域、仅用法、侧开、删除、取消及重查。验证 2305 条引用全部可达，显示部分无法定位的条数。另记录实际 rust-analyzer 语义行为。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-08-refs.md)

### P08 LNG-08 / feat-030 四类符号导航（Issue #412）

- Windows 工作台和真实协议夹具验证定义、声明、实现、类型定义、只读打开、滚动与回退。保留完整链接范围并拒绝目标修改前的结果。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-08-nav.md)

### P08 LNG-07 / feat-030 参数提示和重载（Issue #411）

- Windows 工作台与真实子进程验证触发、重触发选择、UTF-16 参数标签、嵌套、取消、撤销、关闭括号和禁用。 [验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-07-signature.md)

### P08 LNG-07 / feat-030 可取消的 Hover 与安全链接（Issue #410）

- Windows 工作台与真实子进程验证诊断和语言内容合并、禁用与焦点、边缘浮窗和长代码、失效请求和本地文件行定位。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-07-hover.md)

### P08 LNG-06 / feat-030 按需解析补全详情（Issue #409）

- Windows 真实子进程与工作台验证同名候选独立解析、关闭后复用、Markdown 代码块、保持焦点、失序取消与原始编辑回退。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-06-resolve.md)

### P08 LNG-06 / feat-030 应用补全和附加编辑（Issue #408）

- Windows 工作台和原生协议夹具验证范围、自动导入、字符去重、嵌套占位符、单步撤销和 BOM/CRLF 保存。接受后命令按 ABI 72 交回同一语言服务。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-06-apply.md)

### P08 LNG-06 / feat-030 文档单词与片段建议（Issue #407）

- Windows 原生库和工作台夹具验证无语言进程的快速与手动建议、来源更新、范围开关、同名去重及片段 Tab 跳转。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-06-words.md)

### P08 LNG-06 / feat-030 建议列表触发、聚合与排序（Issue #406）

- 原生和工作台夹具验证三种触发上下文、等分组预选、同名来源、重查、退格、空列表、Escape 和 IME。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-06-suggest.md)

### P08 LNG-05 / feat-030 按需启动和回收语言进程（Issue #405）

- 真实子进程与工作台验证空窗、双根和视图复用、受限模式退出、失败退避、拒绝退出与崩溃子树回收。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-05-process.md)

### P08 LNG-05 / feat-030 语义请求失效与背压（Issue #404）

- 延迟对端与工作台补全夹具验证请求代次、点击失效、峰值 32 槽、超时释放和停读期间编辑保存。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-05-cancel.md)

### P08 LNG-05 / feat-030 协商位置编码并同步文档（Issue #403）

- 四个协议组合对照 Rust 文档与服务端镜像。验证完整 Unicode 夹具、原子范围验证、URI 与模式变化、共享视图及重连。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-05-sync.md)

### P08 LNG-05 / feat-030 语言能力注册与选择（Issue #402）

- 固定版 14 条评分和 7 组排序通过。验证双根、未命名文档、动态注销、信任与设置，工作台菜单读取挂接 LSP 的实际层级能力。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-05-registry.md)

### P08 LNG-02 / feat-030 构建、版本控制及搜索结果语法（Issue #401）

- 8 条声明对拍通过，累计 89 条语法声明均已采集。修复 Git 提交消息的内嵌 diff 结束锚点，跨行编辑与撤销均对照全文分词。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-02-color-tools.md)

### P08 LNG-02 / feat-030 托管与函数式语言语法（Issue #400）

- 7 条声明对拍通过，覆盖多行注释、插值、多层类型及关键字边界。跨行编辑与撤销均对照全文分词。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-02-color-vm.md)

### P08 LNG-02 / feat-030 脚本与数据分析语法（Issue #399）

- 11 条声明对拍通过，覆盖 heredoc、插值、三引号、正则、嵌套变量与 Julia 内嵌 Python。跨行编辑与撤销均对照全文分词。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-02-color-scripts.md)

### P08 LNG-02 / feat-030 系统语言与着色器语法（Issue #398）

- 12 条声明通过，覆盖预处理、泛型、宏、原始字符串和 ShaderLab 内嵌 HLSL。跨行编辑与撤销均对照全文分词。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-02-color-native.md)

### P08 LNG-02 / feat-030 Markdown、数学与文档语法（Issue #397）

- 15 条声明通过，含三条 Markdown 数学注入、LaTeX 内嵌 C++、reStructuredText 指令和四个提示文档语言。跨行编辑与撤销均对照全文分词。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-02-color-docs.md)

### P08 LNG-02 / feat-030 配置与结构化数据语法（Issue #396）

- 17 条声明通过，含不同 YAML 版本宿主、独立的 INI 与 Properties、XML 属性等。增量编辑与撤销均和全文分词一致。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-02-color-data.md)

### P08 LNG-02 / feat-030 JavaScript 与 TypeScript 语法（Issue #395）

- 八条声明全部对拍通过，含 CoffeeScript、独立正则及两条 JSDoc。跨行编辑和撤销对照新建全文分词。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-02-color-js.md)

### P08 LNG-02 / feat-030 网页模板和样式语法（Issue #394）

- 11 条声明对拍通过，覆盖捕获组依赖、跨行编辑和撤销。HTML 工作台另验证脚本区域恢复和磁盘字节。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-02-color-web.md)

### P08 LNG-04 / feat-030 语言检测反馈（Issue #393）

- 显式重检、语言模式和未命名状态提示共享当前文档检查。复测剪贴板、键盘接受、两根设置、关联与模型缺失。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-04-detectui.md)

### P08 LNG-04 / feat-030 本地自动语言检测（Issue #392）

- 固定版量化模型按编辑器前缀离线判断，识别结果遵循语言设置及文档版本。覆盖 13 个固定版输入、快速切换、手动模式、资源缺失和禁用。[验收与复测](docs/diagnostics/2026-12-12-p08/parity-lng-04-detect.md)

### P08 LNG-03 / feat-030 文件模板与嵌入语言片段（Issue #391）

- 模板将选择的语言应用到共享文档；片段候选跟随光标内层语言与 Profile。复测 HTML、Markdown、TSX、无标题文档及 17 条随附贡献。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-03-snip.md)

### P08 LNG-03 / feat-030 词边界、缩进与折叠（Issue #390）

- 生效语言配置驱动选词、Enter、重缩进及回退折叠。Rust 行计划复测空行、嵌套、区域标记、结构优先级及跨视图状态。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-03-indent.md)

### P08 LNG-03 / feat-030 注释、括号与包围（Issue #389）

- 按固定版生成 75 条语言规则。有效语言驱动注释、匹配、自动闭合及多选区包围，专项覆盖设置热改、UTF-16 和撤销。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-03-comments.md)

### P08 LNG-03 / feat-030 语言模式与配置关联（Issue #388）

- 状态栏、命令和选择器切换共享文档语言。两根同名文件、无标题、扩展名关联写入、设置热改及清除回退已验证，切换保持未保存文本、选区和历史。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-03-lang.md)

### P08 LNG-02 / feat-030 逐声明 colorize 对拍（Issue #387）

- 建立 89 条声明的独立 case ID、采集和差异报告。HTML、Markdown 数学注入、INI 和 Properties 共 4 个独立样本，覆盖 77 个词元。报告单独记录其余 85 条的采集状态和桌面设备状态。[验收与复测](diagnostics/2026-12-12-p08/parity-lng-02-colors.md)
- 故障注入验证错误词元的首个差异、共享源文件时漏掉的声明及缺失的参考条目。#394–#401 承接余下逐声明采集。

### P08 LNG-02 / feat-030 真实语法词元着色与检查（Issue #386）

- 有效语言、版本和视图范围驱动 Rust TextMate。编辑视图和检查器使用同一份词元，保留语义覆盖。分屏主题、用户规则、换窗与编辑、大文件对拍和采样见[验收记录](diagnostics/2026-12-12-p08/parity-lng-02-paint.md)。
- ABI 65 增加显式视图请求，后台分词串行使用单文档缓存。Windows x64 专项 83 项、原生桌面 2 项通过，覆盖同文档两个视图。阶段前置与设备验收见 docs/03。

### P08 LNG-02 / feat-030 嵌入语言与注入语法（Issue #385）

- HTML 的脚本和样式、Markdown 的围栏及数学注入进入逐行 TextMate 分词，保留外层 scope、内层语言 ID 和标准词元类型。起止标记编辑、缺失目标和主题选择器复测见[验收记录](docs/diagnostics/2026-12-12-p08/parity-lng-02-inject.md)。
- Windows 基线全量并发出现 Git 通知、快捷键等失败，相关六个测试文件串行复跑 33 项通过、1 项跳过。候选完整门禁通过，Flutter 3,047 项通过、9 项跳过。P08 父项仍按 docs/03 的前置与阶段出口管理。

### P08 LNG-02 / feat-030 TextMate 逐行增量分词（Issue #384）

- Rust 与 JSONC 接入 Rust 端按 scope 分词，逐词元核对 UTF-16 与完整 scope 栈。多行编辑、取消、降级、切换文档及保存见[验收与复跑](docs/diagnostics/2026-12-12-p08/parity-lng-02-token.md)。

- 下一步的相邻问题。Windows 全量并行时，SRC-06 搜索上限用例曾保留上一次 500 条的结果；基线单独复跑通过。同一轮的局部语法、粘贴与保存验证按 #384 记录。

### P08 LNG-02 / feat-030 TextMate 声明与引用（Issue #383）

- 按来源和声明序号注册51 个包、89 条声明、84 份离线语法，逐项对账 #252 的 90 条引用并验证缺文件和循环回退。Windows Flutter 资产包复测和固定引擎对拍见[验收记录](docs/diagnostics/2026-12-12-p08/parity-lng-02-grammar.md)。
- C++ 按固定版选中 `source.cpp`，三处 `jsx-tags` 保留已注册嵌入 ID 的口径。下一步按前置核对 #384，目前 P08 父项仍等待阶段前置。

### P08 LNG-01 / feat-030 文件语言关联（Issue #382）

- 工作台按固定清单识别文件名、路径模式、复合后缀和首行。另存为、重命名、手选别名和重开复测覆盖同一 Rust 文档、正文、撤销及原始编码。[识别与复测](docs/diagnostics/2026-12-12-p08/parity-lng-01-assoc.md)
- 固定版注册器 74 个 ID、21 个优先级案例及 zsh 别名通过。Windows 工作台专项与既有保存、重命名、窗口标题回归 106 项通过。

### P08 LNG-01 / feat-030 语言清单（Issue #381）

- 固定 Git 源码的 90 个 manifest 中有 81 条声明、74 个 ID。复跑 74 个上游识别夹具，并对账 4 组重复声明、5 个无配置 ID、P00 运行时独有项和未解析登记。[清单与复测](docs/diagnostics/2026-12-12-p08/parity-lng-01-catalog.md)
- P08 主项继续等待阶段前置。#382 已使用此清单接入打开文件和另存为流程。

### P07 / feat-029 矩阵与阶段出口复核（Issue #267）

- 核对 #176–#266 共 91 个子 issue 均由独立 PR 合入并关闭，逐切片登记 27 行的上游贡献、实现入口、夹具、预期与实测和平台口径。27/27 行有证据，三平台桌面证据齐备的行为 0/27。[P07 验收账本](docs/diagnostics/2026-12-12-p07/p07-stage-exit.md)
- Windows 本机跨切片复验设置有效值、平台键位、离线资产与 Profile 四组共 329 项，13 项桌面集成通过。基线 `bash init.sh` 有两项失败，只在 TEMP 为目录链接时出现，改用规范 TEMP 后通过，转 #372。基线 Platform Availability 的 Linux 启动间歇段错误与 X11 系统级断言转 #368。
- 基线仍有 P05 前置及 N.2 第 2、4 条缺口，feat-029 保持 in-progress。#370–#372 的修复和处置已合入，开放余项由 #368、#369、#377–#379 及对应后续阶段承接。

### P07 固定参考差异处置（Issue #371）

- docs/11 登记 29 个切片的 34 条处置，每条链接原始切片记录。P07 继续进行阶段验收。设置清单及三平台默认值两项生成校验通过，仓库 Harness 100/100。

### P07 CFG-07 / feat-029 面包屑符号选择器（Issue #266）

- 符号选择器应用位置、名称和种类排序，在两根资源中独立应用 26 种显示开关。复验嵌套、同名、空状态、配置清除、UTF-16 跳转和键盘回焦。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-cfg-07-breadcrumb-symbol-picker.md)

### P07 CFG-07 / feat-029 面包屑呈现（Issue #265）

- 面包屑应用文件、符号图标及可用的编辑器类型；复制命令读取资源和语言分隔符。复验宽窗、窄窗溢出和键盘焦点。[验收与截图](docs/diagnostics/2026-12-11-p07/parity-cfg-07-breadcrumb-presentation.md)

### P07 CFG-07 / feat-029 路径与符号面包屑设置（Issue #264）

- 文件路径与符号路径分别应用三种配置。设置界面和命令写入可见性，复验选择器初选、跨组回焦和无符号文档的文件选择。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-cfg-07-breadcrumb-settings.md)

### P07 Windows 原生复验（Issue #370）

- Windows Platform Availability 补齐 Flutter SDK 解压并保留 MSAA 和关闭断言。#259、#264、#265 已接入常驻桌面验证。原生运行证据及其余切片见 [Windows 原生复验](docs/diagnostics/2026-12-12-p07/windows-native-follow-up.md)。

### P07 CFG-07 / feat-029 Open Editors 排序设置（Issue #263）

- 配置文件、Settings 和列表菜单使用同一排序设置。固定版运行三种排序，工作台复验同名文件、草稿、多组、选中项与重置后的标签顺序。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-cfg-07-open-editors-sort-setting.md)

### P07 CFG-07 / feat-029 Zen 模式设置（Issue #262）

- 配置接通 Zen 的全屏、居中、标签、活动栏、状态栏、行号、通知和启动恢复。Windows 集成读回原生全屏，重建工作台后逐项复验退出和布局恢复。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-cfg-07-zen-mode-settings.md)

- 下一步的相邻问题。Windows 的 TEMP 使用 8.3 路径时，本地图标字体的路径校验会比较短目录与已解析的长路径。独立复现确认 `p.isWithin` 返回 false，测试进程使用规范目录后通过。

### P07 CFG-07 / feat-029 菜单助记键与 Alt 聚焦（Issue #261）

- 标题栏使用当前用户设置决定菜单访问键与单按 Alt。四种选项组合、Alt+F 的命令归属、Escape 回焦和 macOS 启动设置按固定参考复验。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-cfg-07-menu-keyboard-settings.md)

### P07 Windows TEMP 路径回归（Issue #372）

- 产品图标和窗口标题恢复支持 junction 与 8.3 临时目录。[回归及门禁记录](docs/diagnostics/2026-12-12-p07/windows-temp-paths.md)

### P07 CFG-07 / feat-029 窗口标题模板（Issue #260）

- 标题接入窗口配置、活动文档、工作区、Git 与命名档案。在 Windows 比对可见标题与系统窗口读回，固定参考核对三平台默认值。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-cfg-07-window-title-templates.md)
- 下一步的相邻问题。Windows 受监听的档案目录在一次测试中拒绝将 `profiles.json.tmp` 改名为 `profiles.json`，复测覆盖外部更新名称后的标题监听。

### P07 CFG-07 / feat-029 当前文档的粘贴配置（Issue #259）

- 普通粘贴、覆写及格式选择读取当前根和语言的设置。实际桌面用例复用同一多格式样本，核对根路径、设置监听、一次撤销、分屏和保存字节。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-cfg-07-resource-paste-settings.md)
- 下一步的相邻问题。分屏切换后，部分粘贴的格式提示因视图恢复了旧选区而消失。候选的两视图内容及活动视图光标仍已校验。

### P07 CFG-07 / feat-029 当前文档的缩进配置（Issue #258）

- 有效设置按当前资源和语言加载，分屏共用宽度和模式。状态栏操作复用 Tab、转换、撤销及原子保存事务。Windows 原生双根用例核对选择器和 BOM／CRLF 回读。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-cfg-07-document-indentation.md)

- 下一步的相邻问题。#257 的 macOS x64 Skia 探针截图中正文行距压缩，macOS ARM64 的 Impeller 截图行距正常。证据保留在 [PR #357](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/357) 和 [Intel 截图归档](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/48765060536/artifacts/16513559275)。

### P07 THM-10 / feat-029 发布包资源与离线渲染（Issue #257）

- 对照固定版的发布包资源目录，逐项验证归属和随包声明。解包后的可执行文件使用清洁档案和受限网络执行主题切换、字体加载及语法渲染。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-10-offline-release-resources.md)

### P07 THM-09 / feat-029 生成当前颜色主题（Issue #256）

- 开发者命令生成可编辑 JSONC，逐行对照显式颜色、继承注释和 TextMate 规则。设置入口复验三类定制错误的范围、修复及源文件读回。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-09-generate-color-theme.md)

### P07 THM-09 / feat-029 光标词元与作用域检查器（Issue #255）

- 固定开发者命令检查当前版本的语法和语义词元。原生对照覆盖嵌套键、空白、主题切换、带修饰符的 Rust 词元以及关闭行为。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-09-token-scope-inspector.md)

### P07 THM-06 / feat-029 语义开关与语法回退（Issue #254）

- 当前语义和语法范围按属性叠加。固定版逐位置对照覆盖启用、禁用、部分样式、无匹配及旧响应到达后的绘制。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-06-semantic-syntax-fallback.md)

### P07 THM-05 / feat-029 编辑视图的 TextMate 语法与定制（Issue #253）

- JSONC 编辑视图使用固定版 grammar 的 scope。全局、主题限定、编辑和清除规则的颜色与字形对拍，核对 BOM、CRLF 及保存读回。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-05-editor-textmate-customizations.md)

### P07 THM-10 / feat-029 随包离线语法资产（Issue #252）

- 固定版 89 条声明及 84 个原始语法文件，附随包 scope 目录、引用、缺失项和许可声明。Release Linux 作业以空用户目录和隔离网络复验解包产物。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-10-offline-grammar-assets.md)

### P07 THM-08 / feat-029 产品图标主题选择器（Issue #251）

- 清洁环境列出 Default，本地已启用主题参与预览、保存和启动回读。原生复验 Explorer 局部替换、Search 像素一致及缺字回退。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-08-product-icon-theme-picker.md)

### P07 THM-08 / feat-029 默认产品图标注册表（Issue #250）

- 从固定版桌面工作台注册表和随包 Codicon 字体生成默认图标与别名，接入活动栏、工作台工具栏和 Outline。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-08-default-product-icons.md)

### P07 THM-07 / feat-029 文件图标主题切换（Issue #249）

- 文件图标主题命令预览、取消、写入和恢复 None。Explorer、标签、Open Editors、Quick Open 和辅助窗口共享主题配置。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-07-file-icon-theme-picker.md)

### P07 THM-07 / feat-029 Explorer 目录与根目录图标（Issue #248）

- 各 Explorer 行按根目录与展开状态解析随附图标。原生复测重叠根、嵌套行、Seti 空槽位、缩进、箭头及方向键。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-07-explorer-folder-icons.md)

### P07 THM-07 / feat-029 随附文件图标与文件关联（Issue #247）

- 读取三个实际随附文件图标主题，按固定版匹配文件名、复合后缀、语言和默认项。热更新验证 Seti 字形、Modern 单色 SVG 及 Minimal 明暗图像。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-07-file-icon-catalog.md)

### P07 THM-06 / feat-029 语义词元主题规则（Issue #246）

- 沿现有 legend 接入颜色主题、用户规则、语言与 modifier。两套 provider legend、固定版属性叠加及同文档的 Windows 切换、清除与禁用已复测。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-06-semantic-token-themes.md)

### P07 THM-05 / feat-029 TextMate scope 主题规则（Issue #245）

- Rust 语法捕获随 ABI 63 提供 scope 栈，按固定版定出前景及字体规则。Windows 原生选择器验证同一文档在 Dark+ 和 Monokai 下的逐词样式及焦点恢复。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-05-textmate-scope-themes.md)

### P07 THM-04 / feat-029 工作台颜色定制（Issue #244）

- 接入全局、精确及通配规则，按固定版解析 alpha、无效值和注册表缺省。Windows 同窗口热更新和实际像素对照验证半透明叠加、删除覆盖及活动栏颜色。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-04-workbench-color-customizations.md)

### P07 THM-03 / feat-029 系统高对比与主题恢复（Issue #243）

- 高对比优先读取对应首选值，退出后恢复手动或当前普通明暗主题。Windows、macOS、Linux 的四组开关与多次状态按固定版对照。验证 Windows 桌面 runner 中正文、焦点和 Quick Input 边框。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-03-system-high-contrast.md)

### P07 THM-03 / feat-029 跟随系统明暗主题（Issue #242）

- 使用已有窗口配置和 Flutter 桌面亮度事件选择首选主题。验证原生 Windows 两种启动模式、往返切换，验证禁用检测时手动切换，以及启用时的信息提示和用户设置定位。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-03-system-color-theme.md)

### P07 THM-02 / feat-029 颜色主题选择器（Issue #241）

- 从命令面板、默认和弦和主题菜单打开已安装颜色主题。按活动项预览，Esc 撤销预览并回焦，Enter 按固定版目标写入用户值或已有工作区覆盖。Windows 验证重建工作台读盘、JSONC 字节及失败回退。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-02-color-theme-picker.md)

### P07 THM-01 / feat-029 编辑区和辅助窗口主题颜色（Issue #240）

- 接入正文、选区、标签组和小地图配色。辅窗随载荷首帧应用主题，登记后收取属主当前版本及变更。Windows 复测脏文档的焦点、撤销、重做、CRLF 保存与切换前后打开辅窗。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-01-editor-window-colors.md)

### P07 THM-01 / feat-029 主工作台主题颜色（Issue #239）

- 已交付区域从当前配置解析主题颜色，覆盖主窗自绘外框、活动栏、侧栏、面板、状态栏、菜单与 Quick Input。Windows 原生 runner 按暗、亮、高对比导出固定布局的渲染帧，验证焦点、选中文件和尺寸保持。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-01-workbench-colors.md)

### P07 THM-01 / feat-029 随附颜色主题目录（Issue #238）

- 从固定版清单生成 19 项颜色主题目录。目录可按设置 ID 读取主题以及相对 include 合成的规则。扩展宿主与内容加载器逐项对照，检查缺失或错误资源仍可读取其他主题。[验收与复测](docs/diagnostics/2026-12-11-p07/parity-thm-01-bundled-color-themes.md)

### P07 CFG-16 / feat-029 将所选档案资源导出到 GitHub Gist（Issue #237）

- 档案导出复用已有预览，通过 GitHub CLI 登录会话验证权限并显示账号。确认后创建非公开列出的 Gist 并返回分享链接。受控服务复测精确导出和匿名读回，实际授权条件单独登记。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-16-profile-export-gist.md)

### P07 CFG-16 / feat-029 从 GitHub Gist 导入档案（Issue #236）

- Profiles 支持 Gist 链接和分享标识的匿名读取，按固定版顺序处理首文件。真实 GitHub 复测同一公开档案的两种入口和设置部分导入，受控 HTTPS 复测缺失、空列表、二进制、截断、限流与取消。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-16-profile-import-gist.md)

### P07 CFG-16 / feat-029 从 URL 导入配置档案（Issue #235）

- Profiles 可在页内读取通用 HTTP 或 HTTPS URL，返回后使用既有资源预览及部分导入。固定版和 Alula 都复测了受控 HTTPS 成功、错误状态及无效正文。Alula 验证工作台继续编辑、取消、超时、旧响应与同文件结果。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-16-profile-import-url.md)

### P07 CFG-16 / feat-029 恢复中断的档案导入（Issue #234）

- 导入准备和写入在档案登记锁内记录恢复计划。按登记提交状态区分回滚与保留。Windows 复测原进程中断、只读故障、文件哈希、活动档案及同选择重试。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-16-profile-import-recovery.md)

### P07 CFG-16 / feat-029 导入本地配置档案（Issue #233）

- Profiles 可选择本地 `.code-profile` 并逐项查看、勾选。固定版实际导出的六类资源可创建或按确认更新命名档案。无效来源、取消同名更新及登记写入失败均复验了原状态。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-16-profile-import.md)

### P07 CFG-16 / feat-029 导出本地配置档案（Issue #232）

- Profiles 针对所选档案预览六类资源与精确输出。全选及部分导出的 `.code-profile` 由固定版读回，Windows 桌面复验取消、只读失败保留原字节及重试。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-16-profile-export.md)

### P07 CFG-14、CFG-15 / feat-029 从现有档案复制（Issue #231）

- Profiles 从当前或其他本地档案预览副本。设置、键位、片段、任务、界面状态和扩展可分别复制、使用默认档案或留空。所选文件准备完成后才发布登记，取消、重名及部分失败可重试。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-14-copy-profile.md)

### P07 CFG-15 / feat-029 档案扩展（Issue #230）

- Profiles 显示固定内置清单与本机声明式片段扩展。片段选择器遵守当前档案的启用状态，本机扩展可共享并保留各档案自己的禁用状态。导入清单保留缺失扩展的标识和版本要求。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-15-profile-extensions.md)

### P07 CFG-15 / feat-029 档案界面状态（Issue #229）

- 依据固定版存储键提取可迁移界面状态，支持默认档案旧布局迁移、单档案保存及实时共享。桌面复验两工作区的脏缓冲区、选区和面板停靠位置各自恢复。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-15-profile-ui-state.md)

### P07 CFG-13、CFG-15 / feat-029 档案片段与用户任务（Issue #228）

- Profiles 分别共享片段和任务，选择、打开、保存与监听跟随当前资源。旧选择器失效后停止应用，任务和片段文件仍保有各自的路径，项目资源保持工作区身份。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-13-profile-snippets-tasks.md)

### P07 CFG-15 / feat-029 跨档案共享单项设置（Issue #227）

- 用户设置行可启用和取消单项共享。共享状态、有效值、行内写入和 JSON 跳转跟随默认档案。取消后重新读取档案自己的值，共享期间的默认值保留。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-15-shared-profile-setting.md)

### P07 CFG-15 / feat-029 档案设置与键位资源（Issue #226）

- Settings 与 Keyboard Shortcuts 分别支持默认档案共享。切换路径后主窗设置和主辅窗口快捷键热更新，关闭共享后恢复使用自己的原文件。Windows Release 复验 A → B → A、默认资源热更新及辅助窗口系统注册。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-15-profile-settings-keybindings.md)

### P07 CFG-13 / feat-029 用户任务配置（Issue #225）

- 命令面板和首选项打开当前档案的用户任务文件。首次创建提供四种模板，取消保留原状态，原子发布保留竞争创建的现有文件。三种工作区形态及只读失败已复验。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-13-user-tasks.md)

### P07 CFG-13 / feat-029 随附片段与文件模板（Issue #224）

- 发行包携带 17 条锁定语言贡献引用的 15 个原始片段文件。插入选择器按语言加载随附片段，文件填充提供五个语言模板入口与一次全文件撤销。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-13-bundled-snippets.md)

### P07 CFG-13 / feat-029 全局和工作区片段（Issue #223）

- 插入片段按当前资源 URI 汇总语言、全局和各根的项目片段，应用 scope、include/exclude 及档案内的最近使用顺序。双根原生插入、外部更新、移除与重开已复验。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-13-workspace-snippets.md)

### P07 CFG-13 / feat-029 用户语言片段（Issue #222）

- 首选项路由打开当前档案的语言片段文件。插入选择器按当前语言读取 JSONC，通过名称、前缀选择片段并复用现有占位符和撤销。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-13-language-snippets.md)

### P07 CFG-14 / feat-029 临时配置档案（Issue #221）

- 临时新窗从空白配置启动，临时档案可重命名或原地保留。同一档案的窗口各持有独立记录，最后一个正常关闭时清理临时资源。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-14-temporary-profiles.md)

### P07 CFG-14 / feat-029 工作区关联及新窗口档案（Issue #220）

- 文件夹和 `.code-workspace` 分别保存档案关联，另存后的工作区沿用当前命名档案，解除或删除关联时回到默认。新空窗使用独立会话入口记录所选档案。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-14-workspace-profiles.md)

### P07 CFG-14 / feat-029 切换活动配置档案（Issue #219）

- 命令面板和 Profiles 支持切换当前窗口档案。重载后按窗口会话路径恢复档案、普通正文和配置 JSON，保留 UTF-16 选区。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-14-switch-active-profile.md)

### P07 CFG-14 / feat-029 空白命名档案（Issue #218）

- Profiles 编辑器接通命名档案创建、名称和图标修改、删除确认与同目录原子写入。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-14-named-profiles.md)

### P07 CFG-14 / feat-029 默认配置档案（Issue #217）

- 默认档案复用原用户目录。首选项和命令面板打开档案中的设置与键位，Windows Release 两次实测旧快捷键、脏正文恢复与原文件字节，空目录启动及会话写入中断恢复通过。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-14-default-profile.md)

### P07 CFG-12 / feat-029 多窗口系统级快捷键（Issue #216）

- 主辅窗独立发布有效规则，原生注册取并集，焦点拥有者优先，后台按登记顺序降级。Windows Release 复验共享键单次触发、参数回退、热重载和关闭释放。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-12-multi-window-system-wide-keybindings.md)

### P07 CFG-12 / feat-029 macOS 系统级快捷键（Issue #215）

- macOS 主窗口接入 Carbon 注册、事件分派、冲突、热重载和关闭释放。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-12-macos-system-wide-keybindings.md)

### P07 CFG-12 / feat-029 Linux 系统级快捷键（Issue #214）

- Linux 主窗口接通 X11 被动抓取及 Wayland 门户，复用首条优先、原参数和退出释放契约。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-12-linux-system-wide-keybindings.md)

### P07 CFG-12 / feat-029 Windows 系统级快捷键（Issue #213）

- Windows 主窗口注册显式用户规则，后台触发保留原参数，首条胜出。原生复验确认不抢前台、辅助编辑器由命令切到前台、冲突重试、删除与关闭释放。[验收与复测](docs/diagnostics/2026-12-10-p07/parity-cfg-12-system-wide-keybindings.md)

### P07 CFG-12 / feat-029 键盘快捷方式故障排查（Issue #212）

- 工作台诊断记录物理键、布局与上下文候选，记录共享前缀等待和实际命令。日志限额 128 条，测试覆盖停用后冻结与窗口释放。固定解析器 6/6。[验收与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-12-keybinding-troubleshooting.md)

### P07 CFG-11 / feat-029 图形键位编辑与复位（Issue #211）

- 键位表支持增改删、When 条件与复位。同命令多键定位到选中规则，保留 JSONC、参数和选区。固定版对拍 9 项，工作台复验保存分派和失败后重试。[验收与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-11-keybinding-row-edits.md)

### P07 CFG-11 / feat-029 键位录制与系统布局（Issue #210）

- 图形键位表可录制搜索及定义新规则。捕获显示当前布局、物理位置和 JSON 文本，保存后使用现有热更新路径。固定版映射器 8 项对拍。[验收与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-11-keybinding-recording.md)

### P07 CFG-11 / feat-029 键位搜索、同键规则与优先级（Issue #209）

- 键位表支持文本、命令及条件、来源和按键查询。行菜单列出同键候选，优先级排序读取实际分派顺序。固定版对拍 26 项，工作台复验搜索回焦与 F4 焦点分派。[验收与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-11-keybindings-search.md)

### P07 CFG-11 / feat-029 图形键位表和首选项路由（Issue #208）

- 文件菜单与命令面板打开键位表，显示条件、来源和未绑定命令。三种模态模式覆盖表尾导航、关闭回焦、移回标签及保存 JSON 后刷新。固定版模型对拍 5/5。[验收与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-11-keybindings-table.md)

### P07 CFG-10 / feat-029 用户键位参数和 runCommands（Issue #207）

- 工作台键位可调用带参命令和按序等待的 runCommands。普通参数保持原结构，子命令列表按位置传参。固定版对拍 9/9。[验收与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-10-run-commands.md)

### P07 CFG-10 / feat-029 条件移除、空命令与多条绑定（Issue #206）

- 同一命令保留多组键位，定向移除只覆盖匹配的默认规则。显式空命令按上下文占据匹配键位，删除用户条目后可恢复默认键。固定版规则和分发对拍 25/25。[验收与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-10-keybinding-removals.md)

### P07 CFG-10 / feat-029 用户键位 JSONC 和运行时重载（Issue #205）

- 活动用户文件支持注释、尾逗号及损坏数组的有效条目恢复。主辅窗随保存和外部替换重载，菜单和分发使用同一有效表。固定版 JSONC 对拍 11/11。[验收与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-10-keybindings-jsonc-reload.md)

### P07 CFG-09 / feat-029 多段键位等待与取消（Issue #204）

- 主辅窗支持条件序列与共享前缀，等待提示和取消共享生命周期。固定版候选 8/8，另复测固定版及工作台等待、出错、失焦与超时场景。[验收与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-09-chord-lifecycle.md)

### P07 CFG-09 / feat-029 同键规则与焦点（Issue #203）

- 同键候选按默认贡献及用户顺序求值，正文、资源树和辅助窗口的快捷路径读取有效规则。工作台和辅助窗复测记录焦点、调用次数、文本框和菜单状态。固定版 11/11。[验收与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-09-keybinding-precedence.md)

### P07 CFG-09 / feat-029 when 表达式（Issue #202）

- 菜单、命令和键位共用正则、比较和集合表达式。损坏规则在通知中心显示条目位置。固定版 Windows 对拍 56/56，工作台复验菜单显隐、F9 分发和同键后备规则。[验收与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-09-context-keys.md)

### P07 CFG-08 / feat-029 组合输入与快捷键分发（Issue #201）

- 保留编辑器、搜索和快速选择器中的 IME 与 AltGr 输入。Windows 原生与固定版比较了德语 AltGr、美式国际死键、微软拼音和正常 Ctrl+Alt。[验收与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-08-composition-shortcuts.md)

### P07 CFG-08 / feat-029 键盘布局与物理键（Issue #200）

- 物理代码和逻辑字符支持同键冲突处理、组合键和实时布局标签。记录 US 与瑞士德语对拍、工作台回归及 Windows 原生键位。[验收与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-08-keyboard-layout.md)

### P07 CFG-08 / feat-029 三平台默认键位（Issue #199）

- 对账固定版核心及 Git、Markdown、References View 随附贡献共 3,681 行。默认键位接入工作台分发、提示和只读 JSONC，平台覆盖与无绑定命令可查询。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-08-default-keybindings.md)
- Windows 专项与相邻回归 119 项通过，完整门禁 Flutter 2,658 项通过、8 项跳过。Rust 格式、Flutter 静态检查及 harness 通过。
- #200 接续键盘布局与物理键解析。三种平台的映射和 Flutter 工作台变体作为本切片验证，实机验证范围见验收记录。

### P07 CFG-17 / feat-029 工作区外文件打开（Issue #198）

- 接通文件对话框、最近项目和编辑区文件拖放的信任判断。已确认的决定覆盖原窗、受限新窗和取消。用户 JSONC 记忆选择在切换和重启后继续生效，保留其他配置及原窗口脏编辑。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-17-untrusted-file-open.md)

- 固定版 18 项对照通过，Windows Release 启动与恢复 3 项通过。Windows 完整门禁 Flutter 2,652 项通过、8 项跳过，Rust 和 Flutter 静态检查通过。

### P07 CFG-17 / feat-029 受限工作区的设置求值（Issue #197）

- 按固定版 restricted 与 scope 元数据过滤工作区和目录设置，涵盖语言覆盖。信任页提交授权后重算已打开 Settings。其他窗口撤销授权后，重新聚焦的工作台恢复用户层或默认来源。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-17-restricted-settings.md)
- 固定版 16 个共享场景通过。Windows 增量及相邻回归 164 项通过、2 项跳过。Windows 完整门禁 Flutter 2,646 项通过、8 项跳过。Rust 工作区测试、Clippy、核心库构建及 Flutter 分析通过。

### P07 CFG-17 / feat-029 管理工作区信任（Issue #196）

- 文件菜单和命令面板打开同一信任页。按当前根与清单显示状态和来源，支持添加、撤销、移除及取消。多根授权一次原子提交，切换或重开后重新读取生效状态。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-17-manage-workspace-trust.md)
- Windows 信任专项 10 项通过，覆盖键鼠及焦点、继承与多根、写失败和磁盘读回。 完整门禁 Flutter 2,628 项通过、8 项跳过，Rust、Clippy、格式和 Flutter 静态检查通过。

### P07 CFG-17 / feat-029 工作区信任判定（Issue #195）

- 应用级存储维护显式授权，按本地 URI 身份计算最具体的可信祖先。增删工作区根即时重算，已保存的工作区也检查清单路径。独立进程复测撤销后重启，改写清单和根设置均无法授予信任。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-17-workspace-trust.md)
- Windows 定向回归 41 项通过、1 项跳过。完整门禁 Flutter 2,624 项通过、8 项跳过。固定版 Code OSS 实测 5 个资源、增删根及重新初始化结果。

### P07 CFG-07 / feat-029 Explorer 有效设置（Issue #194）

- Explorer 统一求值排序、紧凑目录、过滤、文件嵌套和自动定位设置。双根回归覆盖外部改写、同名文件、选区与未保存文本。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-07-explorer-settings.md)
- Windows 完整门禁通过，Flutter 2,618 项通过、8 项跳过。固定版 Code OSS 的四组 Explorer 桌面夹具共通过 84 个检查点。

### P07 CFG-07 / feat-029 设置损坏与保存恢复（Issue #193）

- 损坏 JSONC 保留当前文件中完整的设置，Settings 提供到原文件的入口。配置编辑器比较磁盘和草稿，确认覆盖后检查磁盘字节，遇到只读或写失败可重试。[固定参考与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-07-settings-recovery.md)

### P07 CFG-07 / feat-029 设置生效时机（Issue #192）

- 即时设置继续刷新现有窗口。用户标题栏样式保存后提示重启，取消保留窗口与草稿，确认先写会话 journal 再启动替代进程。固定版同时验证桌面重启与 Web 重载反馈。[验收与复测](docs/diagnostics/2026-12-09-p07/parity-cfg-07-setting-activation.md)
- Windows 完整门禁通过，Flutter 2,615 项通过、8 项跳过。Release 验证取消、正常重开、确认重启、进程替换及草稿恢复。

### P07 CFG-07 / feat-029 配置文件实时生效（Issue #191）

- 用户设置、工作区清单及根设置的保存与外部事件合并重读。Windows 专项覆盖独立进程写盘、首次创建、改名替换、删除和切换，双根配置按资源求值。[固定参考和复测](docs/diagnostics/2026-12-09-p07/parity-cfg-07-configuration-reload.md)
- Windows 完整门禁重跑通过，Flutter 2,611 项通过、8 项跳过。46 项定向回归、固定版参考探针、静态检查和 Windows Release 构建通过。

### P07 CFG-03 / feat-029 Settings 注册筛选（Issue #190）

- Settings 可组合 `@modified`、`@lang`、`@id`、`@tag`、`@feature`、`@ext`、`@hasPolicy`、`@stable` 和普通文本。复验了键盘提示、单条件删除、用户/工作区/根切换与组合语言覆盖。[固定版对照和验证](docs/diagnostics/2026-12-09-p07/parity-cfg-03-settings-filters.md)
- Windows 完整门禁通过，Flutter 2,608 项通过、8 项跳过。CFG-02/03/05/06 专项 86 项通过、2 项跳过，Flutter 静态分析无问题，harness 100/100。 Windows runner 补验 42 项通过，覆盖桌面聚焦时的筛选提示。

### P07 CFG-03 / feat-029 设置编辑器本地文本搜索（Issue #189）

- 搜索本地匹配设置 ID、key label、固定版离线描述和 keywords；目录展示去重计数与无结果状态，Escape/清除恢复原分类。Windows Code OSS 1.145.0 的 2,130 条注册表元数据快照中，1,757 项投影为离线搜索文本。[固定参考、用例与验证](docs/diagnostics/2026-12-08-p07/parity-cfg-03-settings-search.md)
- CFG-02/03 专项 7 项通过；`cargo fmt --check`、Rust workspace 测试、Clippy、core 构建和 `flutter analyze` 通过。完整 Flutter 首轮有 5 个既有跨模块失败，3 组定向复跑全部通过；详情见验收记录。PR #283 已创建为 draft，GitHub 确认关闭 #189；CI 仍在运行。

### P07 CFG-02 / feat-029 Settings 行重置与复制（Issue #188）

- 通过设置行菜单重置当前目标的 JSONC 属性，界面随求值刷新继承和修改状态。Windows 桌面回读剪贴板、各层配置文件及 Escape 返回焦点。[验收与复测](docs/diagnostics/2026-12-08-p07/parity-cfg-02-settings-row-actions.md)

### P07 CFG-02 / feat-029 Settings 列表、对象和复杂值（Issue #187）

- 按注册表为集合项提供新增、修改和删除。复杂值打开当前作用域的 JSONC 属性，返回保留目录、作用域及选中行。覆盖两个同名根、工作区清单、无效输入和取消草稿。[固定参考与复测](docs/diagnostics/2026-12-08-p07/parity-cfg-02-settings-complex.md)

### P07 CFG-02 / feat-029 Settings 标量与枚举（Issue #186）

- 四种控件复用局部 JSONC 写入和注册表校验，目标对应用户、工作区或所选根。新增 Windows 工作台回归覆盖有效值、输入焦点、磁盘字节和重开读回。[固定参考与复测](docs/diagnostics/2026-12-08-p07/parity-cfg-02-settings-controls.md)

### P07 CFG-02 / feat-029 Settings 编辑器与作用域（Issue #185）

- 管理菜单、命令面板与 Ctrl/Cmd+, 打开设置标签。目录按目标筛选，列表显示有效值和来源。同名根在下拉菜单与当前目标中显示区别路径。
- 空窗口、直接打开单根、多根以及目录和列表之间的键盘往返有专项回归。[验收与复测](docs/diagnostics/2026-12-08-p07/parity-cfg-02-settings-editor.md)

### P07 CFG-05 / feat-029 受管理的配置策略（Issue #184）

- 策略在语言设置之后替换有效值。资源查询返回实际策略名、来源和锁定原因，结构化写入在落盘前检查锁定。Windows 使用注册表，Linux 使用系统 JSON，macOS 使用受管理偏好。
- 固定版模型和五份 Windows 原生注册表快照对拍通过。Windows 专项及相邻回归 106 项通过，平台验收范围见[复测记录](docs/diagnostics/2026-12-08-p07/parity-cfg-05-policy.md)。

### P07 CFG-06 / feat-029 单语言和组合语言设置覆盖（Issue #183）

- 配置读取可传入当前语言 ID。先按资源选根，再把语言块叠加到普通设置。相同有序组合跨层合并，单语言组在组合组之后应用。

- 固定版共享夹具 21 项、Windows 专项和相邻回归 102 项通过，覆盖两根、两种语言、同资源切换、块删除回退和值来源。 [验收与复测](docs/diagnostics/2026-12-08-p07/parity-cfg-06-language-overrides.md)

### P07 CFG-06 / feat-029 资源归属与设置作用域（Issue #182）

- 多根查询按 URI 使用最深归属目录。直接打开的单个文件夹作为工作区层。作用域过滤使用固定版设置清单，Explorer 的窗口选项和目录筛选走同一求值器。
- 固定版 13 项，Windows 专项及相邻回归 98 项通过，覆盖根移除、来源回退和同名根切换。 [验收与复测](docs/diagnostics/2026-12-08-p07/parity-cfg-06-resource-scopes.md)

### P07 CFG-05 / feat-029 四层设置求值（Issue #181）

- 实现默认、用户、工作区和目录四层读取。查询返回有效值、各层原值和最高优先级来源，支持对象递归合并、数组替换和显式空值。Explorer 排序、自动定位和紧凑目录选项使用同一求值器。
- 固定版对拍和 Windows 专项及相邻回归 78 项通过。Windows 全量 Flutter 的 7 条失败均在串行复跑通过。Git 变更列表也曾在未改动基线上复现固定等待后焦点节点缺失。 [验收与复测](docs/diagnostics/2026-12-08-p07/parity-cfg-05-layers.md)

### P07 CFG-04 / feat-029 设置 JSONC 补全与诊断（Issue #180）

- 用户、工作区、根目录和组合语言覆盖共用固定版设置清单。标签与模态编辑器可请求键和值补全，诊断覆盖弃用、类型和作用域。保存的工作区只在顶层 settings 段使用设置清单。
- 专项和相邻回归 81 项通过。Rust 文档覆盖了 Emoji、CRLF、BOM、尾逗号和版本更新。[验收与复测](docs/diagnostics/2026-12-08-p07/parity-cfg-04-settings-schema.md)

### P07 CFG-04 / feat-029 设置 JSONC 局部写入（Issue #179）

- 实现按对象路径新增、更新和移除属性，通过工作台命令写入用户、工作区或根目录的设置。原始 UTF-8 字节保留 BOM、CRLF、注释和其他工作区段；语法破损时报告行列。
- 两个分栏同步保存点和选区。验证撤销重做、脏缓冲区与损坏文件保护。[验收与复测](docs/diagnostics/2026-12-08-p07/parity-cfg-04-jsonc-write.md)

### P07 CFG-04 / feat-029 设置 JSON 入口（Issue #178）

- 接通只读且可查找的默认设置、用户设置、单根和多根工作区设置、所选根目录设置。用相同文档身份重开，用户设置可在模态与标签间切换。
- 专项及相邻回归共 40 项通过，覆盖同名根、取消与创建失败。多根补入空 settings 段保留原配置注释、BOM 和 CRLF，已有未保存配置时提示先保存。[验收与复测](docs/diagnostics/2026-12-07-p07/parity-cfg-04-settings-json.md)

- CFG-04 的设置 JSON 入口已提交 PR #271 评审。Windows Release 的命令面板卡顿转入 [#272](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/272) 单独跟踪，已在该 Issue 登记原生调用栈、对照结果和验收条件。

### P07 CFG-01 / feat-029 产品默认值读取（Issue #177）

- 产品按平台查询固定版默认值，支持 28 个随附语言覆盖。Explorer 的排除和文件嵌套默认值已接入。[验收与复测](docs/diagnostics/2026-12-07-p07/parity-cfg-01-defaults.md)
- Windows 与 Linux 快照逐键对账。Windows 固定版默认配置模型实测一致，macOS 记录源码推导和 Dart 测试，原生注册表待采集。

### P07 CFG-01 / feat-029 固定版设置清单（Issue #176）

- 核定 2,367 行设置与覆盖。纳入 1,823 行、排除 539 行，5 行保留未决依据。Windows 与 Linux X11 快照、逐键 CI 对账和复采步骤已登记。[验收记录](docs/diagnostics/2026-12-07-p07/parity-cfg-01.md)
- Windows 全量基线在既有 Git 键盘用例复现一处失败。macOS 注册表待采集，设置读取由 #177 接续。

### P05 / feat-027 矩阵与阶段出口复核（Issue #28）

- 逐行登记 LAY-01–20、CMD-01–12 的固定上游入口、可达条件、本地实现与交互证据，汇总各平台和资源生命周期。父项仍为 in-progress，平台未验收项链接至 #155、#173。[P05 验收账本](docs/diagnostics/2026-12-07-p05/p05-stage-exit.md)

### P06 / feat-028 矩阵与阶段出口复核（Issue #71）

- 核对 #72–#119 全部以 completed 关闭，回填 32 行及 48 个切片。固定版七条夹具复跑退出 0。父项仍为 in-progress，P05 前置及 P06 的 Linux overflow、Quick Open、Search Editor 与平台剩余验收见账本。[P06 验收账本](docs/diagnostics/2026-12-07-p06/p06-stage-exit.md)

### P06 SRC-13 / feat-613 Search Editor 重搜与编辑交互（Issue #119）

- 查询工具栏及重搜快捷键复用实际搜索服务。改词和取消回收进程，当前正文继续可编辑。有效结果写回所属文档，复用原标签或在指定侧边新建独立文档。[复测命令及平台](docs/diagnostics/2026-12-07-p06/issue-119-search-editor-rerun.md)

### P06 SRC-12 / feat-612 Search Editor 文件保存与重开（Issue #118）

- 从 Search 生成可保存结果文档。真实 `.code-search` 往返保持转义查询、参数和跨行正文，重开后仍可定位 Emoji 命中。取消保存保留编辑器，损坏头显示错误。[复测命令及平台](docs/diagnostics/2026-12-07-p06/issue-118-search-editor-file.md)

### P06 SRC-11 / feat-611 Quick Text Search 选择器（Issue #117）

- Quick Access 的 `%` 搜索有界候选，按键切换会临时预览匹配位置，关闭恢复源编辑器。改词和取消回收真实进程，转完整搜索保留字面查询及大小写语义。[复测命令及平台](docs/diagnostics/2026-12-07-p06/issue-117-quick-text-search.md)

### P06 SRC-10 / feat-610 全局替换提交与撤销（Issue #116）

- 已确认计划通过 P02 文档事务写入暂存文件，磁盘字节核对通过后原子发布。搜索栏显示成功、失败和已撤销文件。只读转可写可重试，冲突时保护外部版本，撤销能复原磁盘原字节及原先未保存的缓冲。[复测命令及平台](docs/diagnostics/2026-12-07-p06/issue-116-search-replace-commit.md)

### P06 SRC-09 / feat-609 全局搜索替换预览（Issue #115）

- 单条、文件和完整结果使用相同的工作区编辑计划，核对 CRLF、Emoji、捕获组和保留大小写。取消后仍可查看原缓冲，磁盘字节一致。[复测命令及平台](docs/diagnostics/2026-12-07-p06/issue-115-search-replace-preview.md)

### P06 SRC-14 / feat-608 Quick Open 跨根搜索及续取（Issue #114）

- 保留 #20 的父目录提示、剪贴板和在侧边打开等动作。双同名根夹具共 2020 个可见文件，11 批可达并验证筛选、重查、打开和取消焦点恢复。[复测命令及平台](docs/diagnostics/2026-12-07-p06/issue-114-quick-open-multi-root.md)

### P06 SRC-14 / feat-607 续读超过 500 条的全文搜索结果（Issue #113）

- 每批最多 500 条，继续前核对已读前缀。共享夹具的 1055 条命中按 500、500、55 逐条对齐，取消可以回收子进程。[复测命令及平台](docs/diagnostics/2026-12-07-p06/issue-113-continue-text-search.md)

### P06 SRC-08 / feat-606 限定搜索到已更改文件（Issue #112）

- 固定版 Search 详情的 SCM 开关经实际桌面验证。Alula 复用 Git 状态，按工作区根将暂存、未暂存和未跟踪路径与现有筛选相交。[复测命令及平台](docs/diagnostics/2026-12-07-p06/issue-112-changed-file-search.md)

### P06 SRC-08 / feat-605 从 Explorer 发起单根或多目录限定搜索（Issue #111）

- Explorer 目录和根菜单、Shift+Alt+F 将当前选择写入可编辑搜索范围。共享夹具复验同名根、字面目录、范围外负样本和清空恢复。[复测命令及平台](docs/diagnostics/2026-12-07-p06/issue-111-explorer-folder-search.md)

### P06 SRC-07 / feat-604 搜索命中导航与复制（Issue #110）

- 现有搜索结果回跳复用 Rust UTF-16 选区，补齐前后、侧开、复制与明确的过期、失效状态。固定版实跑与工作台共用中文、Emoji、CRLF 和跨行夹具。[复测命令及平台](docs/diagnostics/2026-12-07-p06/issue-110-search-navigation.md)

### P06 SRC-06 / feat-603 搜索结果树、列表与统计（Issue #109）

- 搜索按工作区根和文件分组，树视图再展示目录。排序和续批保留单项状态，移除时按结果类型衔接焦点。固定版实跑确认达到 500 条即显示上限提示。[复测命令及平台](docs/diagnostics/2026-12-07-p06/issue-109-search-result-view.md)

### P06 SRC-05 / feat-602 全文搜索增量与取消清理（Issue #108）

- 固定版与现有搜索路径经共享的受控真实子进程复验。首批结果在进程退出前显示，取消与工作区切换能回收进程，立即重查隔离旧结果。[复测命令及平台](docs/diagnostics/2026-12-07-p06/issue-108-search-lifecycle.md)

### P06 SRC-04 / feat-601 未保存缓冲覆盖磁盘搜索结果（Issue #107）

- 全文搜索按文档身份合并缓冲和磁盘命中。用户编辑或关闭最后一个视图时按原查询刷新，缓冲与磁盘共用结果上限。
- 固定版 3 个场景通过，工作台夹具验证真实多视图、旧请求和磁盘字节。[复测命令与平台边界](docs/diagnostics/2026-12-07-p06/issue-107-search-open-buffers.md)

### P06 SRC-03 / feat-600 全文搜索文件范围与编码（Issue #106）

- 搜索逐根配置文件编码和链接跟随。隐藏文件继续应用路径排除，ripgrep 对链接环实行有界重试，结果回跳复用 Rust 解码。
- 固定版 7 个场景通过。[配置矩阵、复测命令与平台边界](docs/diagnostics/2026-12-07-p06/issue-106-search-file-scope.md)

### P06 SRC-02 / feat-599 全文搜索忽略规则与排除设置（Issue #105）

- 搜索按根应用本地、父级与全局忽略及三层配置。搜索视图可临时绕过配置排除和忽略规则，手填筛选继续生效。
- 固定版 Code-OSS 9 个共享规则场景通过。工作台夹具用真实 ripgrep 复验临时切换、重新启用及切根。[复测命令、平台和覆盖边界](docs/diagnostics/2026-12-06-p06/issue-105-search-ignore-rules.md)

### P05.512 Linux X11 辅助窗收尾（Issue #67、#68）

- 宿主修复消除了 X11 辅助窗关闭时的 shader 清理告警。Hyper-V 来宾两种 GL 配置的完整关闭矩阵多数运行通过，首次关闭后的间歇性堆损坏经 A/B 排除两项假设。[关闭复测](docs/diagnostics/2026-12-06-p05/issue-68-x11/README.md)
- 来宾复拍 Alula 与固定版 Code-OSS 六态，配对差与 WSL2 收尾相差不超过 0.7 个百分点。辅助窗拖动与边缘缩放三次运行一致。[来宾复验](docs/diagnostics/2026-12-07-p05/issue-67-linux-vm/README.md)
- 按约定来宾通过即关闭 #67、#68。堆损坏、两个插件缺陷、来宾 F 键与实体显示复验由 [#173](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/173) 长期留档。

### Platform Availability macOS 与 Windows 复验

- Windows MSAA 烟测加载固定文本文件。macOS 相关 Explorer 用例按 Flutter 测试平台发送修饰键。文件监视用例在真实文件系统上验证工作区边界，在注入事件下验证兄弟分支的精确刷新。[失败复现与复验](docs/diagnostics/2026-12-06-p06/platform-availability.md)

### P06 SRC-02 / feat-598 全文搜索路径筛选（Issue #104）

- 展开全文搜索的路径条件可指定 include/exclude glob、按根名选择搜索范围并在清空后恢复两根。结果保留源根和相对路径，点击次根同名文件跳至其命中行。
- Windows 固定版 Code-OSS 12 个共享场景通过，Windows 与 WSL2 Ubuntu 的 Alula 专项各 26 项通过。ignore 与配置开关由后续切片验收。[复测记录](docs/diagnostics/2026-12-06-p06/issue-104-search-path-filters.md)
- PR #154 对齐已合入的 #153。新增组合回归覆盖排除文件的上下文、跨根匹配限额和次根 CRLF 跨行选区。

### P06 SRC-01 / feat-597 全文搜索匹配选项与跨行结果（Issue #103）

- 复用 ripgrep，支持大小写、全词、正则、跨行与上下文。匹配范围换算为 UTF-16，CRLF 结果在 LF 编辑缓冲区内精确定位。
- 固定版 Code-OSS 运行 14 个共享用例。Windows 完整门禁通过，Flutter 2,419 项通过、6 项跳过。WSL2 搜索和宿主入口专项通过 42 项。复测命令、内存采样和平台边界见[验收记录](docs/diagnostics/2026-12-06-p06/issue-103-workspace-search.md)。

### P06 FS-17 / feat-596 Git 文件历史（Issue #102）

- Explorer Timeline 按活动文件加载真实 Git 提交，来源可以独立筛选。翻页期间固定 HEAD，按提交时的文件路径打开历史版本。Git 不可用、仓库外文件及无提交状态有独立提示。
- Windows 共享夹具复测 Git 提交顺序、来源筛选、分页和只读打开。重命名前版本的固定版差异、Alula 实测及覆盖边界见[验收记录](docs/diagnostics/2026-12-06-p06/issue-102-git-timeline.md)。
- Windows 完整门禁通过，Flutter 2,403 项通过、6 项跳过。

### P06 FS-18 / DOC-17 / feat-595 已删文件查找与恢复（Issue #101）

- Explorer 时间线和命令面板可按原路径查找已删文件的持久化快照。可预览、与上一版本比较，或比较同名重建文件。
- ABI 62 支持以排他方式发布快照。Windows 固定版 Code-OSS 夹具与 Alula 48 项专项通过，覆盖取消、同名竞争、失败保全及 BOM/CRLF/Emoji 原字节恢复。[验收记录](docs/diagnostics/2026-12-06-p06/issue-101-deleted-local-history.md)

- Windows 完整门禁通过，Flutter 2,400 项通过、6 项跳过。Rust 格式、Flutter 分析与 harness 校验通过。

### P06 FS-17 / FS-18 / DOC-17 / feat-594 现有文件历史管理与恢复（Issue #100）

- Timeline 可查看、行内重命名及删除条目，历史与当前脏文本分侧比较。ABI 61 复用 Rust 原子写入，恢复后更新共享文档及保存点。
- 固定版 Windows Code-OSS 与 Alula 专项覆盖取消、外部写入冲突、缺少快照、只读拒绝及恢复字节。已删除文件恢复由 #101 跟进。[复测与覆盖边界](docs/diagnostics/2026-12-06-p06/issue-100-local-history-management.md)
- Windows 完整门禁通过，Flutter 2,396 项通过、6 项跳过。Rust 格式、Flutter 静态分析与仓库 harness 校验也通过。

### P06 FS-17 / DOC-17 / feat-593 本地历史条目（Issue #99）

- 成功保存后以提交到磁盘的字节建立历史。支持命令面板手动命名、同源合并、按文件淘汰、大小与排除规则、重启回读和 Explorer Timeline 自动刷新。
- Windows 固定版 Code-OSS 共享夹具通过 7 步和 3 项重启检查。 WSL2 Flutter 全量 2,394 项通过、4 项跳过。Alula 专项覆盖 P02 保存点、Unicode/BOM/CRLF 字节、历史条目来源、分页及工作台入口。[验收记录](docs/diagnostics/2026-12-06-p06/issue-99-local-history.md)

### P05.513 / feat-592 macOS 实机验收（Apple Silicon，2026-12-06）

- Issue #27。在 MacBook Air（Mac15,13、M3、8 GB）/ macOS 27.0 上用官方 arm64 预览包宿主与当前源码 `App.framework` 运行真实窗口引擎：主窗移动/缩放/最小化/最大化/全屏、辅助窗创建/移动/双窗焦点/关闭全部通过。[证据](docs/diagnostics/2026-12-06-p05/issue-27-macos-device/README.md)
- 修复 macOS 辅助窗关闭退出整个应用：`window_manager.destroy()` 在 macOS 调用 `NSApp.terminate(nil)`；改为只关闭辅助窗自身的 `NSWindow`，并加 `_closingNativeWindow` 重入守卫。修复前探针在 `auxiliary.move` 后应用退出且无结果，修复后同一探针 10/10 步骤通过。
- 退出观察：`open -n -W` 启动后 AppKit 终止请求 15 秒内应用未退出、窗口仍存、wrapper 存活；强制 SIGTERM 后 wrapper 退出 0。菜单 Quit 的 AX 路径仍待 Accessibility 授权。[记录](docs/diagnostics/2026-12-06-p05/issue-27-macos-device/release-quit.json)
- 门禁：cargo fmt/test/clippy、build_core、flutter analyze 通过。首次 macOS `cargo test --workspace` 暴露 mem-probe 的 Linux `/proc` 断言失败，本次为 3 个快照测试与 /proc 集成测试加平台门。Flutter 全量 2,272 通过、3 跳过、4 失败；4 个失败均由测试 `TMPDIR` 指向仓库内导致，改用系统临时目录后 48/48 通过，干净 TMPDIR 全量复跑见 PR CI。
- 未覆盖：菜单交互、系统级键盘、拖放需要 Accessibility；像素对照需要 Screen Recording。本机均未授权，未以模拟结果替代。
- 在 Reims-Go 的 macOS 26.7.0 x86_64 客体补测菜单、键盘保存、Finder 文件拖放、文本拖放及退出。#27 已结案，物理 Mac 上的剩余项目迁至 #155。[虚拟机复验](docs/diagnostics/2026-12-06-p05/issue-27-macos-reims/README.md) · [实机跟进](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/155)

### P06 FS-17 / feat-591 Explorer Timeline 与 provider 分页（Issue #98）

- 在 Explorer 下挂载 Timeline 区域；provider 独立加载和分页，支持刷新、source 筛选、稳定合并排序、空/错误态、重试、活动资源切换及过期响应丢弃。每个来源默认最多保留 500 条并显示上限状态。
- 固定版参考、实现范围和验收边界见[记录](docs/diagnostics/2026-12-05-p06/issue-98-timeline.md)。Git 与 Local History provider 由独立切片验收。
- PR [#147](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/147) 关联 Issue #98，exact-head `b6502b728665c67940ac9b879f1fa6606d4e6805` 的 hosted CI 全绿（run [47544891692](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/47544891692)）。专项 6/6、Flutter analyze 无问题；完整 `bash init.sh` 通过，Flutter 2,390 passed / 4 skipped，Rust 工作区测试、clippy、格式和 Linux core build 全绿。

### P06 FS-08 / feat-590 Explorer Compare 身份复验（Issue #97）

- 固定版 Code-OSS 复验 Select for Compare + Compare with Selected 及 Compare Selected；双根同名文件的 diff 两侧按完整路径取值，原文件只读时仍可比较。
- 修复无效目标重选后遗留旧比较来源的问题，并补 Explorer widget 回归和共享 FS-08 对照夹具。[实现、命令与覆盖边界](docs/diagnostics/2026-12-05-p06/issue-97-explorer-compare-identity.md)。
- 全量 Flutter 2,371 passed、6 skipped、11 failed；失败中含未生成的 LSP/FFI fixture 可执行文件（如 `async_completion_fake_lsp.exe`），不是 Explorer Compare 用例。Compare 专项 14/14、FS-08 fixture 2/2、静态分析、Rust fmt/clippy、Windows core ABI 与固定版对照通过；完整覆盖边界见复验记录。

### P06 FS-08 / feat-590 Explorer 路径操作（Issue #96）

- 修复多根工作区相对路径复制总以首根为基准的问题；改为按每个资源的最长所属根计算。Explorer 右键新增路径操作子菜单，包含系统文件管理器定位、绝对路径和相对路径复制。定位命令按 Windows/macOS/Linux 传递独立参数，Linux 文件定位失败时回退打开父目录。
- 双根同名文件、空格和 Unicode 的 Windows widget 专项、跨平台命令参数、P10 cwd 规则单元专项通过。Windows 原生 Explorer 实际选中 `notes with spaces 🐙.txt`；终端运行时按 Issue #96 留待 P10。
- 固定版夹具、完整 DoD 与覆盖边界见 [FS-08 验收记录](docs/diagnostics/2026-12-05-p06/fs-08-path-actions.md)。

### P06 FS-07 / feat-589 Explorer Open With 与重新打开（2026-12-05）

- Issue #95。Explorer 和标签支持 Open With、在侧边打开、用默认编辑器重新打开；dirty 文档在组间和 Modal Editor 往返时复用同一文档。共享 fixture 固定 Code-OSS 1.145.0；本地专项覆盖选择、取消、焦点和缓冲保留。[实现及覆盖边界](docs/diagnostics/2026-12-05-p06/fs-07-explorer-open-with.md)。

### P06 FS-07 / feat-588 Explorer 文件状态装饰（2026-12-05）

- Issue #94。Explorer 行投影当前文档 dirty、已有 Git 状态、只读属性与符号链接；目录汇总后代 dirty/SCM 状态。刷新时重取文件元数据，保存、Git 更新和 workspace service 重置沿用既有状态源。[固定版 fixture、专项和覆盖边界](docs/diagnostics/2026-12-05-p06/fs-07-explorer-decorations.md)。

### P06 FS-06 / feat-587 Explorer 活动编辑器自动定位（2026-12-05）

- Issue #93。自动定位使用活动资源的完整路径和所属根，按设置控制展开、选中和滚动。命令面板、标签和 Open Editors 的手动 Reveal 共用定位入口。Windows 固定参考通过 16 个检查点。[复测和覆盖边界](docs/diagnostics/2026-12-05-p06/fs-06-explorer-auto-reveal.md)

### P06 FS-06 / feat-586 Explorer 隐藏规则与排序（2026-12-05）

- Issue #92。按根合并排除设置，复用 Explorer 文件监听和路径选择，覆盖六种排序、嵌套忽略文件、可见编辑器的隐藏祖先及撤回规则后的展开与选择。Windows 固定参考通过 26 个检查点。[复测和覆盖边界](docs/diagnostics/2026-12-05-p06/fs-06-explorer-filter-sort.md)
- Windows 完整门禁通过，Flutter 2,375 项通过、6 项跳过。WSL2 FS-05/06 专项 8 项通过。Windows 发布构建和 1,500 文件夹具的内存对照已登记。

### P06 FS-06 / feat-585 Explorer 文件嵌套规则（2026-12-05）

- Issue #91。Explorer 按同级文件生成可折叠的虚拟分组。共享夹具覆盖默认与自定义规则、父子实际路径、两次重命名和可逆的设置变更。[固定版对照与复测](docs/diagnostics/2026-12-05-p06/fs-06-explorer-file-nesting.md)。
- Windows 固定版通过 17 个检查点，Alula Windows 专项通过 9 项。设置优先级与原生平台的待验收项见复测记录。

### P06 FS-06 / feat-584 Explorer 紧凑目录逐段交互（2026-12-05）

- Issue #90。紧凑显示复用资源树和文件操作，三段目录可逐段定位并发起重命名。切换用户设置、插入和移除同级目录及手动刷新均有共享夹具。[固定版对照、复测与覆盖边界](docs/diagnostics/2026-12-05-p06/fs-06-explorer-compact-folders.md)。
- Windows 固定版通过 25 个检查点，Alula 发布版显示和最终专项通过。WSL2 完整门禁通过，Flutter 2,374 项通过、4 项跳过。

### P06 FS-05 / feat-583 Explorer 多选和树导航（2026-12-05）

- Issue #89。方向键和输入定位保留选择，指针区间保留区间外独立项，折叠后重新展开恢复子项的选择高亮。文件监听刷新后按资源路径保留有效选择并清理已删除项。[固定版对照、复测与覆盖边界](docs/diagnostics/2026-12-05-p06/fs-05-explorer-navigation.md)。

### P06 FS-04 / feat-582 Explorer 系统文件导入与跨窗资源拖放（2026-12-05）

- Issue #88。Explorer 接收原生文件 URI，按行或空白区确定落点。目录可复制或添加为工作区根，覆盖在确认后发布。单文件导入回焦编辑器，辅助窗保留原文档及未保存文本。[固定版与桌面复测](docs/diagnostics/2026-12-05-p06/fs-04-native-import.md)。

### P06 FS-04 / feat-581 Explorer 内部拖放与跨根拖放（2026-12-05）

- Issue #87。复用文件复制和移动服务，实现同卷跨根、拖放修饰键、文件父目录与空白区落点。移动与替换分别确认，取消在写入前结束。复测整树磁盘字节、脏文档身份和替换失败还原。[共享夹具与覆盖边界](docs/diagnostics/2026-12-05-p06/fs-04-explorer-drag-drop.md)。

### P06 FS-03 / feat-580 Explorer 剪切、跨目录移动与撤销（2026-12-05）

- Issue #86。剪切、排他移动和撤销验证目录字节、冲突、权限拒绝、剪切标记和脏文档路径迁移。[共享夹具与复测](docs/diagnostics/2026-12-05-p06/fs-03-explorer-cut.md)。

### P06 FS-03 / feat-579 Explorer 复制、粘贴与创建副本（2026-12-05）

- Issue #85。共用排他复制服务。固定版、Windows 和 WSL2 复验默认命名、递归目录、多选、权限失败和取消，核对源脏文档及副本磁盘字节。[验收记录](docs/diagnostics/2026-12-05-p06/fs-03-explorer-copy.md)。

### P06 FS-02 / feat-578 Explorer 删除与回收站（2026-12-05）

- Issue #84。两条删除路由分别确认并保护脏文档。原生移入回收站及取回校验字节。永久删除保留有界的普通文件撤销。[验收记录](docs/diagnostics/2026-12-05-p06/fs-02-explorer-delete.md)。

### P06 FS-01 / feat-577 Explorer 重命名与文档身份迁移（2026-12-05）

- Issue #83。排他重命名成功后更新树与共享文档路径，保留脏缓冲和撤销。Windows 和 WSL2 的固定版与工作台共享夹具覆盖大小写、打开后代、冲突和取消。[复测与覆盖边界](docs/diagnostics/2026-12-05-p06/fs-01-explorer-rename.md)。

### P06 FS-01 / feat-576 Explorer 文件与文件夹创建（2026-12-05）

- Issue #82。工作台入口共用 Rust 排他创建，覆盖默认根、资源选择与嵌套输入。Windows 与 WSL2 夹具验证已有字节保留、真实权限拒绝和焦点恢复。[验收记录](docs/diagnostics/2026-12-05-p06/fs-01-explorer-create.md)。

### P06 FS-12 / feat-575 根目录失效与工作区切换（2026-12-04）

- Issue #81。真实根目录重命名、删除与重现仍保留其他根和脏编辑器。切换复用脏文档保护，在关闭前复验目标。失效或切换按工作区归属回收旧任务和监听。[固定版与复测](docs/diagnostics/2026-12-04-p06/fs-12-workspace-recovery.md)。

### P06 FS-11 / feat-574 工作区另存与根路径重定位（2026-12-04）

- Issue #80。文件菜单和命令面板共用工作区另存命令。目标配置经校验和 Rust 原子写入后，当前窗口与最近项目采用新配置路径。跨目录重开验证根顺序、名称、资源身份及 JSONC 配置保留，取消和失败保留脏编辑器。[固定版对照与复测](docs/diagnostics/2026-12-04-p06/fs-11-workspace-save-as.md)。

### P06 FS-11 / feat-573 读取和打开 JSONC 工作区文件（2026-12-04）

- Issue #79。配置文件解析覆盖有序本地根、相对路径基准、名称、配置段和 schema。打开失败后原编辑器仍可保存，最近项目和会话恢复按配置文件读取。[固定版对照和复测](docs/diagnostics/2026-12-04-p06/fs-11-workspace-file.md)。

### P06 FS-10 / feat-572 工作区根排序与显示名称（2026-12-04）

- Issue #78。Explorer 支持拖放重排和自定义显示名。同名根通过路径区分，顺序和名称在重启后恢复，根 URI 及未保存编辑保持一致。Windows、WSL2 Linux 和固定版复验见[验收记录](docs/diagnostics/2026-12-04-p06/fs-10-workspace-root-labels.md)。

### P06 FS-10 / feat-571 当前窗口工作区根增删（2026-12-04）

- Issue #77。工作台按完整路径维护有序根，Explorer 支持同名与嵌套根独立展开和移除。会话重启恢复根顺序，根增删保留当前编辑器及未保存输入。[验收记录](docs/diagnostics/2026-12-04-p06/fs-10-workspace-roots.md)

### P06 FS-09 / feat-570 空窗打开文件和文件夹的窗口路由（2026-12-04）

- Issue #76。文件、文件夹和最近项目共用窗口设置决策，取消保留工作台与 MRU。独立工作台使用各自会话并共享最近项目。Windows 发布构建启动、WSL2 Linux X11 原生重启和固定版复验见[验收记录](docs/diagnostics/2026-12-04-p06/fs-09-window-routing.md)。

### P06 FS-16 / feat-569 监听失效恢复（2026-12-04）

- Issue #75。监听错误或结束后按受影响范围重订阅并重扫。权限不足时退避，递归能力不可用时使用逐目录订阅，切根或停止时取消重扫和订阅。复验 Windows 原生缓冲区溢出、WSL2 Linux 权限恢复、固定版对照、工作台漏事件及脏缓冲保护。[验收记录](docs/diagnostics/2026-12-04-p06/fs-16-watcher-recovery.md)

### P06 FS-15 / feat-568 递归文件监听与路径合批（2026-12-04）

- Issue #74。文件事件按路径合批，Explorer 仅重列受影响的目录，已打开文档按路径过滤后沿用 P02 判定。切根释放旧订阅和待发批次。Windows、WSL2 Linux 和固定版对照见[验收记录](docs/diagnostics/2026-12-04-p06/fs-15-recursive-watcher.md)。

### P06 FS-14 / feat-567 本地文件服务读写与错误契约（2026-12-04）

- Issue #73。ABI 55 提供本地 stat 元数据，区分缺失、路径类型错误、文件只读、权限拒绝和原子替换失败。真实目录复验包含 Windows ACL、Windows 目标文件占用、Linux 目录权限及包含 BOM、Emoji、CRLF 的读写和监听。[验收记录](docs/diagnostics/2026-12-04-p06/fs-14-local-file-service.md)。

### P06 FS-13 / feat-566 本地文件 URI 与平台路径身份（2026-12-04）

- Issue #72 复用工作台和文件系统入口，修复 UTF-8 转义、Windows 盘符与 UNC 身份及 Unix 字面反斜杠。复验无效 URI、真实监听、权限、符号链接保存和两端 rust-analyzer。覆盖边界与复测命令见[验收记录](docs/diagnostics/2026-12-04-p06/fs-13-local-file-uri.md)。

### feat-565 0.1.0 开发预览发布（2026-12-04）

- 发布流程固定 Flutter 3.47.8，从默认分支版本标签构建 Windows x64 ZIP 和 Linux x64 tar.gz。两端归档都经过解包启动和随包 Rust 核心加载检查。[发布流程 PR](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/69)
- `v0.1.0-preview` 指向 `641dddbb`。发布任务已上传两端归档与 `SHA256SUMS.txt`，下载回读的校验结果一致。[GitHub Release](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/releases/tag/v0.1.0-preview) · [发布运行](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/47249480698)
- 本地 `bash init.sh`、`cargo fmt --check` 与 Flutter 静态分析通过。Flutter 全量 2,276 项通过、3 项跳过。[主线 CI](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/47249390532)

- macOS Apple Silicon 和 Intel 包已补发到同一预览版。两个归档从原标签 `641dddbb` 构建，通过对应 Runner 的签名校验、解包启动及 Rust 核心加载验证。下载回读与 `SHA256SUMS-macos.txt` 一致。[macOS 补发运行](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/47255040536) · [发布流程 PR](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/pull/70) · [PR 发布矩阵](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/47255040897)

### P05.512 / feat-564 工作台视觉修复复验（2026-12-04）

- 统一 Linux 文件标签的测宽与实际系统字体，校正 Windows/Linux 主窗标签起排与主辅窗正文基线。Explorer 标题使用系统字体和 32 逻辑像素的默认行高，随系统文字缩放增长。固定版 Windows/Linux 的简体中文标题和同文件名均有原生对照。[最终排字复验](docs/diagnostics/2026-12-03-p05/issue-26-visual/typography/README.md)
- 后续验收分别登记为 [#67 物理 Linux 显示设备](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/67) 与 [#68 Flutter X11 关闭告警](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/issues/68)。
- 补齐主窗 Windows 与两端辅助窗的标题区按钮，修复 Linux 三组标签条下缘和文件标签字号。以真实窗口操作、RenderBox 和同文本字形测量复验。物理 Linux 显示设备尚未验收，固定版 Flutter X11 清理告警保留上游链接。[补充复验](docs/diagnostics/2026-12-03-p05/issue-26-visual/closeout/README.md)

- PR #66 修复主侧栏、状态栏、Ctrl+P 文件选择器、主/辅助编辑器外观和 Linux X11 默认 GL 辅助窗创建。两端复测 55 个可测控件均在 1 逻辑像素内，整体视觉余项仍登记。[修复复验](docs/diagnostics/2026-12-03-p05/issue-26-visual/fix/README.md)
- Issue #26 修复前基线记录了 Windows 与 Linux X11 代表状态、未掩膜的 RGB 差分、控件超差和排字环境条件。[截图与复测条件](docs/diagnostics/2026-12-03-p05/issue-26-visual/README.md)
- Windows 完整门禁重跑通过，首次快速门禁失败的保存态比较测试文件单独复跑 14 项通过。Windows 和 Linux 全量 Flutter 各 2,267 项通过、3 项跳过。

### Dependabot 版本更新（2026-12-03）

- `.github/dependabot.yml` 为 Rust 工作区、Flutter 主应用和 GitHub Actions 配置每周版本检查。配置与验证证据随启用 PR 提交，GitHub 更新任务在配置进入默认分支后启动。

### P05.511 / feat-563 编辑器链接识别与宿主路由（2026-12-03）

- Issue #25。共享检测器返回版本化的 HTTP(S) 与本地文件 URI 范围，命令、修饰键点击和悬停按钮报告网页链接状态并恢复源焦点。本地相对路径、侧开与行列定位通过回归。
- 固定版编译产物、ABI 54 和三个 Flutter 目标平台变体的证据见[验收记录](docs/diagnostics/2026-12-03-p05/p05.511-editor-link-routing.md)。系统打开、确认和允许域持久化由 P14 验收。

### P05.510 / feat-562 Problems 跨页筛选与诊断刷新（2026-12-03）

- Issue #24。跨页筛选保留有界读取，快照变化后废弃旧游标并重新匹配。树和表格按诊断身份恢复焦点与选区，F8 等待当前文档版本并按新快照计算序号。 [验收记录](docs/diagnostics/2026-12-03-p05/p05.510-paged-problems.md)。

### P05.509 / feat-561 调用与类型层级宿主（2026-12-03）

- Issue #23。懒加载子项到达后保留已选根节点。普通树行确认选中目标的 UTF-16 范围，Shift+Enter 仍将所选符号作为新根。
- Linux 全量 Flutter 2,262 项通过、3 项跳过，专题 45 项通过。Linux Release 使用真实 rust-analyzer 和 clangd 核对切方向、重定位、空态与释放旧响应。新增语言提供程序归 P08。[验收记录](docs/diagnostics/2026-12-03-p05/p05.509-symbol-hierarchy.md)

### P05.508 / feat-560 Peek 与语义位置导航（2026-12-03）

- Issue #22 的定义与引用请求随活动文档、版本和选区取消。普通 Peek 确认可选择提供程序范围，显式 Peek 确认后跟随目标并保留树焦点，历史往返恢复来源和目标。
- Windows 完整门禁 2,260 项通过、3 项跳过。Linux 专项 40 项、Release 桌面 39 个观测点通过。真实 rust-analyzer 验证取消、晚到响应、UTF-16 选区及文件哈希。[验收记录](docs/diagnostics/2026-12-03-p05/p05.508-semantic-navigation.md)

### P05.507 / feat-559 文档与工作区符号提供程序（2026-12-03）

- Issue #21 接通文档选择器的真实版本化符号请求。切换编辑器时保留输入，取消旧请求并拒绝晚到结果。工作区查询使用与工作区同寿命的请求文档。
- Windows 全量 2,256 项通过、3 项跳过。Windows 系统 Ctrl+Shift+O 与 Linux X11 原生键位、两端真实 rust-analyzer 分组、跨文件落点和焦点通过。[验收记录](docs/diagnostics/2026-12-03-p05/p05.507-symbol-pickers.md)

### P05.506 / feat-558 Quick Open 文件动作与位置输入（2026-12-03）

- Issue #20 为文件结果增加绝对和相对路径复制，验证跨页、后缀修改、延迟和取消期间的候选与 MRU。位置选择器补上右方向键后台接受和修饰键侧开，清空或取消回滚未接受的预览。Windows 全量 2,255 项通过、3 项跳过，Release 夹具 15 项通过，Linux 专项 74 项通过。[验收记录](docs/diagnostics/2026-12-03-p05/p05.506-quick-open-position.md)

### P05.505 / feat-557 Quick Access 提供程序与命令贡献（2026-12-03）

- Issue #19 接通 Open View 和三种编辑器前缀，增加规范 ID 查找、默认键位与排序回归。视图沿当前布局聚焦，取消恢复原焦点。
- Windows 全量 Flutter 2,254 项通过、3 项跳过，专项 125 项通过，Windows 独立桌面 Release 夹具 16 项。固定参考的已采样路径及 Search、Tasks、Debug 等后续宿主已登记。[验收记录](docs/diagnostics/2026-12-03-p05/p05.505-quick-access-contributions.md)

### P05.504 / feat-556 原生跨应用拖放与输入焦点（2026-12-03）

- Issue #18 接通主窗的系统文件拖放。正文边缘预览和拆分、两种来源的文件打开、取消和无效区域已纳入桌面验收。顶级菜单关闭恢复编辑器焦点。
- Linux 完整门禁 2,250 项通过、3 项跳过。Windows 专项 40 项通过。两端各 19 个原生检查点覆盖资源来源、落点、焦点、拼音提交与撤销。Windows 全量初跑的三项失败均通过独立复跑。[验收记录](docs/diagnostics/2026-12-03-p05/p05.504-native-resource-drop-focus.md)

### P05.503 / feat-555 Welcome、引导与最近项目（2026-12-03）

- Issue #17 接通桌面启动偏好与空组入口，修复无参数打开最近项目。引导重开选择首个未完成步骤，Back 恢复引导卡片焦点。
- Windows/Linux 完整门禁各 2,249 项 Flutter 通过、3 项跳过。两端各 20 个原生窗口检查点和三次正常退出。[验收记录](docs/diagnostics/2026-12-03-p05/p05.503-welcome-startup.md)。

### P05.502 / feat-554 通知、进度和错误入口（2026-12-03）

- Issue #16 接通工作区搜索进度、真实取消和异常退出重试。工作区 banner 和文件、Git、语言服务通知提供对应恢复操作。
- Linux 完整门禁 Flutter 2,246 项通过、3 项跳过，Linux 专项 43 项、Windows 专项 53 项通过。Windows 全量 Open Recent 清理一处文件占用，专项复跑通过。[验收记录](docs/diagnostics/2026-12-03-p05/p05.502-notification-progress.md)。

### P05.501 / feat-553 QuickInput 多步骤与取消恢复（2026-12-03）

- Issue #15 修复移动视图 Back 的桌面键位、查询和选中项恢复，验证再次前进和 Escape 焦点恢复。
- Windows 完整门禁 Flutter 2,239 项通过、3 项跳过。专项 133 项、Linux X11 原生键盘 24 个检查点及符号请求关闭回归通过。[验收记录](docs/diagnostics/2026-12-03-p05/p05.501-quick-input-steps.md)。

### P05.500 / feat-552 SCM 同路径双组（2026-12-02）

- Issue #14 完成。按路径及暂存侧区分行、比较和刷新目标。两侧可独立折叠、选择及执行操作。真实 Git 验证 index 与工作区不同字节。
- PR 原分支的 Windows SCM 专项 44 项通过，Linux 完整门禁 Flutter 2,226 项通过、3 项跳过。PR #40 合入前的 Windows fast 基线有 2,206 项通过、3 项跳过、18 项失败。

Issue #13 (LAY-16) verified native Problems resizing, restart, and context-menu copy on Windows and Linux with 27 + 5 + 18 checkpoints per host. The Windows full-suite run used the test baseline fix from PR #40. The [host matrix](docs/diagnostics/2026-12-02-p05/issue-13-host-interactions/matrix.json) records widget coverage and platform limits for Explorer, Outline, Git Changes, and Open Editors.

### P05.498 / feat-550 首选项入口与模态编辑器交接（2026-12-02）

- Issue #12 完成。Settings JSON 可按模式进入模态，Keys JSON 按固定版使用标签组。取消关闭和移回标签保留原文档及选区。Windows 和 Linux 新增专项各 7 项通过，Linux X11 发布构建六个路由通过。Linux 完整门禁 Flutter 2,231 项通过、3 项跳过。[验收记录](docs/diagnostics/2026-12-02-p05/p05.498-preference-modal-routes.md)
- 下一步的页面提供程序归 P07（图形设置、键位、Profiles）、P13（Extensions）及 P14（Workspace Trust）。

### P05.497 / feat-549 辅助窗口标签、组与文档交接（2026-12-02）

- Issue #11 实现多标签、多组和跨窗移动、共享复制、重开。ABI 53 保持同一 Rust 文档身份，主窗保留撤销栈，关窗确认整窗接收后回收引用。
- Windows 原生 Debug、Linux X11 Release 双辅助窗及 Windows 专项 90 项通过。核对脏草稿、目标组拒收、撤销重做、精确写盘和 journal。Linux 完整门禁通过，Flutter 2,224 项通过、3 项跳过。[验收记录](docs/diagnostics/2026-12-02-p05/p05.497-auxiliary-editor-handoff.md)。

### P05.496 / feat-548 Outline 活动编辑器与版本恢复（2026-12-02）

- Issue #10 完成。当前文件和组绑定可取消的符号请求，结果同时核对提供程序和 Rust 文档版本。折叠随资源与符号身份恢复。
- Linux Flutter 2,222 项通过、3 项跳过，Windows 专项 135 项通过。 固定版 8 个状态。Windows 和 Linux 真实 rust-analyzer 验证两个快照版本、UTF-16 选择和焦点，保留文件字节。[验收记录](docs/diagnostics/2026-12-02-p05/p05.496-outline-snapshots.md)

### P05.495 / feat-547 面包屑路径与符号选择器状态（2026-12-02）

- Issue #9 已完成。独立文件保留路径操作，符号树非空时在符号范围外提供整树入口。选择器内的键鼠切换、右侧组复用、旧版本预览失效与焦点恢复通过回归。
- Linux 完整门禁 Flutter 2,220 项通过、2 项跳过，Windows 专项 81 项通过。 固定版 14 个状态，Linux X11 发布夹具 16 个状态。正式设置归 P07。[验收记录](docs/diagnostics/2026-12-02-p05/p05.495-breadcrumb-picker-state.md)

### P05.494 / feat-546 Open Editors 行与组菜单状态（2026-12-02）

- Issue #8 已完成。普通行补齐侧开、磁盘还原和文件比较入口，组菜单按点击组和跨组选区定位。Close All 移除已空组，Close Saved 等待共享文档写入并按结果处理。取消恢复原有效焦点和选区。
- Linux 完整门禁通过，Flutter 2,215 项通过、2 项跳过，Windows 专项 102 项通过。固定版菜单采样与 Linux 发布夹具覆盖空组、焦点和实际 CRLF 写盘。正式排序配置归 P07。[验收记录](docs/diagnostics/2026-12-02-p05/p05.494-open-editors-row-group-menus.md)

### P05.493 / feat-545 编辑器组方向与标签组合（2026-12-02）

- Issue #7 将方向聚焦、移动和侧开目标收敛到共享边界与 MRU。关闭后台组的活动标签后，组内候选更新时保留组的实际激活次序。固定版与 Alula 发布构建重放非对称网格、锁组固定及预览标签多选拖放、脏关闭取消和共享撤销。[记录](docs/diagnostics/2026-12-02-p05/p05.493-editor-group-tab-combinations.md)。

- 后续兼容差异已登记。切换到另一组执行撤销时，Alula 保留原组多选，固定版会收起该多选。

### P05.492 / feat-544 工作台分隔线与恢复（2026-12-02）

- Issue #6 修复拖过限位无法折叠、隐藏区域比例漂移、双击复位尺寸和重启编辑器焦点。主次侧栏与四向面板覆盖限位、取消、边缘展开、密度切换和 Zen 恢复。Windows 专项 150 项通过。系统窗口缩放、跨显示器 DPI 热切换与 macOS 设备验收归 P15。 [实施及验收证据](docs/diagnostics/2026-12-02-p05/p05.492-layout-sash-recovery.md)。

### P05.491 / feat-543 内置视图容器移动与恢复（2026-12-02）

- Issue #5 补齐四种内置视图的 24 条跨区域入口路线。拖放和命令支持现有容器分组、拆出和排序，恢复容器位置、选中项、比例、折叠及搜索查询。Linux 完整门禁 2,174 项通过、2 项跳过。Windows 和 Linux 的 30 项矩阵测试通过。Windows 前台原生复验通过跨区域拖放、整组移动、分隔线、折叠、重启恢复和复位。详见 [P05.491 证据](docs/diagnostics/2026-12-02-p05/p05.491-view-container-matrix.md)。

### P05.490 / feat-542：主窗菜单（2026-12-02）

- Issue #4 的菜单实现已完成。Windows 和 Linux 各通过 16 个原生状态。Linux 完整 DoD 通过，Flutter 2,162 项通过、2 项跳过。详见 [p05.490-main-window-menus.md](docs/diagnostics/2026-12-02-p05/p05.490-main-window-menus.md)。

### CI 和 README 命名（2026-12-02）

- 英文版为 `README.md`，简体中文版为 `README.zh-CN.md`。四个 Flutter 文件分片的英文标题列出所含的代表性测试，分配与检查命令沿用上一版。

### CI 和仓库维护（2026-12-01）

- `main` 的 [CI 基线](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/46672498912)用时 21 分 57 秒，Flutter 测试步骤用时 19 分 04 秒。新工作流共用一次 Rust 动态库和模拟 LSP 构建，再并行运行四个 Flutter 分片。`Flutter (analyze + test)` 汇总各分片和原生依赖任务的结果。
- `.agents/skills/`、`.claude/skills/` 和旧 `tests/fixtures/rust-mini/` 由 Git 忽略。自动化使用 `scripts/validate_harness.mjs` 和 `app/test/fixtures/rust-mini/`。`actionlint`、README 相对链接和 harness 校验已通过，PR 的 CI 运行记录用于比较托管耗时。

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
- P05.453 / feat-505 完成。大纲 PageUp/PageDown 先聚焦当前视口边缘，到达边缘后按实际视口高度翻页，首尾停住。筛选结果可分页，源光标和选中状态保持。固定版 20 个状态，Windows/Linux 发布构建各 18 个状态通过。专题 499/499，Flutter 2,106 项通过、2 项跳过。产品 ba14451 的 CI 46386661482 四项及 Platform Availability 46386653042 Windows/Linux 通过。macOS 实机暂缓。 详见 docs/diagnostics/2026-11-30-p05/p05.453-outline-page-navigation.md。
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

- 下一步。继续核对 CMD-11 中间空行及最后换行之前一行的占位坐标。无可用空白和连续空行的布局仍待核对，连续空行的 LF/CRLF 浮层行为已在 Linux 复现。按 docs/03 核对 CMD-12 编辑器链接识别、键鼠交互和既有宿主。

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
- P05.224 已复验 Windows 侧开后 Ctrl+T 空查询的三次加载指示。修复后同夹具直接显示输入指引。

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

- P05.184 / feat-236 完成。产品 b8355eef526924f5682329504b4dc6a54e36b6f3 已推草稿 PR #3。Windows 11 125% 与 Linux xfwm4 验证清除命令、取消保留、确认清空主 journal 与备份、编辑选区及后续输入。Windows 以无效主记录重启后空历史仍成立。专项 18/18，全量 Flutter 1,765 passed / 2 skipped。同 SHA CI 44989174352 四项与 Platform Availability 44989171964 Windows/Linux 通过。P05.183 证据 CI 44988207664 四项全绿。macOS 实机暂缓。详见 docs/diagnostics/2026-11-22-p05/p05.184-clear-palette-history.md。 下一步核对默认 Quick Access 帮助前缀和已接线入口。

- P05.183 / feat-235 完成。产品 f6b8e41692d456015e75395736dcd9c1f5cfa7ba 已推草稿 PR #3。主窗 F1 与平台组合键调用 workbench.action.showCommands。旧 ID 覆盖、按键移除与诊断命令仍可用。Windows 实机三组、Linux xfwm4 两组通过，关闭面板后原编辑器恢复焦点，正文、选区及原文件保留。专项 177/177，全量 Flutter 1,762 passed / 2 skipped。同 SHA CI 44987263595 四项及 Platform Availability 44987261037 Windows/Linux 通过。macOS 托管通过，macOS 实机暂缓。详见 docs/diagnostics/2026-11-22-p05/p05.183-main-palette-entry.md。 下一步核对命令历史清除的确认和重启恢复。

- P05.182 / feat-234 完成。产品 646a7ca207561dc0cc9c6931a724ff750ba2e31c 已推草稿 PR #3。Windows 11 125% 与 Linux xfwm4 验证辅助窗 F1 和 Ctrl+Shift+P、Escape 与执行后的焦点、标题区启用和退出。主窗命令面板无紧凑命令。保留脏正文、选区及文件字节，Alt+F4 后可在主窗直接继续输入。专项 62/62，Flutter 1,757 passed / 2 skipped。同 SHA CI 44984802808 四项和 Platform Availability 44984800385 Windows/Linux 通过。macOS 托管两轮原生 Quit 观察超时，macOS 实机暂缓。详见 docs/diagnostics/2026-11-22-p05/p05.182-auxiliary-compact-commands.md。 下一步核对主窗默认 F1 路由及规范 showCommands 命令。

- P05.181 / feat-233 完成。产品 cd8e73cfc0eab8476b53e4512063a5a2e8da1613 已在草稿 PR #3。Windows 11 125% 普通与贴靠主窗 Alt+F4 均先取得主窗原生焦点，接收后保留脏正文、UTF-16 选区并可直接输入。切到主窗后关闭辅助窗，以及非活动测试桌面的外部前台保持与冲突拒收均通过。专项 46/46，Flutter 1,754 passed / 2 skipped，Linux xfwm4 五种场景通过。产品 CI 44981197602 四项及 Platform Availability 44981195018 Windows/Linux 通过。macOS 托管首轮正则替换测试失败，同 SHA 第二轮全通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-22-p05/p05.181-auxiliary-system-close-focus.md。

- P05.180 / feat-232 完成。产品 1119c910bd9bd7a52100e10993c17c5b270f8961 已推草稿 PR #3。Windows 和 Linux 三个辅助窗关闭入口均能交还脏正文和 UTF-16 选区。同路径冲突与主窗不可达保留源窗，超时重试与迟到确认通过回归。Windows 贴靠摆位中一轮系统关闭未自动给主窗焦点，激活标签后可编辑，登记为 P05.181。专项 41/41，Flutter 1,754 passed / 2 skipped，同 SHA CI 44977861786 四项与 Platform Availability 44977859156 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-22-p05/p05.180-auxiliary-close-return.md。下一项 P05.181 / feat-233，辅助窗系统关闭后的 Windows 焦点交接。

- P05.179 / feat-231 完成。产品 1f3f504fc52fba1ccc89af94524bef341d9ea162 已推草稿 PR #3。Windows 11 125% 实机验证右、下两种相邻建组。Linux xfwm4 验证四向边缘、Alt 中心回退、拒收与 P05.178 回归。修复主窗获得焦点时的合成 Alt 按下引发标题栏抢焦点。专项 47/47，Flutter 1,752 passed / 2 skipped，同 SHA CI 44974007130 四项与 Platform Availability 44974002421 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-22-p05/p05.179-auxiliary-tab-split.md。下一项 P05.180 / feat-232，正常关闭辅助窗口的未保存文档确认交接。

- P05.178 / feat-230 完成。产品 d931478aa3af1bf173279d39221d536250211751 已推草稿 PR #3。固定版源码核对正文、标签落点和最后一组关闭。Windows 11 125% 原生拖放和 Linux xfwm4 验证两个落点、未保存文本、UTF-16 选区及后续输入。Windows 非编辑器落点、Linux Escape 取消与同路径冲突均保留源窗。专项 35/35，Flutter 1,751 passed / 2 skipped，同 SHA CI 44970867854 四项及 Platform Availability 44970865584 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-22-p05/p05.178-auxiliary-tab-return.md。下一项 P05.179 / feat-231，辅助窗标签拖到主窗组边缘建组。

- P05.177 / feat-229 完成。产品 0205034c94ea14819793993cd1a6797130b6c98b 已推草稿 PR #3。Windows 11 125% 同机复验显示活动标签和正文，首次、紧凑、恢复和窗口调整均可见。Windows 和 Linux xfwm4 复验输入、保存点脏标、紧凑恢复、标签和系统关闭路径。本地 Flutter 1,749 passed / 2 skipped，同 SHA CI 44928231147 四项与 Platform Availability 44928228908 Windows/Linux 通过。早期白屏在本次未复现，原因未定。macOS 实机暂缓。详见 docs/diagnostics/2026-11-22-p05/p05.177-auxiliary-active-editor-tab.md。下一项 P05.178 / feat-230，辅助窗活动文本标签回拖主窗。

- 补核 P05.177 同 SHA Windows 托管产物。Release 主窗可见截图哈希一致，辅助窗 Debug 焦点切换修订号 2–5。证据提交 01163d2 的四项 CI 44929434775 通过。Windows 11 辅助窗实机复验仍待进行。

- 产品 0205034c94ea14819793993cd1a6797130b6c98b 已推草稿 PR #3。辅助窗已支持活动标签、固定关闭槽脏标、紧凑恢复及正确的单次输入提交。Linux xfwm4 真实窗口两种关闭入口通过，Windows Release 构建及 125% 离屏几何通过，最终 Windows 实机截图与交互待复验。本地 Flutter 1,749 passed / 2 skipped，同 SHA CI 44928231147 四项和 Platform Availability 44928228908 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-22-p05/p05.177-auxiliary-active-editor-tab.md。

- 2026-11-22 完成 P05.176 / feat-228。产品 f206f3dbe5f80b8daab702c086a4e129599356ae 已推草稿 PR #3。Linux GTK 先隐藏辅助窗再销毁，xfwm4 中两次应用内关闭和一次 Alt+F4 均回收脏文档并可继续输入，Windows 实机回归通过。专项 43/43，Flutter 1,749 passed / 2 skipped。同 SHA CI 44921293006 四项与 Platform Availability 44921288023 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.176-linux-xfwm4-auxiliary-close.md。

- 2026-11-21 完成 P05.175 / feat-227。产品 e18328f1b6a367fcd2b39a2d3f26046431191f03 已推草稿 PR #3。固定版与 Windows 实机、Linux xfwm4 验证辅助窗 35/30 逻辑像素标题行、紧凑与恢复、置顶和文档保留，Windows 关闭回主窗通过。Linux xfwm4 关闭 GLX BadAccess 登记 P05.176。专项 43/43，Flutter 1,749 passed / 2 skipped。同 SHA CI 44916113131 四项与 Platform Availability 44916109760 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.175-auxiliary-compact-native.md。

- 2026-11-21 完成 P05.174 / feat-226。产品 5a592570b0a927aedd58f198011116ad41e34034 已推草稿 PR #3。修复辅助引擎 Rust 文档 ID 冲突、原生窗口位置更新缺失和 Windows 辅助窗关闭崩溃。Windows 实机与 Linux Xvfb 的取消、重叠拒收、交换及关闭回主窗通过，两份脏文本和三个磁盘文件验证通过。专项 43/43，Flutter 1,749 passed / 2 skipped。同 SHA 的 PR CI 44910776052 四项及 Platform Availability 44910771568 Windows/Linux 通过。macOS 实机暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.174-auxiliary-tab-exchange-native.md。

- 2026-11-21 完成 P05.173 / feat-225。产品 0a57370117a4c1fbeda9b037ae37c9d1b59e2935 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对次侧栏组拖到面板标题。整组保留，底部横排、右侧纵排，原次侧栏回到 SCM，Search 保留两处结果。专项 171/171，Flutter 1,746 passed / 2 skipped。同一 SHA 的 PR CI 44904213504 四项及 Platform Availability 44905152176 Windows 和同 SHA 44904209090 Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.173-secondary-container-to-panel.md。

- 2026-11-21 完成 P05.172 / feat-224。产品 781f4da0d97cee2bd19eb158341fff295f2c1c79 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对独立面板整组拖到次侧栏标题。组成员、权重、折叠和两处结果保留，次侧栏原入口仍可切换，诊断页接管面板。专项 169/169，Flutter 1,744 passed / 2 skipped。同一 SHA 的 PR CI 44901980641 四项及 Platform Availability 44901976731 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.172-panel-container-to-secondary.md。

- 2026-11-21 完成 P05.171 / feat-223。产品 32ad1cac134cc990624770e3761230529bb16a9e 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对独立面板整组拖回活动栏。窗格顺序、折叠、权重和两处查询结果保留，候选标准诊断页接管。专项 167/167，Flutter 1,742 passed / 2 skipped。同一 SHA 的 PR CI 44899940303 四项及 Platform Availability 44899938003 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.171-panel-container-to-activity.md。

- 2026-11-21 完成 P05.170 / feat-222。产品 1a5fd3071dcf2e321b5106152d75d055cecf0720 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对主侧栏整组拖到面板标题。底部横排、右侧纵排，成员、折叠、权重和查询结果保留，Search 可从诊断页重新打开并聚焦。专项 164/164，Flutter 1,739 passed / 2 skipped。同一 SHA 的 PR CI 44897680554 四项及 Platform Availability 44897677388 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.170-sidebar-container-to-panel.md。

- 2026-11-21 完成 P05.169 / feat-221。产品 7d0ebad5841e765b23d076dede575af2fb3aec67 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对图标前后及空白处的整组插入。活动栏顺序、组成员、窗格权重和两处搜索结果通过验证。专项 160/160，Flutter 1,735 passed / 2 skipped。同一 SHA 的 PR CI 44894553365 四项及 Platform Availability 44894551436 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.169-activity-container-placement.md。

- 2026-11-21 完成 P05.168 / feat-220。产品 e856deb35f9b00d038cd4a01fd9fb50436232780 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对次侧栏组标题拖回活动栏。窗格顺序、权重、折叠、查询结果及原 SCM 入口保留。活动栏落点排序差异登记 P05.169。专项 156/156，Flutter 1,731 passed / 2 skipped。同一 SHA 的 PR CI 44892334029 四项及 Platform Availability 44892330729 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.168-secondary-sidebar-container-move.md。

- 2026-11-21 完成 P05.167 / feat-219。产品 b7b822c64bf5c469ffe1b164b90ea79ec7284324 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对活动栏分组容器移到次侧栏。窗格顺序、权重、折叠、查询结果及目标原入口保留。专项 155/155，Flutter 1,730 passed / 2 skipped。同一 SHA 的 PR CI 44890433058 四项及 Platform Availability 44890430904 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.167-sidebar-container-move.md。

- 2026-11-21 完成 P05.166 / feat-218。产品 4590fc534e3f5f19223bda70a1a583c67f5499f6 已推草稿 PR #3。固定版、Windows 实机 F6 和 Linux Xvfb 默认 Ctrl+Shift+F 验证两侧栏 Search 的四种打开与聚焦状态。修复前后的 Windows 实机均运行同一命令，实机默认组合键送达限制保留。专项 153/153，Flutter 1,728 passed / 2 skipped。同一 SHA 的 PR CI 44886744177 四项及 Platform Availability 44886738603 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.166-sidebar-search-focus.md。

- 2026-11-21 完成 P05.165 / feat-217。产品 ed26e989333e933221ed2e17bbc8c38723022eff 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对主次侧栏分组成员拖到同侧入口。Search 保留位置、创建独立入口并聚焦，原组 Outline、权重和两个结果保留。专项 122/122，Flutter 1,726 passed / 2 skipped。同一 SHA 的 PR CI 44884037580 四项及 Platform Availability 44884032849 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.165-sidebar-member-detach.md。

- 2026-11-21 完成 P05.164 / feat-216。产品 585a4b8f3c1a1047ef4d7e661a29a6b124b45573 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对分组标题跨侧栏拖至活动栏或次侧栏标题。独立 Search 入口创建并聚焦，原源代码管理与目标 Explorer 入口可达，两处结果保留。专项 119/119，Flutter 1,723 passed / 2 skipped。同一 SHA 的 PR CI 44881993018 四项及 Platform Availability 44881988769 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.164-grouped-sidebar-entry.md。

- 2026-11-21 完成 P05.163 / feat-215。产品 6e2ab28b1bb656c3d2e188a4ae014ea5a39062d7 已推草稿 PR #3。固定版、Windows 实机和 Linux Xvfb 核对主次侧栏标题拖到面板标题区。Search 独立入口激活并聚焦输入，原侧栏分组保留，反复切换后有两处结果。专项 117/117，Flutter 1,721 passed / 2 skipped。同一 SHA 的 PR CI 44879949427 四项及 Platform Availability 44879945621 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.163-grouped-sidebar-panel-tab.md。

- 2026-11-21 完成 P05.162 / feat-214。产品 10ef145f564053d740a2735add41beca027a469a 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证两个方向的侧栏分组标题直接迁移。Search 按目标 Outline 上半区或 Explorer 下半区插入，原源代码管理容器、目标权重及两个结果保留。专项 115/115，Flutter 1,719 passed / 2 skipped。同一 SHA 的 PR CI 44877241328 四项及 Platform Availability 44878132579 Windows 和同 SHA 44877236768 Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.162-cross-sidebar-group.md。

- 2026-11-21 完成 P05.161 / feat-213。产品 483688212955d46ffce881d4f16fc0f14bb84605 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 核对面板标题至主侧栏 Outline 上半区和次侧栏 Explorer 下半区。两路均在侧栏既有窗格之间插入 Search，保留权重、归属、原面板和两个搜索结果。专项 113/113，Flutter 1,717 passed / 2 skipped。同一 SHA 的 PR CI 44875236741 四项及 Platform Availability 44875230226 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.161-sidebar-group-insertion.md。

- 2026-11-21 完成 P05.160 / feat-212。产品 57ac5330f5d104779baf70547fc5294a3cb76e6a 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 核对活动栏至底部原窗格左半区、次侧栏标题至右侧 Outline 下半区。两路均在既有窗格之间插入 Search，保留权重、归属和两个结果。专项 110/110，Flutter 1,714 passed / 2 skipped。同一 SHA 的 PR CI 44873058519 四项及 Platform Availability 44873055120 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.160-panel-group-insertion.md。

- 2026-11-21 完成 P05.159 / feat-211。产品 4e71b60e7e66f7452c6c5135b85359ebedb3c800 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证主侧栏至底部左半区、次侧栏至右侧下半区。保留 Explorer、Diagnostics 和两个搜索结果，持久化迁移位置。专项 107/107，Flutter 1,711 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44871027179 四项及 Platform Availability 44871023371 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.159-sidebar-group-to-panel.md。

- 2026-11-21 完成 P05.158 / feat-210。产品 `8ba064e1b42809635430cb6dbe968abab41b812b` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证底部和右侧面板的窗格标题排序、半区反馈、折叠、比例、内容和显隐恢复。成员可拖回主侧栏。专项 105/105，Flutter 1,709 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44868880615 四项及 Platform Availability 44868874401 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.158-panel-group-reorder.md。

- 2026-11-21 完成 P05.157 / feat-209。产品 `afb33ec775b9d055e8ae0514d461b106a75e66ca` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证底部和右侧面板的窗格折叠、比例恢复、搜索聚焦、双折叠及显隐和重挂载。专项 102/102，Flutter 1,706 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44866645581 四项及 Platform Availability 44866638620 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.157-panel-group-collapse.md。

- 2026-11-21 完成 P05.156 / feat-208。产品 `0cdf815555b33d238217385fef766349756295fb` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证标准面板分隔线单击保留尺寸、双击等分、保留内容及显隐恢复。固定版切换方向后丢失复位，本产品实测保留复位。专项 99/99，Flutter 1,703 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44864002211 四项及 Platform Availability 44863997717 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.156-panel-sash-reset.md。

- 2026-11-21 完成 P05.155 / feat-207。产品 `5e9cb5b4eef9c7737d632bf71606bacfea482fa6` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证底部和右侧面板分隔线主轴、228 逻辑像素下限、内容、显隐及重挂载。专项 99/99，Flutter 1,703 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44861987749 四项及 Platform Availability 44861984589 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.155-panel-group-sash.md。

- 2026-11-21 完成 P05.154 / feat-206。产品 `a777bc18aee35d6513912ccf69884ba78541344f` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证主次侧栏同组标题拖动排序、上下半区反馈、折叠和尺寸随窗格移动及显隐恢复。专项 91/91，Flutter 1,700 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44859446825 四项及 Platform Availability 44859445195 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.154-sidebar-group-reorder.md。

- 2026-11-21 完成 P05.153 / feat-205。产品 `d043cd9210b8d9e6d796acd577b437a02feeaaac` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证主次侧栏窗格折叠至标题、展开恢复高度、查询与焦点、双窗格折叠及显隐恢复。专项 88/88，Flutter 1,697 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44856874979 四项及 Platform Availability 44856872329 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.153-sidebar-group-collapse.md。

- 2026-11-21 完成 P05.152 / feat-204。产品 `f9b624274c54b3182911d2dc5b1788a74946d32f` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证主次侧栏分隔线单击保留尺寸、双击等分相邻窗格、查询及显隐恢复。专项 85/85，Flutter 1,694 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44854035451 四项及 Platform Availability 44854029976 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.152-sidebar-sash-reset.md。

- 2026-11-21 完成 P05.151 / feat-203。产品 `f6e5a271bfd7a771ec2dc57cbb7ada1e43461db2` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证主次侧栏内分隔线拖动、148 像素下限、保留查询及显隐恢复。专项 85/85，Flutter 1,694 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44851649424 四项及 Platform Availability 44851641315 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.151-sidebar-group-sash.md。

- 2026-11-21 完成 P05.150 / feat-202。产品 `fe5fd41d10e49d7a6dd6d5d00fad862a82452c63` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证次侧栏正文分组的前后落点、原容器、原入口、面板保留、查询与焦点。专项 92/92，Flutter 1,691 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44848080923 四项及 Platform Availability 44848074686 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.150-secondary-view-group.md。

- 2026-11-21 完成 P05.149 / feat-201。产品 `d4773a9d45f66e5762ca0c3e62a27890ebe750de` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证主侧栏正文分组前后顺序、原容器与面板、查询、焦点、重置及主动显示。专项 89/89，Flutter 1,688 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44844469177 四项及 Platform Availability 44844462012 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.149-primary-view-group.md。

- 2026-11-21 完成 P05.148 / feat-200。产品 `233736ae8fc96dcf4e8142fadaf810e973e3c8ba` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证分组标题拖回主次侧栏的独立入口、查询、焦点、其余分组和次侧栏切换。专项 49/49，Flutter 1,685 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44840906126 四项及 Platform Availability 44840896134 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.148-grouped-view-sidebar.md。

- 2026-11-21 完成 P05.147 / feat-199。产品 `cf8b667c3d37646e649cdfce8444c1975c4ceeb4` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证面板正文的四个分组落点、原标签、查询、焦点、重置和显示分组搜索。专项 67/67，Flutter 1,683 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44837281133 四项及 Platform Availability 44837271640 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.147-panel-body-group.md。

- 2026-11-21 完成 P05.146 / feat-198。产品 `16984daf914569f02872360859912b8df85544ff` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证活动栏拖到面板标题区、独立入口、无效释放、查询、焦点与入口往返。专项 35/35，Flutter 1,678 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44832281058 四项及 Platform Availability 44832273110 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.146-sidebar-view-drag.md。

- 2026-11-21 完成 P05.145 / feat-197。产品 `4601bc1bf1eaaa7ef4c3b8d73178f1c1aa20fafb` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证面板入口拖回两个侧栏、无效释放、搜索查询与两处匹配、焦点及悬停提示。专项 25/25，Flutter 1,677 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44828717927 四项及 Platform Availability 44828704542 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.145-panel-view-drag.md。

- 2026-11-21 完成 P05.144 / feat-196。产品 `1e3fa2b601b9be3380de5fcd3dd82bfd7081e70e` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证内置视图面板入口、搜索查询与焦点、次侧栏和重置。专项 23/23，Flutter 1,675 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44825134506 四项及 Platform Availability 44825122656 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.144-view-move-panel.md。

- 2026-11-21 完成 P05.143 / feat-195。产品 `cd588649d3446f1adb82b0dfb95f2ad141d17439` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证四种固定标签关闭保护、编辑器焦点、明确关闭和原有整批取消。专项 32/32，Flutter 1,673 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44819630190 四项及 Platform Availability 44819617013 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.143-pinned-tab-close.md。

- 2026-11-21 完成 P05.142 / feat-194。产品 `d5b629ea426395bf45942379b8eb4a3660027060` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证固定标签停靠、窄宽滚动、范围恢复、换行和焦点。专项 35/35，Flutter 1,668 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44814735539 四项及 Platform Availability 44814716139 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.142-pinned-tab-scroll.md。

- 2026-11-21 完成 P05.141 / feat-193。产品 `de33306a06c5cec10ee815a508863dad5cea7ccd` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证固定标签紧凑 28、收缩 80、两侧命中、普通标签和独立固定行。普通按内容计宽的绝对差异见证据。专项 25/25，Flutter 1,667 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44810999031 四项及 Platform Availability 44810984769 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.141-pinned-tab-sizing.md。

- 2026-11-21 完成 P05.140 / feat-192。产品 `19f79cf421c5a42e077e98c5a6485269059e9761` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证跨组多选复制、重复视图、共享文件及未命名文本、源组和目标活动项。专项 28/28，Flutter 1,665 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44806052076 四项及 Platform Availability 44806033831 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.140-tab-batch-copy.md。

- 2026-11-21 完成 P05.139 / feat-191。产品 `b2e544b5dacbda5cb31e337ce39a64ecb626fe08` 已推草稿 PR #3。固定版、Windows 实机与 Linux Xvfb 验证跨组多选的前后落点、重复文档、未保存内容、源组移空与焦点。专项 8/8，Flutter 1,664 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44801767785 四项及 Platform Availability 44801751972 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.139-tab-batch-cross-group.md。

- 2026-11-21 完成 P05.138 / feat-190。产品 `8160d300a3099c5d80b4425bdbc125ed2d580c83` 已推草稿 PR #3。固定版、Windows 11 实机与 Linux Xvfb 验证同组多选相对顺序、前后落点、固定区与活动视图。专项 34/34，Flutter 1,662 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44796951850 四项及 Platform Availability 44796940311 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.138-tab-batch-reorder.md。

- 2026-11-21 完成 P05.137 / feat-189。产品 `3207d3a4775f0c5044de9b53f5fa2c7b39867e5a` 已推草稿 PR #3。固定版、Windows 11 实机与 Linux Xvfb 验证组内双向循环、修饰键松开、取消、跨组重复文档和焦点。专项 83/83，Flutter 1,660 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44792092379 四项及 Platform Availability 44792079134 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.137-editor-mru.md。

- 2026-11-21 完成 P05.136 / feat-188。产品 `c0c04ed8d4b9e3adeaaf777031d34b2f45aecca3` 已推草稿 PR #3。固定版、Windows 11 实机与 Linux Xvfb 验证组内 Ctrl 增减选择、最近活动回退、Shift 范围、关闭的选择范围以及批量取消和保存。专项 73/73，Flutter 1,659 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44787029079 四项及 Platform Availability 44787011636 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.136-tab-selection.md。

- 2026-11-21 完成 P05.135 / feat-187。产品 `ecbc5fd0b2a3a1d87055ddce04c57801d937d45f` 已推草稿 PR #3。固定版、Windows 11 实机与 Linux Xvfb 验证单标签双视图、两侧文本一致、独立焦点和滚动、方向与分隔条、保留活动视图的合并及文件保存。专项 53/53，Flutter 1,656 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44781172968 四项及 Platform Availability 44781156916 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.135-split-in-group.md。

- 2026-11-21 完成 P05.134 / feat-186。产品 `50caa0718335eeffd9a99875c9527064aec27f9a` 已推草稿 PR #3。固定版、Windows 11 实机和 Linux Xvfb 验证嵌套单轴及两轴扩展、220×70 最小尺寸、均分、同时隐藏两侧栏和视图身份。专项 71/71，Flutter 1,655 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44774272272 四项及 Platform Availability 44774255986 Windows 和同 SHA 44775806212 Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.134-editor-group-expansion.md。

- 2026-11-21 完成 P05.133 / feat-185。产品 `99c8c0cd71d8c37cc5e09937554f9dc5d7c8d821` 已推草稿 PR #3。固定版、Windows 11 实机和 Linux Xvfb 检验锁定后的原文档复用、最近可用组回退、新建邻组和解锁路由。Windows 两次 Release 退出码 0，重启后活动锁组与文档列表一致。专项 38/38，Flutter 1,652 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44769214633 四项及 Platform Availability 44769197746 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-21-p05/p05.133-editor-group-lock.md。

- 2026-11-20 完成 P05.132 / feat-184。产品 `cbc142c93f119f6ac4ccfb2df0f1cc97267a18b7` 已推草稿 PR #3。固定版、Windows 11 实机和 Linux Xvfb 已验证整组移动与复制、活动文档和视图身份、滚动恢复与实际保存。专项 61/61，Flutter 1,651 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44764891062 四项及 Platform Availability 44764880915 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.132-editor-group-transfer.md。

- 2026-11-20 完成 P05.131 / feat-183。产品 `88d745b475ecfc353145dbbf73a76406e8cde6fd` 已推草稿 PR #3。固定版、Windows 11 实机和 Linux Xvfb 已验证嵌套两轴尺寸重置、最大化、原尺寸与焦点恢复，以及视图身份和布局持久化。专项 92/92，Flutter 1,649 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44759034934 四项及 Platform Availability 44759015365 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.131-editor-group-arrangement.md。

- 2026-11-20 完成 P05.130 / feat-182。产品 `7b7061bc150281deb22b687fd7868e235fa18ca6` 已推草稿 PR #3。固定版、Windows 11 实机鼠标及 Linux Xvfb 已验证筛选批量全选或清除、隐藏条目保留、总计数和确认。分组专项 13/13，Flutter 1,648 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44754987137 四项及 Platform Availability 44754975228 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.130-quick-input-bulk-selection.md。

- 2026-11-20 完成 P05.129 / feat-181。产品 `9713bfe7171b2f5565eea6d4610bac0370c3cfd5` 已推草稿 PR #3。固定版、Windows 11 实机及 Linux Xvfb 已验证分组双向跳转、环回、焦点与接受。过滤后按首尾回退，未构建组首正确滚入视口。专项 126/126，Flutter 1,646 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44750425700 四项及 Platform Availability 44750415925 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.129-quick-input-groups.md。

- 2026-11-20 完成 P05.128 / feat-180。产品 `8b016160e8125931456dae77999ca94bc72a1da8` 已推草稿 PR #3。固定版、Windows 11 125% DPI 和 Linux Xvfb 对照响应式宽高、普通行 22 与 detail 行 44。小窗视口 560×340 调整为 493.52×233，高窗为 551.55×321。专项 124/124，Flutter 1,644 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44746980907 四项及 Platform Availability 44746970668 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.128-quick-input-density.md。

- 2026-11-20 完成 P05.124 / feat-176。Windows 11 build 26200、125% DPI 的真实桌面键位已验证。P05.123 Release 的 Ctrl+Shift+F8 与 P05.125 Release 的 Ctrl+Shift+A 均验证最新回退、旧行聚焦优先和仅执行首个主操作。默认键在同一进程内由真实 Narrator 状态门控，未启动与正常退出后均保留通知。两个进程均退出码 0。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.124-windows-notification-keys.md。

- 2026-11-20 完成 P05.127 / feat-179。产品 `3e79a3bce0f1abe1e2d4243ff8dc217c7be63b7f` 已推草稿 PR #3。固定版与 Linux Xvfb 验证分页、首尾、输入焦点和接受。专项 123/123，Flutter 1,643 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44741974110 四项及 Platform Availability 44741963739 Windows/Linux 通过。Windows 11 125% DPI 的原生键位亦通过，macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.127-quick-input-page.md。

- 2026-11-20 完成 P05.126 / feat-178。产品 `d84894e03d512b53e302510a3fd6d81ea7fdd37e` 已推草稿 PR #3。固定版与 Linux Xvfb 验证长列表滚动条显隐、8 像素宽度、按住越界拖动、滚轮和短列表。基线与修复版空闲帧相同。专项 151/151，Flutter 1,641 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44738453249 四项及 Platform Availability 44738442824 Windows/Linux 通过。Windows 11 125% DPI 的实际拖动、滚轮和短列表实机复验通过，macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.126-notification-scrollbar.md。

- 2026-11-20 完成 P05.125 / feat-177。产品 `0befd12e9a8063f692aaacb13ec4be21b281634b` 已推草稿 PR #3。固定版开关条件与 Linux Xvfb 的真实 X11 键位通过，Windows Release 核对两次无屏幕阅读器状态。专项 154/154，Flutter 1,640 passed / 2 skipped，完整本地门禁通过。同一 SHA 的 PR CI 44734835788 四项及 Platform Availability 44734825742 Windows/Linux 通过。Windows 实机自定义键、默认组合键与 Narrator 开关留在 P05.124，macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.125-notification-reader-shortcut.md。

- 2026-11-20 完成 P05.123 / feat-175。产品 `9318a5fb7f433a368d678f40854c87f022f6510d` 已推草稿 PR #3。固定版 Windows 与 Alula Linux Xvfb 核对聚焦优先、最新回退与第一个操作。专项 148/148，Flutter 1,638 passed / 2 skipped，完整本地门禁通过。Windows Release 已构建、启动并通过命令服务调用，Windows 实机键位按 P05.124 继续验收。同一 SHA 的 PR CI 44729917962 四项及 Platform Availability 44729910176 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.123-notification-accept-primary.md。

- 2026-11-20 完成 P05.122 / feat-174。产品 `e5f720cfd978e346f8bff22c5443cf6a73147136` 已推草稿 PR #3。固定版与 Windows 11 125% DPI Release 用 12 个来源复验配置菜单仅显示前十个、按稳定 ID 更新、更多进入完整选择器与全局勿扰。专项 114/114，Flutter 1,636 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44726959456 四项与 Platform Availability 44726947590 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.122-notification-filter-menu.md。

- 2026-11-20 完成 P05.121 / feat-173。产品 `96a2ac6c34b1223454dad9137b0911a08e4f46f8` 已推草稿 PR #3。固定 Code-OSS 与 Windows 11 125% DPI Release 对照。三条通知中心总高 180→172，固定版 172.6。头部恢复 35，18 条通知列表视口恢复 400，工具栏顺序相符且滚轮可到达最旧条目。专项 113/113，Flutter 1,635 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44724309808 四项与 Platform Availability 44724302967 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.121-notification-density.md。

- 2026-11-20 完成 P05.120 / feat-172。产品 `88911fc074decf58535ad35778d3987c06e3f1a3` 已推草稿 PR #3。固定版与 Windows 11 125% DPI Alula Release 复验两个规范命令、旧自定义键和旧历史迁移。清除时保留活动进度，勿扰时错误继续弹出。专项 155/155，Flutter 1,633 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44721822544 四项与 Platform Availability 44721816048 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.120-notification-commands.md。

- 2026-11-20 完成 P05.119 / feat-171。产品 `2d497365eadeacbe310cd45ec9516de534134d1c` 已推草稿 PR #3。固定版与 Windows 11 125% DPI Alula Release 复验未读圆点、后台进度及完成状态、中心展开标记、勿扰与标题栏入口。专项 110/110，Flutter 1,630 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44719347201 四项与 Platform Availability 44719339108 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.119-notification-bell.md。

- 2026-11-20 完成 P05.118 / feat-170。产品 `0e156e85010fcceae3c2cd262c3297227d968286` 已推草稿 PR #3。固定版与 Windows 11 125% DPI Alula Release 复验 toast 和中心主按钮在回调完成前收起原条目，显式保持可继续显示，异步失败同源回报。真实另存为和 journal 重试回归通过。专项 128/128，Flutter 1,629 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44716581302 四项及 Platform Availability 44716570972 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.118-notification-primary.md。

- 2026-11-20 完成 P05.117 / feat-169。产品 `785b5e6a5990e4f8013df8c335142d8c1c235080` 已推草稿 PR #3。固定 Code-OSS 与 Windows 11 125% DPI Alula Release 对照验证通知行展开、折叠、键鼠和错过首个到期后仍保留。折叠后在后续到期收起，中心仍保留条目。专项 141/141，Flutter 1,624 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44713994088 四项及 Platform Availability 44713987929 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.117-notification-disclosure.md。

- 2026-11-20 完成 P05.116 / feat-168。产品 `bcb3dfb57f41d0f0f4ac22223a2d8827f4e3dbe4` 已推草稿 PR #3。固定 Code-OSS 与 Windows 11 125% DPI Alula Release 验证 toast 聚焦命令、上/下、Home/End、PageUp/PageDown、边界、清除后焦点接续和最后一条移除后回到编辑器。Alula 获焦行显示主题描边并经原始像素扫描确认。专项 141/141，Flutter 1,620 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44711232580 四项及 Platform Availability 44711223066 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.116-toast-focus.md。

- 2026-11-20 完成 P05.115 / feat-167。产品 `367dbdb2f83acd53c0ef129aad7ba07428e63251` 已推草稿 PR #3。固定 Code-OSS 与 Windows 11 125% DPI Alula Release 验证组合键打开通知中心、Escape 关闭及恢复编辑器焦点，核对查找与中心、toast 的关闭顺序。专项 144/144，Flutter 1,618 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44707226037 四项及 Platform Availability 44707218155 的 Windows 与 44709013464 的 Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.115-notification-keys.md。

- 2026-11-20 完成 P05.114 / feat-166。产品 `d7d17bdadf5c38d2c846396b1e33f256425da0e1` 已推草稿 PR #3。固定版与 Windows 11 125% DPI Release 实机对照，中心打开时收起旧 toast、新条目直接留在中心且未读为零，关闭后无回放，后续只显示新发的一条。专项 90/90，Flutter 1,610 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44703684119 四项及 Platform Availability 44703675374 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.114-notification-lifecycle.md。

- 2026-11-20 完成 P05.113 / feat-165。产品 `b45cb4a50ead9d98779a38334e33a97dcc1500c7` 已推草稿 PR #3。Windows 11 125% DPI 用编辑器查找输入验证可选 toast 抑制及关闭后恢复，常规与紧急通知照常显示，静默错误留在中心。专项 78/78，Flutter 1,607 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Dart analyze 通过。同一 SHA 的 PR CI 44700895664 四项及 Platform Availability 44700885939 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.113-notification-priority.md。

- 2026-11-20 完成 P05.112 / feat-164。产品 `52748d9b84777f5204079932f53aa84d1fb5f87b` 已推草稿 PR #3。按稳定 ID 设置来源勿扰，固定命令 ID 和单条更多菜单可配置。Windows 11 125% DPI 对同名两来源验证只撤出选定来源普通 toast，已有和新错误保留，中心保留六条，重启恢复。专项 76/76，Flutter 1,605 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库、Dart analyze 通过。同一 SHA 的 PR CI 44697845569 四项及 Platform Availability 44697837635 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.112-notification-source-do-not-disturb.md。

- 2026-11-20 完成 P05.111 / feat-163。产品 `519a826e13fca2db3e8d23f7ecc810c0c258ff20` 已推草稿 PR #3。Windows 11 125% DPI 对照固定 Code-OSS，开启勿扰收起中心和旧 toast，随后只有新错误弹出，中心保留五条样本，Alula 新进程从 journal 恢复勿扰并仅显示两条错误 toast。专项 71/71，完整 Flutter 1,602 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Flutter analyze 通过。同一 SHA 的 PR CI 44694591580 四项及 Platform Availability 44694584435 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.111-notification-do-not-disturb.md。

- 2026-11-20 完成 P05.110 / feat-162。产品 `3ed5f8d244790a5b8db1e0de3ae161216eb2a23d` 已推草稿 PR #3。toast 右键与通知中心键盘菜单实机开启，Escape 关闭。组件层核对含中文、Emoji、CRLF 的原文写入、焦点恢复、Delete 不受影响。专项 69/69，完整 Flutter 1,600 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Flutter analyze 通过。同一 SHA 的 PR CI 44691943586 四项及 Platform Availability 44691935212 Windows/Linux 通过。macOS 实机验收暂缓。证据 docs/diagnostics/2026-11-20-p05/p05.110-notification-copy-text.md。

- 2026-11-20 完成 P05.109 / feat-161。产品 `630f42bbd16e6749e24bd96ce8e019a7f6bdb046` 已推草稿 PR #3。toast 和通知中心共用绑定当前条目的次级操作菜单。Windows 11 125% DPI 实机记录两次选择各一次回调，Escape 取消无回调，Enter 能重开。菜单到期、撤出、错误和进度保护经专项 60/60 验证。完整 Flutter 1,598 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Flutter analyze 通过。同一 SHA 的 PR CI 44688759654 四项及 Platform Availability 44688750790 Windows/Linux 通过。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.109-notification-secondary-actions.md。

- 2026-11-20 完成 P05.108 / feat-160。产品 `a8ae00621f360db2e6acb0592f798642e09b5be4` 已推 PR #3。Windows 11 125% DPI 同样本对照：三处锚点侧距 8、顶或底距 36，toast 间距 4，外框宽 452 对照固定版 451.6，位置按钮 24 × 24。三种位置的铃铛打开中心、退出码 0。专项 48/48，完整 Flutter 1,595 passed / 2 skipped，Rust fmt、工作区测试、Clippy、核心库和 Flutter analyze 通过。同一 SHA 的 PR CI 44685832926 四项及 Platform Availability 44685826609 Windows/Linux 通过。中心总高差 7.4，留待中心密度复验；macOS 实机验收暂缓。证据 docs/diagnostics/2026-11-20-p05/p05.108-notification-modern-geometry.md。

- 2026-11-20 完成 P05.107 / feat-159。产品 `9573dd41f5e299d62088f0014a89c0ec4c127a8e` 已推草稿 PR #3。通知 UI 和编辑器绘制定向 39/39，Dart analyze、Rust fmt、完整 bash init.sh 通过，Flutter 1,595 passed / 2 skipped。Windows 11 125% DPI 开着 Rust 编辑器时三种位置的铃铛均可打开中心，修复前共享画布覆盖标题栏。最终精确 SHA 的 PR CI 44683449380 四项及 Platform Availability 44683443277 Windows/Linux 通过。固定版几何差异由 P05.108 跟踪，macOS 实机验收暂缓。证据 docs/diagnostics/2026-11-20-p05/p05.107-notification-position.md。

- 2026-11-20 完成 P05.106 / feat-158。产品 `91488d11bb6464e9df3afa01d7ae0aef747cb222` 已推 PR #3。在同一 Windows 11 x64 桌面以 125% DPI 复拍固定 Code-OSS、Alula 基线和修复版。中心和 toast 共用宽度与右下锚点，最新 toast 在上，普通消息默认单行，展开状态跨两表面继承，来源与操作同行，进度条移到底部。可见填充宽度由 336.8 / 377.6 统一为 447.2 逻辑像素。通知与键位专项 104/104，本地全量 Flutter 1,591 passed / 2 skipped。精确 SHA 的 CI 44676516275 四项及 Platform Availability 44676509667 Windows/Linux 通过。采集时 macOS 托管 job 仍在 Flutter 测试。macOS 实机验收继续暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.106-notification-visual-parity.md。

- 2026-11-20 完成 P05.105 / feat-157。产品 `d412c0b94f9421c280da4d426836d6539e54fe29` 已推 PR #3。当前会话的系统 Narrator 运行时，Windows runner 每次只发一个 Win32 警报。Windows 11 x64 实机复验 Delete、单条按钮、全部清除各新增一条语音回顾并匹配一次系统提示音。在工作台保持运行时退出 Narrator，三个入口均无警报或系统提示音。两组都保留活动进度。通知与键位专项 100/100，完整本地 Flutter 1,587 passed / 2 skipped，Rust workspace、Clippy、核心库、fmt、Dart analyze 通过。精确 SHA 的 CI 44670062672 四项与 Platform Availability 44670057435 Windows/Linux 通过。采集时 macOS 托管 job 仍在 Flutter 测试。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.105-windows-notification-feedback.md。

- 2026-11-20 补登记 P05.104 Windows 11 x64 实机。使用 `e6f81ad` Release 工作台注入通知夹具，Delete、单条按钮、全部清除分别移除 1、1、2 条，保留活动进度。WASAPI 确认每次一声。Narrator 语音回顾每次新增两条相同内容，关闭 Narrator 时语义树仍启用且三个入口均响。已在 docs/03 登记两项 Windows 验收差异。macOS 实机暂缓。[Windows 原生验收](docs/diagnostics/2026-11-20-p05/p05.104-windows-native-clear.md)

- 2026-11-20 完成 P05.104 / feat-156。产品 `c2bf107774188446848d651b98eeef2512903ac6` 已推 PR #3。成功的键位、通知中心单条按钮和批量清除会播报并调用系统提示音。批量播报一次并使用实际清除数，活动进度保留。Linux Release 原生探针收到批量 AT-SPI 播报和一次 GDK 提示音调用，屏幕阅读器关闭时静默。专项 103/103，本地 Flutter 1,585 passed / 2 skipped，Rust workspace、Clippy、核心库、fmt 和 Dart analyze 通过。精确 SHA PR CI 44656072778 四项和 Platform Availability 44656065738 Windows/Linux 通过。采集时 macOS 托管 job 仍在 Flutter 测试。macOS 实机验收暂缓。详见 docs/diagnostics/2026-11-20-p05/p05.104-notification-clear-accessibility.md。

- 2026-11-20 完成 P05.103 / feat-155。产品 `a1f82b1455ee1886e952a5c8a6884905909ee23b` 已推 PR #3。鼠标中键在 toast 或通知中心行内释放时清除当前位置的单条通知。保留活动进度和其他通知。中键与快捷键共用模型校验，同步检查当前条目身份及活动进度。专项 97/97，本地 Flutter 1,579 passed / 2 skipped，Rust workspace、Clippy、核心库、fmt 和 Dart analyze 通过。精确 SHA PR CI 44648381359 四项和 Platform Availability 44648372041 Windows/Linux 通过。采集时 macOS 托管 job 仍在 Flutter 测试。 macOS 实机验收暂缓。最终 staged all-scope 为 MEDIUM，9 个文件、27 个映射符号、2 个流程，无 partial/truncated。两个流程均经过 clearNotification，分别通往 ById 和 Dismiss。累计 compare-main 为 CRITICAL，767 个文件、2,705 个映射符号、80 个流程，重跑仍有列表截断。 证据：docs/diagnostics/2026-11-20-p05/p05.103-notification-middle-click.md。

- 2026-11-20 完成 P05.102 / feat-154。产品 `846e0b7ae8b01b37392a84eddc38a1523cb518dc` 已推 PR #3。Windows/Linux Delete、macOS Cmd+Backspace 通过 notification.clear 清除当前获焦的 toast 或通知中心条目。保留活动进度、已收起 toast 与其他通知。支持重绑，编辑器 Delete 按原有路径处理。打开时聚焦首条，后续到达不会抢焦点。专项 91/91，本地 Flutter 1,573 passed / 2 skipped，Rust workspace、Clippy、核心库、fmt 和 Dart analyze 通过。精确 SHA PR CI 44643034139 四项和 Platform Availability 44643024085 Windows/Linux 通过。采集时 macOS 托管 job 仍在 Flutter 测试。 macOS 实机验收暂缓。最终 staged all-scope 为 CRITICAL，10 个文件、11 个映射符号、414 个流程，无 partial/truncated。414 个流程全部仅经焦点解析器的空 UID 映射，源码核对真实调用点，并以键位隔离和全量测试复核。累计 compare-main 为 CRITICAL，766 个文件、541 个映射符号、419 个流程。 证据：docs/diagnostics/2026-11-20-p05/p05.102-notification-clear-keybinding.md。

- 2026-11-20 完成 P05.101 / feat-153。产品 `f9c5874572315e9403808bc140a60aee757a1eca` 已推 PR #3。toast 与通知中心条目的关闭按钮在活动进度期间隐藏，完成后恢复。关闭 toast 保留中心条目与未读状态，关闭中心条目移除该通知。专项 47/47，完整本地 Flutter 1,566 passed / 2 skipped，Rust workspace、Clippy、核心库、fmt 和 Dart analyze 通过。精确 SHA PR CI 44635509218 四项和 Platform Availability 44635498901 Windows/Linux 通过。采集时 macOS 托管 job 仍在 Flutter 测试。 macOS 实机验收暂缓。最终 staged all-scope 为 7 个文件、10 个映射符号、0 个流程、LOW，无 partial/truncated。累计 compare-main 为 CRITICAL，764 个文件、78 个流程，重跑的 1,286–1,313 个映射符号列表仍截断。 证据：docs/diagnostics/2026-11-20-p05/p05.101-notification-dismiss-progress.md。

- 2026-11-20 完成 P05.100 / feat-152。产品 3ae14156c16ae2bd436acc78bb4207eadf7c85b0 已推 PR #3。活动进度和对应未读、toast、banner 保留，普通及已完成条目成批清除。仅活动进度时按钮禁用，完成后恢复，命令面板与按钮共用收起面板和清除入口。通知专项 47/47，完整本地 Flutter 1,566 passed / 2 skipped，Rust workspace、Clippy、build_core、fmt 和 Dart analyze 通过。精确 SHA PR CI 44560999812 四项全绿，Platform Availability 44560982836 Linux/Windows jobs 通过。采集时 macOS 托管 job 仍在 Flutter 测试，实机验收按现有约定暂缓。 staged all-scope GitNexus 10 files / 8 symbols / 0 mapped flows / LOW，工作台大文件和累计 compare-main CRITICAL 截断限制保留。证据：docs/diagnostics/2026-11-19-p05/p05.100-notification-clear-all.md。

- 2026-11-19 完成 P05.99/feat-151 bounded Linux/Windows native focus slice：首次 Linux Xvfb smoke 定位 child engine 未注册 generated plugins，按 `desktop_multi_window` 0.3.1 文档补 Linux/Windows/macOS runner callbacks；focus channel 仍只含活动 window/group 标识。完整 `FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 全绿（Rust workspace/Clippy/build_core，Flutter1563 passed/2 skipped），cargo fmt、完整 flutter analyze 0 issues、焦点/auxiliary 定向16/16。Linux Xvfb 双窗 auxiliary→main→auxiliary→main 及 Windows hosted smoke通过，snapshot allowlist只有windowId/groupId/revision且无文档sentinel。产品 SHA `6b4e6dd7c934f1e5c7d35a05fbf8abda75d74554` 的 PR CI `44524110062` 四 job全绿；Platform Availability `44524100180` Linux/Windows jobs全绿。macOS Release bundle成功编译 callback；该 Platform Availability macOS job 因既有 synthetic pointer route unavailable 与 native Quit observation 失败而整体红，不声称 macOS focus通过。Linux/Windows focus artifact ID/digest、Mac build/diagnostic artifact、原生失败精确记录见 `docs/diagnostics/2026-11-19-p05/p05.99-auxiliary-focus-native-smoke-scope.md`。GitNexus 产品扫描 all-scope 10 files/7 symbols/0 processes/LOW；最终 docs-only closeout 扫描映射6 files/1 documentation section/1 MEDIUM `InitState→Hunk`，不是 runtime flow。compare-main累计 PR 762 files/79 flows/CRITICAL，symbol count在1274–1355间变化且listing capped；不归因本slice。Workbench大文件/FTS/跨语言/流程覆盖缺口保留。PR #3保持OPEN/DRAFT，P05父行继续in-progress。
- 2026-11-19 收尾 P05.97/feat-149：Open Editors 增加每组 locale/numeric 名称排序及 fullPath 下无资源条目的名称排序，复用会话持久化；不改标签、焦点或文档状态。完整 `bash init.sh` 通过（Rust workspace/Clippy/build_core/fmt/analyze，Flutter1560 passed/2 skipped），强制 native ICU4X 对拍17/17、Linux release build成功；三文档串行内存样本见 `p05.97-memory-comparison.md`。产品 `960da3163d068ff85255a066c7717d7346de632d` 已推 PR 实际 head `codex/vscode-parity-p05`；准确 SHA PR CI `44501865076` 四 job 全绿，Platform Availability `44501856661` Linux/Windows 全绿，native collation smoke通过。artifact ID/digest 与 macOS采集状态见 `p05.97-hosted-verification.json`；macOS job采集时仍在跑Flutter测试且未等待，无设备，不声称验证。产品差异 GitNexus all-scope为7符号/15文件，流程映射在0/LOW与1个 `InitState→Hunk`/MEDIUM间变化；最新收尾docs-only scan为7文件/1 section symbol/1 MEDIUM flow，将 session-handoff 的 “Blockers / Limits” 错映射为 `InitState→Hunk`，不是 runtime 影响。大文件/候选截断/FTS缺失及UNKNOWN保留，非 all-clear。PR仍OPEN/DRAFT，P05父阶段继续in-progress。用户限定的 LAY-12b focus channel 只同步活动窗口/组标识，不传文档内容/选区/文本；不扩大协议。范围 `docs/diagnostics/2026-11-19-p05/p05.97-open-editors-alphabetical-sort-scope.md`。

- 2026-11-19 收尾 P05.96/feat-148：Open Editors editor row 中键关闭调用所属组 `_closeDoc`，复用 dirty-safe close 且不先激活行。聚焦7/7验证另一组焦点保持与脏 Cancel 保留 row/text/dirty/disk/session；精确 `bash init.sh` Rust workspace/Clippy/build_core + Flutter1558/1558、cargo fmt、flutter analyze0均通过。产品 `e9ab5a05eb7d7551afc7a40d7d27d38c9f602d38` 已推 PR 实际head `codex/vscode-parity-p05`；准确SHA PR CI `44488427815` 四job全绿，Platform Availability `44488418388` Linux/Windows全绿，macOS未等待/不声称验证。artifact及digest见 `p05.96-hosted-verification.json`。GitNexus all-scope仍明确not clean：6触碰文件无索引符号重叠；WorkbenchPage >512KiB跳过、432/1338流程候选、FTS失败，不当all-clear，直接代码审查已完成。PR仍OPEN/DRAFT。用户限定的 LAY-12b focus channel 只同步活动窗口/组标识（不传文档/选区/文本），feat-119 已满足，不扩大此协议。范围 `docs/diagnostics/2026-11-19-p05/p05.96-open-editors-middle-click-close-scope.md`。

### P05 / feat-027 持续推进；P05.98 / feat-150 收尾完成

- 2026-11-19 实现 P05.98/feat-150：脏计数 badge 现在有 Tooltip、button 语义与独立 FocusNode，鼠标/触控及 Enter/Space 选择布局叶子顺序与组内文档顺序的首个脏项，并调用既有 `_activateOpenEditorsRow`。零计数仍隐藏。Open Editors 专项 10/10；测试覆盖折叠状态、多脏跨组/组内顺序、clean 项跳过、语义、Enter/Space 和普通输入 flush 后的文本/选区/version/dirty/pending/disk bytes 不变。完整本地门禁通过：精确工作树 `bash init.sh` 全绿（Rust workspace/Clippy/core，Flutter 1563 passed/2 skipped），`cargo fmt --all -- --check` 与 `cd app && flutter analyze --no-pub` 0 issues；专项10/10。PR exact-SHA CI 与 Linux/Windows Platform Availability 结果已收尾登记见 p05.98-hosted-verification.json。
- 2026-11-19 P05.98 hosted closeout：产品 SHA 970ea5c6ee7ed7dbf8f99eb569265fcfd62df848 的 PR CI 44512676524 四项全绿，Flutter 1,563 passed / 2 skipped、analyze 0 issues、强制 native ICU4X 17/17；Platform Availability 44512666184 Linux/Windows 全绿。Linux/Windows bundle 与 DnD artifact IDs/digests 见 docs/diagnostics/2026-11-19-p05/p05.98-hosted-verification.json。macOS job 采集时仍在 Flutter tests 且未等待；无设备，未声称 macOS 验证。feat-150 限定子项 done，P05 父项继续 in-progress，PR #3 保持 OPEN/DRAFT。 文档收尾 all-scope GitNexus 7 files/5 docs section mappings/0 processes/LOW；大 Workbench 文件与 FTS/跨语言限制仍保留。
- 预编辑 GitNexus 已刷新到 PR base `eefe3a321f9be35a5b68ccb499193c010ea5cb4c`：`_buildOpenEditorsSection`、`_activateOpenEditorsRow`、`WorkbenchPage` impact 均 UNKNOWN/target-not-found；WorkbenchPage 超512KiB未入图，不能当作无调用。文本检索确认实际 badge 和行激活调用；concept query返回无关流程。FTS失败、跨语言字段与流程候选限额仍为未解限制。post-change fresh index 为13,318 nodes/29,851 edges/432 clusters/flows；最后 staged all-scope 为8 files/12 symbols/0 processes/LOW，WorkbenchPage >512KiB仍未入图，因此不是 runtime clean。早期工作树扫描7 files/3 symbols/1 MEDIUM，将计划标题映射到 `InitState→Hunk`。compare-main 重复扫描为752–753 files/1249–1399 symbols/76–81 flows/CRITICAL；默认与 `--limit 2000` 重跑仍 capped，不当作本slice caused regression，也不称干净。范围和覆盖见 `docs/diagnostics/2026-11-19-p05/p05.98-open-editors-dirty-counter-scope.md`。

- 2026-11-19 收尾P05.95/feat-147：固定 Code-OSS `breadcrumbs.focusNextWithPicker` / `focusPreviousWithPicker`；Win/Linux Ctrl+Right/Left、macOS Alt+Right/Left 仅在 picker route 拥有主焦点时移动当前段，菜单保持打开且边界不循环。普通段导航只在 picker 关闭时启用，裸箭头/Enter/Escape 仍由菜单处理；临时 FocusManager listener 用 primary focus 的 ModalRoute 与 picker route identity 对照，覆盖 dialog 时禁用，post-frame 初始同步合并，并在 finally/dispose 清理。专项 keyboard10/10、keybindings32/32、picker8、reveal6、overflow2、context collision5；本地 `bash init.sh` Rust workspace/Clippy/build_core 与 Flutter1556/1556、cargo fmt/analyze0全绿。产品 `8a995b08a8ec908575d53af1215b6b64536e012f` exact-SHA PR CI `44481175224` 四 job 全绿，Platform Availability `44481166897` Linux/Windows成功；Win桌面交互/原生拖放/剪贴板/无障碍/关闭和Linux构建/剪贴板/拖放/启动通过。Windows/Linux包及DnD诊断artifact ID/digest、macOS hosted未等待记录于 `p05.95-hosted-verification.json`。PR #3 保持 OPEN/DRAFT，macOS实机缺口保留。Post-change GitNexus all10files/5symbols/0processes/LOW；compare-main累计742files/75processes/CRITICAL且LISTING CAPPED，重复scan为2195–2369symbols（最近2226）；WorkbenchPage >512KiB skipped、432/1338 candidate flows、FTS due 2GiB pool allocation failure，UNKNOWN真实调用点已rg确认，不称全图clean。范围 `docs/diagnostics/2026-11-19-p05/p05.95-breadcrumb-picker-focus-navigation-scope.md`。

- 2026-11-19 收尾P05.94/feat-146：Breadcrumb 文件/符号 picker 支持 Ctrl+Enter、macOS Cmd+Enter 侧开；目录仍 reveal，符号按 Rust UTF-16 起点打开同文档侧视图并获焦。聚焦回归 8/8，覆盖 macOS Cmd、Windows 符号 Ctrl、Linux 目录 Ctrl、stale-version 拒绝和既有 picker 行为；全量 `bash init.sh` 的 Rust workspace/Clippy/build_core 与 Flutter 1555/1555、`cargo fmt --check`、`flutter analyze` 均通过。PR CI `44467133921` 在产品 SHA `c46b56548bc7e04aa6656a55f9a99278c0f1200d` 四 job 全绿。Platform Availability 初次 Windows DnD 探针 timeout、Linux 成功；同 SHA 重跑 `44468690336` 的 Linux/Windows jobs 均成功，原始失败与重跑证据一并保留在 `p05.94-hosted-verification.json`。无 Rust/FFI 改动。PR #3 保持 OPEN/DRAFT。macOS hosted job 未等待，设备验证不声称通过。GitNexus 重建索引后最终 `detect-changes` 为 6 files/3 symbols/0 mapped processes、LOW；索引跳过 7 个大文件、流程仅覆盖432/1338候选且 FTS 缺失，LOW仅代表不完整索引子集。范围见 `docs/diagnostics/2026-11-19-p05/p05.94-breadcrumb-picker-aside-scope.md`。

- 2026-11-19 登记P05.92/feat144，独立修复切换同级workspace后旧文件absolute路径Row overflow，水平有界视口/键盘揭示/挂载资源释放，不删路径段或常驻polling。代理631仅helper+新overflowtest；真实red两组Row溢出738/749px已捕获，freshimpact控件CRITICAL78/2direct/152flows、privateCRITICAL3/1direct/140flows，文件LOW不降级。最小SingleChildScrollView+ownedcontroller/单currentsegmentkey/coalescedpostframe完成，新2+旧17组合19/19、父侧review（代理服务失败未计pass）通过；最终init1547/1547、Rust/Clippy/core/fmt/analyze0全绿，graphall9/12/434、main724/675/419CRITICAL完整稳定。准确CIWinLinux待补。143收尾4e7a622已推PR同步。

- 2026-11-18 登记P05.91/feat143组标题多组inline关闭按钮：显式owner全部view含sticky、既有dirty-safe共享关闭、成功空组移除/最后组保留，取消不变。共享close/removeRegionCRITICAL、builderUNKNOWN源码确认，审查后共享close/save仅新增默认不变可选keepEmpty/currentguard，贯穿ordinary/merge确认、SaveAs/overwrite到write，并rootgeneration防A-B-A复活；typedmergeveto保持livesession。新7/7/真实merge嵌套race通过，reviewpass；首full1542/1543lazy行失败经18px按钮几何修正，related22/22、最终init1545/1545与Rust/Clippy/core/fmt/analyze0全绿；graphall9/3/426、main704/705/408CRITICAL完整稳定。产品adffce0准确CI44350097917四项/1545tests与PA44350075665 Win/Linux成功，Win desktop25/clipboard1/DnD12callbacks、Linuxclipboard1/launch/DnD19callbacks，summary p05.91-hosted-verification.json归档，feat143限定子项done；相邻siblingroot绝对Breadcrumb overflow保留，后续独立修复。P05.90收尾f5ca288已推PR同步；Breadcrumb侧开真实ID及listFocus/SIDE_GROUP/目录错误合同已核对留后续。

- 2026-11-18 登记P05.90/feat142 breadcrumbs.revealFocused路径段Space/CtrlCmdEnter：文件直接返回owner、不改pin/preview，目录移下一视觉段并列原目录children（避免误进末段symbolpicker）。独立reveal callback，复用picker准确route/ownerguard；narrowimpactLOW3/4/3但历史广域CRITICAL保留。新真实5/5与组合49/49，lazy目录读取/选filefocus问题修正并redgreen复核，复审通过；最终init1537/1537、Rust/Clippy/core/fmt/analyze0全绿，graphall12/19/321与main681/1368/334CRITICAL完整precapcapture、稳定快照，原生cap保留。产品22612d3准确CI44320717951四项/1537tests与PA44320705616 Win/Linux成功，Win desktop25/clipboard1/DnD12callbacks、Linuxclipboard1/launch/DnD21callbacks，summary p05.90-hosted-verification.json已归档，feat142限定子项done；mac未等待/父行开放。141收尾4241eb2已推、PR同步。

- 2026-11-18 登记P05.89/feat141，独立真实两组closeAllGroups在HEAD76c2cf8无Breadcrumb命令也确认disposedScrollController重挂异常；_closeDocNowMEDIUM8direct/2flows、disposeViewHIGH5direct/3flows风险保留。修正限定逻辑关闭共享引用立即释放、ScrollController延至明确调度帧结束；孤立dirtyCancel通过；四项生命周期+MRU/OpenEditors/Breadcrumb/copy组合28/28、完整init1532/1532与Rust/Clippy/core/fmt/analyze0通过，testlint修正后4/4复验。父侧源码review完成，代理两次服务错误未计pass。Graphindex默认256MiB耗尽，1GiB重建过；comparemain1000symbol硬截断已用samehandler只读捕获补齐2765symbols/74flows CRITICAL，原生capped响应完整保留，receipt计数与repo/index/graph/tool快照稳定；all15/0LOW不降级HIGH。产品6dd3048准确CI44311176344四项/1532tests与PA44311162250 Win/Linux成功，Win desktop25/clipboard1/DnD13callbacks、Linuxclipboard1/launch/DnD23callbacks，summary p05.89-hosted-verification.json归档，feat141限定修复done，mac未等待/父行开放。P05.88收尾76c2cf8已推PR同步。

- 2026-11-18 登记P05.88/feat140六个Breadcrumb键盘focus/select命令与平台键位，补.;解析、左右不循环、picker Escape返回owner编辑器及打开前激活所属组；Active含picker。Workbench/KeybindingSet CRITICAL121/47direct/4modules、私有UNKNOWN源码补查。withPicker/reveal/fullsymbolpath/provider留后续。父侧实现有界widget focusowner（产品代理服务失败未交付），keybindings32/32、真实键盘9/9与旧picker3/3，早期组合42/42；review修复Escape遮挡、精确route/idempotence、覆盖dialog失效、path/workspace资源/索引与菜单focus层级，复审通过。最终init1528/1528、Rust/Clippy/core/fmt/analyze0全绿，graphall12/47/444与main624/386/421 CRITICAL完整稳定。产品16a22f3准确CI44304287547四项/1528tests与PA44304274319 Win/Linux成功，Win desktop25/clipboard1/DnD12callbacks、Linuxclipboard1/launch/DnD23callbacks；summary p05.88-hosted-verification.json归档，feat140限定子项done，mac未等待，父行开放。前139收尾b99e60d已推、CI44297873742全绿，PR同步。
- 相邻问题：P05.88首轮测试closeAllGroups准备阶段触发layout disposedScrollController，后续树连带失败；根因未定且未修。当前pathless上下文测试避开该路径，不作为已修复证据，后续独立任务复现。

- 2026-11-18 登记P05.87/feat139组标题右键Close Saved/Close All，固定目标组、排除sticky、复用dirty-safe共享关闭；普通Cancel/Save/Discard及共享view/非focused/排序隔离验收，完整菜单/isSaving/已有空组语义保留。WorkbenchPage impactCRITICAL49direct/4modules，私有方法UNKNOWN已核对实际调用；不修改共享关闭内部。新真实菜单7/7、既有OpenEditors/closepolicy/组MRU12/12与产品只读review通过；first2/7是lazy标题定位夹具问题，日志保留，非产品red。最终init1516/1516、Rust/Clippy/core/fmt/analyze0全绿。graphall9/12/0LOW、main604/332/441CRITICAL完整稳定，UNKNOWN和历史共享CRITICAL保留。产品36e4db2准确CI44295956176四项/1516actualtests与PA44295946254 WinLinux成功，Win desktop25/clipboard1/DnD12callbacks、Linuxclipboard1/launch/DnD23callbacks，摘要p05.87-hosted-verification.json已归档，feat139限定子项done；mac未等待，父行开放。

- 2026-11-18 P05.86/feat138实现editorOrder/fullPath显示投影与header/session偏好，不改tabs/MRU/view。policy13+真实OpenEditors5=18/18，独立实际固定源码核对26goldenkeys/676pairs一致。审查P1发现共享URI生成器POSIX/特殊文件名不兼容，真实z%done#.rs先红后局部Uri.file修正绿，未扩大LSP修正。最终init1509/1509、Rust/Clippy/core/fmt/analyze0及复审通过；graph含新增文件all10/13/438、main581/320/441 CRITICAL完整稳定。产品3c1efd9准确CI44290357627四项/1509tests与PA44290348170 Win/Linux成功，Win desktop25/clipboard1/DnD13callbacks、Linuxclipboard1/launch/DnD19callbacks；准确摘要p05.86-hosted-verification.json已归档，feat138限定子项done。mac未等待暂留。alphabetical/locale/nullresource名称排序与P07正式配置后续，minimapUnknownDoc非失败输出根因未定，父LAY11/P05开放。
- 下一步相邻问题：共享_pathToUri对POSIX多斜杠、百分号/井号与UNC的协议编码需在独立任务核对LSP/文档调用和回归；本片只修显示投影，不宣称该全局问题解决。


- 2026-11-18 登记P05.85/feat137，补通知toast10/12/15秒自动隐藏、deadline hover/focus/sticky完整周期延期、失焦到期后等聚焦重起，center/unread保留。现有WindowListener焦点接线，无polling，最多3toast计时器；已推产品7fe2a11；component16+UI5=21、full1495/1495、Rust/Clippy/core/fmt/analyze0通过。父侧review完成，graph完整CRITICAL。准确CI44282450910与Win/Linux平台成功、实际1495tests，证据p05.85-hosted-verification.json。首轮Gitwrite-tree128失败根因未定，改只读index快照+stderr后真实repo和全量通过，失败保留。feat137窄子项done，mac设备缺口继续暂留。P05.84收尾7ffc101与交接37db43c已推、PR已同步。


- 2026-11-18 P05.84/feat136已推产品697ab24：兼容legacy validator、独立typed severity回调、Info/Warning可接受、Error即使空消息阻止、pending保持旧消息及stale异常隔离。真实GotoLinetypedError集成，专项13/13、review通过，完整init1478/1478、Rust/Clippy/core/fmt/analyze0全绿。图谱all14/2/1 MEDIUM、main551/286/441 CRITICAL完整导出；编辑前QuickInput CRITICAL104/31direct/3modules风险保留。CI44272272721四项/1478tests与Platform44272261767 Win/Linux全部成功，准确摘要p05.84-hosted-verification.json归档，feat136窄子项done；mac设备缺口暂留未等待，父P05仍开放。
- 2026-11-18 P05.83产品f4b1faf的CI44264627191、Win/Linux均通过，1472tests与desktop/clipboard/DnDcallback证据已归档，收尾14b9420已推。菜单组件37/realrepo1/full1472全绿；macOS未等待且保留未验证。


- 2026-11-18 用户明确要求：当前无macOS设备，保留原生/视觉/实测与既有缺口未验证，继续P05，不再以macOS实机/探针排障为推进前置。已同步docs03 N.2与连续路线，hosted不能代替实机。
- 当前P05.83/feat135已登记：固定SCM右键改变focus但保留S/anchor，ContextMenu/ShiftF10 keyup打开，已有OpenDiff/单项Stage/Unstage宿主与旧目标动作保护；完整贡献/batch归P09。本机启动1462/1462全绿，图谱File空name异常+symbolUNKNOWN，实际唯一产品构造点源码补查、历史MEDIUM/CRITICAL保留。组件37/37、实际repo1/1及审查修正通过；最终顺序完整init1472/1472、Rust/Clippy/core、fmt/analyze0全绿。并行测试曾占用DLL导致core复制失败，已保留失败并顺序复验。graph/提交/可用平台证据待补。


- 2026-11-18 P05.82最终d5c11f2 CI44247773016和Platform44247766537全部成功。macSwift原生编译、1462tests、Release/clipboard/launch/Quit/package通过，DnD明确skip。实际prelaunch空、唯一app36952/wrapper36949、AXTitleQuitAlulaCode matchAXTitleprefix、alive/alive->gone/gone open_status0，步骤18秒；watchdog本次未触发。App14403778075 ZIP81项完整，SHA13f1b8dacd21588cd9e9ce71572529c6148ca02cee6304c3a8d29e86552f6939匹配sidecar。初版2c超步骤/job预算仍卡住且无终端日志，历史根因不作已修复声明。feat134诊断子项done，P05父阶段开放。准确JSON/log/report p05.82-hosted.md，下一按docs03继续LAY16context/后续路线。

- 2026-11-18 P05.81证据4e769d7已推。登记P05.82/feat134，独立helper/workflow诊断绑定新actualPID/launch/path并双观察app和wrapper，记录AX属性/匹配依据，不先改产品关闭路径或放宽退出验收。helper/workflow实现完，YAML/21Bash语法/Swift结构和10mockworkflow夹具通过，脚本/JSON/log归档；定向review修复observer失败丢失wrapperstatus后通过。本地完整init.sh Flutter1462/1462、Rust/Clippy/core/fmt/analyze0全绿。nativeSwift编译未验证，准确hosted与graph待补。方案docs/plans/macos-native-quit-diagnostics.md。

- 2026-11-18 P05.81准确hosted收尾：产品4c6f6de CI44233637698四job全绿，Platform44233632031整体失败仅macnativeQuit；Win/Linux全绿，nativeDnD13/21pointerevents实测通过。mac1462tests/Release/clipboard/launch/package通过，DnD syntheticroute不可用明确skip；AX通用菜单选择后open-W20秒仍活，实际PID/匹配原因待诊断，没有重试。App L14395749487/W14396372829/M14397173049，macZIP SHA65dfb58877a805e20b8766924777bf83ec4a32b59bdb23e2e9c6970556c321b1匹配sidecar、81项完整。feat133窄多选done，父P05/LAY16/nativeQuit开放。证据p05.81-hosted.md；诊断方案docs/plans/macos-native-quit-diagnostics.md。

- 2026-11-18 P05.81/feat-133按固定reference登记，依赖已完成feat-132。现有flatSCM资源多选/范围，明确排除完整树/group/header/mixed双侧和P09批量action；S有界当前资源数、刷新清理/键盘singletonpreview复用onOpen。产品仅GitChangesList及对应测试，真实repo fixture补index/disk不变。组件27/27、真实repo1/1通过，gitwrite-tree和磁盘bytes不变；首轮full1458/1458全绿。审查补foreignmodifier/externalfocus/Shift O(N²)并红绿修正，targetedreviewpass、analyze0，最终完整init.sh Flutter1462/1462、Rust/Clippy/core、fmt/analyze0全绿；graph完整CRITICAL结果已归档；产品4c6f6de已推，CI44233637698/Platform44233632031运行中，Linux已通过，Win/mac余下门禁待结果。范围p05.81-scm-multiselection.md。

- 2026-11-18 P05.80 / feat-132最终收尾：6e529d4 CI44222976491四job通过，Platform44222968734 Linux/Windows/macOS全部通过；macOS1446tests/Release/clipboard/nativeQuit/package通过，DnD syntheticpointerroute不可用明确skip。App artifacts L14392430112/W14391638012/M14393775629；macZIP SHA2563f57c6bf8e7485bca9fc0ba6ce7776a8a920113bef34496c49fc00f22ef592e6与sidecar匹配，81项完整。7项验收映射区分测试/源码审查/未验证，不关闭LAY-16/P05。证据docs/diagnostics/2026-11-18-p05/p05.80-final-hosted.md。下一SCM多选/范围需单独登记。

- 2026-11-18 P05.80只读review补出两项产品缺陷：Tab进入资源行后Enter的内部焦点转移使异步focus guard拒绝交焦点；相同entries的父刷新无条件reveal导致手动滚动回跳。两项回归先红后绿；现保留已有SCM descendant焦点，仅焦点行pixel offset变化时update reveal。组件11/11、真实仓库1/1、analyze0；首轮全量1445/1446仅merge fixture teardown errno32，补显式卸载/settle/runAsync后merge15/15、最终完整init.sh Flutter1446/1446与Rust/Clippy/core/fmt全绿。修复6e529d4已推，CI44222976491四job全绿；Platform44222968734 Linux/Windows通过，macOS仍运行。e865b11 CI44219803751、b162222 CI44220241478均四job全绿；e865b11 Platform44219797014 Linux/Windows成功，macOS1444测试/Release/launch/package成功但Quit失败、DnD明确skip。包14392000849已核对81项/sidecar；Quit仅观察open -W wrapper，应用实际PID退出状态未定，诊断p05.80-macos-quit-observation-limits.md。报告`docs/diagnostics/2026-11-18-p05/p05.80-focus-scroll-review-fixes.md`。

- 2026-11-18 会话恢复：独立工作树 HEAD9117a06。首次启动 `bash init.sh --fast` Rust/core通过、Flutter1442/1444：SCM异步diff焦点断言固定100ms失败，改10秒上限等待真实FocusNode；Smart Enter临时工作区teardown errno32，改显式卸载/settle/runAsync删除。专项焦点1/1、Smart Enter+SCM27/27；修正后完整 `bash init.sh` Flutter1444/1444、Rust tests/Clippy/core全绿，独立fmt/analyze0通过。首次失败日志和最终绿日志已归档 `docs/diagnostics/2026-11-18-p05/p05.80-startup-focus-regression.md`。Platform44141648010 attempt1 Windows native DnD drop超时、macOS Quit未退出；同SHA attempt2 Windows全绿（native DnD13 pointerevents），macOS1443/1444仅SCM焦点固定100ms断言失败，后续Release/Quit/package skipped。修正e865b11与日志b162222已推，CI44219803751/44220241478、Platform44219797014运行中。历史P05.71–76准确提交/hosted/六份macOS ZIP校验已核对补账，P05.75保留macOS native DnD失败，其余mac DnD明确skip；父LAY/CMD/P05保持开放。

- 2026-11-18：P05.80 / feat-132：抽取懒构建 GitChangesList，焦点与选择分开、裸方向键/Home/End reveal、Enter交焦点、Space保留焦点且不修改index；hover不更改键盘目标，行内stage/unstage按钮独立激活。首次WIP误设Space暂存/hover选择已按固定源码评审修正。父工作台补显示diff面板、未跟踪文件缓存标记、Git/workspace/request代次拒绝迟到结果。组件9/9、Git专项20/20、真实工作台临时仓库fixture通过；最终完整init.sh Flutter1444/1444、Rust/Clippy/core、fmt/analyze0。产品9117a06已推；CI44141662139四job成功，Platform44141648010首轮Linux成功、Windows native DnD未完成drop而失败、macOS仍运行；同SHA复验和产物核对中。_gitTile图谱CRITICAL、private方法UNKNOWN及重建budget/cross-language限制保留；完整all/main JSON已归档。混合双侧资源/多选/分组菜单/原生视觉仍未完成。

- 2026-11-17：P05.77 工作区符号 ABI41/LSP start-poll-cancel 与 `#` picker hosted closeout 完成。产品 `5683e77`，CI fixture修复与证据 `0995dc8`；本地 `bash init.sh` 全绿（Rust tests/Clippy/core build/fmt、Flutter 1431/1431、analyze0），真实 FFI 和3个picker tests通过。首次门禁曾因Git Bash PATH未含Dart SDK导致session_store子进程无法启动；加入Flutter bundled Dart后重跑全绿。此前hosted CI `44064904867`/`44069169937` 唯一失败因Flutter测试前未生成standalone fake LSP；已于CI和macOS workflow显式构建。修复后 PR CI `44077819111` 四job全绿，Platform `44077810454` Linux/Windows/macOS全绿；macOS Quit通过，DnD pointer-route不可用明确skip。artifacts Linux `14324484867`、Windows `14326840370`、macOS `14327488151`、macOS DnD诊断 `14327948384`。GitNexus unstaged all-scope只看到工作流文件/no indexed symbol overlap，暂存扫描 LOW、7 files/5 doc symbols/0 processes；不称全树clean。PR #3保持OPEN/DRAFT，P05整体仍进行中。
- 2026-11-17：P05.79 / feat-131 LAY-18b 进度通知完成/取消生命周期。Commit `0683785`；本地 focused model/UI12/12、analyze0，完整 `bash init.sh` Flutter1434/1434、Rust/Clippy/core/fmt全绿。PR CI `44110829105`全绿。Platform `44110812720` Linux/Windows全绿；macOS Flutter/Release/clipboard/Quit/package通过，但native DnD integration app在90秒内未ready、日志停留于“Building macOS application...”，probe step失败；这不是progress产品失败，也不是DnD验证通过；artifact `14343719095`。app artifacts Linux `14339774563`、Windows `14340438602`、macOS `14344941314`。GitNexus NotificationProgress HIGH（96 lower-bound/29 direct），保留风险。父行LAY-18其余provider/actions/error/native a11y仍未完成。
- P05.78 / feat-130 `76d70d5` 对齐固定 Code-OSS `list.expandSelectionUp/Down`，Explorer 聚焦时 Shift+Arrow 从稳定 anchor 扩展/收缩可见文件选择；目录只移动焦点，既有鼠标范围、Ctrl/Cmd toggle 和比较选择顺序保留。Focused explorer keyboard/typeahead 4/4、compare regression13/13；完整 `bash init.sh` 全绿（Flutter1432/1432、Rust workspace、Clippy、core、fmt、analyze0）。PR CI `44094751711` attempt1 在既有 editor tab selection test 出现一次空 selection，隔离重跑 pass，attempt2 所有 jobs 成功。Platform `44094742100` Linux/Windows全部成功；macOS Flutter tests、Release、clipboard 通过，native DnD因pointer route不可用明确skip；native-titlebar Quit probe卡住并触发60分钟 job timeout，macOS packaging未执行，均未报pass。GitNexus staged risk LOW（7 files/5 documentation symbols/0 mapped processes），workbench private source symbols仍UNKNOWN；已核对实际 Explorer callers。LAY-16整行仍未完成。
- P05.75已提交d791b45，本地1425全绿、CI44037192587成功；Platform44037183025首轮macOS regex replace单项时序失败（1424/1425），native Quit skipped，已保存失败并同SHA --failed复验。P05.74 Platform44031913266首轮macOS native Quit AX菜单不可见/fallback超时，普通启动通过且无crash artifact，按已验证同SHA先例复验。P05.76文档symbol picker/预览取消/类别/侧开已实现，综合58/58、首轮全量1426/1426；评审修复accept重入与side source restoration，专项22/22。

- 2026-11-17：P05.74已提交3aa5b97，最终Flutter1407/1407、analyze0，Quick Open异步/MRU/路径位置/分页取消已接通，CI44031921916成功。P05.75版本化层级Outline本地全量1425/1425、模型17/17、workbench+breadcrumb21/21、analyze0；修复同名文档id/version缓存、null旧符号，新增filter/sort/collapse/follow cursor与预算错误。下一文档符号picker预览/取消/侧开。

- 2026-11-17：中断恢复后继续P05.74，异步itemsProvider/取消/分页200+lookahead/MRU/绝对路径:行:列已接入，旧同步2000文件索引删除。专项38/38、pageguard/销毁取消专项24/24、旧Ctrl+P工作台回归通过，analyze0。全量两次仅既有filewatch teardown未卸载导致Windows errno32；已补先卸载+有界等待，最终全量运行，证据保留。P05.73 8a4ef28的CI44016110199和Platform44016101825均success。

- 2026-11-17：P05.73本地完成，行列/::offset/零基切换、预览/取消多选恢复、有界长行尾部定位；FFI+widget8/8，analyze0，全量Flutter1386/1386及Rust/Clippy/core/fmt全绿。完整graph10/31/450 CRITICAL、main累计366/468/453 CRITICAL，无partial/truncated。P05.72 f92257e产品CI44010850566与Platform44010843172三平台全绿；P05.71补全d3e537b全部hosted全绿，macOS包77864ecd...272baad匹配且81项完整。下一Quick Open路径/MRU/全文件可达。

- 2026-11-17：P05.71 初版29924ce与固定评分/导航d3e537b已推。1378/1378全量、3482实际upstream score/range对拍、50专项与35 Explorer交互专项、analyze0；初版hosted全绿，d3e537b CI44007182727通过、Platform44007176331 Linux/Windows通过macOS运行。当前P05.72异步QuickInput.input/历史/校验/取消与MRU分节、>前缀、多选隐藏picked保留，28专项与1381全量通过；评审修复接受重入与selection-only revalidation，最终guards门禁运行。

- 2026-11-17：用户授权连续完成整个 P05，中间不停止等待普通进度批准。P05.70 hosted closeout 完成：产品 CI 43992774712、证据 CI 43996231773、Platform 43992763968 三平台全绿；macOS package 14290614081 SHA-256 4ca6a5b3a868e205b9e1404ba40651cd765536f4d4e86021874b9040deded497 与 sidecar 一致，81 项 ZIP 完整；native Quit 14290374408 成功，DnD 14291206588 pointer route unavailable 明确 skip。连续实施启动基线 Flutter 1360/1360 全绿。当前 P05.71 / feat-123 LAY-16b tree find/filter 本地完成：定向 41/41、全量 Flutter 1369/1369、Rust/Clippy/core build、fmt/analyze、Harness 全绿。异步目录搜索、祖先投影、200+1 分页、UTF16 query/close/cancel/focus、F3 context、Unicode type navigation；评审边界已修。图谱完整 all 13/9/440 CRITICAL、main 累计 336/583/444 CRITICAL。hosted 等提交后补录。

- 2026-11-17：P05.70 / feat-122 Windows 文件身份与验证基线。干净 PR head `4839090` 启动 Flutter 1323 passed / 37 failed；修复路径/URI/行尾与已有标签定位假设后，暴露同文件混合分隔符重复创建 Rust 文档的产品缺陷。`_openFileByPath` 现使用已有 `_canonicalPath` 比较；现有跨组预览恢复测试先红后绿。最终完整 `bash init.sh` 全绿（Flutter 1360/1360、Rust tests、Clippy、core build）、cargo fmt、flutter analyze 0 issues。图谱扩展至 1024 KiB 纳入 WorkbenchPage；共享入口 HIGH（28 affected、10 direct、3 process families、2 modules），已报告并保留。工作树 E:/Temp/alula-pr3-20261117，原两个脏工作树未触碰。报告：`docs/diagnostics/2026-11-17-p05/p05.70-windows-path-identity.md`。产品 `231e853` 已推 PR #3，PR CI `43992774712` 四项全绿；Platform `43992763968` Linux/Windows 全绿、macOS 仍运行。结构化 GitNexus export 解决 CLI 列表裁剪，product 26 files/11 symbols/103 processes，main 累计 325/888/304，无 partial/truncated、均 CRITICAL；原始 JSON 已归档。本机 Windows Release build 成功。LAY-16b 树筛选仍为下一独立项，PR #3 保持 OPEN/DRAFT。

- 2026-11-17：P05.69 / feat-121 / LAY-12b4 本地与 hosted N.2 closeout 完成。主窗 tab 拖入已存在 auxiliary 后交换单文档，目标旧文档回主窗；focus channel 保持 window/group-only。PR CI `43941953054` 四 job 全绿，Platform Availability `43941942416` Linux/Windows/macOS Intel x64 全绿。Linux/Windows 通用原生 DnD 通过，macOS 因 pointer route unavailable 明确 skip；现有 DnD fixture 未覆盖 Alula auxiliary 交换，专属原生跨窗路径仍未验证。应用 artifacts `14264550521` / `14264616080` / `14265886712`；DnD diagnostics `14265025133` / `14263916308` / `14266081126`；macOS startup/native Quit artifact `14266101279`。GitNexus 产品提交 all-scope 为 11 files/41 symbols/418 processes/CRITICAL 且截断；本次 evidence 文档 all-scope 为 5 files/5 symbols/0 processes/LOW；compare-main 为 309 files/450 symbols/421 processes/CRITICAL 且输出截断，均非 clean。详见 `docs/diagnostics/2026-11-17-p05/p05.69-auxiliary-window-cross-window-drop.md`。PR #3 保持 OPEN/DRAFT。

- 2026-11-17：P05.68 / feat-120 / LAY-12b3 Compact 模式 hosted closeout 完成。PR CI `43900198139` 四 job 全绿；Platform Availability `43900182449` Linux/Windows/macOS 全绿。Linux/Windows DnD diagnostics `14240123820` / `14240964046` 通过 move/cross-document copy/external text（19/11 pointer events）；macOS DnD `14256920434` 因 hosted runner 未路由合成 pointer 事件明确 skip。macOS native Quit 通过 Accessibility；startup artifact `14255711563`，启动 `Invalid engine handle` 为非阻塞观察。App artifacts Linux/Windows/macOS `14241267651` / `14241891156` / `14255681783`；macOS ZIP SHA-256 `a33e3747f6991095085276c58674830fbbec8f47fb537ded522c337bdf3907f3` 与 sidecar 匹配且 ZIP 81 项完整。原生 OS Compact pixel/reference diff 未验证。P05.68 标记 done；完整 N.2、实现与本地证据见 `docs/diagnostics/2026-11-16-p05/p05.68-auxiliary-window-compact-mode.md`，完整本地日志 `p05.68-init.log`。PR #3 保持 OPEN/DRAFT。

- 2026-11-16：登记并完成 P05.68 / feat-120 / LAY-12b3 辅助窗口 Compact 模式。本地几何、state/payload 不变证据与 GitNexus 编辑前分析见范围报告；后续 PR CI 与三平台 hosted closeout 于 2026-11-17 完成。compact 标题区隐藏名称并减小 8px，正文边界上移 12px/左移 4px；restore 几何逐值还原，pin/close 保留。首次测试发现 rebuild 重建 RustTextInputWindow 会清选区，现改为在 _openDocument 创建并缓存；CRLF/emoji、全文/version/dirty/selection/payload 均不变。focused 1/1，辅助窗口回归 9/9；cargo fmt、flutter analyze 0 issues、bash init.sh 全绿（Rust tests/Clippy/core build、Flutter 1348/1348），Harness 100/100。完整日志：docs/diagnostics/2026-11-16-p05/p05.68-init.log。测试 Ahem 字体截图不作产品像素证据，原生 OS screenshot/reference diff 未验证。提交前 GitNexus all-scope 多次扫描为 5–8 files/3 symbols/348–352 processes/CRITICAL（暂存扫描 8 files；列表 capped，含 _inputWindow 的宽泛 flow 映射）；compare-main 多次扫描为 303–306 files/508–538 symbols/377–381 processes/CRITICAL（暂存扫描 306 files，PR 累积，列表 capped）。不称 clean，详情见范围报告。范围/影响/N.2：docs/diagnostics/2026-11-16-p05/p05.68-auxiliary-window-compact-mode.md。
- 2026-11-16：P05.66 / feat-118 / LAY-12b1 hosted closeout 完成。PR CI `43830753979` 四 job 全绿；Platform Availability `43830744187` Linux/Windows/macOS build/test/launch/package 全绿。Artifacts Linux/Windows/macOS `14208363679` / `14208024361` / `14209833192`；macOS ZIP SHA-256 `3dfb70eccf9fd3e3f5d0028f5d7e03fc454ba32998b8a543dcea47efbc4b4e6d` 与 sidecar 一致、`unzip -tq` 81 项通过。macOS native DnD 因 pointer route unavailable 明确 skip；native Quit 成功。startup diagnostics 中 `desktop_multi_window` invalid-engine warning 与 P05.65 上次成功 run 相同，作为重复非阻塞观察登记；OS always-on-top 原生层级仍未实测。产品/本地证据见 `p05.66-auxiliary-window-always-on-top-scope.md` 与相邻日志，PR #3 保持 OPEN/DRAFT。下一项先按 docs/03 独立登记 LAY-12b 组/焦点同步 slice。
- 2026-11-16：登记 P05.67 / feat-119 / LAY-12b2 辅助窗口活动组与焦点上下文同步。初始范围写为 window/group/document identity + revision；登记时确认 workbench `_focusedRegion`/`_active` 为 engine-local、auxiliary 有独立 `AlulaDoc`，原 channel 仅处理 close/reopen。用户在本地验证前明确选择“只同步活动窗口/组标识”，因此最终 focus protocol 收窄为 window/group + revision，不传 document identity、全文、selection、dirty/savepoint 或 session，也不改命令路由；既有文档移交/恢复 payload 保持原样。GitNexus 初步 exact impact 为 LOW，超大 workbench 私有 state/handler UNKNOWN，历史 CRITICAL 保留。范围/N.2：`docs/diagnostics/2026-11-16-p05/p05.67-auxiliary-window-focus-context.md`。PR #3 保持 OPEN/DRAFT。
- 2026-11-16：P05.67 / feat-119 / LAY-12b2 window/group-only 本地与 hosted closeout 完成。主窗 owner/MRU registry、活动 window/group + revision、每窗序号去重、mainWindowId/handler-ready handshake、focus/blur 广播、WindowListener lifecycle、owner 上限 32 与 close cleanup 均保留；focus protocol 不含 document identity，既有文档移交/恢复 payload 不变。focused context + auxiliary-window + tear-out 27/27；`cargo fmt --check`、最终 `bash init.sh`（Rust workspace tests、Clippy、core build、Flutter 1347/1347）、`flutter analyze` 0 issues。PR CI [43856316621](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/43856316621) 四 job 全绿；Platform Availability [43856306528](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/43856306528) Linux/Windows/macOS 全绿。Artifacts Linux/Windows/macOS `14221408002` / `14222615131` / `14224230533`；Linux/Windows native DnD 通过 move/cross-document copy/external text（20/13 pointer events）；macOS DnD `14224125174` 因 pointer route unavailable 明确 skip。macOS native Quit 通过，ZIP SHA-256 `72a7077bf28703f5179dbb7343f3716b2e31525da780e632b0ab91b9760bb43b` 与 sidecar 一致且 `unzip -tq` 通过（81 项）。startup log 的 invalid-engine warning 未阻止启动/退出。GitNexus staged all-scope 在 MEDIUM/CRITICAL 间波动（13 files/11–13 symbols/2–354 processes，最近 CRITICAL）；compare-main 累积 CRITICAL（303 files/538–574 symbols/377–381 processes，输出仍截断）；本次文档提交 staged scan 在 LOW 与 CRITICAL 间波动，CRITICAL samples 为 5 files/1 symbol/336–352 processes（最近 336），trace 扩展至通用 Build/LSP flows，未视作 clean；Event 与主窗私有 state/initState UNKNOWN。原生 OS 双窗口 focus/blur 仍未实测。完整 N.2/证据见 `docs/diagnostics/2026-11-16-p05/p05.67-auxiliary-window-focus-context.md`；PR #3 保持 OPEN/DRAFT。

- 2026-11-16：完成 P05.62 / feat-114 / LAY-19c hosted closeout 登记；PR CI `43745604458` 四项全绿，Platform Availability `43745600249` attempt 2 三平台全绿，PR #3 保持 OPEN/DRAFT。开始 P05.63 / feat-115 / LAY-20a：仅处理编辑器标签拖放 hover overlay（组区域整区、正文中心/拆分方向预览、有效复制提示）。基线 `bash init.sh --fast` Rust/core/Flutter 全通过（Flutter 1315/1315）；生成的五个 Flutter registrant 文件已恢复。GitNexus index 与 `aa16d67` 一致；对 `_handleGroupAreaDrop`、`_handleBodyAreaDrop`、`_buildEditorArea` 的 impact/context 为 UNKNOWN/未索引（`workbench_page.dart` 超 512KiB）。文本检索确认 drag target 构建点和两个 drop handler 的调用边，不能把 UNKNOWN 视作低风险。固定 Code-OSS 1.145.0 来源、N.2 测试要求和 scope 见 `docs/diagnostics/2026-11-16-p05/p05.63-drop-target-feedback.md`。 |

- 2026-11-16：P05.63 / feat-115 / LAY-20a 本地与 hosted closeout 完成。组区/标签/正文 hover overlay、中心和四方向拆分预览、有效复制 badge、modifier 实时刷新与拖动清理均已接入；新增 focused 4 个，拆分/组区合计 13/13。`cargo fmt --check && bash init.sh` 全绿（Rust、Clippy、core build、Flutter analyze 0、1319/1319）；Harness 100/100。PR CI `43782830766` 四项全绿；Platform Availability `43782824700` 三平台 build/test/launch/package 全绿。Linux/Windows native DnD 通过；macOS DnD 因 `CGEventPostToPid pointer route: false` 明确 skip。app artifacts Linux `14189760470`、Windows `14188839971`、macOS `14190945481`；DnD artifacts `14189002576` / `14189098230` / `14190342194`；macOS startup `14190427237`。macOS 包 sidecar SHA-256 `65dad7f75346230423d3f6702f19f7fe456a50ecb48fdb598cebac86b7251b7d` 一致，ZIP 完整 81 项。GitNexus all-scope LOW/MEDIUM 输出有波动，保守记录 MEDIUM；compare-main 的 CRITICAL 是 PR 累计历史范围，WorkBenchPage >512 KiB 未入图，UNKNOWN 仍保留。报告：`docs/diagnostics/2026-11-16-p05/p05.63-drop-target-feedback.md`。 |

- 2026-11-16：按 docs/03 N.2 登记 P05.64 / feat-116 / LAY-10g 编辑器组标签溢出与 MRU 选择。固定 Code-OSS 1.145.0 `showEditorsInGroup` 行为为按目标组 MRU 列表切换已有编辑器；范围明确排除全局 Quick Access/fuzzy/Ctrl+Tab 和拖出窗口。GitNexus 对 `workbench_page.dart` 私有方法为 UNKNOWN（文件超 512 KiB），源码检索确认标签栏构造、MRU/focus/session 更新与 overflow 选择调用边。范围/验收：`docs/diagnostics/2026-11-16-p05/p05.64-group-editor-overflow-mru.md`。

## P05.64 LAY-10g 编辑器组标签溢出与 MRU 选择（2026-11-16）

- 实现每个多文档编辑器组自己的 overflow 列表，按组内 MRU 排序，展示路径消歧标签和 dirty/sticky/current 状态；single/none 标签显示模式仍可选择已有文档。选择从未聚焦的组时提交当前输入组合、激活目标组/文档、更新 MRU/命令上下文/session、恢复焦点并揭示活动标签；取消不更改组内活动文档。
- 保留 `editor.verifyIntegrity`，多文档组通过同一紧凑 overflow 菜单访问，以维持既有工具栏宽度。PopupMenuButton 使用 compact density 并移除误施加到菜单本身的按钮宽度约束，保持 tab geometry 与菜单锚点命中。定向回归 57/57 通过。
- policy/widget 新测共 5 项；完整 `bash init.sh` 全绿：Rust workspace tests、Clippy、core build、Flutter 1324/1324。独立 `cargo fmt --check`、`flutter analyze` 0 issues、Harness validator 100/100 全绿。
- Hosted closeout：PR CI `43794320814` 四项全绿；Platform Availability `43794316315` Linux/Windows/macOS 三平台全绿。包 artifacts Linux/Windows/macOS `14193972371` / `14193678983` / `14194524746`；Linux/Windows native DnD 通过；macOS DnD artifact `14195185944` 因 pointer route false 明确 skip。macOS ZIP SHA-256 `8ae0e37c3f149af3de11f8aaf83db702be2bf2bc2b21f792c471872374f0a4ff` 与 sidecar 一致，81 项 ZIP 完整；native-titlebar Quit Accessibility 探针成功。
- GitNexus 1024 KiB 索引让 852 KB WorkbenchPage 可分析：`_buildTabStrip` LOW/3 upstream、overflow activation LOW/4；`_noteActiveDocument` 仍 UNKNOWN，调用点源码已核对。`_WorkbenchPageState` class-level impact CRITICAL（206 symbols/79 processes/20 modules），all-scope CRITICAL（9 files/10–17 symbols；进程计数重跑为 61–305）；该单体 class 扩展是保留的结构性风险。Compare main CRITICAL（286 files/586–1170 symbols/169–309 processes）是 PR 累积 diff；跨语言链接与 flow truncation 限制已记入报告。
- 完整范围、证据与限制：`docs/diagnostics/2026-11-16-p05/p05.64-group-editor-overflow-mru.md`。feat-116 已 done；P05 与 PR #3 仍保持 in-progress / OPEN-DRAFT。


## P05.66 / feat-118 / LAY-12b1 辅助编辑器窗口置顶开关（2026-11-16）

- 本 slice 已完成 auxiliary editor title-row always-on-top UI；状态经原生 API 读取，切换成功后更新，失败保留旧状态并用 live region 播报。新测覆盖状态异步更新、开/关/失败、读取失败，以及含 CRLF/emoji 的 Rust 全文、输入镜像、dirty 与 payload 不变。
- 固定 Code-OSS 1.145.0 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 与 window_manager 0.5.2；明确排除 compact、组/焦点同步、移回主窗、跨窗拖拽、层级持久化和 palette command IDs。
- 本地：focused always-on-top 3/3，辅助窗口测试 7/7，`bash init.sh` Flutter 1339/1339 且 Rust tests/Clippy/core build 全绿，`cargo fmt --check`、`flutter analyze` 0、Harness 100/100、diff check 通过。日志：`docs/diagnostics/2026-11-16-p05/p05.66-init.log` 与 `p05.66-auxiliary-window-tests.log`。
- Hosted closeout：PR CI `43830753979` 四项成功；Platform Availability `43830744187` Linux/Windows/macOS 三平台成功。Artifacts `14208363679` / `14208024361` / `14209833192`；macOS ZIP SHA-256 `3dfb70eccf9fd3e3f5d0028f5d7e03fc454ba32998b8a543dcea47efbc4b4e6d` 与 sidecar 一致，`unzip -tq` 81 项通过。macOS native DnD artifact `14210336955` 因 runner pointer route unavailable 明确 skip，native Quit 成功（startup diagnostics `14209304237`）。`desktop_multi_window` invalid-engine warning 与 P05.65 上次成功 run 一致，作为非阻塞重复观察；OS always-on-top 原生层级仍未验证。
- GitNexus 保留 AuxiliaryEditorApp 曾报告的 CRITICAL，重复查询从 CRITICAL 到 LOW 波动；新方法与 initState/build 为 UNKNOWN，源码调用已核对。完整范围/影响/证据：`docs/diagnostics/2026-11-16-p05/p05.66-auxiliary-window-always-on-top-scope.md`。feat-118 done；P05 / feat-027 仍 in-progress，PR #3 保持 OPEN/DRAFT。

## P05.65 / feat-117 / LAY-10h 标签拖出主窗口创建辅助窗口（2026-11-16）

- 依 docs/03 继续 LAY-10 尚余的 tab tear-out；复用已完成的 P05.49 / LAY-12a 辅助窗口基础设施与 payload 路径。范围限于拖动标签并在主窗口边界外释放时创建一个新辅助窗并移动源视图；创建失败保留源文档，组内有效 drop 或窗口内未命中 drop 不创建。已有辅助窗间转移、copy、compact/pin-top、焦点/组同步及完整 LAY-12b 排除。
- 固定 Code-OSS 1.145.0 commit `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，上游拖出行为及已有 Alula 近似实现/偏差见 `docs/diagnostics/2026-11-16-p05/p05.65-editor-tab-tear-out-scope.md`。
- 实现：`EditorTabTearOutPolicy` 比较 `window_manager.getBounds()` 与 `screen_retriever.getCursorScreenPoint()`；只对 `details.wasAccepted == false` 且指针确在原生窗口矩形外的释放调用既有 `_moveEditorToNewWindow(group, doc)`。插件查询失败/几何无效和新窗创建失败均保留源视图；成功路径沿用 payload、flush 和 session 保存。`screen_retriever` macOS 副屏纵向排列的 Y 原点与 window_manager 不同，加入 `getAllDisplays` 几何校正。Wayland 不提供全局窗口坐标，检测到 Wayland 时禁用自动 tear-out，避免错判；生成的多平台 registrant 同步包含依赖插件。
- 新增 `editor_tab_tear_out_test.dart` 12 项（Linux X11/Wayland 能力、几何/DPR/负坐标/macOS 下方副屏 + widget：dirty payload、只建一次、窗口内已接收/未接收、create 失败、pointer 未知），focused 12/12 通过。`cargo fmt --check`、`bash init.sh`（Rust workspace tests、Clippy `-D warnings`、core build、Flutter 1336/1336）、`flutter analyze` 0 issues、Harness validator 100/100、`git diff --check` 全通过。大文件 `workbench_page.dart` 保持 43 行局部 diff，未用写入式 formatter 重排。
- 2026-11-16：P05.65 / feat-117 / LAY-10h 标签拖出主窗口创建辅助窗口完成。产品提交 `f4f95d7` 与 macOS hosted test selector 修复 `831c5c5` 已推送；本地 N.2 全绿（focused tear-out 12/12、完整 `bash init.sh` Flutter 1336/1336、Rust tests/Clippy/core build、cargo fmt、analyze 0、Harness 100/100、diff check）。首轮 Platform Availability `43808260927` 暴露 workspace edit 测试依赖不存在的 tab-2；改按 Cargo.toml/main.rs 可见标签后 PR CI `43814360627` 四项全绿。Platform Availability `43814354795` attempt 1 的 macOS Flutter 1336/1336 和 Release 构建通过，但 ordinary launch-stop smoke 与 native-titlebar Quit 失败；attempt 2 两项成功并完成三平台 package。Artifacts Linux/Windows/macOS `14202041981` / `14202401615` / `14205627497`；macOS ZIP SHA-256 `cfd8fc3976f8aacea8435a4c76658ee49f5191929a78c243470c09d7d5733f3e` 与 sidecar 一致、81 项完整；startup/Quit diagnostics `14205681919`。macOS native DnD artifact `14205611876` 因 `CGEventPostToPid pointer route: false` 明确 skip，不计为原生拖放或标签 tear-out 通过。GitNexus风险与UNKNOWN保留在范围报告；PR #3 仍OPEN/DRAFT。下一项依 docs/03 从 LAY-12b 拆分子 slice 后单独登记，P05总体保持in-progress。

- 2026-11-08：P05.39 / feat-091 / LAY-09b 本地实现完成：sticky 标签按组形成连续前缀，Pin 清除 preview、Unpin 移到首个普通标签；状态经 session journal 恢复并随 split/move 携带。右键菜单和 Semantics custom action 提供 Pin/Unpin，加入 Pin/Unpin、Ctrl/Cmd+W、Close All 与 Close All Groups 命令。新增 widget 测试覆盖预览转固定、排序、恢复、MRU 键盘关闭、显式关闭、批量关闭、split/move；键位测试覆盖 Linux/Windows/macOS。完整 `bash init.sh` 全绿：Rust 71+54、Clippy、build_core、Flutter 1,188/1,188；`cargo fmt --all -- --check`、`flutter analyze` 0 issues 已通过。当前等提交后的 PR CI 与 Linux/Windows/macOS Intel x64 平台证据；P05.39 保持 in-progress 直至 hosted checks 完成。编辑前风险和全范围：`docs/diagnostics/2026-11-08-p05/p05.39-sticky-editors-scope.md`。

- 2026-11-08：P05.38 / feat-090 / LAY-09a 完成。产品提交 `03cbd9e` 与 macOS Quit 验证修复 `60c7078` 已推 PR #3。Explorer 预览替换/固定、斜体、dirty 保护、组隔离、session 恢复及 split/move 携带通过本地 DoD。完整 `bash init.sh` Rust 71+54、Clippy、build_core、Flutter 1,185/1,185，以及 cargo fmt、analyze 0、Harness 100/100 全通过。最终 PR CI `42453315726` 全绿；Platform Availability `42453311903` Linux、Windows、macOS Intel x64 build/launch/clipboard/native Quit/package 全通过。macOS ZIP `13607606033` SHA-256 `3b071a67e6a0fd305041d31f63b7cba69e81121c8c40d916cdd4ff20f9e1152a` 匹配 sidecar 且 unzip 完整；macOS DnD 因 hosted pointer route unavailable 明确 skip；原生 Quit 日志显示激活后菜单退出成功，无 crash report。Linux/Windows DnD move/copy/external text 通过。GitNexus 保留 `_updateDirty` CRITICAL 与图谱覆盖限制。详情见 `docs/diagnostics/2026-11-08-p05/p05.38-explorer-preview-editor-scope.md`。P05/feat-027 继续 in-progress。

- 2026-11-08：P05.35 / feat-087 / LAY-08f 完成，产品提交 `812a755`。默认保留 18 px close-action slot；accessible session toggle 关闭后 clean inactive tabs 紧凑显示，active/dirty 与焦点/悬停 action 行为、左右 action、所有尺寸/换行/关闭显隐、文档状态和 session 恢复均覆盖。Focused tab suites 14/14；完整 `bash init.sh` Rust 71+54、Clippy、build_core、Flutter 1,168/1,168；fmt、analyze 0、Harness 100/100、JSON/diff 全通过。PR CI `42430812448` 全四 job 成功；Platform Availability `42430806927` Linux/Windows/macOS Intel x64 全成功。Packages `13597413199` / `13598080336` / `13598288795`; macOS SHA-256 `47e02be1221bf2ff0046ed840d02e1d8dbcbf97e9df0e136efd5e718c69aa757` 匹配 sidecar、76 项 ZIP 完整；Linux/Windows native DnD artifacts `13597711414` / `13597239700` 验证 move/copy/external text（23/13 pointer events），macOS artifact `13598009484` 因 hosted pointer route unavailable 明确 skip；native Quit/startup artifact `13598109269`。GitNexus CRITICAL/UNKNOWN 限制与完整证据：`docs/diagnostics/2026-11-08-p05/p05.35-editor-tab-action-reserve-space-scope.md`。

- 2026-11-08：P05.37 / feat-089 / LAY-08h 完成，产品提交 `477dbe2`、license 打包修正 `c5da368`。Seti special filename/compound extension/language-id/generic 映射、22 px decorative slot、tab fit/shrink/fixed/wrap、active-tab reveal、semantics/pointer routing 保持；MIT notice、TTF、JSON 均进入 app assets。Focused policy/asset 6/6；`bash init.sh` Rust 71+54、Clippy、build_core、Flutter 1,183/1,183；cargo fmt、Flutter analyze 0、Harness 100/100、JSON/diff 全过。PR CI `42444192270` 全绿；Platform Availability `42444188669` Linux/Windows/macOS Intel x64 全绿。Packages `13602544652` / `13603216469` / `13604350150`；macOS ZIP SHA-256 `43271ac8e4564ffad3fbb8db1a0c2bc545d0e50b6e8ada93e7230bc268cc4476` 匹配 sidecar且 ZIP 完整；Linux/Windows DnD `13602748806` / `13603570073` move/copy/external text 通过（21/12 pointer events），macOS DnD `13603288418` 因 input route unavailable 明确 skip；macOS native Quit/startup artifact `13603662609`。GitNexus all-scope/compare 不稳定风险与完整范围见 `docs/diagnostics/2026-11-08-p05/p05.37-editor-tab-file-icons-scope.md`。P05/feat-027 继续 in-progress。

- 2026-11-08：P05.36 / feat-088 / LAY-08g 完成，产品提交 `3cb8381`。同组 basename 冲突会显示最短唯一路径后缀，且 tooltip、语义、宽度和拖动预览使用同一标签；唯一名、其它组及 pathless/untitled 不误改。Focused tab suites 23/23；完整 `bash init.sh` Rust 71+54、Clippy、build_core、Flutter 1,177/1,177；fmt、analyze 0、Harness 100/100、JSON/diff 全通过。PR CI `42436462682` 与 Platform Availability `42436457807` 的 Linux/Windows/macOS Intel x64 jobs 均通过。Packages `13600355207` / `13599483291` / `13600113065`；macOS ZIP SHA-256 `01ec5ac37cb26d168cb3648e9066d824af612a23a97732823dea3f6e8ac286d2` 匹配 sidecar 且 ZIP 完整。Linux/Windows DnD artifacts `13599424662` / `13599816834` 通过 move/copy/external text；macOS artifact `13600073105` 明确记录 pointer route unavailable 并跳过实际交互。macOS native Quit/startup artifact `13600172773`。GitNexus 更新和全部证据见 `docs/diagnostics/2026-11-08-p05/p05.36-editor-tab-path-disambiguation-scope.md`。

- 2026-11-08：P05.33 / feat-085 / LAY-08d 完成：关闭操作位置 left/right（默认 right）、可访问菜单、跨组即时更新与 session 恢复；左侧遵循 Code-OSS edge padding 与 fixed 80 px 下限。Focused 3/3、size/mode/wrap 9/9；完整本地 `init.sh` Rust 71+54、Clippy、build_core、Flutter 1,166/1,166；cargo fmt、Flutter analyze 0、Harness 100/100 通过。产品 `cd2f99c` 与 CI 修复 `a7e584f` 已推送；PR CI `42417701437`、Platform Availability `42417696120` 全绿。三平台 build/test/launch/package 通过；Linux/Windows native DnD move/copy/external text 通过（23/13 Flutter pointer events），macOS native DnD 因 hosted pointer route unavailable 明确 skip。macOS ZIP SHA-256 `4a1325b9a8f8e9726ca1d5d823dda0b4170be18c8c5de037f16df829b5cbc49e` 匹配 sidecar，76 项完整性通过；Quit 日志确认 Release 路径/PID 和正常 Accessibility 退出。首次 macOS Quit 探测失败及修正、GitNexus CRITICAL/UNKNOWN 限制：`docs/diagnostics/2026-11-08-p05/p05.33-editor-tab-action-location-scope.md`。P05/feat-027 仍 in-progress。
- 2026-11-08：P05.34 / feat-086 / LAY-08e 完成，产品提交 `6f56ef3`。本地完整 DoD 通过：focused/action-location/mode/sizing/wrap 13/13，`init.sh` Rust 71+54、Clippy、build_core、Flutter 1,167/1,167，cargo fmt、Flutter analyze 0、Harness 100/100、JSON/diff。PR CI `42425373336` 四 job 全绿；Platform Availability `42425368677` Linux/Windows/macOS Intel x64 全绿，耗时 3.5/9.6/19.6 分钟。包 artifacts `13594648388` / `13595119663` / `13595558898`；macOS ZIP SHA-256 `490560d410e5e4ea8e73641ab71bc84bc6469263a3ac0c94b834281582b20273` 匹配 sidecar，`unzip -tq` 通过且 76 项。Linux/Windows 原生 DnD artifacts `13595162235` / `13595184226` 通过 move/copy/external text（19/14 pointer events）；macOS DnD artifact `13595384708` 因 hosted pointer route unavailable 明确 skip。macOS startup/native Quit artifact `13595354985` 记录 Release bundle 与 Accessibility Quit 成功。保留 GitNexus CRITICAL/UNKNOWN 图谱限制；完整范围、影响及证据：`docs/diagnostics/2026-11-08-p05/p05.34-editor-tab-close-action-visibility-scope.md`。P05 保持 in-progress，下一项须单独登记。
- 2026-11-08：P05.32 / feat-084 / LAY-08c 完成，产品提交 `59f1880`。fit 内容宽度/横向滚动、shrink 等宽且最小 80 px、fixed 等宽 50–160 px、悬停关闭宽度稳定；View > Appearance 模式菜单支持可访问 checked 状态、所有组即时更新与 session journal 恢复。Focused sizing/mode/wrap tests 9/9；完整 `FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter RUST_TEST_THREADS=1 bash init.sh` EXIT=0（Rust 71+54、Clippy、build_core、Flutter 1,163/1,163）；cargo fmt、Flutter analyze 0、Harness 100/100、JSON/diff 全通过。PR CI `42410236245` 四 job 全通过；Platform Availability `42410233784` Linux/Windows/macOS Intel x64 build/test/launch/package 全通过。Packages `13589046891` / `13589517096` / `13589962995`；macOS SHA-256 与 sidecar 一致，76 项 ZIP 检查通过。Linux/Windows native DnD artifacts `13589606117` / `13589606754` 通过 move/copy/external text（18/13 pointer events）；macOS artifact `13589839009` 因 hosted pointer route unavailable 明确 skip；native Quit/startup artifact `13590311119` 记录正常退出与非致命 frame-time clamp warning。GitNexus 在 512 KiB 上限下仍跳过 `workbench_page.dart`，方法影响 UNKNOWN；文本核实与剩余风险见 `docs/diagnostics/2026-11-08-p05/p05.32-editor-tab-sizing-scope.md`。P05/feat-027 继续 in-progress。

- 2026-11-08：P05.30 / feat-082 / LAY-08a 完成。产品提交 `569f15c`；本地完整 DoD 已通过。产品 PR CI `42386329936` 四 job 全绿，关闭证据提交 `c8c8d61` 的 PR CI `42389616967` 也全绿；Platform Availability `42386324811` Linux/Windows/macOS Intel x64 build/test/launch/package 全通过。平台包 artifacts Linux/Windows/macOS `13580315004` / `13579907735` / `13580179917`；macOS ZIP SHA-256 `e778097b939908ff4b8a99d42aa79be7e53a54b96d8749787b95b9208de0067e` 与 sidecar 匹配，`unzip -tq` 通过。Linux/Windows 原生 DnD `13579353302` / `13580156506` 通过；macOS hosted DnD `13580337352` 因 pointer route unavailable 明确 skip；native Quit/startup artifact `13580209690` 检查通过。P05.30 范围与 GitNexus UNKNOWN 限制：`docs/diagnostics/2026-11-07-p05/p05.30-editor-tab-visibility-modes-scope.md`。P05/feat-027 继续 in-progress。
- 2026-11-08：P05.31 / feat-083 / LAY-08b `workbench.editor.wrapTabs` 完成于产品提交 `80aab55`，macOS native Quit helper/timeout 修复提交 `6b3bc98`。Focused `editor_tab_wrap_test.dart` 1/1，完整本地 `init.sh` Rust 71+54、Clippy、build_core、Flutter 1,157/1,157，cargo fmt、Flutter analyze 0、Harness 100/100、JSON/diff 全通过。PR CI `42403241718` 四 job 全绿；Platform Availability `42403234488` Linux/Windows/macOS Intel x64 build/test/launch/native-titlebar Quit/package 全绿。包 artifacts Linux/Windows/macOS `13586810711` / `13586816217` / `13587572211`；macOS ZIP SHA-256 `e46f2d0a47910ca32c95c262641c0de644bdd3de1035ba707c8a037e11e825da` 匹配 sidecar，76 项完整性通过。Linux/Windows DnD `13586153587` / `13586054554` 通过；macOS DnD `13587696038` 因 pointer route unavailable 明确 skip；Quit/startup artifact `13587646786` 验证了可访问 Quit 项与正常退出。一次失败尝试与限时 System Events fallback 修复、GitNexus 图谱噪声见 `docs/diagnostics/2026-11-08-p05/p05.31-editor-tab-wrap-scope.md`。P05/feat-027 继续 in-progress。

- 2026-11-07：登记提交 `690b4a1` 已推送，PR CI `42382820769` 四 job 全通过。P05.30 / feat-082 / LAY-08a 实现 multiple/single/none 三态、默认 multiple、View > Appearance 可访问互斥菜单、所有组即时更新与 session 恢复，保留布局树及 Rust 编辑器状态；wrap/multirow、大小、关闭按钮、图标和路径消歧仍拆为后续项。固定上游核对及编辑前 GitNexus UNKNOWN（`workbench_page.dart` 超 512 KiB 未入索引）记录在 `docs/diagnostics/2026-11-07-p05/p05.30-editor-tab-visibility-modes-scope.md`。本地 focused 2/2，`bash init.sh` Rust 71+54、Clippy、build_core、Flutter 1,156/1,156 全通过；cargo fmt、Flutter analyze (0)、JSON/diff 检查全过。产品 PR CI 已在 2026-11-08 完成并登记于上方。
- 2026-11-07：P05.30 本地实现完成：默认 multiple；View > Appearance 的互斥可访问菜单切换 multiple/single/none，并对所有 editor groups 即时生效；状态写入 session journal、不改 layout JSON。Focused test 2/2 覆盖默认/非法值、无文档、多文档、split groups、checked 语义、Rust 编辑器 State/input window/focus/selection/scroll identity 和 session 重启恢复。完整 `bash init.sh` 通过（Rust workspace 71+54、Clippy、build_core、Flutter 1,156/1,156）；`cargo fmt --check`、`flutter analyze` 0 issues、JSON/diff 检查通过。本地实现及 GitNexus 限制见 `docs/diagnostics/2026-11-07-p05/p05.30-editor-tab-visibility-modes-scope.md`。

- 2026-11-07：登记 P05.29 / feat-081 / LAY-07b：将活动编辑器视图按 Left/Right/Up/Down 移到相邻组；无目标时按方向创建组，目标获焦；保留原 view identity、输入/选择/滚动和共享 Rust 文档状态，处理空源组与已有同文档目标。仅覆盖活动编辑器；复制、组内 tab 重排、多选和拖放另列。固定 Code-OSS 1.145.0 源码确认方向目标缺失时 `addGroup`、之后 `moveEditors` 并聚焦目标；GitNexus `WorkbenchLayout` MEDIUM/exact，`WbSplit`/`WbLeaf` CRITICAL/lower-bound，`splitRegion`/`removeRegion` 方法限定结果 UNKNOWN（源检索确认生产调用），`OpenDoc` UNKNOWN（大文件未入图，源检索核实视图生命周期）。query 的流程结果与编辑器组移动无关。范围与验收：`docs/diagnostics/2026-11-07-p05/p05.29-editor-group-directional-move-scope.md`。
- 2026-11-07：P05.29 本地实现完成：注册四方向 moveEditorTo*Group，按布局方向最近邻选组，无邻组时新建；迁移同一 OpenDoc、GlobalKey 输入控件、FocusNode 和滚动控制器，保留源组其他 tab；目标有同文档时聚焦已有 view 并释放源 view；空源组清理并折叠。覆盖 no-active、四方向新建/已有、三组嵌套邻接、同文档去重、root 直接子删除、JSON round-trip 以及 view/input/focus/scroll/State identity。完整 `bash init.sh` Rust 71+54、Clippy、build_core、Flutter 1,154/1,154 通过；`cargo fmt --check`、`flutter analyze` 0 issues、Harness 100/100、JSON/diff 检查均通过。GitNexus 刷新至 `c03452a`：WorkbenchLayout MEDIUM exact 13/12；WbSplit CRITICAL lower-bound 224/17；WbLeaf CRITICAL lower-bound 251/18（两者各 149 process hits、20 modules）；限定 Method 的 splitRegion/removeRegion 为 UNKNOWN，源代码已核实；产品提交前重复 all-scope 扫描为 9 files/3–8 symbols/227–311 process hits CRITICAL；compare-to-main 为 132 files/251–273 symbols/395 process hits CRITICAL。两者映射噪声与 workbench_page.dart 索引缺口已写入范围报告；产品 PR CI 与平台 hosted 验收待提交后补录。详情：`docs/diagnostics/2026-11-07-p05/p05.29-editor-group-directional-move-scope.md`。
- 2026-11-07：P05.29 / feat-081 / LAY-07b 完成；产品提交 `6516479` 加 macOS hosted Quit 时序修正 `2549e9b` 已推送。最终 PR CI `42378205009` 四项全绿；Platform Availability `42378201537` Linux/Windows/macOS Intel x64 全通过。Packages Linux/Windows/macOS `13576811004` / `13576508596` / `13577516376`；macOS ZIP digest `7dee735a024f605c9b2e506eb15b53d06ded935630b1219b7e78a2353965ed43` 匹配 sidecar、`unzip -tq` 通过；native Quit/startup artifact `13576849734` 验证通过；macOS DnD `13577775515` 因 hosted pointer route unavailable 明确 skip。PR 中先前 macOS Quit 检查两次受 AX/menu 时序影响失败，修正后完整 lane 通过；未发现 crash report，不据此称历史崩溃已修复。GitNexus 工作流文件无索引符号，all-scope “无 overlap”不视为 clean；compare-to-main CRITICAL 及 Swift helper 错连/UNKNOWN 保留。详情：`docs/diagnostics/2026-11-07-p05/p05.29-editor-group-directional-move-scope.md`。
- 2026-11-07：P05.28 / feat-080 / LAY-07a 完成，产品提交 `1dd2997`。四向编辑器组拆分命令、`editor.split` Right alias、活动文档复制到独立视图、嵌套布局与 root JSON round-trip/remount 已实现；focused suites 15/15，完整本地 `init.sh` Rust 71+54、Clippy、build_core、Flutter 1,152/1,152，cargo fmt、app Flutter analyze 0、Harness 100/100、JSON/diff 全过。PR CI `42369664624` 四个 job 全绿；Platform Availability `42369661019` Linux/Windows/macOS Intel x64 build/test/launch/package 全绿。Packages `13572744842` / `13572917765` / `13574570286`；macOS ZIP SHA-256 `cd46ee2d2dc8e54c37c2b38bbbfe02f9a627a6683b51f4952899b3458691e6b7` 与 sidecar 一致，`unzip -tq` 通过。Linux/Windows 原生 move/copy/external-text DnD artifacts `13573063176` / `13572454644` 通过；macOS DnD `13574610174` 明确 skip（hosted pointer route unavailable），native Quit/startup `13573857175`。实现和 GitNexus CRITICAL/UNKNOWN 限制：`docs/diagnostics/2026-11-07-p05/p05.28-editor-group-directional-split-scope.md`。P05 保持 in-progress。

- 用户恢复总计划并要求新建分支、开 PR、完成 P05。P04 已通过 PR #2 合并到 `main`，merge commit `46084e9`；新分支 `codex/vscode-parity-p05` 从该基线创建。
- 2026-11-07：已登记 P05.25 / feat-077 / LAY-05d Panel maximize/restore。固定上游命令为 `workbench.action.toggleMaximizedPanel`；最大化按 VS Code 作为内存态，不改布局 JSON/split 树；面板隐藏时命令先显示再最大化。预检记录：`WorkbenchLayout` MEDIUM/exact 12，`WorkbenchGrid` UNKNOWN（`rg` 确认一个生产构造点），`workbench_page.dart` 页面/Panel builder 未索引，`WbSplit` HIGH/lower-bound 23 与 build flow/dispatch 边界。保留 HIGH/UNKNOWN 风险，避免修改 split 拓扑。范围、边界、固定上游及验收计划：`docs/diagnostics/2026-11-07-p05/p05.25-panel-maximize-restore-scope.md`。该记录保留范围登记阶段的预检；当前实现与验收状态见下一条完成记录。P05/feat-027 仍保持 in-progress。
- 2026-11-07：P05.25 / feat-077 / LAY-05d 完成，产品提交 `c456374`，格式噪声清理 `1188cdf`。Panel 最大化命令、隐藏时显示、可访问标题区 action、瞬时状态及恢复保留树/编辑器状态已实现；focused tests 15/15。完整 `bash init.sh`：Rust 71+54、Clippy、build_core、Flutter 1,140/1,140；cargo fmt、Flutter analyze 0、Harness 100/100、JSON/diff 全通过。PR CI `42351275970`、Platform Availability `42351272135` 三平台全绿。Packages `13565473635` / `13565957319` / `13566890763`；macOS ZIP SHA-256 `478112e02c66f2295c5b00bdb0fd1beda567728342fa1c8bdc4e3270f1213ba7` 与 sidecar 一致、76 项检查通过。Linux/Windows DnD 全通过；macOS hosted DnD `13566920565` 因 pointer route unavailable 明确 skip；Windows 可见客户区/UIA/MSAA/close artifact `13565957319`，macOS native Quit/startup `13566750908`。完整证据与 GitNexus 限制：`docs/diagnostics/2026-11-07-p05/p05.25-panel-maximize-restore-scope.md`。P05/feat-027 仍保持 in-progress。
- 2026-11-07：P05.26 / feat-078 / LAY-05e 完成，产品提交 `71b2a03`。Panel 300px 宽/77px 高方向下限、递归最小值、权重保留、旧默认值迁移和不足视口压缩均实现。Focused tests 44/44；完整 `bash init.sh` Rust 71+54、Clippy、build_core、Flutter 1,145/1,145；cargo fmt、Flutter analyze 0、Harness 100/100、JSON/diff 全通过。PR CI `42356533251` 全绿；Platform Availability `42356528682` attempt 2 的 Linux/Windows/macOS Intel x64 build/test/launch/package 全绿。Artifacts `13567643420` / `13567409444` / `13569481669`；macOS ZIP SHA-256 `982a268a7f81c209686751b4829c76509d5d25670654763b7bcfbc62dc9cee12` 匹配 sidecar、76 entries 完整；Linux/Windows DnD `13567382776` / `13567938375` 通过，macOS DnD `13569167779` 因 hosted pointer route unavailable 明确 skip；native Quit/startup `13568644648`。Platform attempt 1 的既有 regex preserve-case test 曾单项失败，定向本地重跑与 attempt 2 全量通过，根因未确认。证据及 HIGH/UNKNOWN 图谱限制：`docs/diagnostics/2026-11-07-p05/p05.26-panel-minimum-size-scope.md`。P05/feat-027 继续 in-progress。
- 2026-11-07：登记 P05.27 / feat-079 / LAY-06b：为现有 WorkbenchGrid sash 增加双击复位，将两侧相邻弹性节点在最小尺寸约束内尽量平分合计尺寸，保留其它兄弟及布局 JSON 比例；不扩展 Panel/Side Bar 拖放、snap 或折叠策略。固定 Code-OSS `Sash.onDidReset` → `SplitView/GridView` → `ViewPaneContainer.onDidSashReset` 作为语义来源。预检 `WbSplit` CRITICAL/lower-bound（92 nodes/71 flows/20 modules、2 dispatch boundaries）、`_Divider` CRITICAL/exact（50 nodes/25 flows/6 modules）、`WorkbenchLayout` MEDIUM/exact（13 nodes/12 importers）；`dragDivider` 与 `applyDrag` 为 UNKNOWN，源码搜索确认生产链与 model tests，保留所有图谱风险。范围与预检见 `docs/diagnostics/2026-11-07-p05/p05.27-sash-double-click-reset-scope.md`。登记提交后再改产品代码；P05 仍 in-progress。
- 2026-11-07：P05.27 / feat-079 / LAY-06b 完成，产品提交 `880ebec` 已推送至 draft PR #3。模型按相邻节点当前合计可用像素和递归最小值平分，固定/折叠节点不改权重，其它兄弟尺寸保留；raw pointer 双击识别继续沿用原拖动手势。Focused 49/49；完整 `bash init.sh` Rust 71+54、Clippy、build_core、Flutter 1,150/1,150，cargo fmt、Flutter analyze 0、Harness 100/100、JSON/diff 全通过。产品 GitNexus all-scope 6 files/7 symbols/30 process hits CRITICAL，compare-to-main 127/168/260 CRITICAL；文档证据扫描的 CRITICAL、误映射与图谱覆盖缺口如实保留在范围报告。PR CI `42362871885` 全绿；Platform Availability `42362866427` Linux/Windows/macOS Intel x64 全绿，Windows P03.7 交互与 Linux/Windows 原生 DnD 通过，macOS hosted DnD 因 pointer route unavailable 明确 skip。Packages Linux/Windows/macOS `13571020067` / `13571275187` / `13570959133`；macOS ZIP SHA-256 `6d302c880d24a69b2842fa7a6b62e4764fd82449c16c224027a6e2d3c024e29c` 与 sidecar 匹配、unzip 完整；startup/native Quit artifact `13571213638`。P05 整体仍 in-progress，后续 LAY/CMD 矩阵项继续逐项推进。完整证据：`docs/diagnostics/2026-11-07-p05/p05.27-sash-double-click-reset-scope.md`。
- 2026-11-07：登记 P05.28 / feat-080 / LAY-07a：编辑器组按 Left/Right/Up/Down 拆分，复制活动文档并聚焦新组；保留默认 `editor.split` 到 Right，覆盖嵌套布局和 root JSON 往返。GitNexus 预检对 `_splitFocusedGroup` / `splitRegion` 为 UNKNOWN（页面超 512 KiB 且跨语言边未收录），`splitLeaf`、`WbSplit` 为 CRITICAL，`WorkbenchLayout` 为 MEDIUM；源码搜索确认生产调用，风险与 analyzer 截断明确记录。登记扫描 all-scope 为 4 files / 4 symbols / 0 processes LOW；compare-to-main 为累计分支 127 files / 118 symbols / 422 process hits CRITICAL，命中大量 createState/Build 映射，未降级风险。Harness 100/100，JSON 与 diff check 通过。范围、扫描和固定上游点：`docs/diagnostics/2026-11-07-p05/p05.28-editor-group-directional-split-scope.md`。登记阶段只改计划、状态与证据文件；产品实现随后按范围推进。
- 2026-11-07：P05.28 / feat-080 本地实现完成。四方向拆分及 `editor.split`→Right 映射、新组活动文档复制和焦点更新已实现；`splitLeaf(insertBefore)` 保持现有 root JSON schema。Directional/model/multi-view/widget focused suites 15/15；完整 `init.sh` Rust 71+54、Clippy、build_core、Flutter 1,152/1,152；cargo fmt、app Flutter analyze 0、Harness 100/100、JSON/diff 全通过。产品提交、PR CI 与 Linux/Windows/macOS x64 hosted package/platform 证据待补齐；状态保持 in-progress。实现和 GitNexus refreshed-impact 限制见 `docs/diagnostics/2026-11-07-p05/p05.28-editor-group-directional-split-scope.md`。
- 2026-11-07：登记 P05.18 / feat-070 / LAY-04a：次侧栏默认隐藏、空态、显隐命令与布局 JSON 迁移。编辑前 GitNexus `WbSplit` 为 CRITICAL/lower-bound（61 nodes、148 process hits、20 modules），`WorkbenchLayout` 为 UNKNOWN/0，`toggleRegion` 为 CRITICAL（56 nodes）；保留图谱不完整与大文件/跨语言缺口；登记阶段 all-scope 5 files / 4 doc symbols / 0 processes LOW，compare-to-main 96 files / 78 symbols / 414–418 processes CRITICAL。P05.18 产品提交 `b3d2a78`；本地完整 DoD 1,104/1,104、PR CI `42281213183` 与 Platform Availability `42281207384` 的 Linux/Windows/macOS x64 lanes 全通过。Packages `13535158520` / `13536590321` / `13537081275`；macOS ZIP SHA-256 `a4efe22b255ae5713e4a6bb4249c576244ee1c5677a47ef2be785fa98b206461` 与 sidecar 匹配且 unzip 检查通过。macOS hosted DnD 因 pointer route unavailable 明确 skip；startup diagnostics 留存 foreground warning；本地实机 GUI 验证仍待有设备时进行。详细范围与验收见 `docs/diagnostics/2026-11-07-p05/p05.18-secondary-sidebar-scope.md`。
- 2026-11-07：P05.19 / feat-071 / LAY-04b 完成。产品提交 `d44e364`，remount 回归提交 `077d234`：主侧栏 Left/Right 切换、Activity Bar 外缘随动、次侧栏反向布局、旧 JSON 默认 Left 与位置持久化；保留侧栏/编辑器组/Panel 树状态。Focused suites 6/6，完整 `bash init.sh` Rust 71+54、Clippy、build_core、Flutter 1,109/1,109，cargo fmt、Flutter analyze 0 issues 全绿。PR CI `42296299632` 四 job 通过；Platform Availability `42296292652` attempt 2 Linux/Windows/macOS Intel x64 全绿。Packages `13542566431` / `13542681784` / `13545142985`，macOS ZIP SHA-256 `7232ef2bb37c42a1cdc08443b4d987cd66fad69811aaccc43d60d06a32393cb1` sidecar 匹配、unzip 检查通过；Linux/Windows DnD smoke 通过，macOS hosted DnD `13546375113` 因 pointer route unavailable 明确 skip；native Quit/startup artifact `13545676609`。首轮 macOS package artifact finalize transient ETIMEDOUT 后经 attempt 2 复验通过。预编辑 GitNexus CRITICAL/UNKNOWN、截断和大文件/跨语言缺口及全验证证据见 `docs/diagnostics/2026-11-07-p05/p05.19-sidebar-position-scope.md` 与 `p05.19-sidebar-position-implementation.md`。P05 仍进行中，下一项按单特性注册流程处理。
- 2026-11-07：P05.20 / feat-072 / LAY-04c 完成。产品提交 `7576e3c`：双固定命令在 Primary/Secondary Side Bar 间移动四个内置视图并持久化位置/selection。Focused suites 6/6；完整 `bash init.sh` Rust 71+54、Clippy、build_core、Flutter 1,113/1,113；analyze/fmt 通过。CI helper fixes `ab815e2`, `e56e81e`, `e2a94dd`；PR CI `42325095582` 全绿。Platform Availability `42325090905` Linux/Windows/macOS Intel x64 全绿：macOS 全量 tests、clipboard、普通启动、直接 AX native Quit 和 package 成功。macOS DnD 明确 skip（host pointer route unavailable）；不作为本项 command-based movement 的验收项。Linux/Windows DnD artifacts `13555241582` / `13555246298`; macOS package `13555536496` SHA-256 `c8c66a5473cfacb966dd43f5845460e73c7c2e92673535a4765c9b08b52b0e5b` sidecar 匹配且 unzip 通过；native Quit evidence `13555029159`。P05.20 验收证据见 `docs/diagnostics/2026-11-07-p05/p05.20-sidebar-view-move-scope.md` 与 `p05.20-sidebar-view-move-implementation.md`。
- 2026-11-07：P05.21 / feat-073 / LAY-06a 完成，产品提交 `2eb5353`。Focused suites 9/9；完整 `bash init.sh` Rust 71+54、Clippy、build_core、Flutter 1,118/1,118；cargo fmt 与 Flutter analyze 0 issues。PR CI `42330219602` 与 Platform Availability `42330215622` 的 Linux/Windows/macOS Intel x64 lanes 通过。Packages `13557157023` / `13557556347` / `13557268378`；macOS DnD 因 hosted pointer route unavailable 明确 skip，native Quit/startup `13557636534`。详见 `docs/diagnostics/2026-11-07-p05/p05.21-reset-view-locations-scope.md`。
- 2026-11-07：P05.22 / feat-074 / LAY-05a 完成，产品提交 `78ebda0`。Top/Bottom 命令、Appearance 当前态及 root JSON 保存重挂均完成；focused 26/26，完整 `bash init.sh`、cargo fmt、Flutter analyze 全绿。PR CI `42336252273` 与 Platform Availability `42336247962` Linux/Windows/macOS Intel x64 lanes 全通过，packages `13560255249` / `13559801677` / `13560237125`。Linux/Windows DnD 通过，macOS hosted DnD 明确 skip；macOS ZIP SHA-256 与 sidecar 一致。证据见 `docs/diagnostics/2026-11-07-p05/p05.22-panel-position-top-bottom-scope.md`。
- 2026-11-07：P05.23 / feat-075 / LAY-05b 完成，产品 commit `b9a1b4b`：Panel Left/Right 命令、四向切换、JSON 保存/重挂、菜单当前态和布局子树/state 保留通过。Focused suites 27/27；完整 `bash init.sh` Rust 71+54、Clippy、build_core、Flutter 1,126/1,126；cargo fmt、Flutter analyze、Harness 100/100、JSON/diff 全绿。PR CI `42340702008` 四 job 全绿；Platform Availability `42340697752` Linux x64、Windows x64、macOS Intel x64 全绿。Packages Linux/Windows/macOS artifacts `13561543111` / `13561309118` / `13562435512`；macOS ZIP SHA-256 `e73c36ff01ecae7f551866a5906c12fa0eca2423448a44222ab11a32e39422c1` 与 sidecar 一致，76 个 ZIP entries 校验通过。Linux/Windows native DnD artifacts `13561715983` / `13561433885` 确认 move/copy/external-text drop；macOS artifact `13562470304` 明确 skip（hosted pointer route unavailable）。macOS native Quit/startup artifact `13561608842`，Quit 后 exit 0。全量证据与 GitNexus 覆盖限制见 `docs/diagnostics/2026-11-07-p05/p05.23-panel-position-left-right-scope.md`。
- 2026-11-07：P05.24 / feat-076 / LAY-05c 完成，产品提交 `66d2867`。四态 Panel alignment 命令、Appearance checked submenu、根 JSON 持久化、投影重排、区域 State/focus 保留、投影分割条权重回写通过。Focused suites 60/60；完整 `bash init.sh` 通过 Rust 71+54、Clippy、build_core、Flutter 1,133/1,133；`cargo fmt --check`、Flutter analyze 0 issues、Harness 100/100、JSON/diff checks 均通过。PR CI `42346270441` 四 job 全绿；Platform Availability `42346265567` Linux x64、Windows x64、macOS Intel x64 build/test/launch/package 全绿。Packages `13563747335` / `13563878275` / `13564202569`；macOS ZIP SHA-256 `08d70b5f79b0ba19845180781c452ffface11f370a1a8b57ce25b5172f262c4b` 匹配 sidecar 且 76 entries 完整。Linux/Windows DnD artifacts `13563713521` / `13564265224` 通过；macOS DnD artifact `13564985209` 明确 skip（hosted pointer route unavailable）；macOS native Quit/startup artifact `13564990249`。编辑前 GitNexus `WbSplit` HIGH/lower-bound (21)、`WbNode` HIGH (25)、`WorkbenchLayout` MEDIUM (11)、`LayoutStore` LOW (1) 与 UNKNOWN/大文件/跨语言/flows 缺口仍保留。post-edit all-scope MEDIUM 11 files/24 symbols/3 flows；compare-to-main CRITICAL 119 files/397 symbols/26 flows（累计 P05 分支，重复符号计数有波动）。完整本地/hosted evidence 与 GitNexus 限制见 `docs/diagnostics/2026-11-07-p05/p05.24-panel-alignment-scope.md`。P05 与 LAY-05 仍开放，下一切片尚未登记。
- 2026-11-07：P05.17 / feat-069 / LAY-03h Accounts/Manage 完成，产品提交 `247879a`。Side/Top/Bottom 全局动作区、Accounts 空 provider 状态与显隐/JSON 持久化、Manage 已注册命令入口均通过；Focused suites 50/50，完整 `bash init.sh` Rust/Clippy/build_core 与 Flutter 1,096/1,096 全绿，cargo fmt 和 Flutter analyze 0 issues。PR CI `42269272957` 四 job 全绿；Platform Availability `42269263469` Linux/Windows/macOS Intel x64 lanes 全绿，含 clipboard、原生 DnD、Windows accessibility/lifecycle、macOS Quit 与包检查。Packages `13529305581` / `13528569171` / `13532686496`，macOS ZIP SHA `9ed879ec238dfdf75fcbe5798a3babb772951e14464ff495d1225f82a3ec2e4c` 与 sidecar 一致且 unzip 通过；DnD diagnostics `13528102955` / `13529032663` / `13533171235`，macOS startup diagnostics `13531896813`。Windows 客户区截图已检查。范围、边界与 GitNexus 风险见 `docs/diagnostics/2026-11-07-p05/p05.17-accounts-manage-scope.md`。Hosted x64 不等于本地设备验收；Accounts auth 留 P13，Profile 留 P07。P05 与余下 LAY/CMD 仍开放，下一项先按唯一状态权威登记再实现。
- 2026-11-07：P05.15 证据提交 `813c2f8` 已推送，PR CI `42253151367` 四项全绿。P05.16 / feat-068 / LAY-03g 已登记：为现有视图项实现 number/icon/progress badge、逐视图 Show/Hide Badge 和根布局 JSON 持久化，不伪造缺失的 provider 数据；Accounts/Manage 全局动作栏另立下一子项。登记 docs-only GitNexus 重复扫描的 all-scope 在 5 files / 无重叠符号与 5 files / 1 symbol / 410 processes CRITICAL 间波动；compare-to-main 在累计 92 files / 39–42 symbols / 410–417 processes CRITICAL 间波动。图谱噪声说明见 `docs/diagnostics/2026-11-07-p05/p05.16-activity-bar-badge-scope.md`。
- 2026-11-07：P05.16 / feat-068 / LAY-03g 完成，产品 commit `1e392ec`。四项既有 Activity Bar view 支持 provider number/icon/progress badge、可访问说明、逐视图 Hide/Show Badge 与根布局 JSON 保存/重挂载；无真实 provider 时保持无徽章。Focused suites 43/43、Flutter analyze 0 issues、完整 `bash init.sh`（Rust workspace、Clippy、build_core、Flutter 1,089/1,089）、cargo fmt 与 JSON/diff 检查通过。PR CI `42260398932` 四项全绿；Platform Availability `42260392232` Linux/Windows/macOS Intel x64 lanes 全绿。平台 artifacts `13524223608` / `13525266755` / `13526462716`；macOS ZIP SHA-256 `3d401295790f8b769b3fe6f4996b647fa9f34ef17fd0b7b2a697414472e54ce6` 匹配 sidecar，`unzip -t` 通过。Linux/Windows DnD artifacts `13525465930` / `13523799856` 成功；macOS DnD `13527091011` 因 hosted pointer route unavailable 明确 skip。原生 Quit/startup artifact `13526432902`。GitNexus broad CRITICAL 与图谱覆盖/映射限制保留。完整本地与 hosted evidence：`docs/diagnostics/2026-11-07-p05/p05.16-activity-bar-badge-scope.md`。P05/LAY-03 仍开放，下一项单独登记 Accounts/Manage。
- 2026-11-06：P05.10 / feat-062 / LAY-03a 完成：产品提交 `570bec2` 与边界修正 `df530b2`；Activity Bar 独立测试 3/3、完整 `init.sh` Flutter 1,055/1,055、Rust/Clippy/build_core、cargo fmt、Flutter analyze 0、Harness 100/100 通过。PR CI `42166343434` 四 job 全绿；Platform Availability `42166338201` Linux/Windows/macOS Intel x64 全绿。Linux/Windows DnD 通过，macOS hosted pointer route 明确 skip。三个包 artifacts `13480050460` / `13478814930` / `13480535582`，macOS ZIP SHA-256 `c3ccee5020e51410b3c32a74782f41eb2be408b16dd05239fde1d26bec0f5354` 匹配 sidecar 且 unzip 完整；macOS System Events native Quit 通过。完整实现、图谱风险和 hosted evidence 在 `docs/diagnostics/2026-11-06-p05/p05.10-activity-bar-keyboard-scope.md`。P05/LAY-03 继续进行。
- 2026-11-06：P05.10 evidence docs commit `956170e` 已推送，docs-head PR CI `42169323073` 全绿。新范围 P05.11 / feat-063 / LAY-03b 已登记：Activity Bar Side/Hidden 命令、View > Appearance 状态菜单与现有布局 JSON 持久化；只实现隐藏/恢复，不扩展 top/bottom、size、reorder、badge 或上下文菜单。范围和 GitNexus 预检记录在 `docs/diagnostics/2026-11-06-p05/p05.11-activity-bar-visibility-scope.md`。
- 2026-11-06：P05.11 / feat-063 完成。产品提交 `2e8813c`，本地完整 DoD、PR CI `42173966605` 通过；证据提交 `e61127b` 已推送，docs-head PR CI `42180805639` 通过。Platform Availability `42173957807` attempt 2 的 Linux x64、Windows x64、macOS Intel x64 均通过；attempt 1 macOS 启动清理与 native Quit 超时保留记录，不推断根因。平台包 artifacts `13481689556` / `13482881497` / `13484129888`；macOS ZIP SHA-256 `b5805f43e485214265a45541223872f0d84de7fd6547fd20f1f837ab1d5028bf` 匹配 sidecar 且 unzip 检查通过。startup/System Events Quit artifact `13484214739`；Linux/Windows DnD 通过，macOS hosted pointer route unavailable 明确 skip。完整本地与图谱风险证据见 `docs/diagnostics/2026-11-06-p05/p05.11-activity-bar-visibility-scope.md`。
- 2026-11-06：P05.12 / feat-064 / LAY-03c 完成。产品 `8afd9cc`、macOS CI helper 修复 `46c9536`；本地 focused 10/10、完整 `bash init.sh` Flutter 1,064 / Rust 71+54 / Clippy / build_core、cargo fmt、Flutter analyze 0 issues、Harness 100/100 通过。PR CI `42194094020` 四 job 全绿；Platform Availability `42194086250` Linux/Windows/macOS Intel x64 全绿。Linux/Windows DnD 通过；macOS hosted pointer route 在 artifact `13491948546` 明确 skip。平台包 `13491710949` / `13490743620` / `13493495104`，macOS ZIP SHA `6f1184e2dae9b9ae47412fcb2118f7eb7c02c09607aca483af6e8ce621724ea0` 与 sidecar 匹配且 unzip 通过；System Events Quit artifact `13492900963` 成功。失败尝试、修复、图谱风险及边界在 `docs/diagnostics/2026-11-06-p05/p05.12-activity-bar-top-bottom-scope.md`。P05/LAY-03 仍开放。
- 2026-11-06：P05.13 / feat-065 完成，产品提交 `3841f7e`。本地完整 `bash init.sh`：Rust 71+54、Clippy、build_core、Flutter 1,070；`cargo fmt --check`、Flutter analyze 0 issues、P05.12/P05.13 focused regression 43/43、ActivityBar widget 6/6、size integration 1/1 全通过。PR CI `42204378410` 全绿，Platform Availability `42204370958` Linux/Windows/macOS Intel x64 lanes 全绿。Linux/Windows native move/copy/external-text DnD `13496321529` / `13495993506` 通过；macOS hosted DnD `13497601428` 因 synthetic pointer route unavailable 明确 skip；System Events native Quit/startup `13498175441` 通过。平台包 artifacts Linux/Windows/macOS `13496391434` / `13496108307` / `13496948638`，macOS ZIP SHA `288d5282a87834918cb5a2565796834baea132227224c8d2be1d39434bdc99ff` 与 sidecar 匹配且 unzip 通过。尺寸、迁移、持久化及 GitNexus graph 边界完整记录在 `docs/diagnostics/2026-11-06-p05/p05.13-activity-bar-size-scope.md` 与 `p05.13-local-validation.txt`。P05/LAY-03 继续开放。
- 2026-11-06：P05.14 / feat-066 / LAY-03e 完成并登记：本地完整 DoD（Flutter 1,076、Rust 71+54、Clippy、build_core、cargo fmt、Flutter analyze 0、Harness 100/100）与 PR CI 42216043944 全绿；Platform Availability 42216038049 的 Linux x64、Windows x64、macOS Intel x64 build/test/launch/package 全绿。Linux/Windows 原生 move/copy/external-text DnD artifacts 13501522144 / 13501257868 通过；macOS DnD artifact 13503490499 记录 hosted pointer route 不可达并 skip。平台 artifacts 13501112903 / 13501357974 / 13503042243；macOS ZIP SHA-256 f1502651f4c1b17d482a9612b1f2bdb150359367bd4901390adab8479daa956d 与 sidecar digest 相同且 unzip -t 通过；startup/System Events Quit artifact 13502643476。完整范围、GitNexus 限制和 hosted/local evidence：docs/diagnostics/2026-11-06-p05/p05.14-activity-bar-reorder-scope.md 与 p05.14-local-validation.txt。
- P05.5 / feat-057 的证据提交 `d6d1f29` 已推送；PR CI `42096263789` 四 job 全绿，本地 `bash init.sh --fast` 全绿。P05.6 / feat-058 / LAY-01f 已完成并登记：macOS 原生菜单映射当前已实现菜单，About/Quit 接回既有路由和关闭清理。
- P05.1 / feat-053 / LAY-01a（标题栏模式、拖动与窗口控制）已通过本地与 hosted 门禁并登记完成；范围、实现和逐项证据在 `docs/diagnostics/2026-11-05-p05/p05.1-titlebar-mode-scope.md`。P05 父项仍为 `in-progress`：20 个 LAY 与 12 个 CMD 矩阵行继续逐项验收，尚未声称 LAY-01 或阶段完成。
- P05.3 / feat-055 / LAY-01c 已完成：本地完整 `init.sh` Flutter 1,037 与 focused suites 全通过；PR CI `42070134834` 四 job 全绿；Platform Availability `42070123908` 的 Linux、Windows、macOS Intel x64 全部构建、测试、启动并打包通过。Linux/Windows 原生 DnD 通过；macOS artifact `13437054363` 记录 pointer route unavailable，按 skip 记载。macOS 包 artifact `13436534087`，SHA-256 `a866957c2fc2ddcd10e4896ab9fce5e0257602da1b924a3f9acdb0ddcda8cf03` 与 sidecar 一致且 zip 完整；启动诊断 `13436249236` 未含 crash report。P05.3 scope/evidence：`docs/diagnostics/2026-11-05-p05/p05.3-menu-mnemonics-scope.md`。P05/LAY-01 仍开放；默认菜单全集仍未实现。
- P05.4 / feat-056 / LAY-01d 已完成：File 菜单按 VS Code 默认组整理为 Open Folder / Save+Save As / Revert File，未实现项不作占位，Compare 与 Encoding/EOL 保留其他入口。定向 widget 1/1、完整 init.sh Flutter 1,038、Rust/Clippy/build_core、cargo fmt、Flutter analyze 0 issues、Harness 100/100 通过；PR CI `42079988344` 四 job 全绿，Linux/Windows/macOS Intel x64 Platform Availability `42079981274` 全绿。Linux/Windows DnD `13441306811` / `13441605922` 通过；macOS DnD `13441829448` 明确 skip（合成指针路由不可用）。平台包 Linux/Windows/macOS：`13442405983` / `13441361037` / `13442660378`；macOS ZIP SHA `5be93632fdc224b98a60dbbc477dcd80e9bbe25c648f5f08c67476b6a924e873` 与 sidecar 匹配且 unzip 完整，startup artifact `13442710356`。编辑前 GitNexus `TitleMenuItem`/`AlulaTitleBar` exact impact UNKNOWN，`workbench_page.dart` >512 KiB 未入图；文本调用点已核查。完整范围与证据见 `docs/diagnostics/2026-11-06-p05/p05.4-file-menu-catalog-scope.md`。下一项应按单特性流程从未完成 LAY/CMD 项中拆解并登记；P05 与 LAY-01 仍开放。
- P05.5 / feat-057 / LAY-01e 已完成并通过 hosted 验证：产品 `37d8d1b`；固定 `workbench.action.files.newUntitledFile` 在 File `1_new`，菜单、Command Palette 与 Ctrl+N/Cmd+N 共用 handler；通过现有 Rust `openDoc` 创建独立当前组文档，另存/恢复正常。快捷键 28/28，File 菜单 1/1，新建回归 1/1（键位、菜单、Command Palette、独立编辑、另存读回、session journal）。完整 init.sh Flutter 1,041，Rust/Clippy/build_core、cargo fmt、Flutter analyze 0、Harness 100/100、JSON/diff check 通过。PR CI `42090523256` 四 job 全绿；Platform Availability `42090510939` Linux/Windows/macOS Intel x64 全绿。平台 packages `13444882188` / `13444329627` / `13447725989`；Linux/Windows DnD `13443849286` / `13444559360` 通过，macOS DnD `13446402871` 因 pointer route unavailable 明确 skip；macOS ZIP SHA `5512edb3bc5d6b55f2df81e1b3242e3774ab018aa80ed17c461479516f0590b0` 匹配 sidecar 且 unzip 完整；startup logs `13448185247` 仅观察到 frame timestamp clamping，没有 crash report。GitNexus all-scope 与 compare-scope 都报告 CRITICAL/branch-wide 误映射，scope report 保留原始计数和 skipped-file/跨语言限制。P05/LAY-01 仍开放，下一项须先登记范围和重跑 impact。
- P05.6 / feat-058 / LAY-01f 已完成：产品 commit `5d402a2` 在 macOS 用 `PlatformMenuBar` 承载当前 File/Edit/View 与 Appearance；About/Quit 复用既有路由和受控工作区清理；菜单仅出现在宿主菜单栏。Focused titlebar 14/14、跨窗拖动/行选择 30/30；本地完整 `bash init.sh` Flutter 1,043、Rust workspace、Clippy、build_core，cargo fmt、Flutter analyze 0、Harness 100/100 通过。PR CI `42126750902` 与 Platform Availability `42126740014` 全绿，Linux x64、Windows x64、macOS Intel x64 build/test/launch/package 成功。Packages `13460989187` / `13460804491` / `13462422950`。System Events 原生 Quit 实际点击并关闭 app，startup artifact `13462059875`；Linux/Windows DnD artifacts `13462875529` / `13460983192` 通过；macOS DnD `13461989896` 因 `CGEventPostToPid pointer route: false` 明确 skip。macOS ZIP SHA `57ca89156ca082d0241558e20ad87e86ae8c087b934d9a144ca438540ea28010` 与 sidecar 一致且 unzip 完整。GitNexus helper CRITICAL 误映射及跨语言/大文件/truncation 限制见 `docs/diagnostics/2026-11-06-p05/p05.6-macos-native-menu-scope.md`。P05 与 LAY-01 继续开放；下一项先从未完成 LAY/CMD 矩阵拆分并登记。
- 2026-11-06：P05.7 / feat-059 / LAY-02a 产品提交 `cea75a9` 已推送。默认标题组合活动文档、dirty `●`、workspace 与应用名；另存/切换时同步自绘标题和系统窗口标题。纯逻辑 3/3、标题栏 15/15、`widget_test.dart` 26/26；完整 `bash init.sh` Flutter 1,047/1,047、Rust workspace/Clippy/build_core、cargo fmt、Flutter analyze 0、Harness 100/100 全绿。PR CI `42136137652` 四 job 通过；Platform Availability `42136128518` Linux/Windows/macOS Intel x64 通过。Linux/Windows DnD 通过，macOS hosted pointer route unavailable 明确 skip。平台包 artifacts `13465457185` / `13465103365` / `13466946378`；macOS ZIP SHA-256 `99fad9b8ffaa5c34c21f4b6bc629bb0dfff3ffc76081a0315d8457a0f0c9af5a` 与 sidecar 一致、unzip 完整，System Events Quit 成功。GitNexus all-scope 9 files/7–9 symbols/415 flows CRITICAL，compare 24 files/20–23 symbols/415 flows CRITICAL，误映射/截断如实保留。macOS `●` 与 VS Code 原生 dirty dot 有视觉差异。证据：`docs/diagnostics/2026-11-06-p05/p05.7-window-title-scope.md`。
- 2026-11-06：P05.8 / feat-060 / LAY-02b 完成。产品 `bdfc0a9` 已推送到 draft PR #3；Command Center 入口的标题语义、鼠标/键盘激活和工作台焦点恢复通过，focused titlebar 16/16、Workbench 集成 1/1；完整本地 `init.sh` Flutter 1,049/1,049、Rust workspace、Clippy、build_core、cargo fmt、Flutter analyze 0 issues、Harness 100/100、JSON/diff check 全绿。PR CI `42146276524`、文档 CI `42147697880`、最新 head CI `42151217088` 和 Platform Availability `42146270634` 三平台 job 全通过。Linux/Windows native DnD artifacts `13470377116` / `13470362721` 通过；macOS DnD `13470849355` 因 hosted pointer route unavailable 明确 skip。Linux/Windows/macOS x64 packages `13470536916` / `13470871404` / `13471148329`；macOS ZIP SHA `4867c01d38aa99fd8a96e60164bea523e79206aecb4fbeca6b62f98ce6e0bf19` 与 sidecar 一致、unzip 完整；System Events Quit/startup artifact `13471826760`。Apple Silicon/本机设备继续留 P15。GitNexus UNKNOWN/CRITICAL/误映射/图谱截断均保留；详细 evidence 在 `docs/diagnostics/2026-11-06-p05/p05.8-command-center-entry-scope.md`。
- P05.9 / feat-061 / LAY-02c 完成：产品提交 `04b11b7` 增加标题栏 Layout Controls 入口；macOS hosted helper 的 5 秒进程注册等待修复为 `769c759`。focused titlebar 18/18、Workbench 集成 1/1、完整 init.sh Flutter 1,052 与 Rust/Clippy/build_core、cargo fmt、Flutter analyze、Harness 100/100 通过。PR CI `42158822999` 与 Linux/Windows/macOS Intel x64 Platform Availability `42158817921` 全绿；三平台包 artifacts `13475473924` / `13475634355` / `13477088081`，macOS ZIP SHA `c9e9e7f69bd4c11f5576227cf5f58550951d3fbf88f76e7533d80962b0db782c` sidecar 匹配且 zip 完整。Linux/Windows DnD 通过，macOS hosted pointer-route unavailable 明确 skip；System Events 原生 Quit 成功。首次 macOS run `42155160263` 暴露进程注册竞态，修复后复验通过。完整范围与图谱风险见 `docs/diagnostics/2026-11-06-p05/p05.9-layout-controls-entry-implementation.md`。P05 与 LAY-01/LAY-02 仍 open；下一项从 Activity Bar / LAY-03 拆分并先做影响分析。
- P05.2 / feat-054 / LAY-01b 已完成：新增递归 command/submenu/separator 和 `View > Appearance`，覆盖 visible/enabled、arguments、分隔线、鼠标与键盘导航及 workbench 生产入口。完整 `init.sh` Flutter 1,032、Rust、Clippy、build_core、analyze 0 issues、fmt、titlebar 8/8、workbench integration 1/1、Harness 100/100 通过。PR CI `42044717588` 全绿；Platform Availability `42044705607` attempt 2 三平台通过。attempt 1 macOS 因两项既有固定等待测试失败（Git commit 后 500ms 未见 clean 状态、搜索提交后 600ms 未见结果），重跑同一 SHA 的 1,032 项全过；未改该既有测试，作为 CI 时序波动观察。Linux/Windows DnD smoke 通过；macOS DnD `13427973390` 因合成指针路由不可用明确 skip。平台包 artifacts Linux/Windows/macOS Intel x64：`13425020073` / `13423773712` / `13427823993`；macOS SHA-256 `5a2d3d9916ec45425d04ebb82d41b16733f8eaef07d1eb721c4d67f7056c64af` 与 sidecar 一致，zip 完整。Apple Silicon/原生设备验收留 P15；mnemonic 与 macOS 原生菜单独立排期。完整证据：`docs/diagnostics/2026-11-05-p05/p05.2-menu-hierarchy-scope.md`。
- P05.2 编辑前 GitNexus：精确 `TitleMenuItem` / `AlulaTitleBar` impact 均 UNKNOWN，调用需按文本核对；`WorkbenchPage` 因大文件跳过无法获取 context。index at `9573290`: 10,829 nodes / 27,140 edges / 328 clusters / 418 flows。scope staged all-scope 为 5 files / 8 symbols / 0 processes / LOW；compare-to-main 为 14 files / 60 symbols / 6 flows / HIGH，保留 `InitState → Hunk` 文档误映射与 P05.1 受影响窗口流程。
- P05.2 最终全工作树 GitNexus 多次扫描有计数波动：all-scope 9 files / 8–13 symbols / 4 flows / MEDIUM；compare-to-main 15 files / 56–67 symbols / 9 flows / HIGH。4 条菜单映射到无关 Build helper，compare 也覆盖标题栏窗口控制路径。跳过 5 个 >512 KiB 文件（含 `workbench_page.dart`）、779 跨语言属性点未关联、process scan 截断（902 candidates、321 callees、13 walks）；保留 HIGH/UNKNOWN，不称 graph clean。逐次结果见 P05.2 scope report。
- native/custom 配置由 `--native-titlebar` / `--custom-titlebar` 选择，默认 custom；自定义标题栏为 35px。native 模式保留现有菜单入口行和优雅关闭监听。Linux custom 模式因 GTK hidden decorations 采用自绘控制；Windows/macOS 保留系统按钮，VS Code 的 Windows 自绘按钮模式仍是已记录差异。
- 最终本地完整门禁：`FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 通过（Rust 71+54、Clippy、`build_core`、Flutter 1,030 项）；`cargo fmt --check`、Flutter analyze（0 issues）、titlebar/config 定向测试 9/9、Harness 100/100、workflow YAML、JSON、diff check 均通过。W1-3 既有控件测试固定注入 Linux 配置，避免 Flutter 测试默认 Android 平台造成误报。
- GitNexus 在 P05 产品 head `d6e297d` 刷新为 10,821 nodes / 26,755 edges / 328 clusters / 418 flows。`AlulaTitleBar` upstream impact 为 UNKNOWN，生产装配点在未索引的 >512 KiB `workbench_page.dart`；调用风险仍 unresolved。重复证据 all-scope 扫描在 5 files / 1–16 symbols / 0–1 flows / LOW–MEDIUM 间波动，最近为 5 / 16 / 0 / LOW；一次将文档映射到不相关的 `InitState → Hunk`。compare-to-main 在 13 files / 50–70 symbols / 5–6 flows / MEDIUM–HIGH 间波动，最近为 13 / 70 / 5 / MEDIUM。输出无 partial/truncated 标记，但图谱跳过 5 个大文件、779 个跨语言属性点无法关联且 process scan 有预算截断，因此不称 graph clean。
- PR #2 已合并；PR #3 以 `main` 为 base 保持 draft，分支 `codex/vscode-parity-p05`。PR CI `42032128727` 与 Platform Availability `42032120138` 均通过。Linux x64、Windows x64 和 macOS Intel x64 包分别为 artifacts `13415944530` / `13417376645` / `13417219623`；Linux/Windows DnD smoke 通过，macOS DnD artifact `13418970398` 因 hosted pointer route unavailable 明确 skip。macOS ZIP SHA-256 为 `bb12d417b2bfdd2239cbba57c02467beb1bd137bedc84b01525b88cb5d50ad5e`，sidecar 一致且 zip 完整。Apple Silicon 与原生设备验收仍留 P15。暂不启动本机 GUI 或 Narrator；500 MiB 数值目标仍后置。

### P04 / feat-026 已完成并合并；用户现已恢复 P05

- P04.127 / EDT-20e 产品/test commit 4790317 已推送。Workbench review 接入现有 Rust 原子跨文档事务，以冻结版本拒绝过期批次；测试覆盖选择过滤、跨文档 dirty/undo/redo/save readback、Discard/Escape 和 stale 原子失败。没有改 Rust、FFI、ABI 或数值内存目标。
- 本地完整 DoD 通过：Rust workspace、Clippy、build_core、Flutter 1,021；cargo fmt、Flutter analyze 0 issues、Harness 100/100、focused suite 3/3。
- PR CI 42005290509 四个 job 全绿。Platform Availability 42005281831 的 Linux x64、Windows x64、macOS Intel x64 build/test/launch/package 全绿；包 artifacts 13404093792 / 13405495307 / 13405544262。macOS ZIP sidecar SHA-256 与独立重算一致，unzip 完整性通过。
- Linux DnD artifact 13404253418（19 pointer events）及 Windows 13404234177（13 pointer events）完成同文档 move、跨文档 copy、外部文本 drop。macOS DnD artifact 13405309473 因 hosted synthetic pointer route unavailable 明确 skip；macOS startup artifact 13406436899 无 crash report，仅表示本轮未复现，历史 SIGSEGV 未解决。macOS 包为 Intel x64；Apple Silicon 与原生设备检查仍在 P15。
- P04 的 EDT-20 预览、Multi Diff、选择、Workbench 事务出口均完成。Code Action provider 属于 LNG-08/P08；本阶段未声称该 provider 已交付。P04 于 PR #2 合并，merge commit `46084e9`。
- P04.127 实现与 hosted/GitNexus 证据：docs/diagnostics/2026-11-05-p04/p04.127-workbench-bulk-edit-review-transaction-implementation.md。

### P04.122 / EDT-19l 已完成；P04 / feat-026 仍进行中

- P04.122 / EDT-19l 已完成，产品/test commit `d869795ce7d7c070b9c0d3b4ddcef98725a0c79b` 已推送。`mergeEditor.acceptMerge` 仅在 Merge Editor 激活；Ctrl/Cmd+Enter 依 context 调用完成合并或保留普通编辑器插入行。未解冲突需要确认；最终 Rust 结果只在通过现有原子保存/外部磁盘冲突路径并验证 clean/current 后关闭。键位重绑/移除与 context alternatives 上限有测试保护。
- 完整 `bash init.sh` 通过（Rust workspace、Clippy、build_core、Flutter 991）；focused merge/keybinding/close suites 79/79；`flutter analyze --no-pub` 0 issues、cargo fmt、diff check 通过。PR CI [41962049048](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41962049048) 四 job 全绿。Platform Availability [41962043435](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41962043435) Linux x64、Windows x64、macOS Intel x64 build/test/launch/package 全通过。Packages：Linux `13386405521`、Windows `13385988215`、macOS `13387046549`；DnD diagnostics `13385608359` / `13386092048` / `13386123532`；macOS startup diagnostics `13386198353`。macOS hosted package 不是 Apple Silicon 或原生设备验收；设备交互仍属 P15。
- GitNexus post-edit product all-scope: 3 indexed source files / 21 symbols / 0 mapped processes / LOW。`workbench_page.dart` 超过 512 KiB 索引上限、测试文件未映射，且预编辑 UNKNOWN/partial 影响结果未解除；不得称 graph clean。证据文档 staged all-scope: 5 docs / 7 section symbols / 1 mismapped process / MEDIUM，`InitState → Hunk` 指向 progress section，非 P04 runtime flow；mapping unresolved。实现与本地/hosted evidence：`docs/diagnostics/2026-11-05-p04/p04.122-merge-editor-accept-merge-implementation.md`；范围与预分析：`docs/diagnostics/2026-11-05-p04/p04.122-merge-editor-accept-merge-scope.md`。
- P04.121 / EDT-19k 完成：产品 commit `6c2d239` 已推送。F1 `mergeEditor.acceptAllCombination` 使用 ABI v40 原子规划/应用所有可组合冲突；组合状态贯穿 UTF-16 projection、单步 Rust undo、双视图、保存/撤销/重做；历史组合候选另受 8 Mi UTF-16 快照预算保护。定向 38/38、完整 `bash init.sh`（Flutter 979）、cargo fmt、Flutter analyze 0 issues、diff check 全通过。PR CI `41954415397` 四 job 全绿。Platform Availability `41954409959` Linux x64、Windows x64、macOS Intel x64 build/test/launch/package 全绿；Linux/Windows DnD 通过，macOS DnD 因 hosted pointer route unavailable 明确 skip，P15 原生/Apple Silicon 验收仍待。macOS Intel 包 `13383995573` SHA-256 `72a70538852a9f3f5fb5e0e4747b6d0181e6fc2f193fe47c062d87d02d5a4fa0`，zip 完整。实现与所有 hosted evidence：`docs/diagnostics/2026-11-05-p04/p04.121-merge-editor-accept-all-combination-implementation.md`。
- 内存压力样本前后峰值 674.9/812.5 MiB，进程尾部 0 且只采到 Flutter wrapper；`docs/baselines/2026-10-26` 无同工作负载样本，因此不作产品内存下降结论。P04 / feat-026 与 EDT-19 继续进行中，P05 不启动。PR #2 保持 OPEN/draft。历史 Windows `0xC000041D` 与 macOS startup SIGSEGV 未被这些通过的 CI/package 运行结案。

- P04.120 证据提交 `248294d` 的 PR CI `41947501750` 已成功；P04.121 已有产品实现与 hosted evidence，完整范围和证据见上方最新状态与实现报告。此子项完成不代表 P04 / feat-026 / EDT-19 关闭。
- P04.118 / EDT-19h 已完成并推送产品/test commit 6cfb964 与证据 commit 662b002；当前 SHA 662b002 的 PR CI run 41916596535 四 job 全绿。P04.118 证据见 docs/diagnostics/2026-11-05-p04/p04.118-merge-editor-bulk-acceptance.md。
- P04.119 产品提交 70fdf1c 已推送：新增 editor-merge bounded smart-combination planner 与 9 项定向测试；不动现有 apply_changes、FFI/ABI、Dart/session 或 Workbench action。cargo test -p editor-merge 25/25、cargo fmt、package clippy、bash init.sh（Rust/Clippy/build_core/Flutter 966）及 flutter analyze 全过。实现证据见 docs/diagnostics/2026-11-05-p04/p04.119-merge-editor-combination-implementation.md；权威 DoD 在 docs/03 P04.119。
- P04.119 源码变更后索引刷新为 10,681 nodes / 29,297 edges / 313 clusters / 409 flows。保留覆盖缺口：5 个 >512 KiB 文件、763 跨语言属性点、842 丢弃 entrypoint candidates、387 skipped callees、13 budget cuts。combine_conflict 同名 impact 有两个 CRITICAL 候选，context/detect-changes 混入无关流程；调用点文本核对为 crate 导出与测试。apply_changes full impact 223/193/35/7 CRITICAL，但 summary-only 重跑 101/71/35/6；变动未触及该共享 helper。详见 P04.119 implementation report；不得将图谱视作 clean。
- 最近 100 次按 workflow 独立统计：常规 CI 100/100 成功；Platform Availability 74/100 成功。测试门稳定性 commit 4bca258 的 PR CI 41931960773 四 job 全绿；Platform Availability 41931950204 的 Linux x64、Windows x64、macOS Intel x64 build/test/launch/package 均通过。macOS DnD artifact 13374360139 因 hosted pointer route unavailable 明确 skip，保留 P15；Mac 包不是 Apple Silicon 原生证据。
- P04.119 的 Rust planner 与有界 Git stage widget 状态等待均已通过本地完整 DoD 和 hosted gates。此前 Platform Availability 41922478902 两次 macOS 失败都是同一 Flutter TestFailure/exit 1（965 通过/1 失败），没有 app crash signature；修复稳定了该 CI 断言，不代表 Windows 0xC000041D 或 macOS SIGSEGV 根因已解决，也没有建立 CI 红灯与设备崩溃的因果关系。PR #2 保持 OPEN/draft；500 MiB 优化后置。
- P04.120 产品提交 `aac584d` 已推送：ABI v40 增加 stateless `alula_merge_combination_candidate_json`，Dart `AlulaMergeApi.combinationCandidate` 返回完整 candidate 或 null，输入/预算/序列化失败均 fail closed。没有改 MergeProjection wire shape、session、undo/save 或 Workbench UI/F1 action。完整 `bash init.sh` 通过（Rust workspace、Clippy、build_core、Flutter 970），`cargo fmt --all -- --check`、Flutter analyze、定向 Rust/Dart 真实 FFI 测试均通过。报告：`docs/diagnostics/2026-11-05-p04/p04.120-merge-combination-ffi-implementation.md`。
- P04.120 已完成并推送：product `aac584d`，CI timeout amendment `e6a42be`。PR CI `41939954934`（product SHA）与 `41944030272`（CI amendment SHA）均四 job 全绿。首个 Platform Availability `41939946566` 达到 30 分钟 macOS job 限时后取消；Flutter tests、macOS Release bundle 和 clipboard 均通过，app 尚未启动，无 crash signature。将 macOS lane 上限提高至 45 分钟后，`41944020172` 的 Linux、Windows、macOS Intel x64 build/test/launch/package 全绿。Mac DnD artifact `13378059884` 明确记录 pointer route unavailable/interaction skip，startup artifact `13379245557` 无 `.ips`/`.crash`。macOS X64 包 `13378323361`（22,186,029 bytes）SHA-256 `00035167b35bf6475486f4b092047ad8bdc68d95d0bc4a7a7a789dc099a3b85e`，已通过 checksum 与 zip integrity 验证。
- 最新独立 100-run branch 样本普通 CI 100/100 成功；Platform Availability 75 成功、24 failure、1 cancelled。P04.119 两次重复失败是同一个 macOS Flutter assertion（965 通过/1 失败，exit 1），状态等待改为有界轮询后通过 hosted gate；30 分钟取消也没有 app crash signature。CI 曾捕获历史 Windows `0xC000041D` 和 macOS startup SIGSEGV 真实 crash records，但两类重复 test/runner failures 与本机崩溃没有已证实的因果关系。PR #2 保持 OPEN/draft；500 MiB 优化后置。

### P03.7-LC：Windows workspace watcher teardown 跟进（完成；原始句柄所有者未直接确认）

- dispose 现在在 `_watcherTransition` 队列前调用当前 watcher 的 `stop()`，让 native cancellation 立即开始；transition 仍等待同一 Future，workspace 切换 generation 语义不变。新增 watcher 单测：等待 stop 完成后可删除被监视的 workspace 目录。
- 定向 watcher tests 6/6，多视图/50,000 行编辑保存及 teardown 5/5；完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Flutter 932、Rust workspace、Clippy、build_core），`cargo fmt --all -- --check`、`flutter analyze --no-pub` 零问题。PR CI run `41814004328` 四 job 全绿。
- Platform Availability run `41813998224` attempt 1 的 Linux x64、Windows x64、macOS ARM64 jobs 全绿；Windows job 单独 attempt 2 也全绿。P03.7 Windows interaction suite 两次通过（首轮 step 约 10:30:25–10:33:00 UTC，复跑 10:47:03–10:49:10 UTC）；清理仍使用原五秒有界重试，没有扩宽上限。
- 原三次 `errno 32` 样本仍未采集到持有句柄的进程；当前变更是 cancellation 时序缓解并经 hosted 重复验证，不是已证明的句柄根因修复，也不解释历史 Windows `0xC000041D` 或 macOS startup SIGSEGV。GitNexus 精确 `_stopWorkspaceWatcher` impact LOW（6 symbols/2 direct callers/`dispose` flow），但 `WorkspaceWatcher` class 仍 CRITICAL（436 symbols/140 flows/20 modules）；all-scope 仍 CRITICAL（3 files/2 indexed symbols/285 flows，包含无关构建/LSP路径映射），保留风险与覆盖告警。详见 `docs/diagnostics/2026-11-04-p03/p03.7-watcher-teardown-scope.md` 与 `p03.7-watcher-teardown-validation.md`。

### P04.115 / EDT-19e：Merge Editor 会话可视表面（完成；EDT-19 / feat-026 继续）

- 产品/test commit `266e910` 已推送。已挂载 MergeResultSession 的结果文档显示冻结、可选择的输入 pane 和原 Rust OpenDoc 结果编辑器；支持 mixed/columns、初始隐藏且可切换的 base、窄布局回退。未改 Rust/ABI，也未增加 Git 冲突发现、新 session route 或冲突操作控件。
- 完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 通过（Rust 71+50、Clippy、build_core、Flutter 950）；cargo fmt、Flutter analyze 0 issues、定向测试 18/18、Harness 100/100、diff check 通过。PR CI `41843592463` 四 job 全绿；Platform Availability `41843582730` Linux x64、Windows x64、macOS ARM64 build/test/launch/package 全绿。Linux DnD `13330736069`、Windows DnD `13331265405` 通过，Windows graceful-close 断言通过。包 artifacts：Linux `13330506368`、Windows `13330711911`、macOS ARM64 `13330888159`。macOS DnD `13330798167` 因 hosted pointer route unavailable 而跳过，不能算 native DnD 通过，P15 保留；macOS startup artifact `13330678261` 无崩溃签名。未启动本机 GUI/Narrator。
- CI 崩溃关联复核：最新 100 条普通 CI 100/100 成功，Platform Availability 70 成功/30 失败；本轮 PR/platform 运行无 crash signature。历史 Windows `0xC000041D` 有较可信的旧提交销毁顺序缓解线索，但原始栈/根因未证实；历史 macOS startup SIGSEGV 早于 FlutterView readiness/nil guard，后续 smoke 只证明该 runner/SHA 未复现。近期红灯主要为 harness/probe/input/accessibility 或排队取消，不能等同崩溃，也不能据绿色结果宣称历史崩溃已根治。详见 `docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md`。
- GitNexus 本轮 exact impacts 为 LOW；all-scope change detection 6 files/35 symbols/2 flows/MEDIUM，索引仍有覆盖告警，不称 graph clean。500 MiB 目标仍后置，不作内存优化结论。详细证据与限制见 `docs/diagnostics/2026-11-04-p04/p04.115-merge-editor-session-surface-scope.md`。

### P04.116 / EDT-19f：Merge Editor resource open route（完成；EDT-19 / feat-026 与 P15 继续）

- 产品/test commit `d6a79c9` 已推送。新增 typed 四 URI `_open.mergeEditor` route；使用已打开 source 的 Rust 当前文本或 workspace 解码快照，通过 Rust 投影验证现有干净 result，再复用其 `OpenDoc` 并附加 `MergeResultSession`。重复同一 session 幂等；参数/URI 错误、别名、缺失、脏或不匹配 result 均拒绝且不写文件。
- 五个相关 merge/session/open/close suites 26/26；完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 通过（Rust 71+50、Clippy、build_core、Flutter 957），Flutter analyze 零问题，`cargo fmt --check` 和新增 Dart 文件格式检查通过。PR CI `41855606676`、evidence CI `41859658930`、当前头部 CI `41868314580` 均全绿。没有启动本机 GUI/Narrator。
- Platform Availability [`41868298885`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41868298885) 在 macOS 26 ARM64 runner 上成功完成三平台 Release build/test/launch/package。包 artifacts：Linux `13343417280`、Windows `13343912394`、macOS ARM64 `13344758051`。Windows 可见窗口、P03.7 interaction、DnD、clipboard/accessibility 和 graceful-close 通过；Linux clipboard、DnD、Xvfb launch 通过。macOS analyze/tests、Release bundle、clipboard、启动烟测和 `.app` 打包通过；startup diagnostics `13345880319` 没有 `.ips`/`.crash`。但 hosted macOS DnD artifact `13345521077` 记录 `CGEventPostToPid pointer route: false`、没有 Flutter pointer events，测试明确 skip，故 macOS 原生拖放保留为 P15 设备验收，不能称为通过。该次 Mac workflow 还记录 `open returned 1` 前台提示，但 clipboard 通过，独立 startup smoke 读取到活动的 Alula 窗口；它不是崩溃退出证据。
- CI/crash 复核：普通 CI `41868314580` 四 job 通过；平台运行 `41868298885` 三平台全绿，macos-26 标签解决了此前三次 runner 未分配取消。本次没有新 crash signature，但不能据此宣称历史 Windows `0xC000041D` 或 macOS startup SIGSEGV 已根治；常见 DnD/剪贴板/无障碍红灯需按 probe 与应用故障分开。`docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md` 记录了分类依据。
- GitNexus product all-scope 为 1 file/4 symbols/237 flow matches/CRITICAL；本次最终证据 diff 的 all-scope detection 为 6 files/4 section symbols/0 affected processes/LOW。此前证据扫描曾把无关 Build/ApplyWorkspaceEdit 路径错误映射为 CRITICAL，也曾返回损坏 section 名；保留最高风险和映射不一致，不能把最新 LOW 解读为覆盖缺口消失。完整记录见 `docs/diagnostics/2026-11-04-p04/p04.116-merge-editor-open-route-scope.md`。500 MiB 优化仍后置。

### P04.119 / EDT-19i：Rust Merge Editor 冲突智能组合候选规划（完成；EDT-19 / feat-026 与 P15 继续）

- 固定版 Code-OSS 的 Accept All Combination 遍历 modified base ranges，只将满足 eligibility 且 canBeCombined 的范围切到 both/smartCombination；候选通过 base-coordinate subrange edits 排序构造，遇到重叠或边界不符返回不可组合。实现源见 commands.ts 与 modifiedBaseRange.ts，链接和精确验收在 docs/03 P04.119。
- planner 以 Unicode scalar 边界运行有界 Myers diff，非重叠改动按 base offset 组合，相同位置按 Input 1/Input 2 排序；重叠、内部顺序或边界重建失败时 fail closed。byte/trace/work 超限返回 CombinationError。MergeProjection 保持只读；FFI/ABI、Dart resolution state、Workbench F1 action/toolbar 下一阶段另行登记。
- Platform Availability 41922478902 两次 macOS attempt 在 `widget_test.dart:565` 同一固定 400 ms Git stage 断言失败（各 965 passed / 1 failed），Linux/Windows 两次均通过；失败为 Flutter TestFailure/exit 1，无 crash signature。按登记的 scope amendment，仅将该测试改为最长 10 秒的状态轮询；定向测试两次通过，`bash init.sh` 全绿（Flutter 966），`cargo fmt --check` 与 `flutter analyze --no-pub` 通过。修复 SHA 4bca258 的 PR CI 41931960773 四 job 全绿；Platform Availability 41931950204 三平台 build/test/launch/package 全绿。Linux package/DnD artifacts 13372576214/13371388536，Windows 13373355045/13373365021，macOS 13373561958；macOS startup 13373292643 无 crash report，DnD 13374360139 明确 skip（hosted pointer route unavailable），Apple Silicon/native DnD 留 P15。最近 100 次按 workflow 统计为 CI 100/100、Platform Availability 74/100。Graph refreshes 10,549/30,211 then 10,549/30,254 (313/409)；all-scope amendment scan 8 files/6 symbols/326 flows/CRITICAL，映射到无关测试变量、文档与 build/LSP flows；later evidence scan 19 doc sections/0 processes/LOW 且遗漏 widget test symbol。最终全范围扫描也报 8 files 无索引符号重叠并明确 not clean。保留更高风险与覆盖缺口，不称 clean。该改动改善 CI 对异步 Git 更新的判定稳定性，不构成历史 Windows/macOS 崩溃修复。
- 代码前 GitNexus 风险：apply_changes CRITICAL 174/144/35/6，MergeConflict CRITICAL 217/1/137/20，merge FFI CRITICAL 223/193/35/6；MergeProjection UNKNOWN，planAcceptAll UNKNOWN lower-bound。保留全部 HIGH/CRITICAL/UNKNOWN，不把共享 helper 的 CRITICAL 解释为无关或豁免；本切片只增新 helper，不改 apply_changes / FFI。query 的流程映射不相关。详细证据见 docs/diagnostics/2026-11-05-p04/p04.119-merge-editor-combination-scope.md。

### P04.118 / EDT-19h：Merge Editor 整组按侧采纳（完成；Apple Silicon/native 验收留 P15）

- 产品/test commit 6cfb964 已推送。新增 merge.acceptAllInput1 与 merge.acceptAllInput2 toolbar/F1 actions，分别通过 planAcceptAll 生成整组选择，并复用 Rust TextOp/Workbench undo、split synchronization 与保存路径；stale/已销毁/零冲突状态 fail closed。未修改 Rust/ABI。
- 覆盖 Input 1/Input 2、多冲突、覆盖部分已有侧选择、BOM/emoji/CRLF、单次 undo/redo、分屏同步、磁盘保存回读与 stale/零冲突禁用。Focused suites 18/18；完整 bash init.sh 通过（Flutter 966、Rust workspace、Clippy、build_core）；cargo fmt、Flutter analyze（0 issues）与 git diff --check 通过。
- PR CI 41909792608 四 job 全绿。Platform Availability 41909781449 的 Linux x64、Windows x64、macOS Intel x64 build/launch/package 全绿；包 artifacts 为 13361293861、13361054496、13362504934。macOS DnD 13364211629 因宿主 pointer route unavailable 明确 skip，startup 13363567297 无 crash report。Mac Rust dylib 仅 x86_64；Apple Silicon/native DnD 留 P15。发布前仍需检查 macOS Bundle Identifier 警告。
- P04.118 时点的最新 100 次 workflow 样本是 CI 100 成功/0 失败、Platform Availability 73 成功/27 失败；随后 P04.119 新 SHA 的平台 run 三平台通过。该历史窗口不是 crash rate；旧 Windows 0xC000041D 和 macOS startup SIGSEGV 无新复现，也没有声称根因修复或因果消除。无本机 GUI/Narrator。完整证据与 GitNexus coverage 限制见 docs/diagnostics/2026-11-05-p04/p04.118-merge-editor-bulk-acceptance.md 和 docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md；证据 diff 的 GitNexus 扫描触及 6 文件但无索引符号重叠，报告非 clean，按未解决映射保留。

### P04.117 / EDT-19g：Merge Editor 冲突导航与按侧采纳（完成；Apple Silicon/native 验收留 P15）

- 产品/test commit `2e29786`、本地完整 DoD 和当前分支 hosted 证据齐全。完整实现及 GitNexus 高风险/coverage 限制见 `docs/diagnostics/2026-11-05-p04/p04.117-merge-conflict-navigation-scope.md`。
- 最新 PR CI `41900518582` 四 job 通过；Platform Availability `41900505688` Linux x64、Windows x64、macOS Intel x64 build/test/launch/package 全通过。包 artifacts `13357831986`、`13358516412`、`13360141416`。Mac DnD 因 pointer route unavailable skip；启动日志无 crash report。该 Mac 包由 Intel runner 构建，Rust dylib 只有 x86_64 slice，不能作为 Apple Silicon native 证据。
- 为解决连续 ARM runner 0-step 取消，`macos-26`→`macos-15` ARM fallback 仍在 run `41898034610` 中被取消；`macos-15-intel` 成功分配并产出包。Windows 11、macOS 原生设备、Linux native DRM 等门仍待 P15；未启动本机 GUI/Narrator。

### P04.114 / EDT-19d：合并结果会话与 Rust 工作副本生命周期（完成；EDT-19 / feat-026 继续）

- 产品/test commit `c72f824` 已推送。MergeResultSession 经 Workbench factory 接入共享 Rust OpenDoc；冲突计划通过标准 Rust TextOp 和通用 undo 历史应用，多个 split view 同步；undo/redo 恢复留存投影，未知手工编辑保守地把冲突设为 unresolved。Close/save/discard/cancel、最近保存结果恢复和最后视图 teardown 均由真实 Rust 文档承载；registry 槽位复用断言通过。没有增加 Git 冲突发现、可见四栏 UI/命令或 ABI 变更。
- 定向真实 FFI 模型/Workbench 套件 15/15。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 通过（Rust 71+50、Clippy、build_core、Flutter 946）；cargo fmt、Flutter analyze 0 issues、Harness 100/100、diff check 通过。没有启动本机 GUI 或 Narrator。
- PR CI [`41835905406`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41835905406) 四 job 全绿；Platform Availability [`41835896065`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41835896065) Linux x64、Windows x64、macOS ARM64 全通过。包 artifacts：Linux `13325577130`、Windows `13325917780`、macOS ARM64 `13327727825`。Linux/Windows DnD artifacts `13325627125` / `13327406574` 通过；macOS DnD `13325819353` 因 hosted pointer route unavailable 明确 skip，保留 P15。macOS startup diagnostics `13327298339` 只有 Impeller Metal 初始化，无崩溃签名；这只是该 SHA 的非复现证据。
- GitNexus 产品 all-scope 映射 9 files / 30 symbols / 0 indexed processes / LOW；索引仍有跨语言属性与入口/调用覆盖告警，不称 graph clean。mem-probe 曾采样 Flutter 测试进程峰值 909.7 MiB；测试结束后的僵尸记录导致稳定态为 0，不能与桌面应用 baseline 比较。没有从该样本得出产品内存结论，数值优化目标仍按用户要求后置。完整范围与限制：`docs/diagnostics/2026-11-04-p04/p04.114-merge-result-session-scope.md`。
- CI 崩溃关联复核：最新 100 条普通 CI 100/100 成功，Platform Availability 69/100 成功、31/100 失败。当前提交所有 CI/platform jobs 通过；历史红灯仍需按具体步骤、退出码、系统 fault 和 crash artifact 分类。当前数据未证明反复 CI 红灯与历史 Windows `0xC000041D` 或 macOS startup SIGSEGV 有因果联系，也不把绿色样本称为崩溃修复。关联报告见 `docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md`。
### P04.113 / EDT-19c：冲突在结果文本中的 UTF-16 范围映射（已完成；EDT-19 继续）

- `editor-merge::MergeProjection`、JSON FFI 和 typed Dart bridge 为每项冲突增加当前 projection 的 `resultStartUtf16` / `resultEndUtf16`；Rust/Dart ABI 同步由 v38 升到 v39。未解决项指向 base fallback，已解决项指向选中 input；范围有序、在 result 内，并逐字符验证其切片等于对应贡献。
- 产品 commit `efa4288` 已推送；边界用例 follow-up `d32f5e6` 已推送。覆盖多冲突、前序冲突解决后的范围移动、同位置空 base 的竞争插入、删除、零长度贡献、emoji/代理对、BOM、CRLF/CR/LF 与末尾换行有无。Rust merge 16、core FFI 4、真实共享库 Flutter FFI 6 项通过。
- 完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 通过（Rust workspace、Clippy、build_core、Flutter 931）；`cargo fmt --all -- --check`、Flutter analyze、`git diff --check`、feature JSON 检查通过。
- PR CI [`41805567652`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41805567652) 四 job 全绿。Platform Availability [`41805559426`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41805559426) 的 Linux x64、Windows x64、macOS ARM64 build/test/launch/package jobs 全通过；包 artifacts：Linux `13309658363`、Windows `13309679326`、macOS `13310188443`。Windows P03.7 交互套件此轮通过、窗口正常关闭；macOS DnD 因 hosted pointer route unavailable 跳过，保留 P15。
- CI 关联报告刷新为最新 100 条：常规 CI 100/100 成功；平台可用性 66 成功、34 失败。最新红灯 run `41695384851` 的 Linux/Windows jobs 成功，macOS job 在任何步骤运行前取消；最近实际执行的 Windows 红灯是 MSAA 欢迎文本断言且进程 exit 0。三次旧 P03.7 `errno 32` 清理失败已通过 watcher cancellation 时序缓解并在 Windows hosted suite 连续通过两次；句柄原始所有者仍未确认。当前 CI 红灯没有历史 Windows `0xC000041D` 或 macOS SIGSEGV 的崩溃签名；绿色重放只是不复现证据。三个旧 Windows P03.7 50,000 行 fixture teardown 失败（`41386803238`、`41372382625`、`41306842578`）均有 `errno 32` 文件仍被占用；最新 Windows P03.7 通过属于未复现，不等于根因已修复。下一步先追踪 workspace/document/测试夹具句柄释放，再开下一功能切片。近期失败没有应用崩溃签名；历史 Windows `0xC000041D` 和 macOS SIGSEGV 仍独立跟踪。见 `docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md`。
- GitNexus UNKNOWN/HIGH/CRITICAL 与 all-scope 过度扩展告警保持原级别，未把文本搜索证据解释成 clean scan。暂存文档的 GitNexus all-scope 两次结果不一致：首次 6 files / 8 symbols / 233 processes / CRITICAL（样例为无关 Build/RunBuildCommand/InitState 流程），刷新索引后复扫为 6 / 8 / 0 / LOW。保留较高 CRITICAL 和 coverage 警告，不称 clean。完整范围、实现和 hosted 证据见 `docs/diagnostics/2026-11-04-p04/p04.113-merge-result-range-ffi-scope.md`。PR #2 仍 OPEN/draft；本机未启动 GUI 或讲述人。

### P04.112 / EDT-19b：三方合并投影 FFI 契约（已完成；EDT-19 继续）

- 范围：新增无状态 JSON C ABI `alula_merge_project_json` 与 typed Dart bridge，输入 base/input1/input2、accept-all 和逐冲突选择，输出完整 result/conflicts/unresolved count；Rust/Dart 握手统一升到 ABI v38。不改 `DocRegistry`/`AlulaDoc` 编辑保存语义，不做工作台 UI、Git 冲突发现、导航/combine/Multi Diff。详见 `docs/diagnostics/2026-11-04-p04/p04.112-merge-ffi-contract-scope.md`。
- 已新增无状态 `alula_merge_project_json`，Rust/Dart ABI 同步为 v38；冲突候选、确定性 id、0-based/end-exclusive base 行范围、未解决计数、accept-all 与逐冲突覆盖均由真实 C ABI 往返。请求 16 MiB、响应 32 MiB、逐冲突请求 1,024 项上限；JSON/模型/重复或未知 id 错误不返回部分结果，Dart 按 Rust 所有权合同释放输出。没有修改 `DocRegistry` 或 `AlulaDoc` 行为。
- 验证：Rust FFI 三用例 3/3；真实共享库 Dart→Rust 用例 4/4；完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 通过（Rust workspace、Clippy、build_core、Flutter 929）；`flutter analyze --no-pub` 零问题；`cargo fmt --all -- --check`、`git diff --check`、`feature_list.json` JSON 校验通过。PR CI `41794075155` 四 job 全绿；Platform Availability `41794067407` 的 Linux x64、Windows x64、macOS ARM64 build/test/launch/package 全通过。包 artifacts：Linux `13303914267`、Windows `13304932299`、macOS `13304649644`。Windows 交互、剪贴板、可访问性和关闭检查通过；macOS 原生 DnD 因 hosted pointer route unavailable skip（artifact `13305996091`，保留 P15）；macOS startup diagnostics `13304833892` 无 crash report。Evidence commit 前 GitNexus 在 product HEAD `e08bfe9` 刷新为 9,959 nodes/302 clusters/379 flows（增量刷新间 edge count 不稳定，未作为证据）；文档-only all-scope 输出在刷新间不一致：一轮六个文档无索引符号重叠且标记 not clean，另一轮识别出 `session-handoff.md` 的 3 个章节符号、0 processes、LOW。保留图映射为未解析；产品代码 all-scope 扫描仍为 CRITICAL。覆盖警告：跳过 5 个 >512 KiB 文件、760 个跨语言 property unresolved、815 个未排名 entry candidates、369 个 skipped callees、13 个 budget-cut walks。
- CI 崩溃线索复核：之前 Platform Availability `41695384851` 的 macOS job 在分配 runner 前零步骤取消；Windows ARM run `41626759894` 的红灯是第二视图编辑/保存断言失败，进程正常退出且无崩溃签名；paced 重放 `41627307864` 通过。本次 `41794075155` 与 `41794067407` 均全绿（macOS DnD 的明确 skip 除外），无新 crash signal。此前红灯可降低 CI 稳定性，但没有证据表明它们导致或复现历史 Windows `0xC000041D`、macOS 启动 SIGSEGV；绿色 smoke 也不构成历史崩溃修复结论。详见 `docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md`。
- 阶段提交：产品 `e08bfe9` 与证据 `577a7ac` 已推送；handoff `da57282` 已推送。PR CI `41794075155`、`41797888015`、最新 `41798778875` 均四项全绿。Platform Availability `41794067407` 三平台全绿（macOS DnD pointer route skip 仍留 P15）。PR #2 仍 OPEN/draft。下一项 P04.113 只实现结果范围映射契约。
- GitNexus 预编辑（UID-bound）：`ALULA_ABI_VERSION` 为 UNKNOWN；`alula_abi_version` 的 name-based impact 错配到 Cargokit `BuildCMakeCommand`，path-specific context 因 callable-value probe 未运行而 lower-bound，刷新间也出现空结果/异常 UID，故 export impact 保持 UNKNOWN；文本搜索确认真实 Rust/Dart 握手。`AlulaFfi` CRITICAL（2 direct、135–141 flows/20 modules）；`AlulaCore` HIGH–CRITICAL（17 direct、0–139 flows/20 modules）；`AlulaDoc` HIGH–CRITICAL（17–19 direct、0–141 flows/20 modules）；`DocRegistry` CRITICAL（1 direct、135 flows/20 modules）。跨刷新结果不稳定时保留最坏风险；summary-only/capped 输出省略 flow 轴时不能当作 all-clear。workbench 超大文件跳过和跨语言/flow coverage 限制保留。

### P04.111 / EDT-19a：Rust 三方合并投影模型（已完成；EDT-19 继续）

- 新增依赖零、无 GUI 的 `crates/editor-merge` workspace crate。以 base/input1/input2 计算有界 Myers 行投影：单侧与相同 overlap 自动应用；仅真正重叠的差异形成冲突，初始 result 使用 base；支持逐冲突与 accept-all 选择 input1/input2，并可读 unresolved count。范围上限：三输入合计 8 MiB UTF-8、每侧 8,192 行、每次 diff 2,000,000 个活动 trace cell、两侧合计 4,000,000 work step、1,024 conflicts、16 MiB 保留 projection。
- 插入/替换边界可自动组合；邻接但独立的改动保持在冲突区域外。输出保留 BOM、emoji、CRLF、CR 与 final newline。所有限额失败/未知 conflict id 原子报错，不返回部分 projection。暂不接 FFI/ABI、工作台路由/界面、Rust OpenDoc 保存、组合/导航或 Git；因此 EDT-19、`feat-026` 仍未完成。
- `cargo test -p editor-merge` 14/14 通过；完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 通过（Rust workspace、Clippy、build_core、Flutter 925）；`cargo fmt --all -- --check`、`git diff --check`、`app/` `flutter analyze --no-pub`（0 issues）通过。
- 产品 commit `0c261b2` 已推送。PR CI [41782417039](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41782417039) 四个 job 全绿（Rust Ubuntu/Windows、Flutter analyze/test、Harness）。Platform Availability [41782412210](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41782412210) attempt 2 的 Linux/Windows/macOS ARM64 均通过 build/test/launch/package；包 artifacts：Linux `13300425218`、Windows `13300471052`、macOS `13301288193`。Attempt 1 仅 macOS 的 GitHub ArtifactService `CreateArtifact` 五次超时；只重跑失败 job 后成功，记录为瞬时 artifact 服务故障，不是应用崩溃。CI 证据和详细诊断见 `docs/diagnostics/2026-11-04-p04/p04.111-three-way-merge-core-scope.md`。
- GitNexus 刷新索引：9,941 nodes / 20,756 edges / 299 clusters / 446 flows；仍跳过 >512 KiB 的 workbench 文件，保留 743 个跨语言 property unresolved、800 个未排名 entry candidates、367 个 skipped callees、13 条 budget-cut walks。产品提交前 all-scope 扫描汇总 9 files / 31 symbols / 387 flows / CRITICAL；workspace/build/init 传播较广，未更改既有编辑符号或 build script。索引覆盖局限和完整风险见阶段诊断。
- 该切片仅实现 core projection，不含工作台/保存。EDT-19 与 `feat-026` 仍 in-progress；下一项应为 Merge Editor 工作台/结果文档生命周期注册独立范围，依照 docs/03 单项推进。历史 Windows `0xC000041D` 与 macOS SIGSEGV 仍独立未定位；绿色 CI/重跑不等于 crash 修复。未启动本机 GUI/讲述人。

### P04.110 / EDT-18f：Explorer 多选 Compare Selected（已完成）

- 已实现固定 Code-OSS compareSelected 的 Explorer 双选入口：Windows/Linux Ctrl-click、macOS Cmd-click 切换文件，Shift-click 选择展开树中的可见文件区间；plain click 保留打开文件行为。恰好两项不同普通文件时，点击已选行的菜单才出现 Compare Selected；选择次序决定 original / modified。比较复用冻结原文快照与 Rust 可编辑 modified OpenDoc 路径，保存回读正确。产品 commit efd1ce1 与范围登记 commit 9c4c3fe 已推送。
- 新增两项跨平台目标 Widget 测试覆盖顺序、dirty original、编辑/保存 BOM+CRLF+emoji、macOS Cmd/Shift 和单项/三项菜单 gating。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 通过（Flutter 925、Rust workspace、Clippy、build_core）；cargo fmt、Flutter analyze（0 issues）、Harness 100/100、diff check、Explorer 专项 13/13 通过。
- PR CI [41774434607](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41774434607) 全四 job 通过，含 Flutter 925。Platform Availability [41774429349](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41774429349) 的 Linux x64、Windows x64、macOS ARM64 build/test/launch/package 全通过；Linux/Windows DnD、Windows P03.7/UIA/MSAA/graceful close 通过。包 artifacts：Linux `13296362503`、Windows `13296383113`、macOS ARM64 `13296269888`；DnD artifacts：Linux `13296357485`、Windows `13296637171`、macOS `13297250622`。macOS DnD因 synthetic pointer route unavailable 而 skip，保留 P15；启动 artifact `13296199926` 只有 Impeller 初始化行，无 crash report。绿色 smoke 是不复现证据，不是历史崩溃修复结论。PR #2 保持 OPEN/draft；不启动桌面 GUI 或讲述人。
- CI/崩溃线索：旧 Windows 发行包关闭时 `0xC000041D` 与 macOS 启动 SIGSEGV 是真实历史崩溃；近期多数红灯为 runner/排队/输入丢字符/断言，不含崩溃信号。CI 稳定性可改善回归信号，但不得将绿色重跑记成 crash fix。见 `docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md` 与本阶段报告。
- 最终 GitNexus all-scope scan：2 files / 4 symbols / 17 affected processes / CRITICAL；路径标签仍有过连线。预编辑 `_openTreeFile` CRITICAL，若干目标 UNKNOWN；具体影响和索引覆盖限制保留在 `docs/diagnostics/2026-11-04-p04/p04.110-explorer-compare-selected.md`，未将图上的空结果视为无影响。

### P04.109 / EDT-18e：比较编辑器块与选区回退（已完成；P04 继续）

- 已实现固定 Code-OSS diffEditor.revert：diff hunk 的 Revert Block、modified-side selection 的 Revert Selection，以及通过命令面板触发的焦点 Revert。工具栏行与精确 diff hunk 映射，命令按当前 caret/selection 与 modified-side 行范围定位；macOS 命令面板使用 Cmd+Shift+P，Windows/Linux 使用 Ctrl+Shift+P。
- 操作只把冻结 original snapshot 写入 modified Rust OpenDoc。修改通过版本检查的 Rust 文本事务原子提交，形成一个 undo grouping，支持撤销/重做、兄弟视图同步、保存与磁盘回读。stale/approximate/budget fallback、活跃 IME、文档关闭和 identity/version 变化均在修改前拒绝。未修改 diff model、Rust/FFI/ABI 或保存协议。
- 五项范围映射单测与五项工作台 widget 测试覆盖 UTF-16/CRLF、空行插删、selection/hunk 映射、命令面板、undo/redo、兄弟视图、BOM/non-BMP 保存回读及 IME blur 时拒绝旧 diff。完整 init.sh 通过：Rust workspace、Clippy、build_core、Flutter 923；cargo fmt、Flutter analyze（0 issues）、diff check 通过。未启动桌面 GUI 或讲述人。
- GitNexus 最终代码扫描：5 files / 18 symbols / 3 flows / MEDIUM；预编辑 computeDiffViewModel CRITICAL 与图覆盖限制保留。产品/测试提交 2b671e5 已推送；PR CI 41767192131 四 job 全绿（Flutter 923）。Platform Availability 41767186847 的 Linux x64、Windows x64、macOS ARM64 build/test/launch/package jobs 全绿；Linux/Windows DnD 通过，Windows UIA/MSAA 与 graceful close 通过。macOS DnD artifact 13294480227 记录 hosted pointer route unavailable、交互被 skip，原生 macOS DnD 留 P15；macOS startup artifact 13294295957 只有 Impeller 初始化行。包 artifacts：Linux 13292689699、Windows 13294185107、macOS ARM64 13293522849。当前绿色与无 crash report 只是不复现证据，不声称修复历史崩溃。未启动本机 GUI 或讲述人。
- 固定上游、实现、本地/hosted 证据与崩溃归因见 `docs/diagnostics/2026-11-04-p04/p04.110-explorer-compare-selected.md`、`p04.110-explorer-compare-selected-scope.md` 与 `docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md`。P04.110 完成；进入下一 slice 前仍须按 docs/03/docs/11 单项分解和登记。PR #2 保持 OPEN/draft。

### P04.108 / EDT-18d：Explorer 单资源两步比较（已完成；P04 继续）

- 已实现固定 Code-OSS 1.145.0 Explorer 单资源 `selectForCompare` → `compareFiles`：原始快照在选择时冻结，已打开原文件取 Rust 权威当前文本，否则经 Rust workspace decoder；第二个 Explorer 文件绑定 Rust 权威 `OpenDoc`，复用 P04.107 可编辑预览。目录不显示动作，当前已选资源不显示第二步动作；工作区根、canonical path、文档身份/version、IME、文件字节、全文 UTF-16 与差异预算均受校验，过期或超限整次拒绝并给出状态。比较预览内也接入当前 `file.save` 快捷键。未改 Rust/FFI/ABI/保存协议；多资源 `compareSelected`、Open Editors/tabs、apply/revert 和三方/Multi Diff 仍排除。
- 六项新增 widget tests 通过，覆盖 BOM+emoji+CRLF 磁盘解码与冻结、dirty original、读取期间源文档变更、目录/二进制/删除/切换工作区、2,000,000 UTF-16 上限、行预算超限整次拒绝，及 Rust 编辑/预览内 Ctrl+S 保存回读。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 913）；`cargo fmt --all -- --check`、`flutter analyze --no-pub`（0 issues）、Harness（100/100）和 diff check 通过。headless suite 在已有 saved-compare close-race fixture 输出一条非失败 `UnknownDoc`，不构成崩溃证据。未启动桌面窗口或讲述人。
- 第六测试提交 `11a494e` 的 PR CI [41758044540](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41758044540) 四个 job 全绿。Platform Availability [41758034721](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41758034721) 的 Linux x64、Windows x64、macOS ARM64 job 全绿：Linux 发布/剪贴板/拖放/Xvfb 启动通过；Windows 发布/可见客户区/P03.7 交互/拖放/剪贴板/UIA-MSAA/graceful close 通过；macOS analyze/tests、ARM64 Release、剪贴板、启动和打包通过。包 artifact：Linux `13288599908`、Windows `13289171782`、macOS ARM64 `13289098296`；macOS startup diagnostics `13289078404`，原生 DnD diagnostics Linux/Windows/macOS `13289286604`/`13289496676`/`13288899954`。macOS 包是 hosted 构建证据；本机无 macOS，原生设备交互仍留 P15。
- CI/crash 复核：旧 Windows ARM 重放红灯来自合成键盘丢字符，退出码 0、无应用故障/转储；一次 Platform 红灯在 macOS runner 启动前零步骤取消。历史 Windows `0xC000041D` 与修复前 macOS SIGSEGV 为独立真实崩溃证据。P04.108 不改启动/窗口关闭路径；当前全绿只说明覆盖路径回归通过，不作为崩溃修复证据。GitNexus 实现前 CRITICAL/HIGH/UNKNOWN 与索引覆盖限制保留，提交前需刷新并执行 all-scope change analysis。
- 设计、固定上游、图谱范围与完整证据见 `docs/diagnostics/2026-11-04-p04/p04.108-explorer-compare-scope.md`、`p04.108-explorer-compare.md` 与 `docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md`。本子项完成，P04 / EDT-18 后续能力仍开放。

### P04.107 / EDT-18c：活动文件比较的修改侧可编辑（已完成；P04/EDT-18 继续）

- Compare with Clipboard / Compare with Saved 的 modified pane 现在编辑同一 Rust 权威活动文档；original clipboard/disk snapshot 只读，动态 diff、同文档双视图、selection/undo/redo/dirty/savepoint、保存回读与生命周期 race 维持一致。动态 diff 受 UTF-16、2,000,000 units 与现有行/row/work 预算约束，超限时保留 Rust 编辑并显示完整 fallback；没有改 Rust/ABI/保存协议。固定上游 CompareWithClipboardAction 将活动文件作为 modified resource 打开：https://github.com/microsoft/vscode/blob/4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e/src/vs/workbench/contrib/files/browser/fileActions.ts#L820-L868。
- 产品 commit `945d9576b889cd312689b9462c1b5e0d9c110a80` 已推送；独立测试 commit `8c294309ee469463ac78f0830484fef6cbe42bc3` 补充插入/删除/替换与 IME preedit/commit 用例并已推送。Saved compare focused 14/14、compare suites 22 项、全 Flutter 907 项与本地 `bash init.sh`、当前 `bash init.sh --fast` 均通过；Flutter analyze 0 issues，cargo fmt、Clippy、build_core 与 Harness 100/100 通过。
- PR CI `41740385635`（产品）及 `41741561799`（含补充用例）四 job 全绿。Platform Availability 产品 run `41740379438` 与 follow-up run `41741552975` 的 Linux x64、Windows x64、macOS ARM64 build/launch/package 均通过。最新包 artifacts：Linux `13282810395`、Windows `13282375945`、macOS `13282177699`；Linux/Windows 原生 DnD通过，Windows 可见客户区、P03.7 交互、UIA 与 graceful close 通过。macOS 原生 DnD hosted pointer route unavailable，设备 gate 保留 P15。runner 断连红灯 `41719529276` 同 SHA attempt 2 的 Windows Format/Clippy/tests/10× LSP fixture 全通过；原始失败没有应用 crash signature。完整测试、GitNexus 风险与崩溃关联见 `docs/diagnostics/2026-11-04-p04/p04.107-editable-compare.md` 及 `docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md`。
- 开工前 GitNexus impact 的 `SnapshotComparePreview` 为 LOW；`computeDiffViewModel`、`RustTextInputField`、`_refreshSiblingViews`、`_SnapshotCompareBinding` 为 CRITICAL；`CommandService` 与 compare handlers 为 UNKNOWN。all-scope product scan 5 files/28 symbols/442 process-flow matches/CRITICAL；测试文件无索引 symbol overlap 不能当 clean。433 跨语言 property sites、1,006/1,206 flow candidates 未解析及 15 budget-cut walks 保留未解决，报告详载。
- P04.106 / EDT-18b 已完成，详见下方记录；代码 SHA fe6c13fe76a891eaceffa95025e2f073cffdadfa 的 PR CI 41727303547 与三平台 Platform Availability 41727292646 通过；docs evidence SHA e4974a08a3b40ec07b0248025d95c803393dd01a 的 PR CI 41731775379 也通过。macOS 包 artifact 已生成，hosted 原生 DnD 因指针路由不可用仍待 P15 设备验证。

### P04.106 / EDT-18b：活动文件与磁盘已保存版本比较（此前完成）

- 固定 Code-OSS workbench.files.action.compareWithSaved 已接入 File/命令面板及 Ctrl+K、D；macOS 为 Cmd+K、D。磁盘快照为 original，Rust 权威活动文本为 modified，打开只读 side-by-side 预览；stat 先行限制 6,000,016 bytes，合并输入不超过 2,000,000 UTF-16，并复用差异模型预算。文档切换、编辑、关闭，缺失/二进制/超限磁盘文件均取消整次预览，不写回文档或磁盘。
- 保存比较 widget 9/9；完整 bash init.sh 全绿：Rust workspace、Clippy、core build、Flutter 901；cargo fmt --all -- --check 与 flutter analyze --no-pub 通过（0 issues）。本次启动守则 bash init.sh --fast 也全绿。没有启动本机 GUI/Narrator。
- PR CI [41727303547](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41727303547) 在 SHA fe6c13fe76a891eaceffa95025e2f073cffdadfa 四 job 全通过。Platform Availability [41727292646](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41727292646) 的 Linux x64、Windows x64、macOS ARM64 build/test/startup/package job 全通过；包 artifacts：Linux 13274942383、Windows 13275866747、macOS 13274164639。
- Linux/Windows hosted native move/copy/external-text DnD 都成功，diagnostics 分别为 13273658708 和 13274418074。macOS 包与启动 smoke 成功，但 DnD artifact 13275379020 显示 hosted CGEventPostToPid pointer route: false、交互跳过，macOS 原生 DnD 仍留 P15。macOS startup artifact 13275923616 只有 Metal/Impeller 初始化行，无 crash report；12 秒存活后由 harness SIGTERM 清理。Bundle ID com.alula.alula_app 的无效下划线 warning 留给 release packaging 修正。
- 最近 100 条 branch Actions 记录：regular CI 69/70 成功（唯一 runner communication failure 为 41719529276；稍后的 41727303547 在另一提交上通过，不是同 SHA 重跑）；Platform Availability 23/24 成功（唯一失败 41695384851 是 macOS runner 分配前零步骤取消）；Windows artifact validator 1/6 成功，5 个旧断言失败都因 SendKeys 丢首字符，进程 exit 0 且无 crash dump。不同红灯按 runner、排队或测试输入问题分类；历史 Windows/macOS 真崩溃及证据限定见 docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md。
- GitNexus 风险边界保持不变：大文件跳过、跨语言 property/flow 预算告警未解除；全量 changes 仍为 CRITICAL/UNKNOWN 风险证据，不声称 clean scan。P04.106 不修改启动/关闭路径，也不声称修复 crash。
- P04.106 本地与 hosted DoD 已完成，证据页：docs/diagnostics/2026-11-04-p04/p04.106-compare-with-saved.md。P04 / EDT-18 仍在进行；下一项先从总计划中分解为独立 DoD 并登记到 docs/03，再开始实现。

### P04.105 / EDT-18a：活动文件与剪贴板文本比较预览（此前完成）

- 完成 P04.104 / EDT-17l：inline unchanged-region folding 默认关闭，严格 source row 映射，3 行上下文/20 行逐次展开。代码 `43e35cd`，本地 full init.sh (Flutter 881)、analyze 0、focused 9/相关回归 46、GitNexus all-scope detect 保留 CRITICAL。PR CI `41706323129` 与 Linux/Windows/macOS Platform Availability `41706312269` 通过；P04.104 证据提交 `26cdf35` 的 PR CI `41709174313` 四 job 也全部通过（Harness、Linux/Windows Rust、Flutter analyze、881 tests）。平台包 artifact：Linux `13266685006`、Windows `13267056042`、macOS `13267221143`。Linux/Windows native DnD 与 Windows UIA/MSAA/graceful close 通过；macOS hosted DnD pointer route unavailable，device gate 保持 P15。
- 当前 SHA 无 crash signal/dump 或非零应用退出；P04.104 不涉及启动/关闭路径，不能作为 crash fix。历史真实 Windows/macOS 崩溃与 ARM SendKeys assertion race 分开记录，详见 `docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md`。
- P04.105 / EDT-18a 完成：活动文件与剪贴板只读 side-by-side 比较；F1/File 与 Ctrl/Cmd+K,C；异步 clipboard 后复核 view/id/resource/version，关闭、切换、编辑均取消；2M UTF-16 与 DiffViewModel 行/row/work 预算超限整体拒绝。完整 `bash init.sh`（Rust workspace、Clippy、build_core、Flutter 891）、`cargo fmt --all -- --check`、`flutter analyze --no-pub`（0 issues）与 focused suites 通过。代码 commit `f1d204a5c3a0414ce4fb7edd6063efaeeb3ef290` 已推送；PR CI [41713133917](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41713133917) 四 job 全绿（Flutter 891）；Platform Availability [41713121910](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41713121910) Linux x64、Windows x64、macOS ARM64 build/test/startup/package 全成功。Artifacts: Linux `13268317746`, Windows `13269382552`, macOS `13269977828`; Linux/Windows DnD 23/13 events 与三种 drop 结果均通过，Windows 1028×711、96 DPI、WM_CLOSE exit 0。Linux smoke 的 124 与 macOS smoke 的 SIGTERM 15 均由 watchdog 在进程存活 12 秒后按设计发出，macOS startup artifact `13270312636` 只有 Impeller 初始化行、无 crash report。macOS hosted DnD pointer route unavailable 保留 P15；构建出现 `com.alula.alula_app` 无效 Bundle ID warning，后续 release packaging 修正。完整证据与 crash 边界见 `docs/diagnostics/2026-11-04-p04/p04.105-clipboard-compare-preview.md`。
- 关闭竞态测试捕获到已有 minimap 后台 overview 请求在文档关闭后收到 `UnknownDoc`，现有 catch/log 处理，测试通过，无未捕获异常或进程崩溃证据。记为下一步 minimap async-close 诊断；不扩大 P04.105 代码范围。

### P04.104 / EDT-17l：Git Diff inline 未变区域折叠（已完成）

- 固定 Code-OSS 1.145.0 默认 hideUnchangedRegions=false、上下文 3 行、最少隐藏 3 行、reveal 20 行；inline 每视图 toggle 默认关闭。只折叠同 hunk 内 changed runs 之间不少于 9 行的 context，边缘各保留 3 行；导航按 source row 映射到折叠后的可见行，映射不一致时整体回退。
- 独立 Dart projection + Git Diff inline view 已实现：不跨 hunk/file，不折叠 changed/metadata/marker/leading/trailing context；patch 更新清理开关和 reveal 状态；不改 parser/Rust/ABI/side-by-side/持久化/P14。代码 commit `43e35cd2124b8a936c64876f9592e5f7674835ee` 已推送。
- Focused 投影/widget 9/9；相关 Git Diff patch/whitespace/navigation/moved-block 回归 46/46；`bash init.sh` Rust workspace 71+46、Clippy、build_core、Flutter 881 全通过；Flutter analyze 0、cargo fmt、git diff check、Harness 100/100、JSON 校验通过。
- PR CI `41706323129` 四 job 全通过；Platform Availability `41706312269` 的 Linux x64、Windows x64、macOS ARM64 job 全通过。Linux/Windows Release、clipboard、DnD、启动，Windows UIA/MSAA 和 graceful close 均成功；macOS ARM64 Release/package/startup 成功。Packages: Linux `13266685006`, Windows `13267056042`, macOS `13267221143`; Linux DnD `13265773731` (23 events), Windows DnD `13267245821` (14 events), macOS DnD `13267476544` 明确记录 hosted pointer route 不可用，因此 macOS device DnD 仍未验收。当前 SHA 无 crash/非零退出证据；此 UI slice 也未触及启动/关闭路径。详见 docs/diagnostics/2026-11-04-p04/p04.104-inline-unchanged-regions.md 和 docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md。
- 编辑前 GitNexus GitDiffPatchView/State impact UNKNOWN、共享 projection CRITICAL；实现后 detect-changes 仍为 CRITICAL（4 files、7 symbols、434 flows），新 projector impact 44 nodes/43 direct/CRITICAL。保留图谱风险；精确 rg 确认单一 workbench 产品入口与测试调用点。

### P04.103 / EDT-17k：Git diff moved-block side-by-side 视图（已完成）

- 完成严格的 patch source row → projection side-by-side row 映射；映射不一致时所有 moved marks 整体 fallback。每视图 toggle 默认关闭；side-by-side 开启后绘制原/修改边框和中心连接线，inline/raw fallback 不显示，patch 更新会清掉旧投影。Alula 每视图入口与 Code-OSS 全局 diffEditor.experimental.showMoves 设置位置不同，持久化未纳入本切片。
- 25 个 focused projection/view/patch 测试通过。完整 bash init.sh 通过：Rust workspace、Clippy、build_core、Flutter analyze 0 issues、Flutter 872 tests；cargo fmt、git diff check、Harness 100/100 和 feature_list.json 校验通过。代码 commit 56b343e3b19a9e4adc360e24f7107beeae9d9756 已推送。
- PR CI run 41700110715 四 job 全绿。Platform Availability run 41700098639 的 Linux x64、Windows x64 与 macOS ARM64 jobs 全绿；Windows P03.7 交互、DnD、clipboard/accessibility/graceful close exit 0 均通过。macOS package/startup 成功；hosted synthetic pointer route 不可用，因此 macOS 原生 DnD 仍是 P15 device gate。
- 包 artifacts：Linux 13262593289、Windows 13262834152、macOS ARM64 13265030361。macOS startup diagnostics 13263044741。报告：docs/diagnostics/2026-11-04-p04/p04.103-moved-block-view.md。
- GitNexus 保留 UNKNOWN/CRITICAL：代码 all-scope 4 files / 10 symbols / 432 flows / CRITICAL，仅显示前 10；新增 projection function impact 报 41 上游节点并包含与产品函数无文本引用的异名类型。精确 rg 确认产品入口只在 git_diff_patch_view.dart，其他引用均为测试；不降级告警。

### Windows ARM artifact validator 输入首键问题（已通过同工件复验）

- 用户指出 CI 反复失败可能与崩溃有关。2026-11-03 的五个 Windows 11 ARM workflow_dispatch artifact replay runs 41623366222、41624838142、41625760177、41626282817、41626759894 都因第二视图编辑/保存断言失败；不是常规 PR CI。
- run 41626759894 的浅色工件 13226531608 记录输入后四个 MSAA editor values 均为换行后 `iew-2`，自动输入漏掉首字符 `v`，保存前精确文本断言失败；同 run 深色工件 13227025780 的 `view-2` 保存回读成功。失败 session 正常关闭、exitCode=0，Application Fault 和 crash dump 为空，因此这五次重验失败不是应用崩溃证据。
- validator commit `34f1511` 在 Enter 后等待 350 ms，并把 SendKeys 文本改为逐字符 100 ms 间隔；同一旧 Release artifact 的复验 run [41627307864](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41627307864) 浅色/深色两 job 均通过，四个视图同步并保存回读精确 `view-2`，gracefulClose=true、exitCode=0，crash diagnostics 为空。保持精确文本断言；这是 hosted ARM 验收输入稳定化，不是应用 crash 修复。详见 docs/diagnostics/2026-11-04-p04/p04.103-moved-block-view.md、docs/diagnostics/2026-11-03-p04/p04.92-win11-arm-current-artifact.md 与 docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md。

### P04.102 / EDT-17j：Git diff moved-block 配对模型（模型切片完成）

- 新增纯 Dart 有界模型，从同文件、不同 hunk 中唯一配对首尾空白等价的删除/新增块；默认长度门槛 3 行/15 UTF-16 units，重复候选、近似编辑、同 hunk 和跨文件不标记。保留原/修改行号与 patch-row 映射；超过 2,000,000 输入 units、16,384 rows 或 4,000,000 candidate text work 时完整 fallback。尚未接入产品 view/config，因此 UI 没有显示 moved-block 装饰。
- 代码与模型证据 commit `0959e3c0a24ab5776a9575c3e709ad39d642da53` 已推送至 `codex/vscode-parity-p00`。13 个定向 Flutter 测试通过；`cargo fmt --check` 与完整 `bash init.sh` 通过（Rust workspace/Clippy/build_core、Flutter analyze 0 issues、Flutter 865 tests）。
- PR CI [`41695398743`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41695398743) 四 job 全绿。Platform Availability [`41695384851`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41695384851) Linux x64、Windows x64 jobs 全绿；Linux package/DnD artifacts `13261255894`/`13261180829`，Windows `13262211045`/`13261241203`。macOS ARM64 job 后在 queued 阶段被取消且零步骤执行，故该 workflow 整体为 failure；未运行应用，不能归因于应用崩溃，也不计为 macOS 通过。物理 macOS DnD 仍属 P15。
- 相同 1,965,278 UTF-16 / 16,382 row headless fixture 经 tools/mem-probe：parser-only 末次 PSS 178.8 MiB、模型 181.2 MiB（+2.4 MiB）；不是产品进程占用，不调整 P14 数值目标。GitNexus all-scope 9 files / 29 symbols / 430 affected flows / CRITICAL，输出仍只列前 10；全仓精确搜索未发现产品运行时 callsite。保留图谱风险，不将其解释为低风险。诊断：[`p04.102-moved-block-model.md`](docs/diagnostics/2026-11-04-p04/p04.102-moved-block-model.md)。
- 本轮 PR CI 无失败或崩溃信号；Platform Availability 的失败仅来自 macOS runner 在 queued 阶段被取消（零步骤），没有应用进程可产生崩溃信号。模型未接入 workbench，不触及启动/窗口关闭/插件生命周期，不能证明修复历史崩溃。PR #2 保持 OPEN/draft；未启动本机 GUI/Narrator。
- 用户补充怀疑反复 CI 失败可能与应用崩溃相关。后续遇到失败时，应按同一 SHA 对照进程退出码、crash signature/dump 与 runner 日志，区分真实进程崩溃、断言失败、超时及 runner 排队；重跑通过不作为修复证据。历史记录见 `docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md`。

### P04.101 / EDT-17i（已完成注册范围）

- 固定 Code-OSS 1.145.0 的 diffEditor.ignoreTrimWhitespace=true 已接入 Git unified diff：逐 hunk 投影首尾空白等价行，side-by-side 保留双方原文与行号；内部空白继续着色，超限/映射不一致时完整 raw patch fallback。实现与 DoD 见 docs/03-里程碑计划与验收标准.md。
- 实现 commit e39a648ad7af538d45eeb5ac0a0d32515cae67fc 已推送。本地完整 DoD 通过，Flutter 852 项全绿；focused projection/patch suite 22 项，Flutter analyze 0 issues。证据/state commit 2f390e0 已推送，其 PR CI run 41690547161 四 job 全绿。报告：docs/diagnostics/2026-11-04-p04/p04.101-git-diff-trim-whitespace.md。
- PR CI run 41687279291 四 job 全绿：Harness、Ubuntu/Windows Rust、Flutter analyze 与 852 tests。Platform Availability run 41687266257 三平台 job 全 success。Linux x64 Release/clipboard/DnD（22 pointer events）/Xvfb launch 通过，artifacts 13255511248/13256755398；Windows x64 Release/launch、P03.7 interaction、clipboard、DnD（11 events）、UIA/MSAA 和 graceful close exit 0 通过，artifacts 13255204860/13255244745；macOS ARM64 Flutter 852、Release/clipboard/core signing/package 与 12 秒启动 smoke 通过，package/startup artifacts 13256467168/13256402126。macOS DnD 因 CGEventPostToPid pointer route=false 明确 skip，artifact 13255502756；设备级验收仍属 P15。此轮没有新的 crash 信号；smoke 结束处 SIGTERM 由脚本主动发送，不是崩溃。
- 单次受限 headless Dart 模型样本的尾段 private 为 baseline 183.1 MiB、candidate 187.2 MiB（约 +4.1 MiB）；不是桌面应用或真实项目测量，仅登记给 P14。500 MiB 数值目标仍暂停。
- CI 崩溃相关性按证据区分：4 个修复前 macOS SIGSEGV/exit 139 的 .ips 栈指向 engine-context registry readiness race；9f2c70a 后 49 次 hosted 平台成功运行无复现，支持针对性缓解但不是受控证明。平台输入路由与普通断言红灯不能归类为崩溃。报告：docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md。本地未启动桌面 GUI 或讲述人。

### P04.100 / EDT-17h：F1 差异导航命令（已完成注册范围）

- 固定 Code-OSS 1.145.0 F1 action ID 已校正为 editor.action.accessibleDiffViewer.next/prev；新增本地化命令并接入现有 CommandService/QuickInput。命令只在 Git Diff 面板 tab 活动且解析出可导航差异时出现；点击复用 GitDiffPatchView 当前 index、环绕、滚动揭示和播报路径，每次执行一个方向。
- 新的 GitDiffPatchNavigationController 仅持有一个当前 view 的有界回调；状态销毁时按 owner detach。命令上下文随 TabController 变化和 patch parser availability 更新。没有 Rust/ABI、文本、diff parser/模型或内存预算改动。
- 新增 3 个 palette widget 用例，连同导航套件 11/11 通过；覆盖 next/previous exactly-once、环绕、side-by-side、fallback/no-change 与 inactive context。
- 本地完整 DoD 通过：bash init.sh（Rust 71+46、Clippy、build_core、Flutter 847）；cargo fmt --all -- --check；flutter analyze --no-pub（0 issues）；Harness 100/100；JSON/diff check 通过。本机 GUI/Narrator 未启动。
- P04.100 的 GitNexus impact 保留 CommandService class CRITICAL 172 / 140 processes / 20 modules、GitDiffPatchView class CRITICAL 196 / 140 / 20，以及 workbench_page.dart 超 512 KiB 未入索引造成的 UNKNOWN；_navigateToChange 方法影响 LOW（2 callers）。见 docs/diagnostics/2026-11-04-p04/p04.100-diff-palette-actions.md。
- 代码 commit `0b792fd` 已推送。PR CI [`41678408601`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41678408601) 全绿：Linux/Windows Rust、Flutter analyze、847 Flutter tests、Windows LSP shutdown fixture 连续 10 次和 Harness 均通过。
- Platform Availability [`41678397272`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41678397272) Linux x64、Windows x64、macOS ARM64 三个 job 全绿。Linux build/clipboard/DnD/Xvfb 启动通过；Windows 可见客户区、P03.7 interaction、DnD/clipboard/accessibility 与 graceful close exit 0 通过；macOS Release build、clipboard、DnD probe、core signing、startup 和 ARM64 package 通过。macOS DnD 交互明确因 hosted pointer route unavailable 而 skip，设备级交互仍留在 P15。
- 工件：Linux 包 `13252056391`；Windows 包/client metadata `13251498940`，DnD `13250764038`；macOS ARM64 包 `13254280175`，startup `13253715682`，DnD probe `13252374590`。Windows 元数据记录 1028×711、96 DPI、UIA/MSAA 可用、`wmClosePosted=true`、`gracefulClose=true`、exit 0。macOS startup log 只有 Metal/Impeller 初始化行。
- CI 与崩溃的关系见 `docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md` 和 P04.100 报告：本次 CI/平台 job 没有崩溃签名。补查最新 100 个 Platform Availability 失败记录发现，修复前 4 个 macOS 启动失败实际以 SIGSEGV/exit 139 退出；两份 `.ips` 栈落在 `IrondashEngineContextPlugin getFlutterView`，对应 `9f2c70a` 的 engine-context readiness handshake/nil guard。其后 49 次平台成功运行未再复现，支持该修复是有效缓解，但没有回滚对照，仍不是永久修复证明。25 个 macOS DnD 红灯则是 synthetic input route 不可用，当前 workflow 已显式 skip。P04.100 Windows DnD fixture 的非致命 Cargokit PowerShell `Get-Item` 告警与 macOS pointer skip 均不是崩溃；Windows 历史 `0xC000041D` 根因仍未确认。



### P04.99 / EDT-17g：Git unified diff 差异导航（已完成）

- 按固定 Code-OSS 1.145.0 实现 F7 / Shift+F7 上一处/下一处差异导航，跨末/首处循环；连续删除/新增块视为一处，no-newline marker 不拆块。inline 与 side-by-side 都居中揭示并高亮目标，工具栏按钮与 live region 播报序号/总数/行号；patch 更新重置索引，无差异/raw fallback 禁用导航。实现入口为纯模型 `GitDiffPatchView`，无 Rust/ABI 或文本修改。
- 本地验证通过：定向导航/patch widget 25/25；完整 `init.sh`（Rust 71+46、Clippy、build_core、Flutter 844）、cargo fmt、Flutter analyze 0 issues、Harness 100/100、JSON 和 diff check 全绿。本次重新跑的 `init.sh --fast` 也全绿。本机 GUI/Narrator 未启动。
- Code SHA `ce78c3f` 已推送。PR CI [`41670555528`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41670555528) 四 job 全绿、Flutter 844 tests；Platform Availability [`41670544291`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41670544291) Linux x64、Windows x64、macOS ARM64 jobs 全成功。Windows P03.7、DnD、clipboard、accessibility tree 和 graceful close 通过；macOS ARM64 包已产出，启动诊断无 crash report。macOS DnD artifact 记录 `CGEventPostToPid pointer route: false`，明确 skip，原生 DnD/IME 仍待 P15 设备验证。证据见 `docs/diagnostics/2026-11-03-p04/p04.99-diff-navigation.md`。
- 最新样本：regular CI 最近 100 次为 100 成功/0 失败；Platform Availability 最近 100 次为 54 成功/46 历史失败，最新失败仍是 `41458740387`，之后 54 次成功。红灯主要来自输入路由、可访问性断言与探针/验证器；没有把 assertion failure 当作进程崩溃。
- CI 源码复核发现旧 Windows artifact `d5319369` 在 `CoUninitialize()` 后才析构 `FlutterWindow`；`c2b787f` 将 controller 析构移到 COM teardown 前。旧 artifact 在包含 UIA proxy cleanup 的脚本下仍 crash；后续含该修正的 Windows 11 ARM artifact 两主题都保存读回并 exit 0。判定为高度可能缓解历史关闭崩溃，但旧报告无确认调用栈，仍不是单变量根因证明。详见 `p04.92-win11-arm-current-artifact.md` 与 `ci-failures-and-crash-correlation.md`。
- GitNexus implementation staged/all scan preserves CRITICAL 385 flows / capped and class impact with-tests CRITICAL 173/140/20, without-tests UNKNOWN; the >512 KiB workbench caller is skipped, so the code scan is not clean. The fresh docs-only evidence/state staged/all scan covered 7 files / 16 section symbols / 0 flows / LOW and was neither partial nor truncated. Fixed actions' F1 Command Palette exposure remains a separate EDT-17 follow-up.


### P01.5 Windows CI 异步 LSP 关闭 fixture 稳定性（已完成）

- P04.98 的 PR CI 首次 attempt 在 `p01_async_completion` 的 workspace shutdown FFI 断言处失败，返回错误 JSON（`stopped` 为缺失字段）；测试进程以断言退出码 1，没有 Rust panic、Windows 应用故障记录或 crash dump。同 SHA 重跑通过。失败日志没有打印原始错误 JSON，因此错误原因仍未直接观测。
- fake LSP 原先只记录 `$/cancelRequest`，已取消的延迟 completion worker 仍休眠到期；现在用活动 request 集合与 Condvar 让取消立即唤醒 worker。测试失败时打印完整 shutdown FFI JSON。Linux 焦点用例连续 10/10 通过；Windows hosted CI 焦点用例 10/10 通过。原失败的完整 FFI error 没有留存，因此这解释仍是最可能的 fixture 竞争，不能声称根因已被直接捕获。
- `bash init.sh` 全绿：Rust workspace（71+46）、Clippy、`build_core`、Flutter 836；另有 cargo fmt、Flutter analyze 0 issues、Harness 100/100。PR CI [`41666117480`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41666117480) 四 job 全通过。生产 `LspServer.shutdown`、超时与 ABI 未改；这项 CI 修正不证明缓解历史 `0xC000041D`。
- GitNexus 对生产 `lsp_shutdown_for_workspace` 的 impact 报 `CRITICAL`（126 impacted）；本切片不修改该生产函数。fixture `main` 的索引 impact 为 `UNKNOWN`，精确源码搜索确认仅由 `p01_async_completion` 通过 Cargo 测试二进制调用。

### P04.92 / CI-Crash-01：当前 Release artifact 的 Windows 11 ARM 关闭复放（已完成）

- `windows-artifact-validation.yml` 现可选 run/artifact/source SHA，Narrator 与旧源码交互 job 默认关闭。Windows ARM 的多视图编辑回放先后暴露 clipboard 粘贴与 SendKeys 注入丢字符；在回车后等待 350 ms、逐字符间隔 100 ms 后，保留严格同步/保存回读断言的最终 light/dark 两组均通过。当前 run `41627307864` 使用 Platform Availability `41618233435` 的 x64 Release artifact（source `1129d607`，Windows 11 Enterprise ARM64 x64 仿真，96 DPI）；两组四视图同步、保存回读 `view-2` 一致，WM_CLOSE exit 0，无 Application Error 或 crash dump。讲述人未启动。证据 artifacts [`13225549631`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41627307864/artifacts/13225549631)（light）和 [`13226642379`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41627307864/artifacts/13226642379)（dark）。
- 验证器修正 commit `34f1511` 已推送。PR CI [`41627306984`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41627306984) 四个 job 全绿。先前 ARM 红灯是测试输入注入丢字符，相关 session 正常关闭且无崩溃诊断；这是 harness 输入问题。另经源码复核，旧 artifact 的 `CoUninitialize()` 先于 `FlutterWindow` 销毁，`c2b787f` 调整为先销毁 controller；后续新 artifact ARM light/dark 关闭通过，故旧 crash 高度可能已缓解，确切根因仍未被调用栈证实。详见 [`p04.92-win11-arm-current-artifact.md`](docs/diagnostics/2026-11-03-p04/p04.92-win11-arm-current-artifact.md) 与 [`ci-failures-and-crash-correlation.md`](docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md)。

### P04.93 / EDT-17a：有界逐行差异模型（已完成）

- 按固定 Code-OSS `4bda7217` `DefaultLinesDiffComputer` 新增纯 Dart Myers 行对齐模型；返回 1-based、end-exclusive hunk，支持插入/删除/替换和分离变化，默认忽略首尾空白。UTF-16 输入、每侧行数、frontier 历史槽和比较操作均有上限；到限后返回明确标记的粗粒度全文 hunk。
- 新增 10 个定向用例，含 300 组 seeded 随机行输入；覆盖重复行稳定性、行范围映射、首尾空白、BOM/Emoji/CRLF、空文本/末尾换行和资源上限。
- 完整 `bash init.sh` 通过：Rust workspace、Clippy、build_core、Flutter **793**；`cargo fmt --all -- --check`、`cd app && flutter analyze --no-pub`（0 issues）、harness 100/100 与 `git diff --check` 通过。报告：[`p04.93-line-diff-model.md`](docs/diagnostics/2026-11-03-p04/p04.93-line-diff-model.md)。
- 此切片只交付 line-diff model，未接入 UI；inline/side-by-side、word diff、moved blocks、unchanged folding 与导航仍属于 EDT-17 后续任务。GitNexus 的 diff 概念检索无相关调用流，超大 `workbench_page.dart` 不在索引中；保留 UNKNOWN 与 compare-main CRITICAL/capped 图谱限制。

### P04.94 / EDT-17b：有界字符差异与整词范围扩展模型（已完成）

- 新增纯 Dart `computeWordDiff`：按 UTF-16 code unit 做 Myers 字符对齐，以 Code-OSS `LinesSliceCharSequence` ASCII `[A-Za-z0-9]` word 边界和 `3 * equal < oldWordLength + newWordLength` 扩展低相似度变更。双方范围 0-based、end-exclusive；边界外扩以免切开代理对。合计输入最多 262,144 code units，trace 最多 1,000,000 cells，搜索与扩展最多 2,000,000 work；超限回退完整文本 hunk。最终门逐字检查每个 unchanged gap，必要时合并到无不等 gap，否则显式 alignment-invariant 回退。
- 9 个定向测试全过，另有 200 组 seeded 随机字符串对拍验证范围单调、未变区一致和代理对边界安全。完整 `bash init.sh` EXIT=0：Rust workspace、Clippy、build_core、Flutter **802**；`cargo fmt --all -- --check`、Flutter analyze（0 issues）、harness validator（100/100）和 `git diff --check` 全过。报告：[`p04.94-word-diff-model.md`](docs/diagnostics/2026-11-03-p04/p04.94-word-diff-model.md)。
- 该模型尚未接入 P04.93 行 hunk 或 Workbench。inline/side-by-side、moved blocks、unchanged folding、差异导航及 SCM 入口继续属于 EDT-17 后续项。开工时 GitNexus 刷新至 `ca2600e`，提示跨语言属性未连边与流程候选截断；diff 查询没有命中真实 diff flow，`workbench_page.dart` 超过索引大小上限。新增模块生产调用为零；保留此边界，接线时重新做 impact。

- Hosted acceptance after push: PR CI [`41636601665`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41636601665) passed all four jobs; Platform Availability [`41636589670`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41636589670) passed Linux x64, Windows x64, and macOS ARM64. Linux/Windows DnD recorded 21/13 Flutter pointer events and move/cross-document copy/external-text outcomes. macOS ARM64 package and launch passed; DnD was skipped due unavailable hosted pointer routing. Artifacts are linked from the P04.94 diagnostic report. These green checks do not resolve the historical Windows ARM `0xC000041D`.

### P04.95 / EDT-17c：有界行/词差异视图行模型（已完成）

- 新增纯 Dart `computeDiffViewModel` 组合行 hunk 与 UTF-16 word ranges，按顺序配对替换行，保留额外插入/删除行；验证两侧源行精确一次且顺序不变。支持空尾行、CRLF/BOM/Emoji、首尾空白策略、分离 hunk 和 1:N/N:1；最大合并输入 2,000,000 UTF-16 units、16,384 行、聚合 word 输入 262,144 units、聚合 word work 2,000,000 steps。行模型超限不返回部分 rows 并保留全文；inline 超限保留整行且报告 fallback reason。
- 12 个定向用例和 200 组 seeded 随机文本对拍通过。完整 `bash init.sh` 通过（Rust workspace、Clippy、build_core、Flutter **814**）；`cargo fmt --all -- --check`、Flutter analyze（0 issues）、harness 100/100、JSON 与 `git diff --check` 通过。无 GUI/Narrator。
- GitNexus 对新 `computeDiffViewModel` 的 impact 报 CRITICAL（65 symbols/29 processes）；context/flows 指向无关工作台路径。精确源码搜索确认无生产调用者，只有新模型内部和新测试引用；图谱风险作为未解决分析器误连保留，不降级。报告与当前 CI/崩溃关系复核：[`p04.95-diff-view-row-model.md`](docs/diagnostics/2026-11-03-p04/p04.95-diff-view-row-model.md)、[`ci-failures-and-crash-correlation.md`](docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md)。
- 当前分支最近 100 次常规 CI 全绿；Platform Availability 最近 100 次有 47 次历史失败，但最新 53 次连续通过。早期 macOS 启动 SIGSEGV 曾触发生命周期路径修复；历史 Windows 旧 artifact 的 `0xC000041D` 仍未定位。近期 Windows ARM 自动输入丢字红灯已通过节奏修复稳定复验，失败 session 无 crash 证据。具体样本和边界见 CI 关联报告。
- Hosted checks for code commit `e2e3aa3` passed: PR CI [`41641937089`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41641937089) (814 Flutter tests, Rust Windows/Linux, harness) and Platform Availability [`41641927566`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41641927566) (Linux/Windows/macOS). Linux/Windows DnD artifacts recorded 23/12 pointer events and move/copy/external-text routes; macOS ARM64 package/startup passed while native DnD was skipped for unavailable pointer routing. P04.95 report contains artifact links and the distinction from the unresolved historical crash.

### P04.96 / EDT-17d：Git unified diff 行内渲染（已完成）

- 将现有 Git Diff 面板从纯 unified patch 文本升级为带行号、hunk、上下文/新增/删除着色的惰性行列表；保留逐行选择。解析上限 2,000,000 UTF-16 units / 16,384 行，畸形、二进制、元数据-only 与超限输入回退完整原文，不返回部分解析结果。
- GitNexus 1.6.12 索引在 `c4e3f9d` 新鲜。`workbench_page.dart` 超过分析器大小上限，`_buildGitDiffPanel`/`_showGitDiff` 未解析；源码搜索核实单一面板构建点、单一 `_showGitDiff` 调用点和 `GitCli.diff` 的生产/测试引用。GitCli `diff` 的 impact 为 UNKNOWN（无解析边），不是 unused 结论。
- 实现和本地 DoD 已完成，hosted 验证待推送：新增有界 unified patch parser/lazy row renderer 并接入 Git Diff panel；7 个 parser/widget 测试通过；完整 `bash init.sh` 通过（Rust workspace、Clippy、build_core、Flutter **821**），`cargo fmt --all -- --check`、Flutter analyze（0 issues）、harness validator（100/100）、JSON 与 diff check 通过。本机未启动 GUI/Narrator。
- 新索引覆盖 1,263 个文件；`parseGitDiffPatch` impact 返回 CRITICAL（98 symbols/31 flows），context 列出无关 test `main`、编辑组合/LSP/paint 流程；`GitDiffPatchView` 返回 UNKNOWN。精确源码搜索只找到新 parser/renderer、面板接线和本次测试引用。保留 CRITICAL/UNKNOWN 警告，不宣称图谱 clean。完整 staged/all-scope 为 8 files/15 symbols/341–377 processes/CRITICAL；compare-main 为 1,597 files/1,397–1,462 symbols/399 processes/CRITICAL 且清单 capped。流程关联未能由源码调用核实，仍按未解决风险登记。
- Code commit `44807f2` 已推送。PR CI [`41647025365`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41647025365) 四个 job 全绿，Flutter 0 issues / 821 tests；Platform Availability [`41647018011`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41647018011) Linux/Windows/macOS ARM64 jobs 全成功。Linux/Windows DnD artifacts [`13236070883`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41647018011/artifacts/13236070883) / [`13236870442`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41647018011/artifacts/13236870442) 分别记录 19/13 Flutter pointer events 和同文档 move、跨文档 copy、外部文本 drop；Windows 可见客户区 1028×681、DPR 1.0，P03.7/剪贴板/MSAA/graceful close 通过。macOS ARM64 包 [`13236208246`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41647018011/artifacts/13236208246) 和 startup [`13236058618`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41647018011/artifacts/13236058618) 通过，DnD [`13235843924`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41647018011/artifacts/13235843924) 因 `input-route-unavailable` 跳过。报告：[`p04.96-git-diff-patch-renderer.md`](docs/diagnostics/2026-11-03-p04/p04.96-git-diff-patch-renderer.md)。CI 未复现但未修复历史 Windows `0xC000041D`；样本复核见 [`ci-failures-and-crash-correlation.md`](docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md)。

### P04.97 / EDT-17e：Git unified diff 配对改动的词级高亮（已完成）

- 同一 unified hunk 的连续改动块按序配对 deleted/added rows，复用 UTF-16 computeWordDiff 范围着色为可选择的 rich text；context、hunk 边界和未配对行不会跨界。无末尾换行 marker 保留在当前块。超限或模型 fallback 将整对退回整行范围并附原因；完整 raw-patch fallback 保留。
- 定向 parser/model/widget suite 15 项通过；完整 init.sh 通过（Rust workspace、Clippy、build_core、Flutter 829）；cargo fmt、Flutter analyze（0 issues）、harness 100/100、JSON 与 diff check 全过。无 Rust/ABI 或 memory target 改动，本机无 GUI/Narrator。
- PR CI [41653070567](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41653070567) 四 job 全绿；Platform Availability [41653061611](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41653061611) Linux x64、Windows x64、macOS ARM64 全成功。Linux/Windows DnD artifacts [13238248664](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41653061611/artifacts/13238248664) / [13239400814](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41653061611/artifacts/13239400814) 记录 22/13 events 和 move/copy/external text；Windows 客户区 1028×681、DPR 1.0。macOS package [13238993226](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41653061611/artifacts/13238993226) 与 startup [13240410321](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41653061611/artifacts/13240410321) 通过；native DnD artifact [13238189464](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41653061611/artifacts/13238189464) 因 input-route-unavailable 明确 skip，不冒充 macOS DnD pass。
- GitNexus new function impact CRITICAL（76/31），view UNKNOWN；staged scan 3 files/14 symbols/376 flows/CRITICAL，流程明细 capped 且不匹配准确源码调用。workbench_page.dart 大于 512 KiB，caller 未入图；保留所有图谱风险。源码和 CI/crash 边界见 docs/diagnostics/2026-11-03-p04/p04.97-git-diff-word-highlight.md、ci-failures-and-crash-correlation.md。
- 代码 commit 0eaacac 已推送。当前 green CI 只是 non-reproduction evidence；历史 Windows 11 ARM 关闭时 0xC000041D 仍未定位。

### P04.98 / EDT-17f：Git unified diff 并排视图（已完成首批 hosted gate）

- Git Diff 增加 inline / side-by-side 切换；复用有界 patch/word diff 源行，左右分别编号并保持 selectable 高亮，同一行序列同步垂直滚动。上下文、hunk metadata 和 no-newline marker 跨栏；连续删除/新增按序配对，超限仍完整回退原 patch，宽度小于 640 logical px 时只提供 inline。新增纯投影 5 项与 widget 2 项测试；定向 suite 22 项、完整 `bash init.sh`（Rust workspace/Clippy/build_core、Flutter 836）、cargo fmt、Flutter analyze（0 issues）、Harness 100/100 均通过。无 Rust/ABI 改动，无本机 GUI/Narrator。
- Headless Linux/WSL Dart 模型 probe 对 16,384 行/8,191 词对做 10 秒对照，`total_private` 尾部值基线 201.5 MiB、并排 202.8 MiB（方向性 +1.3 MiB）；峰值 204.2/202.9 MiB。该样本不是 Alula 桌面进程或 Windows 产品基线；原始 JSON 与脚本在 `docs/diagnostics/2026-11-03-p04/evidence/p04.98/`，不改变数值内存优化延期决定。
- GitNexus fresh index 覆盖 1,272 个文件，仍跳过 >512 KiB 的 `workbench_page.dart`。本次 docs/evidence staged/all 扫描报 9 文件/1 symbol/385 flows/CRITICAL；唯一识别符号是文档 section，流程却映射到无关 build/LSP 代码。完整记录误连与截断，不把扫描当作 clean。
- 代码 commit `6a247c7` 已推送。PR CI [`41659471482`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41659471482) 最终 attempt 2 四 job 全绿（Flutter 836 tests）；首次 Windows Rust attempt 的既有 `p01_async_completion` 测试在 workspace shutdown 断言遇到缺失 `stopped` 字段、exit 1，未见 crash signature。耗时 3.03 秒；前一次与同 SHA rerun 均 1.80 秒通过。原始 FFI error 未输出，根因保留未定，后续复现时先增加诊断并采集子进程退出状态，不把重跑当成修复。
- Platform Availability [`41659454431`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41659454431) Linux x64、Windows x64、macOS ARM64 jobs 全通过。Linux/Windows DnD artifacts [`13240454720`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41659454431/artifacts/13240454720) / [`13241223425`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41659454431/artifacts/13241223425) 记录 23/13 events 与 move/copy/external-text；Windows 可见客户区 1028×711、96 DPI、UIA available、WM_CLOSE exit 0。macOS ARM64 package [`13242307358`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41659454431/artifacts/13242307358) 与 startup [`13242572135`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41659454431/artifacts/13242572135) 通过；macOS DnD [`13243135661`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41659454431/artifacts/13243135661) 因 hosted pointer route unavailable skip。
- 最新 100 条 branch 常规 CI 最终结论 100 成功；Platform Availability 54 成功/46 历史失败，最近 54 条连续成功。旧 Windows artifact `0xC000041D` 和 macOS 启动 SIGSEGV 仍未定位；当前 smoke 是 non-reproduction evidence。完整报告：[`p04.98-git-diff-side-by-side.md`](docs/diagnostics/2026-11-03-p04/p04.98-git-diff-side-by-side.md)、[`ci-failures-and-crash-correlation.md`](docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md)。

### P04.91 / EDT-15f：Find/Replace 查找栏水平调整（已完成）

- 按固定 Code-OSS 1.145.0 实现 419 logical px 默认宽度、左侧 sash 拖动扩宽/编辑区与 Minimap 上限、双击默认/最大宽度切换、Find/Replace 输入同步及关闭重开宽度保留；窄窗口改为换行显示操作区，避免水平溢出。专用 fixture 覆盖宽度边界、双击、窄窗口、重开状态与文档/选区/磁盘不变；50,000 行双视图回归通过。
- 完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 通过（Rust workspace、Clippy、`build_core`、Flutter **783**）；`cargo fmt --all -- --check`、Flutter analyze（0 issues）、`git diff --check` 与 harness validation（100/100）通过。本机未启动桌面 GUI 或 Narrator。
- 代码 commit `1129d60` 已推送。PR CI [`41618241197`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41618241197) 全绿（Flutter 783）。Platform Availability [`41618233435`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41618233435) 的 Linux/Windows/macOS jobs 全部通过：Linux package/DnD `13223165628`/`13223115653`（23 pointer events、move/cross-document copy/external text）；Windows package/DnD `13222791693`/`13222457221`（可见客户区 1028×711、96 DPI、13 events 与三类 drop、WM_CLOSE graceful/exit 0）；macOS ARM64 包 `13222524463` 与 startup `13223810498` 通过，DnD `13223407455` 因 hosted pointer route unavailable 明确 skip。报告：`docs/diagnostics/2026-11-03-p04/p04.91-find-resize.md`。
- CI/崩溃关系：历史 Windows 11 ARM 对 `d5319369` 旧 artifact 重放直接复现 `0xC000041D`；当前 Windows x64 close smoke 正常退出，但不能证明该历史根因已修复。MSAA/探针类红灯需与崩溃分别诊断；current-build Windows 11 ARM 复测仍开放。

### P04.90 / EDT-15e：关闭 Find/Replace 后恢复编辑器焦点（已完成）

- Escape、Shift+Escape 与关闭按钮关闭 Find/Replace 后恢复同一活动编辑器焦点并清除 Find-in-Selection scope；保留 query，文档、选区、dirty/savepoint 与文本 undo 不变。定向查找/替换回归 22 项、关闭行为 fixture 1 项、完整 `init.sh`（Rust workspace/Clippy/build_core、Flutter **782**）、cargo fmt、Flutter analyze（0 issues）、diff check 与 harness 100/100 全通过。本机全程 headless，未启动桌面 GUI/Narrator。
- 代码 commit `c65f340` 已推送。PR CI [`41611944873`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41611944873) 四 job 全绿、Flutter 782 tests。Platform Availability [`41611937616`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41611937616) Linux/Windows/macOS jobs 全成功：Linux DnD artifact `13220110381` 记录 20 pointer events 与 move/copy/external-text 三路；Windows artifact `13219622795` 记录 13 events 与三路，client artifact `13220455435` 记录可见客户区、UIA/MSAA 与 `WM_CLOSE` exit 0；macOS ARM64 包 artifact `13220810721` 与 startup `13221135196` 生成，clipboard 通过，DnD artifact `13219549723` 因 hosted pointer route unavailable 明确 skip。
- GitNexus `impact` 对 `_toggleFind` 与 `_clearFindSelectionScope` 均为 `UNKNOWN`（超大工作台文件未被索引）；源码搜索核实调用点。重复 all-scope 对 5 changed files 均报 CRITICAL，计数随文档映射波动且流程名与 Find 无关；compare-main 为 1,582 files、超过 1,100 symbols/389 flows，CRITICAL 且列表 capped。保留这些风险，不按 clean 处理。历史 Windows `0xC000041D` 仍未定位，本切片和绿灯 CI 不代表 crash 已修复。详见 `docs/diagnostics/2026-11-03-p04/p04.90-find-close-focus.md`。

### P04.89 / EDT-15d：Find 从光标处单词初始化 query（已完成）

- `editor.find` / Ctrl+F 从关闭状态打开 Find 且主选区为空时，使用固定 Code-OSS 1.145.0 默认 word definition 从光标处读取单词；regex 模式按字面搜索。沿 Rust 权威范围读取最多 1,000 UTF-16 单元，处理长行窗口边界与 surrogate pair；无词、stale、IME 或读取失败时保留旧 query。选区非空仍走 P04.88。光标、文本/版本、dirty/savepoint、磁盘与 undo 不变。
- 定向 17 项、完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh`（Rust workspace/Clippy/build_core/Flutter **781**）、`cargo fmt --all -- --check`、Flutter analyze（0 issues）、`git diff --check` 与 harness validation（100/100）均通过。本机未启动 GUI/Narrator。
- 代码 commit `879e3a6` 已推送，验收证据 commit `5402d71` 与关闭 metadata 补充审计 commit `2ddd70e` 已分开推送。PR CI [`41605702841`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41605702841) 与最新 docs CI [`41608891135`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41608891135) 均通过。Platform Availability [`41605695280`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41605695280) Linux/Windows/macOS jobs 全部通过：Linux/Windows DnD artifact `13216652312` / `13216103431` 记录三类真实 drop route；Windows P03.7、clipboard、UIA/MSAA 与 graceful close 通过；macOS ARM64 包 `13217547195` 生成、clipboard 通过、启动日志仅一条 Metal/Impeller 初始化行。macOS DnD artifact `13216579019` 标记 input route unavailable，故 skip，不计通过。
- 最新 100 条 Actions 仍为常规 CI 65/0、Platform Availability 28/6，另有 1 条旧 Windows artifact replay。抽查到的红灯包括 MSAA 语义文本、PowerShell 编码解析和 clipboard format 断言。下载 5 个红灯 Windows package artifacts 后，其中 `wmClosePosted=true`、`closeTimedOut=false`、`exitCode=0`、`gracefulClose=true`；另 1 个 PowerShell 解析错误发生在生成关闭 metadata 前，结果未知。旧包 `0xC000041D` 是独立应用崩溃；当前证据没有显示修复 probe 红灯会缓解该崩溃。详见 `docs/diagnostics/2026-11-03-p04/p04.89-caret-word-find-seed.md` 与 `ci-failures-and-crash-correlation.md`。

### P04.88 / EDT-15c：Find 从单行文本选区初始化 query（已完成）

- `editor.find` / Ctrl+F 从关闭状态打开 Find 时，按固定 Code-OSS 1.145.0 默认行为，从 Rust 权威文档读取非空单行主选区（长度严格小于 524,288 UTF-16 code units）；regex 模式按字面转义。多行、空、超长、stale、存在未提交输入/IME 或读取失败时保留旧 query。Ctrl+H Replace 与光标处单词种子不在本片；后者列为 P04.89。
- 定向 12 项、完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh`（Rust workspace/Clippy/build_core/Flutter **776**）、`cargo fmt --all -- --check`、Flutter analyze（0 issues）、`git diff --check` 均通过；检查 query/regex 命中、emoji UTF-16、selection、Rust 文档版本、dirty、磁盘字节与 Ctrl+Z。未在本机启动 GUI/Narrator。
- 代码 commit `fd53c85` 已推送。PR CI [`41600604418`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41600604418) 四 job 全绿。Platform Availability [`41600596922`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41600596922) Linux/Windows/macOS jobs 全绿：Linux DnD artifact `13214372411` 记录 22 pointer events 与三种 drop route；Windows 包 `13215235646`、DnD artifact `13215390378` 记录可见客户区、13 pointer events、三种 route 和 graceful-close/accessibility 检查；macOS ARM64 包 `13215810663`、启动诊断 `13215860416` 生成，DnD artifact `13215191894` 标记 input route unavailable、native DnD skip。
- 最近 100 条 branch Actions：常规 CI 65 成功/0 失败、Platform Availability 28 成功/6 失败，另有一条旧 Windows artifact replay 崩溃。平台 probe 红灯仍与旧包 `0xC000041D` 无共同故障签名；本次绿色 close/startup 只是非复现证据，不声称修复崩溃。GitNexus 代码 all-scope 5 files/5 symbols/0 processes/LOW；文档 staging 刷新后多次扫描为 CRITICAL，Section symbols 5–12、flows 16–37，文本搜索未在六个文档 diff 中找到 RunBuildCommand/Cargokit 名称，保留 cross-document mapping 警告；docs compare-main 1,579 files/2,731–2,955 symbols/400 flows/CRITICAL、列表 capped。详见 `docs/diagnostics/2026-11-03-p04/p04.88-selection-seeded-find.md` 和 `ci-failures-and-crash-correlation.md`。


### P04.87 / EDT-15b：查找栏 Shift+Enter 导航上一个命中（已完成）

- Find 输入框聚焦时，裸 Shift+Enter / Shift+NumpadEnter 导航上一个命中，普通 Enter 继续下一个；Replace 输入框不触发 Find。命中循环按绝对 UTF-16 偏移，更新选区但不改文本、文档版本、dirty/savepoint 或文本 undo。定向 workbench 测试 9 项通过；完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 通过（Rust workspace、Clippy、build_core、Flutter **773**），cargo fmt 与 Flutter analyze（0 issues）通过。本机未启动 GUI/Narrator。
- 代码 commit `7523df2` 已推送。PR CI [`41596896260`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41596896260) 四 job 全绿。Platform Availability [`41596889965`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41596889965) Linux/Windows/macOS jobs 全绿：Linux DnD artifact `13212783060` 记录 21 个 pointer events 及同文档 move、跨文档 copy、外部文本 drop；Windows DnD artifact `13212788474` 记录三种 drop 结果，Windows clipboard、UIA/MSAA 与 graceful close 检查通过；macOS ARM64 包 `13213275616`、startup diagnostics `13213196011` 已生成，DnD artifact `13213825783` 标注 input route unavailable、native DnD skip。
- 最新 100 条 branch Actions：常规 CI 66 成功/0 失败，Platform Availability 27 成功/6 失败，另有一条历史 Windows artifact replay failure。新 run 全绿但仅是当前构建的非复现证据，不能据此宣称旧包关闭崩溃已缓解；反复平台 probe 红灯与历史 `0xC000041D` 仍无共同故障签名。GitNexus impact 因 Workbench 跨语言/宽类误连报 CRITICAL，实际 Find/Replace Focus 两调用点已源码核对；代码 all-scope 3 files/2 symbols/0 processes/LOW，staged evidence gate 6 files/2 symbols/0 processes/LOW；compare-main 重复为 1,577 files/2,501–2,536 symbols/402–404 flows/CRITICAL 且 capped、计数波动，不记为 clean。详见 `docs/diagnostics/2026-11-03-p04/p04.87-shift-enter-previous-find-match.md` 和 `ci-failures-and-crash-correlation.md`。

### P04.86 / EDT-15a：查找栏 Alt+Enter 选择全部命中（已完成）

- Find 与 Replace 输入框接入 Code-OSS 默认 Alt+Enter，按 literal/regex、大小写、全字和 Find-in-Selection 选中命中；丢弃过期、非法正则结果，保留当前精确命中为 primary，最多 10,000 个 UTF-16 选区并显示截断状态。单次选择历史更新，不修改文本/dirty/savepoint。定向 Flutter 68 项、完整 `init.sh`（Rust tests、Clippy、build_core、Flutter **772**）、`cargo fmt --check`、`flutter analyze`（0 issues）通过。本机未启动桌面 GUI/Narrator。
- 代码 commit `f24e605` 已推送到 PR #2。PR CI [`41593516002`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41593516002) 四 job 全绿，Flutter analyze 0 issues/772 tests。Platform Availability [`41593509709`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41593509709) Linux/Windows/macOS job 全绿：Linux DnD artifact `13211282750` 记录 22 pointer events 与三种 drop route；Windows artifact `13210964226` 记录可见 1028×711 客户区、96 DPI、UIA/MSAA 与 graceful `WM_CLOSE` exit 0，DnD artifact `13211671290` 记录 13 events 与三种 route；macOS ARM64 app `13212575071` 已生成，startup artifact `13212535093` 只有 Metal/Impeller 行，DnD artifact `13211931578` 明确 input route unavailable、native DnD skip。
- CI 复核：提交前最新 100 次 branch Actions 为常规 CI 65 成功/0 失败、Platform Availability 28 成功/6 失败、旧 Windows artifact replay 1 失败；红灯是 MSAA/clipboard/probe 断言，只有旧包 replay 有 `0xC000041D` 关闭崩溃证据。Windows 关闭校验使用 `if: always()`，故平台断言失败不会跳过关闭检测；暂未发现重复平台红灯与崩溃之间的因果证据。新提交的 Linux/Windows/macOS checks 均通过，详见 `docs/diagnostics/2026-11-03-p04/p04.86-alt-enter-select-all-find-matches.md` 和 `ci-failures-and-crash-correlation.md`。
- GitNexus 对本次工作台入口报 critical，直接函数路径为 `_handleFindInputKey → _selectAllFindMatches → _setDocSelections`；流程列表含大量不相干跨语言命名匹配。已手动检查其单一 Find/Replace 事件入口和共享 selection helper，完成 invalid/stale/limit/widget 测试；compare-main 因整分支差异仍截断，保留该限制，不声明图谱检查 clean。

### P04.85 / EDT-14b：替换保留大小写（本地 DoD 与首批 hosted gates 通过）

- 默认关闭的 Preserve Case 控件支持普通文本/正则当前与全部替换；覆盖全大写、全小写、首字符及 kebab/snake 分段，Unicode 16 多码点大写、点号 I、词尾 sigma；动态捕获/大小写模板不重复转换。正则 worker 的取消/上限/stale guard、selection scope、UTF-16/CRLF/emoji/零宽、单步 undo 与保存读回保持。
- 定向测试 61 项通过；完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 通过（Rust workspace、Clippy、build_core、Flutter **765**）；cargo fmt、Flutter analyze（0 issues）、Dart 格式及 diff check 通过。本机未启动 GUI/Narrator。
- 代码 commit `3949d8d` 已推送。PR CI [`41588501685`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41588501685) 四 job 全绿。Platform Availability [`41588495748`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41588495748) Linux/Windows/macOS job 全绿：Linux DnD artifact `13209266941` 记录 22 pointer events 和 move/copy/external-text；Windows artifact `13208928420` 记录 13 events、1028×681 客户区、DPR 1.0 与三类 drop，release/accessibility/graceful-close 通过；macOS ARM64 包 `13210135594` 生成，startup artifact `13209333872` 只有 Metal/Impeller 行；macOS DnD artifact `13209009030` 明确 route unavailable、零 pointer event、all tests skipped。
- 当前分支最新 100 条 Actions：常规 CI 65 成功/0 失败，Platform Availability 28 成功/6 失败，另有一条旧 Windows artifact replay failure。红灯抽查是 MSAA/clipboard 断言或 PowerShell 中文乱码导致的 probe parse failure；单独的旧 artifact replay 确为旧二进制关闭 `0xC000041D`。稳定 CI probe 有助于诊断，但这批探针红灯本身不证明引起/缓解本机 crash。当前 green runs 仅 non-reproduction evidence。详见 `docs/diagnostics/2026-11-03-p04/p04.85-preserve-case.md` 和 `ci-failures-and-crash-correlation.md`。
- GitNexus 代码变更 all-scope 6 files/12 symbols/0 resolved processes/LOW；helper impact 2 direct/0 processes/LOW。fresh re-index 后，本次文档状态更新 all-scope 为 5 files/1 symbol/0 processes/LOW；compare-main 为 1,574 files/2,770 symbols/384 flows/CRITICAL、列表 capped，风险保留。`workbench_page.dart` 超过 512 KiB 索引上限。


### P04.84 / EDT-14a：正则替换捕获组与替换串语法（已完成本地 DoD 与优先 hosted gates）

- 依 Code-OSS 1.145.0 实现 `$&`、`$0`–`$99`、`$$`、换行/制表/字面反斜线与捕获组大小写变换操作；支持正则当前替换与全部替换。沿用可取消 750 ms isolate、19,999 命中/有界输出、selection scope、零宽推进与 Rust 单 undo transaction；超时、取消、截断与 stale-result 均不写入。Preserve-case 留待 EDT-14 后续切片。
- 新增 11 项替换测试。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter **758**）；cargo fmt、Flutter analyze（0 issues）、新/改 Dart 文件格式检查与 `git diff --check` 通过。本机未启动桌面 GUI/Narrator。
- 代码 commit `8eb2d34` 已推送。PR CI [`41584189165`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41584189165) 四个 job 全绿（Flutter 758）。Platform Availability [`41584184923`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41584184923) Linux/Windows/macOS job 全绿。Linux artifacts `13207296631`/`13207371568` 记录 Xvfb launch、22 pointer events 与同文档 move/跨文档 copy/外部文本 drop；Windows artifacts `13207317283`/`13207886549` 记录 1028×711 可见客户区、96 DPI、UI Automation/MSAA、graceful close exit 0、13 pointer events 与三类 drop。macOS ARM64 package `13208125947`；DnD artifact `13206989416` 显示 pointer route unavailable、交互跳过；startup diagnostics `13207084453` 只有 Impeller 初始化行、无 crash report。
- latest 100 branch Actions 仍为 CI 65 成功/0 失败、Platform Availability 28 成功/6 失败、另有一条历史 Windows artifact replay failure。重复平台红灯是无障碍/MSAA、clipboard、DnD 或 launch-probe 断言/解析失败；当前 green runs 仅是 non-reproduction evidence，未建立与 Windows `0xC000041D` / macOS SIGSEGV 的因果联系，也不声称缓解崩溃。详见 `docs/diagnostics/2026-11-03-p04/p04.84-regex-capture-replacement.md` 与 `ci-failures-and-crash-correlation.md`。
- GitNexus re-index at `8eb2d34` succeeded. Post-code all-scope was 4 files/13 symbols/0 resolved processes/LOW; after status/evidence edits all-scope was 5 tracked files/9 symbols/0 resolved processes/LOW (new untracked report omitted). `workbench_page.dart` remains over the 512 KiB index limit, so zero process count is not complete coverage. Two refreshed compare-main scans reported 1,572 files/2,902–2,903 symbols/384 flows/CRITICAL with capped listing, reflecting cumulative branch divergence.

### P04.83 / EDT-13d：查找与替换历史（本地 DoD 与优先 hosted gates 通过）

- 查找和替换历史默认按工作区保存，也支持 `editor.find.history` / `editor.find.replaceHistory = never` 仅内存保留；每栏最多 100 项，Up/Down 浏览 MRU 并恢复编辑草稿，重复值提升到最新。记录采用 500 ms debounce；每条最多 524,288 UTF-16 单元、最多保留 16 个工作区记录，损坏或超大 journal 回退为空；无 Rust/ABI 改动。
- 聚焦历史测试 11 项通过；完整 `FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter RUST_TEST_THREADS=1 bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter **747**）；cargo fmt、Flutter analyze（0 issues）、新增 Dart 文件格式检查与 `git diff --check` 通过。本机未启动 GUI/Narrator。
- 代码 commit `1c9fa40` 已推送。PR CI [`41580497304`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41580497304) 四 job 全绿（Flutter analyze 0 issues、747 tests、Rust Linux/Windows、Harness）。Platform Availability [`41580492090`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41580492090) 三平台 job 全通过：Linux artifacts `13205786160` / `13206030917` 记录 23 pointer events 与 move/copy/external-text；Windows artifacts `13205298478` / `13205333334` 记录 1028×681、DPR 1.0、P03.7 25 tests、12 pointer events、clipboard/MSAA/graceful close 通过；macOS ARM64 package `13206037907` 已生成，DnD artifact `13206461728` 因 pointer route unavailable 跳过，startup diagnostics `13206326998` 已保留。原生 macOS DnD/IME 与 P15 仍待设备。
- GitNexus all-scope 为 11 files / 46–47 symbols / 1 process / MEDIUM（`Save → _stableHash`），但 `workbench_page.dart` 超过 512 KiB 索引限制；compare-main 为 1,571 files / 384 flows / CRITICAL、清单 capped，重复刷新后的符号总数不稳定。最新 100 条 branch Actions：CI 65/65 成功、Platform Availability 28 成功/6 失败、另有 1 条历史 Windows artifact replay failure。失败样本没有与 Windows `0xC000041D` 或 macOS SIGSEGV 相同的已知签名；本轮绿灯是 non-reproduction evidence，不代表崩溃已缓解。证据：`docs/diagnostics/2026-11-03-p04/p04.83-find-replace-history.md` 与 `ci-failures-and-crash-correlation.md`。

### P04.82 / EDT-13c：选区内查找（本地 DoD 与 hosted gates 通过）

- 查找栏新增“在选区中查找”切换；普通/正则结果共用原文 UTF-16 选区范围，驱动计数、导航、高亮、当前替换与全部替换。多选区范围有序、重叠合并、相邻范围保持隔离；捕获末尾 CR/LF/CRLF 时去除行尾换行。范围绑定文档 id/version，过期后清除并退出选区模式；无 Rust/ABI 改动。
- 定向 find/workbench 48 项通过；完整 `FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter **736**）；`cargo fmt --all -- --check`、Flutter analyze（0 issues）、Dart format check 与 `git diff --check` 通过。本机 GUI/Narrator 未启动。代码 commit `60fd9ef`、导航回归测试 commit `d713321` 已推送。
- GitNexus 编辑前 `findMatches` exact/LOW，直接 dependent `replaceAllMatches`；regex/replace callsites 为 UNKNOWN 后用源码搜索确认。staged/all scan 5 files/12 symbols/0 resolved processes/LOW；compare-main 1564 files/2804 symbols/383 flows/CRITICAL，清单 capped，按累计分支差异保留。详见诊断报告。
- 最新 100 条 Actions：CI 65/65 通过，Platform Availability 27 成功/7 失败；7 个平台红灯定位为 MSAA 文本断言、PowerShell launch-probe 解析、clipboard 与 DnD 输入检查。独立历史 Windows artifact replay 仍报告 `0xC000041D`；这些平台红灯日志未见该退出码或 macOS SIGSEGV，不据此声称缓解崩溃。P04.82 PR CI `41575408281` 与 Platform Availability `41575402869` 均通过；四个 CI job 通过（Flutter 736），Linux/Windows/macOS hosted jobs 成功。Linux、Windows 可用性证据及 macOS ARM64 包详见阶段报告；macOS DnD 因 hosted pointer route 不可用而跳过。证据：`docs/diagnostics/2026-11-03-p04/p04.82-selection-scoped-find.md` 与 `ci-failures-and-crash-correlation.md`。

### P04.81 / EDT-13b：安全正则查找（本地与 hosted gates 通过；原生 macOS DnD 待设备验证）

- 查找栏新增正则开关，与大小写/全字选项组合；普通表达式逐行匹配，显式跨行表达式规范化 CRLF 并映射回原 UTF-16 范围。短生命周期 isolate 限时 750 ms、支持 supersede cancellation、表达式 1,000 UTF-16 与结果 19,999 上限；错误、超时和截断有可见反馈。请求 generation、文档 id/version 与查询选项均校验后才可写 UI。零宽匹配可连续导航；正则替换在 EDT-14 前禁用。不改 Rust/ABI。
- 定向 find/workbench 42 项通过；完整 `FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter **730**），`cargo fmt --all -- --check`、Flutter analyze（0 issues）与 `git diff --check` 通过。本机 GUI/Narrator 未启动。代码 commit `4aa5a62`。
- PR CI [`41572068725`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41572068725) 四个 job 全绿：Flutter Analyze 0 issues / 730 tests，Linux/Windows Rust format、Clippy、workspace tests 和 harness 通过。Platform Availability [`41572064300`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41572064300) Linux、Windows、macOS jobs 全 success。Linux package/DnD artifacts `13201737448` / `13202171502`；Windows app/DnD `13201683521` / `13201803465`，可见客户区 1028×681、devicePixelRatio 1.0、13 pointer events，记录同文档 move、跨文档 copy、外部文本 drop，accessibility/关闭 smoke 通过；macOS ARM64 包 artifact `13202790735`。
- 编辑前 GitNexus `findMatches` impact 为 exact/LOW（直接调用者 `replaceAllMatches`）；`_refreshMatches` 为 UNKNOWN，因为 >512 KiB 的工作台文件被跳过，源码核对确认其调用点并保留限制。代码 staged/all 检查 5 files / 13 symbols / 0 processes / LOW；compare-main 为 CRITICAL（1563 files / 2769 symbols / 383 flows），反映累计分支差异。最终 hosted-evidence 文档 staged/all scan 为 LOW、0 affected processes；compare-main 仍因累计分支差异为 CRITICAL。诊断：`docs/diagnostics/2026-11-03-p04/p04.81-regex-find.md`。
- macOS startup artifact `13202780734` 只有 Impeller 初始化行、无 crash report；DnD artifact `13202362754` 记录 `CGEventPostToPid pointer route: false` 且所有 DnD 测试 skipped，因此原生 macOS DnD 仍待设备。此次 hosted run 未复现历史 Windows `0xC000041D` 或 macOS SIGSEGV；worker timeout/cancellation 是正则路径的保护，不声称修复历史 crash。重复 CI 红灯与已知 crash 签名关联仍无证据，详见 `ci-failures-and-crash-correlation.md` 与 `p04.81-regex-find.md`。

### 最新进展（2026-11-03，P04.80 / EDT-13a 全字匹配，hosted gates 通过）

- 查找栏新增全字匹配开关，按工作台默认分隔符、空白与 BOM 计算边界。大小写/全字选项可独立组合；相同命中列表驱动计数、前后循环、编辑器和 minimap 高亮、当前替换/全部替换。大小写不敏感命中基于原文返回 UTF-16 偏移，修正 U+0130 等 lower-case 长度扩展造成的范围错位；无 Rust/ABI 改动。
- 定向 `find_replace_undo_test.dart` + `workbench_bounded_input_test.dart` 33 项通过，覆盖 Emoji、CRLF、BOM、默认分隔符、underscore 边界、Unicode offset、whole-word replace-all 与工作台当前替换。完整 `FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter **721**）；`cargo fmt --all -- --check`、`app/` Flutter analyze（0 issues）、`git diff --check` 通过。本机 GUI/Narrator 未启动。
- 实现提交 `75c0690` 已推送。PR CI [`41567576972`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41567576972) 四个 job 全绿；Platform Availability [`41567572708`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41567572708) 三个平台 job 全绿。Linux Release/Xvfb 和原生 DnD artifact `13199094910` / `13200150196` 通过；Windows 可见 1028×711、96 DPI、UIA/MSAA 与 graceful close、DnD move/copy/external-text artifacts `13200580572` / `13200650257` 通过；macOS ARM64 hosted package `13199499668` 生成，startup artifact `13199609840` 只有 Impeller 行、无 crash report。macOS DnD artifact `13199239830` 因 input route unavailable 跳过，原生 macOS DnD/IME 仍待设备。
- 最新 100 条 branch Actions：CI 64 success/0 failure，Platform Availability 26 success/9 failure，另有 1 条 exact historical Windows artifact replay failure。P04.80 两个新 run 均成功；近期 probe/fixture 红灯与旧二进制的历史 crash 不共享已知 crash signature。Windows `0xC000041D` 和 macOS SIGSEGV 根因未明，当前通过仅是 non-reproduction 证据。见 `docs/diagnostics/2026-11-03-p04/p04.80-whole-word-find.md` 与 `ci-failures-and-crash-correlation.md`。

### 最新进展（2026-11-03，P04.79 / EDT-12e 多光标片段插入，首批 hosted 门禁通过）

- 多光标 snippet 按各自选区解析 selected text、行号、当前行与当前词，共用文件/工作区/剪贴板变量。最多 64 个同一有界输入窗内的普通选区；占位符总数最多 4096、每个 tabstop transforms 最多 64。所有展开经过快照校验后，以一个 Rust transaction 和一个 undo 帧写入；tabstop/镜像/choice/transform 同步导航，多行 transform 保留每个插入点缩进。IME、列选、跨窗、交叠/无效选区、超限、超时和 stale state 在事务前拒绝。无 Rust/ABI 改动。
- 新增测试覆盖各选区变量、Emoji/UTF-16、不同缩进、多行 transform、镜像编辑、Tab/Shift+Tab、CRLF 保存回读、undo/redo，以及 65 选区拒绝且文本/磁盘不变。定向 parser/session/workbench 41 项通过；完整 `bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter **716**），cargo fmt 与 Flutter analyze（0 issues）通过。本机 GUI/Narrator 未启动。
- 代码 commit `511ec3c` 已推送。PR CI [`41563561890`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41563561890) 四个 job 全绿，Flutter 716 tests。Platform Availability [`41563556374`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41563556374) Linux、Windows、macOS 全通过：Linux DnD artifact `13198557247` 记录 23 events 和 move/copy/external text；Windows client artifact `13197713446` 记录可见 1028×711 客户区、96 DPI、UI Automation/MSAA 与 graceful WM_CLOSE/exit 0，DnD artifact `13197498664` 记录 11 events 和三类 drop。macOS ARM64 包 artifact `13198960553` 已生成，startup artifact `13198499420` 只有 Impeller 行、无 crash report。
- macOS DnD artifact `13199565067` 明确显示 synthetic pointer route unavailable，所有 DnD 测试 skip；不算 macOS 原生 DnD 通过。原生 DnD/IME 和 P15 设备检查仍待原生主机。
- 最新 100 次 branch Actions 计数：CI 63 成功/0 失败，Platform Availability 25 成功/11 失败，另有 1 条历史 Windows artifact 验收失败。当前 P04.79 两个 run 均通过；此前红灯主要是 accessibility、clipboard、DnD、交互夹具与启动脚本探针。历史精确 Windows `0xC000041D` 和 macOS SIGSEGV 仍无源码根因；本轮退出/启动正常只属未复现证据。修复探针可减少误报、提升诊断质量，但不等于修复崩溃。分类见 `docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md`。
- GitNexus staged 扫描覆盖 5 files/18 symbols/0 resolved flows、LOW；all-scope 覆盖 6 files/22 symbols、LOW。工作台文件超过索引源文件限制，关键 handler 图仍 UNKNOWN；compare-main 的 CRITICAL 结果覆盖该分支累计历史变更，不能当作本切片风险结论。具体边界和 hosted artifact 见 `docs/diagnostics/2026-11-03-p04/p04.79-multicursor-snippets.md`。

### 最新进展（2026-11-03，P04.77 / EDT-12d1 片段变量转换，首批 hosted 门禁通过）

- 支持 `${VAR/regex/format/options}` 变量转换，捕获组、TextMate conditional/default/case formats 与 `gimsu` flags；未知变量以空字符串进入 transform，转换结果纯文本。64 transforms、regex/format 512 UTF-16、总输入/输出各 256 Ki UTF-16、worker 750 ms 上限，超限/错误在 Rust 事务前 fail closed；placeholder transform 仍开放，无 Rust/ABI 改动。
- 异步 worker 完成后校验活动文档、Rust 版本、输入窗、选区和字段实例；新增工作台用例覆盖当前行转换的 emoji/CRLF 保存回读、worker 运行中编辑、关闭工作台。局部工作台集成首次暴露了新异步路径可能在 controller dispose 后继续回写的竞态；快照保护和两条回归用例通过。它是本切片找到的新生命周期风险，不解释历史 Windows `0xC000041D` 或 macOS SIGSEGV。
- 最新完整 `bash init.sh` EXIT=0（Rust workspace、Clippy、core build、Flutter **708**）；`cargo fmt --all -- --check`、`flutter analyze --no-pub`（0 issues）、`git diff --check` 均通过。针对 snippet parser/session/workbench 文件的完整用例通过。本机 GUI/Narrator 未启动。
- 受控 Linux/WSL Dart harness mem-probe 79 samples/8 s：100×128 Ki UTF-16 plain variable 的峰值/稳态为 211.8/180.3 MiB；variable transform 为 216.8/175.8 MiB。只说明这两次短 harness 观察到峰值约 +5 MiB、无稳态上升；不等同于 Alula GUI，也不可与 Windows 2026-10-26 工作台基线作跨系统预算比较。证据及限制见 `docs/diagnostics/2026-11-03-p04/p04.77-snippet-variable-transforms.md`。
- PR CI [`41553470823`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41553470823) 四个 job 全绿，Flutter analyze 0 issues、全量 708 tests passed，包含 worker 等待期间编辑/关闭编辑器的生命周期回归。Platform Availability [`41553465771`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41553465771) 的 Linux/Windows/macOS jobs 全成功；Linux DnD 23 pointer events、Windows DnD 12，均验证 move/copy/external text，Windows close metadata 为 gracefulClose=true/exitCode=0，macOS ARM64 包已构建。macOS DnD因 input route unavailable 跳过；startup artifact 仅 Impeller 行、无 `.ips`/`.crash`。这些是当前构建未复现证据，不说明历史 Windows `0xC000041D` 或 macOS SIGSEGV 已根治。P04.77 完成首批 hosted gate；macOS 原生 DnD/IME、P15 设备门仍开放。详见 `p04.77-snippet-variable-transforms.md` 与 `ci-failures-and-crash-correlation.md`。
- GitNexus 最终 staged/all 两项均覆盖 13 files 并报告 CRITICAL；CLI 只列前 10 个流程名，余下结果被省略。长篇状态文档重新索引后扫描计数有波动，因此只记录稳定的 CRITICAL 与覆盖边界，不固化流程计数。常见 `parse`/跨语言映射保留为未解决风险，不作为实际可达流程或安全豁免。工作台 `workbench_page.dart` 超过 512 KiB 未入索引；源码核对和 impact 结果见报告。

### 最新进展（2026-11-03，P04.61 / EDT-11c 跨文档文本拖放复制，首批平台验收完成）

- PR CI [`41548372182`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41548372182) 全部 job 通过，覆盖 Flutter 全量测试/analyze、Rust Linux/Windows 与 harness；工作台 handler 测试验证源文档不变、目标 undo/redo 和保存读回。
- Platform Availability [`41543813557`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41543813557) hosted build/package lanes 通过。Linux DnD artifact `13188595395` 记录 20 个 Flutter pointer events，Windows artifact `13187717018` 记录 13 个；两端均记录显式 Ctrl 跨文档 Copy、同文档 move 和外部文本 drop。native adapter probe 与工作台 widget lifecycle 是分开的验收证据。
- P04.61 对首批 Linux/Windows hosted gate 标为 done。macOS artifact `13189006426` 因 `CGEventPostToPid` pointer route unavailable 明确跳过，macOS 原生 DnD 与任意第三方 drag source 互操作仍待验证。
- 全绿 CI 不构成崩溃修复结论：历史 Windows `0xC000041D` 与 macOS SIGSEGV 仍未解决；没有把 DnD fixture/probe 结果归因成崩溃证据。详见 `docs/diagnostics/2026-11-02-p04/p04.61-cross-document-text-copy.md` 与 `docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md`。

### 最新进展（2026-11-03，P04.60 / EDT-11b 外部纯文本拖入，首批平台验收完成）

- 本地验收合同覆盖 `text/plain` receiver、UTF-16 hit-test、65,536-unit 上限、stale/非法/只读/IME/pending 操作拒绝、CRLF 归一、单步 undo/dirty/保存路径；full Flutter tests 和完整 `init.sh` 既有证据均通过。
- 当前 PR CI [`41543818701`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41543818701) 与 Platform Availability [`41543813557`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41543813557) 通过。Linux DnD artifact `13188595395` 记录 20 个 Flutter pointer events，Windows artifact `13187717018` 记录 13 个；两者均完成 external-text drop，另有同文档 move 与跨文档 copy。doc-only CI [`41546512782`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41546512782) 全绿。
- 本切片标为 done 的范围是 Linux/Windows hosted receiver gate；source 是 Flutter fixture，第三方应用间 source interoperability 未测。macOS ARM64 package `13187783861` 已生成，但 DnD artifact `13189006426` 因 pointer route=false 跳过，原生 macOS DnD/IME 仍待设备。本机 GUI/Narrator 未启动。
- 本轮没有 CI crash artifact；旧 Windows `0xC000041D` 和 macOS SIGSEGV 继续未结。当前红灯分类依据退出码、crash artifact 和失败步骤，不把 probe/fixture 路由问题归为产品崩溃或宣称根因已修复。详见 `docs/diagnostics/2026-11-02-p04/p04.60-external-plain-text-drop.md` 与 `docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md`。

### 最新进展（2026-11-03，P04.59 / EDT-11a 同文档文本拖放，首批平台验收完成）

- 复用最新 PR CI `41543818701` 与 Platform Availability `41543813557` 作为当前代码快照的回归证据：Linux/Windows hosted DnD 均有实际 Flutter pointer events，并记录同文档 move、跨文档 copy、外部文本 drop；Flutter 全量测试覆盖同文档 copy/undo、边界与 UTF-16/CRLF。证据与 artifact 号见 `docs/diagnostics/2026-11-01-p04/p04.59-same-document-text-drag.md`。
- Windows hosted 客户区、UI Automation 与 WM_CLOSE exit 0 通过；macOS ARM64 hosted package 已生成，但其 DnD probe 因 `CGEventPostToPid pointer route=false` 明确跳过。按平台优先级，P04.59 对 Linux/Windows 首批验收标为 done；原生 macOS DnD 继续待验证。无本机 GUI/Narrator。
- CI run `41546512782`（证据文档提交）全绿。成功 run 不能消除历史 Windows `0xC000041D` 或 macOS SIGSEGV；近期 probe/fixture/DnD route/accessibility 红灯需按退出码与 crash artifact 分类，不能一概归为崩溃或声称已修复。

### 最新进展（2026-11-03，P04.76 / EDT-12c3 嵌套片段占位符，托管验收完成）

- 固定 Code-OSS 1.145.0 的嵌套默认值与镜像 tabstop 已实现；session 同步跟踪父子范围，支持 UTF-16/emoji，嵌套深度上限 32，transforms 继续 fail closed；无 Rust/ABI 改动。实现提交 `a5a137888eb2d48aedbf0c3077025d043042ee7a` 已推送。
- parser/session/workbench 定向 80 项通过；完整 `init.sh` EXIT=0（Rust workspace、Clippy、core build、Flutter 697），cargo fmt 与 Flutter analyze 0 issues。PR CI [`41543818701`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41543818701) 四项全绿；Platform Availability [`41543813557`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41543813557) 的 Linux/Windows/macOS jobs 通过。
- Linux DnD artifact `13188595395` 记录 20 个 Flutter pointer events 与 move/copy/external-text drop。Windows artifact `13188850992` 记录可见客户区、UI Automation 与 WM_CLOSE exit 0；DnD artifact `13187717018` 记录 13 个 pointer events 与三种 drop。macOS ARM64 包 `13187783861` 已生成，startup `13188093501` 仅 Impeller 初始化；DnD artifact `13189006426` 因 pointer route=false 跳过，不能算原生 DnD 通过。详见 `docs/diagnostics/2026-11-03-p04/p04.76-nested-snippet-placeholders.md`。
- 用户补充的崩溃假设已对照 CI 失败证据复核：历史 Windows `0xC000041D` 是实际异常关闭，修复同类进程崩溃可能消除此类失败；但近期重复红灯主要是 PowerShell/probe/fixture、不可用的 DnD 注入路由和可访问性断言，不都伴随应用崩溃证据。CI 中出现同类红灯时应先核对进程退出码、崩溃报告和失败步骤，再判断是否由应用崩溃导致。历史 Windows 与 macOS SIGSEGV 根因仍未结案，当前绿灯只是非复现；见 `docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md`。
- GitNexus staged/all 扫描覆盖 11 files / 21 symbols，均报 CRITICAL；affected-process 计数随文案变化为 86–163。保留 CRITICAL、UNKNOWN 及索引跨层映射限制，不作为低风险。PR #2 仍为 OPEN draft。本机 GUI/Narrator 未启动；原生 macOS DnD/IME 与 P15 设备验收仍待 macOS 主机。

### 最新进展（2026-11-03，P04.75 / EDT-12c2 选择占位符建议与接受，托管验收完成）

- P04.74 实现与托管证据阶段已完成：`816ac70` / `08723ef` 已推送；PR CI `41530306532`、文档提交 CI `41533891548` 与 Platform Availability `41530299036` 均通过。历史 CI 红灯分类及“绿灯不等于历史崩溃根因已修复”已记录于 `docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md`。
- EDT-12c2 实现 commit `58fdd31540c8a3e1054e11dcb9000de2e282d1e1` 已推送；caret 附近有界 choice 列表支持上下键预览、点击/Enter/Tab 接受、Shift+Tab 前跳、Escape 先关闭列表；通过既有多选区 formatter 与 Rust delta 替换 linked ranges 并推进 tabstop。定向 snippet widget 19 项通过；完整 `init.sh` EXIT=0（Rust workspace、Clippy、core build、Flutter 688），cargo fmt、Flutter analyze 通过。
- 最终 GitNexus staged/all-scope 均报 8 files/CRITICAL；重复刷新时 affected-process 数在重复扫描间为 52–180；caret scroll helper 为 MEDIUM 13 impacted，`RustTextInputFieldState` 类级风险为 CRITICAL 380。`_focusNodeFor` 预编辑为 HIGH；`_onInputDelta` / `_setDocSelections` 为 CRITICAL 且实现未改。完整风险与索引遗漏见 `docs/diagnostics/2026-11-03-p04/p04.75-choice-snippet-ui.md`。
- PR CI run `41537293168` 全绿；Platform Availability run `41537286459` 的 Linux/Windows/macOS jobs 全绿。Linux Xvfb launch 与真实 DnD 通过；Windows P03.7、clipboard、MSAA、可见客户区与 WM_CLOSE exit 0 通过，close artifact 无 crash；macOS ARM64 package/clipboard/startup 通过，DnD 因 `CGEventPostToPid pointer route=false` 跳过。CI/崩溃复核的最新 100 条记录为 CI 61/61 成功、Platform Availability 23 成功/15 失败；红灯主要为验证探针/fixture，其中 `41454766999` 是 PowerShell 解析错误，未启动 Alula。旧 Windows `0xC000041D` 与历史 macOS SIGSEGV 仍是独立、未定位根因的崩溃证据，当前成功运行不声称修复它们。报告：`docs/diagnostics/2026-11-03-p04/p04.75-choice-snippet-ui.md`、`docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md`。无本机 GUI/Narrator。
- 实现阶段已提交并推送；当前仅待把托管证据和状态更新作为独立文档阶段提交。Linux/Windows 首批可用性通过；macOS 包已在托管 runner 生成，原生 DnD/IME/P15 仍待设备。

### 最新进展（2026-11-03，P04.74 / EDT-12c1 选择占位符解析与 session 元数据，本地门禁通过）

- 对齐固定 Code-OSS 1.145.0 的正整数 choice tabstop；首项展开、逗号/竖线/反斜杠转义、畸形或空 choice 文本回退；选择元数据关联精确范围并随 session 镜像编辑保留。每个 choice 限 256 个选项，UTF-16 范围与既有片段上限不变，无 Rust/ABI 修改。建议列表和选项接受另行拆分，当前不宣称完整交互。
- parser 44 项、session 7 项和 workbench 插入/镜像编辑/保存读回 fixture 通过。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 686）；`cargo fmt --all -- --check` 与 `flutter analyze --no-pub` 通过。本机未启动 GUI/Narrator。
- 编辑前 GitNexus：`SnippetExpansion`、`_SnippetTemplateParser`、`_parsePlaceholder`、`SnippetSession` impact LOW；`SnippetPlaceholderRange` MEDIUM、11 impacted，含 `_buildEditor` flow。已核对 parser/session/workbench 调用链和文本引用；残余跨语言属性边、未排名入口及截断 walks 记于 `docs/diagnostics/2026-11-03-p04/p04.74-choice-snippet-parser.md`。实现 commit `816ac70` 已 push。PR CI `41530306532` 全绿；Platform Availability `41530299036` 的 Linux、Windows、macOS jobs 全绿。Linux/Windows x64 package artifacts `13180814450` / `13181283379`；Linux DnD artifact `13180684685` 记录真实 pointer events 与 move/copy/external-text，Windows artifact `13181473634` 记录三种 drop outcome，client metadata 显示 MSAA focus 与 WM_CLOSE exit 0。macOS ARM64 包 artifact `13181539579` 已产出；startup `13181299922` 只有 Impeller 初始化且无 crash report；DnD `13183156152` 因 hosted pointer route=false skip。历史 Windows `0xC000041D` 与 macOS SIGSEGV 的 source-level 根因仍未结案；本次绿色 CI 不能证明它们已修复。本机未启动 GUI/Narrator。

### 最新进展（2026-11-03，P04.73 / EDT-12b9 `$CLIPBOARD` 片段变量，PR CI 与 Linux/Windows hosted 通过）

- 按固定 Code-OSS 1.145.0 `ClipboardBasedVariableResolver` 接入纯文本 clipboard 变量；空剪贴板走 `${CLIPBOARD:default}` fallback。异步读取后验证文档版本、活动文档、选区、输入值、输入窗和字段实例，变化/异常/超时拒绝插入；限制为 256 Ki UTF-16，无 Rust/ABI 改动。
- 定向 parser/workbench 55 项通过；完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 678），cargo fmt 与 app/ Flutter analyze 通过。编辑前默认阈值 impact 为 UNKNOWN，源码搜索确认调用；随后使用 1 MiB threshold 纳入 527,241-byte 工作台文件，关键 upstream impact 均 LOW，staged/all 为 9 files/23 symbols/0 resolved processes。流程 walk 截断与跨语言 property 漏链保留在 `docs/diagnostics/2026-11-03-p04/p04.73-clipboard-snippet-variable.md`。
- 实现 commit `6acf224` 已 push。PR CI `41522434210` 全绿；Platform Availability `41522426147` 的 Linux/Windows jobs 全绿。Linux Release/clipboard/Xvfb launch 与原生 move、cross-document copy、external text drop 通过；Windows Release、P03.7 interaction、DnD、clipboard、MSAA 与 `WM_CLOSE` exit code 0 通过。Windows artifact `13178576904`、Linux DnD artifact `13177508754`。
- macOS Platform Availability 首次 attempt 因 runner 未分配而取消；只重跑该 job 的 attempt 2 成功，产出 ARM64 package artifact `13180740858`。启动 artifact `13179618766` 只有 Impeller 行，无 crash report；DnD artifact `13179558811` 因 pointer route=false 全部 skip，不视为原生通过。近期 3 个 Windows hosted 红灯已分类为一个 PowerShell probe parse error（应用未启动）和两个 MSAA 文本断言（诊断 JSON 都显示 graceful close / exit 0），不是 crash；旧 Windows binary `0xC000041D` 与历史 macOS SIGSEGV 的 source-level 根因仍未结案。证据：`docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md`。本机未启动 GUI/Narrator。

### 最新进展（2026-11-03，P04.72 / EDT-12b8 `$WORKSPACE_NAME` / `$WORKSPACE_FOLDER`，已推送并通过 hosted CI 与 Linux/Windows 验证）

- 按固定 Code-OSS 1.145.0 单文件夹 resolver 增加工作区名称与路径变量。名称使用根目录 basename，路径是规范化绝对路径并小写 Windows drive letter；路径不缩写 home。只有模板引用变量时才解析，无工作区时显式空值。无 Rust/ABI 改动。
- 定向 parser/workbench 50 项通过；完整 `bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 673），`cargo fmt --all -- --check` 与 `flutter analyze --no-pub` 均通过。编辑前 GitNexus 三个代码入口 impact 均 LOW；属性调用图和索引遗漏按文本核对并保留边界。报告：`docs/diagnostics/2026-11-03-p04/p04.72-workspace-snippet-variables.md`。commit `f2905ff` 已 push；PR CI `41516872987` 与 Platform Availability `41516863565` 三平台全绿。Linux/Windows DnD artifact 分别记录 move、cross-document copy、external text；Windows visible client、UIA/MSAA 与 WM_CLOSE exit 0 通过。macOS ARM64 package artifact `13176282782` 产出，clipboard/startup/package 通过；DnD artifact `13175683851` 因 pointer route=false 明确 SKIP，startup artifact `13176972237` 只有 Impeller 行。历史崩溃仍不宣称永久修复。本机 GUI/Narrator 未启动。

### 最新进展（2026-11-03，P04.71 / EDT-12b7 `$RELATIVE_FILEPATH`，已提交并通过 hosted CI / Linux、Windows 可用性）

- 对齐 Code-OSS 1.145.0：当前 workspace root 内返回不带根名的相对路径，使用宿主分隔符；路径等于 root 和 untitled 文档为空；无 root 或文档位于 root 外时回退到规范化绝对路径标签。仅在模板引用时计算，复用现有 Rust snippet 输入、撤销与保存路径，无 ABI 改动。
- 定向 parser/workbench 46 项通过；`bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 669），cargo fmt 与 `flutter analyze --no-pub` 均通过。GitNexus 1 MiB index 后的三个代码入口 impact 为 LOW；`_workspaceRoot` property 仍 UNKNOWN，文本核对确认真实读写点。commit `dac83fa` 已推送；PR CI `41513096273` 与 Platform Availability `41513086988` 的三平台 jobs 全绿。Linux/Windows 原生 DnD、clipboard、launch smoke 通过，Windows 可见客户区、P03.7、MSAA 与正常关闭通过。macOS ARM64 包 artifact `13174218690` 产出，DnD artifact `13173379014` 因 pointer route=false 明确 SKIP；startup artifact `13173619065` 只有 Impeller 行，无 crash report。详细证据见 `docs/diagnostics/2026-11-03-p04/p04.71-relative-filepath-snippet-variable.md`。

### 最新进展（2026-11-03，P04.70 / EDT-12b6 当前单词片段变量，已提交并通过 PR CI 与 Linux/Windows hosted 可用性）

- 按固定 Code-OSS 1.145.0 增加 `$TM_CURRENT_WORD`：从活动光标 extent 解析当前 word；Alula 尚无每语言 `wordPattern` 配置，本项采用 Code-OSS 默认 word definition。只在模板真正引用变量时读取，通过 Rust 行边界、合法 UTF-16 起点与同版本 `readRange` 读取最多 1000 单元上下文；无 Rust/ABI 改动，未命中保持未知变量原式。
- 定向 parser/workbench 41 项全绿，覆盖分隔符/word 边界、十进制数、Emoji 与 UTF-16、CRLF 保存回读、未知变量、长行 1000 单元窗口。最终完整 `bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 664），`cargo fmt --all -- --check` 通过，`flutter analyze --no-pub` 为 0 issues。GitNexus staged/all 均为 9 files/19 symbols/0 resolved flows、LOW；compare-main 为 CRITICAL，因 parity 分支与 main 相差 2345 commits/1550 files，已在证据报告保留该宽范围告警。代码与本地证据待提交、推送；hosted CI 待补。
- Linux/Windows Release、clipboard、启动与实际 native DnD 路由通过；Windows 可见客户区、P03.7、MSAA 与 WM_CLOSE exit 0 通过。macOS ARM64 包 artifact `13171663410` 已产出，build/clipboard/startup/package 通过；DnD artifact `13173027491` 显示 pointer route=false 且所有 DnD 测试 skip，仍待原生主机；startup artifact `13171469477` 只有 Impeller 初始化行、无 crash report。
- CI 复查：run `41458740387` 的 Windows 红灯是 MSAA 快照缺少欢迎语的语义文本断言；run `41370553563` 有真实 macOS launch SIGSEGV/exit 139，另有无 pointer events 的 DnD 探针超时。P04.70 新 run 未报告崩溃，但不能据此宣称历史崩溃永久修复。CI 错误分类与证据见 `docs/diagnostics/2026-11-03-p04/p04.70-current-word-snippet-variable.md`。

### 最新进展（2026-11-03，P04.69 / EDT-12b5 当前行片段变量，已提交并通过 hosted CI）

- 按固定 Code-OSS 1.145.0 增加 `$TM_CURRENT_LINE`，按插入前光标所在逻辑行展开，去掉 CR/LF 行终止符并保留行内容原样；只有模板确实包含可解析变量时才读取 Rust 行范围。超出 16,384 UTF-16 输入窗上限、版本不一致或读取不完整时不做部分编辑。无 Rust/ABI 改动。
- 新增纯 helper 与 parser/widget 回归，覆盖普通/花括号/default 变量、转义与后缀、嵌套默认文本、emoji、CRLF 保存、当前行超长拒绝、普通片段在长行仍能保存。定向 35 项、完整 `init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 658）、cargo fmt 与 Flutter analyze 0 issues；GitNexus staged/all 均为 9 files/24 symbols/0 resolved processes/LOW，但保留 518 跨语言漏链与流程预算截断警告。commit `ed56d58` 已 push。PR CI `41502782763` 全绿；Platform Availability `41502776628` 全 jobs success。Linux/Windows DnD 实测成功；Windows close/accessibility smoke 通过。macOS `.app` ARM64 zip artifact `13170707375` 已产出；原生 DnD artifact `13169863681` 因 pointer route=false SKIP，startup artifact `13170916969` 仅 Impeller 日志。历史 Windows crash 与 macOS SIGSEGV 未宣称永久修复。本机 GUI/Narrator 未启动。证据：`docs/diagnostics/2026-11-03-p04/p04.69-current-line-snippet-variable.md`。

### 最新进展（2026-11-03，P04.68 / EDT-12b4 行号片段变量，已提交并通过 hosted CI）

- 按固定 Code-OSS 1.145.0 增加 `$TM_LINE_INDEX`（0-based）和 `$TM_LINE_NUMBER`（1-based），均根据插入前活动选区 extent 所在行计算。工作台 flush 并校验输入后读取 Rust 权威位置，再经纯 helper 展开；无 Rust/ABI 改动。
- 定向 parser/workbench 28 项通过；完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 651）；cargo fmt、Flutter analyze 0 issues。commit `6d29a77` 已 push。PR CI `41497584820` 全绿；Platform Availability `41497575540` 全部 job success。Linux/Windows Release、启动与交互 lanes 通过；macOS Release、clipboard、startup/package 通过并产出 ARM64 验证包 `13167398677`。macOS 原生 DnD artifact `13168442013` 因 `CGEventPostToPid pointer route: false` 明确跳过，不能算原生 DnD 通过；startup artifact `13168835425` 只有 Impeller 日志，无 `.ips`/`.crash`。本机未启动 GUI/Narrator。证据：`docs/diagnostics/2026-11-03-p04/p04.68-line-number-snippet-variables.md`。

### 阶段进展（2026-11-03，P04.67 / EDT-12b3 文件路径片段变量，已提交并完成 hosted smoke）

- 对齐固定 Code-OSS 1.145.0 的 `$TM_DIRECTORY`、`$TM_DIRECTORY_BASE`、`$TM_FILEPATH`：命名文档按主机路径风格规范化，POSIX/macOS home 下缩写为 `~`，Windows 盘符小写，根目录 basename 为空；untitled 三变量为空。沿现有 Rust 输入、撤销与保存路径，无 ABI 改动。
- 定向 25 项与完整 `bash init.sh`（Rust workspace、Clippy、build_core、Flutter 648）、cargo fmt、Flutter analyze 0 issues 全绿；commit `6606b77` 已 push。PR CI `41492442098` 全绿；Platform Availability `41492433894` 的 Linux、Windows、macOS jobs 全部 success。Linux/Windows Release、launch、native interaction smoke 通过；macOS Release、clipboard、startup/package 通过并产出 ARM64 验证包 `13167546753`。macOS DnD artifact `13166693448` 明确 SKIP（hosted pointer route=false），startup artifact `13166678983` 只有 Impeller 日志，无 crash report；macOS 原生行为仍需真实设备验证。未启动本机 GUI/Narrator。证据：`docs/diagnostics/2026-11-03-p04/p04.67-file-path-snippet-variables.md`。

### 阶段进展（2026-11-03，P04.66 / EDT-12b2 文件名片段变量，已完成）

- 片段变量新增 `$TM_FILENAME` 与 `$TM_FILENAME_BASE`，flush 后从活动命名文档 basename 解析；base 只去掉最后扩展名，dotfile 保留。未命名文档当前解析为空字符串。无 Rust/ABI 改动。
- 定向 parser/session/workbench 24 项通过；完整 bash init.sh EXIT=0（Rust workspace、Clippy、build_core、Flutter 642），cargo fmt 与 Flutter analyze 0 issues。实现参考固定 Code-OSS 1.145.0；提交 189e920 已 push。PR CI 41482164944、Platform Availability 41482157012 三平台 Release/启动与打包 smoke 全绿；macOS DnD 因 hosted pointer route=false skipped，startup artifact 13161417248 只有 Impeller 日志、无 .ips/.crash。未启动本机 GUI/Narrator。
- 编辑前隔离索引 impact：_insertSnippetTemplate LOW（2 上游入口）、expandSnippetTemplate LOW（3 符号）；OpenDoc.uri 与测试 main 的 UNKNOWN 已文本核实。提交前最终 staged scan 为 9 files/18 symbols/0 flows、LOW。提交后刷新根仓索引时，expandSnippetTemplate impact 报 CRITICAL（76 symbols/142 processes），与隔离快照结果不同；本次证据登记不改代码，未来改该符号前必须复核这项风险与跨语言漏链。

### CI 稳定性跟进（2026-11-03）

- 用户提醒反复 CI 失败可能与崩溃有关；复核 recent 100 runs 后更正分类：PR CI 有 56 success / 1 failure，唯一失败是未启动 Alula 的 vendored Cargokit analyzer；Platform Availability 为 14 success / 28 failure，多数是输入路由、UIA/MSAA、脚本或 fixture 失败；另一个独立 Windows artifact validation failure 确实捕获旧 Release binary `d5319369` 在 `WM_CLOSE` 后以 `0xC000041D` 退出。该旧 binary 的无 UIA/MSAA 对照也崩溃，Windows 事件指向 `flutter_windows.dll` access violation。重建分支 `189e920` 在 run `41482157012` 的 Windows close lifecycle smoke 通过（该步骤断言 exit code 为 0）；当前 PR CI `41487367300` 也通过。详细证据与因果边界见 `docs/diagnostics/2026-11-03-p04/ci-failures-and-crash-correlation.md`。CI 的旧 artifact 回放确实暴露过真实产品崩溃；多数其他红灯仍是探针/runner 假红。Hosted 失败本身不会让本机进程崩溃，修正测试信号不能替代修复运行时关闭路径。旧 artifact 与 P15 Windows 11 验收继续 pending；不在本机启动 GUI/Narrator。
- 后续 P04.67/P04.68/P04.69 的 PR CI 与 Platform Availability 均全绿，三平台 Release/launch/package smoke 无新 crash；P04.69 Linux/Windows DnD pointer/drop 路由真实通过，macOS DnD artifact `13169863681` 仍因 hosted pointer route=false SKIP。P04.69 Windows close/accessibility smoke 通过，旧 Release artifact 的 `0xC000041D` 仍是历史真实崩溃；当前绿灯只说明新构建本次未复现，不证明永久修复。macOS startup artifact `13170916969` 只有 Impeller 日志，无 crash report；历史 SIGSEGV `41370553563` 仍未证明永久消除。
- P04.70/P04.71/P04.72 的 PR CI 与 Platform Availability 均全绿；P04.70 hosted evidence CI `41511068018`、P04.71 证据文档提交 CI `41515815365` 也通过。P04.72 run `41516863565` 的 Windows 新构建在 WM_CLOSE 后 exit 0，macOS startup artifact `13176972237` 仅有 Impeller 行且无 crash report；这不证明旧 Windows `0xC000041D` 或 macOS SIGSEGV 已永久消失。Actions 仍提示 checkout/upload-artifact 的 Node 20 deprecation 与 ubuntu-latest runner migration；均为非致失败告警，后续随 CI/release 整理。P04.71 Windows hosted accessibility 和正常关闭检查通过，Linux/Windows 拖放实际通过。macOS DnD 仍因 runner 的 pointer route unavailable 明确跳过；P04.71 startup artifact `13173619065` 仅有 Impeller 行。历史 Windows close 崩溃 `0xC000041D` 与 macOS SIGSEGV `41370553563` 继续作为未证明永久修复的历史缺陷跟踪。

### 阶段进展（2026-11-03，P04.65 / EDT-12b1 选中文本片段变量）

- 新增 `$TM_SELECTED_TEXT` 与花括号形式；输入 flush 后捕获输入窗内单选区原文，按纯文本展开，不增 tabstop；空选区值为空，unknown variables 保留，变量 transform fail closed。没有 Rust/ABI 变化。
- 定向 parser/session/workbench 20 项通过，含 emoji 代理对与保存回读；完整 `bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 638），cargo fmt 通过，Flutter analyze 0 issues。精确 staged detached snapshot 也通过完整门禁。GitNexus staged scan LOW；私有 parser 方法 UNKNOWN 与索引截断限制已登记。没有本机 GUI。
- commit `a46d63f` 已 push；本项 PR CI 41476559731 与 Platform Availability 41476548776 三平台 lane 全绿。Windows Release/启动、交互、拖放、剪贴板和关闭检查通过；Linux/macOS Release smoke 与 macOS package 通过。macOS startup artifact 13158197946 只有 Impeller 日志，无 `.ips`/`.crash`。历史 CI 红灯已归类为 Windows MSAA/UIA 语义断言、Windows PowerShell 中文脚本编码错误及单 URI clipboard fixture 断言，均无应用崩溃栈；不在本机启动 GUI/Narrator。唯一确认 SIGSEGV 41370553563 单独追踪，不因 CI 绿灯宣称永久消除。证据：`docs/diagnostics/2026-11-02-p04/p04.65-selected-text-snippet-variable.md`。

### 阶段进展（2026-11-02，P04.64 / EDT-12a 基础片段会话）

- 基础 TextMate 子集支持编号占位符/默认值镜像、Tab/Shift+Tab、最终光标、Esc 取消及模板命令；镜像编辑沿用 Rust 输入与撤销路径。多选区、composition 和窗外插入拒绝；choice/transform/nested/其他变量仍开放。
- 解析器/session/工作台定向 17 项通过；完整 `bash init.sh` EXIT=0（Flutter 635），cargo fmt 与 Flutter analyze 0 issues。报告 `docs/diagnostics/2026-11-02-p04/p04.64-snippet-session.md`。P04.64 hosted PR CI 与三平台 Release/launch lanes 随后通过，原生设备/IME 仍 pending。

### 最新进展（2026-11-02，P03.7 hosted MSAA 编辑器文本）

- 修复 Windows hosted CI 的 focused editor `Value` 为空：`RustTextInputField` 的语义节点现在发布当前有界输入窗文本；新增无 GUI widget 回归，证明中文 welcome 文本及 label 都可从 Semantics 读取。修复前测试复现空 value，修复后 `rust_text_input_field_test.dart` 8 项通过。
- `bash init.sh` EXIT=0（Rust workspace tests、Clippy、build_core、Flutter 618 项）；commit `40b8444` 已 push。PR CI `41461810249` 与 Platform Availability `41461800457` 全绿；Windows 当前 Release 的 accessibility 与正常关闭检查通过，Linux lane 通过。macOS build/launch/package lane 通过，但不替代原生 Mac 设备验收。
- 失败分类：前置 run `41458740387` 的 MSAA `State & 4` 已确认焦点真实到位，`Value` 为空；其截图仍可见 welcome 文本。关闭元数据显示 WM_CLOSE 正常、未超时、exit 0。该红灯是语义暴露缺陷，不是崩溃。当前修复提升 CI 检测信号，不据此声称消除了运行时崩溃。
- 历史 Windows 固定旧 artifact 的 `0xC000041D` 和 macOS startup SIGSEGV `41370553563` 均与本次语义问题分开；现有 macOS readiness handshake 后 smoke 未复现 SIGSEGV。Windows 11 Narrator/DPI/主题、Linux native DRM 与 macOS native device 门仍 pending。完整证据：`docs/diagnostics/2026-11-02-p03/p03.7-msaa-editor-value.md`。

### 最新进展（2026-11-02，P04.63 / EDT-11e Paste As 核心实现）

- `EditorClipboard` 现在读取有界 plain/HTML/URI 多 MIME snapshot，并支持 Linux、Windows、macOS URI-list 及平台 file/regular URI formats。新增 Paste As provider/config pipeline：plain text、显式 HTML、绝对 URI/path、工作区 relative path；注册 `editor.action.pasteAs`、`editor.action.pasteAsText`、`editor.changePasteType`、`editor.hidePasteWidget`，默认 Ctrl/Cmd+Shift+V。普通 paste 保持纯文本优先，功能关闭时普通 Ctrl/Cmd+V 仍可用；粘贴后选项为不抢编辑焦点的浮层。
- provider edits 校验 activity/doc version/focus/selections，通过一次 Rust `applyWith` 和单帧 undo；替换 provider 先撤销前一 provider 再应用新值。测试覆盖多格式、URI workspace containment、provider switching、一次 undo/redo、保存回读与设置关闭回退。无 Rust/ABI 改动。
- 定向 Paste As/clipboard/widget tests 全过；`RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 617），`cargo fmt --all -- --check` 通过，`flutter analyze --no-pub` 0 issues；从 HEAD 05afc0d 应用精确 14-file staged patch 的 detached worktree 再跑 init/fmt/analyze 也全部通过；task-scope diff check 通过。真实桌面 clipboard round trip 已加到 Platform Availability integration，不在本机启动 GUI，以免触发 Narrator。
- P04.63 / EDT-11e 已完成并登记。PR CI `41447739900` 全绿；Platform `41447732320` 的 Linux/Windows/macOS native clipboard round-trip 均通过。Linux lane 全绿，macOS clipboard/DnD/startup/package 全绿；Windows app launch、P03.7 interaction 与 clipboard 通过，但 Windows DnD probe 与独立 accessibility label 仍失败，分别记录为后续项。三个 launch smoke 均通过，无新 crash stack。
- 首次 P04.63 push 的 PR CI 41441416426 通过，Platform 41441408464 暴露三类原生 URI 格式差异；修复后 PR CI 41444169065 全绿（Flutter 617、Analyze、Rust Linux/Windows、harness）。Platform 41444162648 最终失败仅在 Windows native clipboard fixture 和独立 accessibility semantic label 断言；Linux clipboard/DnD/Xvfb launch 全绿，macOS clipboard/DnD/startup/package 全绿，Windows app launch/P03.7 interaction suite 通过。新 fixture 已改为 Windows/Linux 单对象多行 URI-list，等待 hosted 重跑。日志无 Alula crash stack；三平台 launch smoke 均成功，所以当前红灯不支持“CI 失败导致产品崩溃”的推断。accessibility 文案问题记录为 P03.7 后续项。
- Hosted completion evidence for P04.63: `8c4ca9c` fixes the platform-native URI-list clipboard fixture. PR CI `41447739900` passed; Platform `41447732320` Linux/Windows/macOS clipboard steps passed. Windows DnD artifact `alula-windows-native-dnd-41447732320-1` has down/move/cancel and times out waiting for drop.json; accessibility smoke still lacks “打开一个文件夹开始工作”. Both are outside P04.63 clipboard DoD and neither emitted a crash stack. macOS DnD and package passed; three OS launch smokes passed.

- 跟进 GitNexus：staged 6 files / 5 symbols / 0 flows / LOW；_decodeUriList 为 UNKNOWN（属性 dispatch 未建边，文本检索已核实 codec registrations 和 unit test）；scope all 重复结果 45 files / 17–18 symbols / LOW；compare-main 1,565 files / 1,566–1,604 symbols / 430 flows / CRITICAL 且列表 capped，代表整条分支，不作为本次 follow-up 风险评级。索引的 567 跨语言属性漏链与流程截断见 P04.63 报告。
- GitNexus staged 两次结果不一致：一次为 4 files / 1 section / 182 flows / CRITICAL；重索引后的复查为“no indexed symbols overlap”且明确不是 clean tree。最后 scope all 43 files / 13 symbols / 0 flows / LOW（含既有工作区修改）；compare-main 1,565 files / 1,355 symbols / 430 flows / CRITICAL 且 capped。P04.63 文档节 impact 曾报 CRITICAL；fixture `main` impact UNKNOWN，已用 workflow 文本确认三平台直接启动此测试文件。告警未消解，未当作 clean，见报告。

### 最新进展（2026-11-02，P04.62 / EDT-11d 跨文档 Move 与联动撤销）

- 跨文档 builder 现在支持默认 Move 与显式 Copy。Move 在 Rust workspace 原子事务内删除源范围并插入目标；两侧用同一 linked transaction id 记录历史。Ctrl+Z/Y 从任一参与文档发起会验证两侧栈顶后原子撤销/重做；栈顶失配拒绝且内容不变。关闭/clear、redo 分叉及本地或共享历史预算淘汰均成对移除帧。拒绝的内部 Move 不会落入 dragCompleted 的源删除回退。
- planner 和工作台用例覆盖 UTF-16 emoji、stale payload/目标版本、move/drop route、两文档 dirty/savepoint/保存回读、双文档 undo/redo、后续单文档编辑导致的 fail-closed、被拒 drop 不误删源；UndoStack 用例覆盖 close、redo branch 与共享预算淘汰。未改 Rust 或 ABI。
- `bash init.sh` EXIT=0：Rust workspace、Clippy、build_core、Flutter 605 tests 全过；`cargo fmt --check` 通过，`flutter analyze` 0 issues。最后追加栈顶失配 widget assertions 后，完整目标工作台 2 tests 再通过。P04.62 报告：`docs/diagnostics/2026-11-02-p04/p04.62-cross-document-text-move.md`。
- 精确 staged snapshot 临时 worktree 的完整 `bash init.sh`、`cargo fmt --all -- --check`、`flutter analyze --no-pub` 全通过。提交 `4a15ac3` 已 push；PR CI `41430406198`（Flutter 605、Analyze、Linux/Windows Rust、harness）及 Platform `41430397498` 三平台 lanes 全绿。Linux/Windows hosted artifacts `13133749226` / `13133069363` 证明 native same-document move、explicit cross-document Copy fixture 和 external drop；跨文档 Move 实际 handler/linked undo 由 PR 工作台 widget tests 覆盖。macOS DnD artifact `13135045729` 明确 route-unavailable / all skipped；startup artifact `13135370216` 只有 Impeller 日志、无 `.ips` / `.crash`。CI 日志的 Windows symlink resolver `Get-Item` 和 Node 20 / `ubuntu-latest` 提示均为非致命 warning。P04.61/P04.62 报告区分 runner/test 假红与真实 SIGSEGV；本次没有新 crash 证据。
- GitNexus 编辑前 `_buildEditorTextDropRequest` impact 为 UNKNOWN/no callers，经文本搜索确认其由 `EditorNativeTextDragDrop.buildDropRequest` 调用；`EditorNativeTextDragDrop` 类 impact CRITICAL（363 symbols / 142 processes / 20 modules），该类未改。Rust workspace transaction 入口已有 CRITICAL 影响提示，保持复用、不修改函数或 ABI。
- CI 红灯审计（`gh run list --branch codex/vscode-parity-p00 --limit 100`）：主 CI 54 success / 1 failure；Platform Availability 11 success / 34 failure。主 CI 唯一失败是已由 `1fbda68` 修复的 vendored Cargokit analyzer 误扫；抽查的 Platform 红灯为 macOS 合成 pointer route、Windows pointer-cancel 断言、Windows 临时目录 teardown 与一次 Swift adapter 编译问题。`5c1c501`、显式 `input-route-unavailable` SKIP 路径和后续 Swift 修正后，最新 PR CI `41433034281` 与 Platform `41430397498` 都通过。该统计反映开发迭代中的历史尝试，不应当作当前故障率；macOS DnD 仍未验收。
- CI 假红没有启动 Alula或可提供崩溃栈。唯一确认产品 crash 为 `41370553563` macOS startup SIGSEGV；`9f2c70a` readiness handshake/nil guards 后的 launch smoke 未复现。CI 稳定有助于发现回归，但当前证据不支持把 runner/test 红灯当作该 crash 的原因。详见 `docs/diagnostics/2026-11-02-p04/p04.62-cross-document-text-move.md`。
- P04.62 已完成并有 Linux/Windows CI 证据；macOS 原生 DnD 仍单独 pending，500 MiB 优化留在 P14。P04.63 当前实现完成并等待 hosted native MIME 验收；Settings UI/持久化留 P07，Markdown URL/文件/图片 providers 留 P08/P12。

### 最新进展（2026-11-02，P04.61 / EDT-11c 跨文档文本拖放复制）

- 跨文档 local text payload 现在支持显式 Copy：目标控件按不同 Rust 文档分支处理，默认 Move 被拒；源文档在 drop 时重读选区并核验 id/version/UTF-16 内容，目标文档版本、输入窗、IME 与 pending 状态也要匹配。目标使用 Rust 单次 insert，进入目标 undo/dirty/Find/保存和分屏同步；源文本保持不变。没有 Rust/ABI 变更。跨文档 Move 留待原子事务与跨文档撤销实现。
- 新增 planner 边界、Rust FFI 与 `DropRegion`/`RustTextInputField` widget 回归；另加真实工作台 handler 测试，覆盖目标单次插入、源内容/磁盘不变、目标 undo/redo/dirty 与 Ctrl+S 读回。`FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 598）；`cargo fmt --all -- --check` 通过，`flutter analyze --no-pub` 0 issues。
- 新 widget test 直接构造 Flutter `DropSession` 事件；handler 测试调用真实工作台 callback。PR CI [`41420735903`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41420735903) 全绿：Flutter Analyze 0 issues、598 tests passed，Rust Linux/Windows 与 harness job 通过。Platform [`41420726253`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41420726253) Linux/Windows/macOS build/package lanes 均成功。Linux artifact `13129633026`、Windows artifact `13130780116` 均完成同文档 move、Ctrl cross-document Copy（fixture target 7002/v4/offset 6）及 external text drop。Mac DnD artifact `13130327858` 为 `input-route-unavailable` / `All tests skipped`，job success 不算原生通过。
- CI 线索复核：PR run `41372387516` 的 Flutter Analyze 误扫 vendored Cargokit `build_tool` 且缺其独立 pub 依赖，已由 `1fbda68` 排除；Windows run `41398574665` 的 pointer cancel 断言假红和 `41386803238` 的大文件 teardown 锁文件已由 `5c1c501` 修复；macOS `41390211533` 是 hosted AppKit 输入无法 foreground/route，现作为 `input-route-unavailable` pending，不计通过。唯一确认的启动 SIGSEGV 是 `41370553563`，`9f2c70a` readiness handshake/nil guard 后多个 Release smoke 未复现；不得将测试假红等同 crash，也不把 smoke 当绝对无崩溃证明。
- Linux Xvfb 和 hosted Linux/Windows 原生 Ctrl+拖放均通过：adapter fixture 的 drop-over 报 copy，callback 收到目标 doc 7002/v4、UTF-16 offset 6；同文档 move 与外部 text 路径仍过。OS 输入 probe 不直接调用工作台 handler，真实 handler 由独立 widget test 经 PR CI 复核。Linux 本地证据 `docs/diagnostics/2026-11-02-p04/p04.61-cross-document-text-copy-linux-xvfb/`；hosted artifacts `13129633026` / `13130780116`。完整 `init.sh` 再次 EXIT=0（Flutter 598、Rust workspace、Clippy、build_core）；Flutter analyze 与 cargo fmt 通过。
- GitNexus 原预编辑索引报告 CRITICAL；重新索引至 `0eccaf3` 后 `_onCrossDocumentTextCopyDrop` 与 `RustTextInputFieldState` 当前 impact 为 LOW/exact，但 `_buildEditorTextDropRequest` 为 UNKNOWN/no callers，文本搜索确认它作为 `DropRegion.buildDropRequest` callback 使用。图谱仍提示 557 个跨语言属性访问未链接，风险和索引变化见 `docs/diagnostics/2026-11-02-p04/p04.61-cross-document-text-copy.md`，不把低风险或 UNKNOWN 当作路径完整证明。
- 下一步：P04.62 / EDT-11d 已在 docs/03 定义：复用 P02.7 Rust workspace 原子事务，新增跨文档 Move 的 linked undo/redo；先实现 pair history 的清除、关闭、预算淘汰语义，再接入拖放。Linux/Windows Ctrl Copy 已有 hosted evidence；macOS DnD 仍 pending（artifact `13130327858` 明确 route unavailable），500 MiB 目标仍留 P14。

### 前次进展（2026-11-02，P04.60 / EDT-11b 外部纯文本拖入）

- 新增单项 `text/plain` 外部拖入：`DataReader` 异步读取（10 秒超时并取消）、65,536 UTF-16 上限、stale/IME/pending/只读状态保护、CRLF/CR 到 LF 归一、Rust 单次插入与单步 undo；串接光标、分屏、dirty、Find、语法和保存路径。localData 类型可识别但损坏时不会退化为外部复制；未改 ABI/Rust GUI 依赖。
- `text_drag_drop_test.dart` 与 adapter widget 定向 12 项通过；Linux X11 本地原生 probe 在 Xvfb 中分别完成内部 move 与外部 plain-text copy，external callback 收到 `external text`、document 7002/v4/offset 6。最终复跑证据：`docs/diagnostics/2026-11-02-p04/p04.60-external-plain-text-drop-linux-xvfb-final2/`。`cargo fmt --all -- --check`、`flutter analyze`（0 issues）及完整 `FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 593）通过。
- Linux 本地/hosted 与 Windows hosted 的内部 move、外部纯文本 copy 双路径均通过。Platform Availability [`41406646083`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41406646083)、PR CI [`41406657349`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41406657349) 全绿；Windows artifact `13123619387` 回报 `external text` / 7002/v4/offset 6 及 `alpha` / move / offset 11，pointer cancel 伴随成功 drop。新 Platform run [`41411218584`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41411218584) 的 Linux/Windows artifacts 再次通过相同两条路径；macOS Release/launch/package 通过，但 DnD artifact 明确记为 route unavailable / all tests skipped，不能算原生 DnD 通过。startup artifact 只有 Impeller 日志、无 crash report；ARM64 validation 包不是 v0.1.0 发行件。真实 macOS native DnD 仍 pending，P04.59 同文档 DnD 也保持 pending。
- CI 线索复核：近期红灯主要来自 `Platform Availability` 的输入/teardown 测试路径；常规 CI run `41406657349` 全绿。修复后本次 Linux/Windows lanes 全过；历史真实 SIGSEGV `41370553563` 与 runner 假红分开，`9f2c70a` readiness handshake 后近期启动 smoke 未复现。GitNexus staged/all 变更审计仍报 CRITICAL 并将新私有拖放方法映射到无源码引用的 Build/ApplyWorkspaceEdit 流程；证据与未解决风险见 P04.60 报告，不宣称图谱审计 clean。
- 报告：`docs/diagnostics/2026-11-02-p04/p04.60-external-plain-text-drop.md`。下一步：按 docs/03 选择 EDT-11 的一个后续架构切片；macOS DnD 保持待验。

### CI 修复记录（2026-11-02，P04.59 / EDT-11a）

- commit `5c1c501` 修复 Windows 两类 CI 假红：50,000 行测试 teardown 先卸载并排空 100ms，再以最多 5 秒重试删除；原生拖放探针接受插件接管时的 pointer cancel。定向 `flutter test --no-pub --reporter expanded test/workbench_multi_view_test.dart` 5 项通过，Dart format 与 Python AST 检查通过。Platform `41400262650` 和 PR CI `41400267570` 全绿，Windows P03.7、clipboard、accessibility、close smoke 均通过；DnD artifact `13121491263` 为 alpha/move/UTF-16 offset 11。Linux X11 artifact `13120289367` 通过。macOS hosted DnD artifact `13121237662` 明确因输入路由不可用而 SKIP；startup artifact `13121502027` 无 `.ips`/`.crash`，ARM64 验证包 `13121626550` 不是 v0.1.0 发行包。P04.59 仍待真实 macOS 原生拖放验收。详见 `docs/diagnostics/2026-11-01-p04/p04.59-same-document-text-drag.md`。

- 本轮提交 `0157e7f` 已 push；PR CI [`41395923079`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41395923079) 与 Platform Availability [`41395917970`](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41395917970) 全绿。Linux hosted X11 native DnD 通过，artifact `13118594194` 收到 down/move/up 并完成 alpha/move/UTF-16 offset 11；Windows Release/交互/剪贴板/UIA/关闭 smoke 通过；macOS Release/clipboard/launch/package 通过。macOS route-check artifact `13119946021` 明确 route false 并 `All tests skipped`，所以仍不是 macOS 原生拖放验收。macOS startup artifact `13119378925` 仅有 Impeller 与窗口/AX 诊断，无 `.ips` / `.crash`；验证包 artifacts `13118923216`/`13119138490`/`13119677748` 不是 v0.1.0 发行包。
- 失败计数复核：最近 50 条 Actions run 中 18 条失败；14 条含 macOS 合成 DnD 输入无法路由的红灯，两条 Windows P03.7 失败均为 50,000 行用例 teardown 时目录被占用（runs `41372382625`、`41386803238`），另有零星 macOS clipboard/Swift helper/Flutter analyze 错误。修复后 `41400262650` 与 `41400267570` 全绿。历史真实 SIGSEGV 仍只指向 `41370553563`，修复 commit `9f2c70a` 后 launch smoke 未重现；测试失败不能等同应用崩溃。

- CI 证据区分了真实崩溃与测试假红：`41370553563` 的 macOS `.ips` 为真实启动 SIGSEGV，栈顶 `objc_loadWeakRetained` → `IrondashEngineContextPlugin getFlutterView:`。commit `9f2c70a` 增加 `irondash_engine_context 0.5.5` 的 FlutterView readiness handshake 和 nil guard，`EditorNativeTextDragDrop` 等 handshake 成功后才创建原生区域。修复后的多次独立 Release launch smoke 未复现崩溃，最新 startup artifact `13113715849` 只有 Impeller 初始化日志；继续保留 crash-report 观察。
- 已修复根 analyzer 扫描 Cargokit 独立 build tool 的失败（`1fbda68`）。PR CI `41380284226` 的 Flutter analyze/tests、Rust Ubuntu/Windows 和文档门全绿；Platform Availability `41380278756` 的 Linux、Windows 全 lane 通过，macOS analyze/tests、Release、clipboard、launch smoke 与 package 通过。
- macOS DnD 注入仍不能进入 Flutter：helper 的 `CGEventPostToPid pointer route` 为 false，Flutter pointer log 为空。workflow 现在将该 hosted-input 限制明确标为 SKIP；artifact `13113691238` 显示 `All tests skipped` 且无 teardown 异常。此前 `41375984424` 的 40 秒超时被 `dadfcdd` 改为显式 skip；`41377581941` 暴露进程过早结束的 temporary listener 清理错误，`64216dd` 改为 marker 协作退出，`41379092637` 又暴露 SemanticsHandle 清理问题，已由 `fd136b1` 修复并经最新 CI 验证。历史 `.ips` 启动崩溃与这些 runner/test 清理问题是不同故障。
- AppKit 路由尝试 run `41390211533` 的 DnD-only timeout 已复核为 runner 输入路径不通，而非应用崩溃；恢复路径已提交为 `04e5055`。PR CI `41392102903` 与 Platform Availability `41392097712` 全绿：Linux、Windows lane 全过；macOS analyze/tests/Release/clipboard/route-check/launch/package 通过。DnD artifact `13118336741` 报 `CGEventPostToPid pointer route: false`、无 Flutter pointer events、`All tests skipped` 且无 teardown error；startup artifact `13118386486` 只有 Impeller 初始化日志，无 crash report。Linux/Windows/macOS 包 artifacts `13117898191`/`13118500343`/`13117399408` 是验证产物。真实 macOS 原生 DnD 仍 pending。
- 2026-11-02 新增 Linux X11 原生输入证据：用普通 `flutter run -d linux` fixture（不使用会拦截 PointerDown 的 `LiveTestWidgetsFlutterBinding`）配合独立 Xvfb/XTEST/xdotool 完成 24 点拖动，Flutter 观察到 down/move/up，拖动源、目标 hover、drop 与完成回调均触发；`alpha` 以 move 操作落在 UTF-16 offset 11。证据在 `docs/diagnostics/2026-11-02-p04/p04.59-linux-native-dnd-xvfb/`。Platform Availability 新增同款 Linux probe 和 artifact 上传，hosted CI 结果待提交后确认。
- P04.59 仍 in-progress：macOS hosted runner 不能把合成指针路由到 Flutter，Linux 证据不替代 macOS；下一步先做本切片全量 DoD、GitNexus 变更审计、精确提交并 push，查看 Linux probe、PR CI 与 macOS route-check 结果。继续避免本机 GUI 操作；真实 macOS 原生 DnD 验收前不推进 EDT-11 后续切片，500 MiB 优化仍留 P14。报告：`docs/diagnostics/2026-11-01-p04/p04.59-same-document-text-drag.md`。

### 前次记录（2026-11-01，P04.59 / EDT-11a 进行中）

- 接入有界同文档原生文本拖放：同视图/分屏视图 move/copy、绝对 UTF-16 payload、Rust 版本与源范围复核、单帧 undo/redo、stale/IME/pending 输入保护；拖出提供 `text/plain`，系统确认 move 后只在源版本仍有效时删除源文本。外部拖入、多文档 provider 与 Paste As 留后续切片。
- run `41288093654` 的 `.ips` 报告（artifact `13076640390`）显示 macOS faulting thread 为 `objc_loadWeakRetained` → `IrondashEngineContextPlugin getFlutterView:`，registry context 为空，后续栈位于 `super_native_extensions`。插件在 main queue 异步发布 FlutterView，首帧 DropRegion/Draggable 会请求它；高置信假设是启动时序重叠。commit `2cca8e6` 将 macOS 原生拖放壳推迟到首帧后，Linux/Windows 不延迟，并新增首帧 widget 回归。其 PR CI `41290051650` 与 Platform Availability `41290048090` 的 attempt 1、2 均全绿；两次 macOS Release launch smoke 均未复现 SIGSEGV，也未产生 crash report。此前重复 CI 红灯中，Clippy lint、断言、剪贴板解码及 fixture teardown 竞态均发生在测试/构建路径，不能单独解释应用崩溃；历史 Windows `0xC000041D` 仍由 P15 独立验证。
- 修复本地及 hosted 回归：新增首帧 widget test 通过；完整 `flutter test` 590 项通过；`flutter analyze` 0 issues；`cargo fmt --check` 通过；`bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 590）。PR CI 与 Platform Availability 的 Linux/Windows/macOS 测试、构建和启动 smoke 均通过。macOS ARM64 验证 artifact `13077042325` / `13077766892` 已生成；它们不是 v0.1.0 公开发行包。`flutter test -d linux` 合成手势未启动原生 drag provider；Xvfb 打开隔离工作区通过，真实原生 DnD 交互仍 pending。
- GitNexus 本阶段 pre-edit `EditorNativeTextDragDrop` upstream impact 为 CRITICAL（79 symbols、145 processes、20 modules）；`RustTextInputFieldState` 也为 CRITICAL（48/114/20）。提交前全树 detect 为 CRITICAL（46 files、18 symbols），重复扫描流程计数观测范围 171–388；staged detect 为 CRITICAL（7 files、7 symbols），也观察到 171–388 条流程，含测试入口 `main` 与文档 section，流程只展示前 10 条。保留风险，不把全树/通用名称匹配计数归属本切片或降级。

### 最新进展（2026-11-01，P04.58 / EDT-10f 完成）

- 富文本桌面剪贴板已接入 plain text、Code-OSS v1 `vscode-editor-data` 和有界 HTML token 输出；剪切、单选/空选区/多光标复制及粘贴读取复用统一适配。Linux 原生回读曾把自定义 target 返回为 UTF-8 bytes；解码器现在接受 `String`/`Uint8List` 并设置 1 MiB 上限。
- Linux Xvfb 原生剪贴板集成测试通过，覆盖 plain text、HTML 和 metadata 往返；定向套件原为 25 项；CI 修正后 27 项通过。完整 `bash init.sh` 通过（Rust workspace、Clippy、build_core、Flutter 579），`cargo fmt --all -- --check` 通过，Flutter analyze 0 issues，Linux Release bundle 构建通过。报告：`docs/diagnostics/2026-11-01-p04/p04.58-rich-text-clipboard.md`。
- 结合用户提供的线索复核 CI：历史重复 Windows CI 红灯集中在 Clippy 测试 fixture lint，修复后后续 runs 连续绿；一次 50k 行临时目录 teardown 占用是测试清理竞态。P04.58 首轮 `41278747568` 暴露 Windows widget mock/native channel 冲突与 macOS custom type 映射；follow-up `41279726799` 通过 Linux/macOS、Windows P03.7，但发现 Windows metadata UTF-16LE/NUL 解码问题。commit `200d6de` 将 Windows MIME 改为 raw UTF-8 并兼容 UTF-16LE/BE/NUL；本地目标回归 27 项、Flutter analyze 0 issues。最终 CI `41280923105` 与 Platform Availability `41280920056` 均全绿，三平台 clipboard、Release/launch 与 Windows accessibility/close smoke 通过。各失败 run 仅报告测试或 metadata 问题，没有应用崩溃/`0xC000041D`；不解释旧 artifact crash，P15 旧精确 artifact 复核仍 pending。
- GitNexus `EditorClipboard` upstream impact 为 CRITICAL（171 impacted nodes、72 reported flows、20 modules、2 direct callers），结果有截断和跨语言边界，保留最高风险。 提交前 all-scope `detect-changes --limit 1000` 为 CRITICAL（54 files、10 symbols、339 processes；流程清单仍截断），含未归属当前切片的既有用户改动，保留最高风险。CI 与三平台原生剪贴板 smoke 已通过；P04.58 已完成，P15 原生剪贴板验收 pending。
- CI 修正后、提交前再次执行全树 GitNexus detect：CRITICAL，48 files、13 symbols、169–293 processes（重复扫描间波动），流程清单仍截断；工作树还含其他既有改动，风险不按总数归属或降级。分析已刷新，Flutter analyze 无问题。
- Windows native MIME 修正后的 precommit detect 同样为 CRITICAL：47 files、14 symbols，重复扫描 175–394 processes、165–384 条未展开；检测含有既有工作树改动，保留风险且不把数字当作本切片影响数量。

### 最新进展（2026-11-01，P04.57 / EDT-10e 完成）

- 完成多光标 clipboard metadata：用有界单条纯文本 sidecar 精确匹配最近一次复制，恢复包含内嵌换行的 `multiCursorText`；目标光标按文档顺序映射，CRLF/CR 片段归一为文档 LF。普通/覆写多光标粘贴接入；外部剪贴板、文本变化、数量不符与超限退回普通纯文本路径。记录上限 64 Ki UTF-16 文本、64 Ki 分段总量和 10,000 项；不改 ABI。
- 新增元数据 exact-match、不可变快照、失效、界限、混合行尾、分发回退/文档顺序与 Windows/Linux 工作台测试，定向组合 45 项通过。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 573）；`cargo fmt --all -- --check` 通过，Flutter analyze 0 issues。报告：`docs/diagnostics/2026-11-01-p04/p04.57-clipboard-metadata.md`。
- CI 失败复核：重复 Windows Clippy 失败是测试 fixture 对 `set_readonly(false)` 的 lint，未启动 Alula，已由 `fd54663` 修复；一次 Windows integration 失败来自 50k 行 fixture 临时目录删除 race，应用启动/关闭与后续可访问性步骤成功。P04.57 commit `1f37b41` 的 CI `41275162368` 与 Platform Availability `41275159178`（Linux Xvfb、Windows 可见窗口/交互/辅助功能/WM_CLOSE、macOS Release 打包与启动）全绿。上述失败不解释历史 `0xC000041D`；该 artifact 仍需 P15 原生复核。
- 提交前 GitNexus `detect-changes --scope all` 报告 51 files、32 symbols、151 affected processes，risk=CRITICAL。全量工作树含大量既有改动，命令返回的符号/流程列表有省略，按最高风险记录，不以计数或截断降级；详见 P04.57 报告。
- 下一步：按固定 Code-OSS 对照拆解 `text/html` 与 `vscode-editor-data` 富文本剪贴板；P15 的 Linux DRM、Windows UIA/IME/关闭/主题/DPI 与 macOS 原生验收仍 pending。

### 上一片（2026-11-01，P04.56 / EDT-10d 完成）

- 多光标 `Ctrl/Cmd+X` 已覆盖混合非空选区与空光标：非空范围剪切选中文字，空光标复制并删除 Rust 权威整行；处理中间/末行 EOL，读取输入窗外绝对 UTF-16 范围，版本与选择快照校验后一次 Rust 事务接通 undo/redo、dirty、双视图、Find 和显式保存。无 ABI 变化。
- 新增 Windows/Linux/macOS `TargetPlatform` fixture 及 3×12,000 UTF-16 单元长行窗口外光标 fixture；与复制、单光标空行剪切和多选回归合计 29 项通过。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 563）；`cargo fmt --all -- --check` 通过，`flutter analyze --no-pub` 0 issues。报告：`docs/diagnostics/2026-11-01-p04/p04.56-empty-selection-multicursor-cut.md`。
- CI 故障复核扩大到 6 个连续 Windows CI 失败 run（41260806566、41262203418、41264327454、41264593223、41266093481、41267027526），均只在 Windows Clippy 因 `permissions_set_readonly_false` fixture 清理 lint 失败；这些 job 没构建/启动 Alula，修复已在 `fd54663`。P04.56 commit `fc032cf` 的 CI `41273058892` 全绿；Platform Availability `41273053709` 的 Linux/Windows/macOS lane 全通过，包含 Windows 交互/辅助功能/WM_CLOSE 与 macOS 构建打包。另一个 41264323909 integration 失败发生于 fixture 目录删除 race，应用关闭结果仍为 `gracefulClose=true` / exit 0。该失败簇不能解释旧 artifact 的 `0xC000041D`；当前 Windows hosted close smoke 通过，但旧 crash 是否对所有原生用户会话修复仍由 P15 验证。
- GitNexus 复核：staged 与 all-scope detect 跨重复扫描都在 HIGH/CRITICAL 间波动，按最高风险保留 CRITICAL；compare-main 多次为 CRITICAL 且列表 capped。当前分析仍漏 817 entry points、399 callees、10 truncated walks。shared `_copyableDocumentSelectionTexts` upstream CRITICAL 保持不降级；报告保留源码复核与测试证据。
- 下一步：按固定 Code-OSS 对照推进 rich-text clipboard slice。P15 的 Linux DRM、Windows UIA/IME/关闭/主题/DPI 与 macOS 原生验收仍 pending。

### 最新进展（2026-11-01，P04.55 / EDT-10c 完成）

- 完成多光标空选区复制：Ctrl/Cmd+C 按文档顺序处理 Rust 绝对 UTF-16 选区；空光标复制当前逻辑行和 EOL，同一行重复空光标去重，非空选区复制所选文本，各段按文档 EOL 拼接。Windows 强制 CRLF，Linux/macOS 使用文件 EOL 元数据；读取可越过有界输入窗，并校验版本与 selection 快照，不改变 buffer、dirty 或磁盘。多选剪切路径未改，无 ABI 变化。
- 新增 4 项测试：Windows/Linux/macOS TargetPlatform EOL fixture，以及 12,000 UTF-16 单元行的输入窗外光标 fixture。与既有多光标测试组合共 21 项通过。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 559）；`cargo fmt --all -- --check` 与 `flutter analyze --no-pub`（0 issues）通过。报告：`docs/diagnostics/2026-11-01-p04/p04.55-empty-selection-multicursor-copy.md`。
- CI 复核：run `41267446041` 只在 Windows Clippy 的只读 fixture 清理 lint 失败，已由 `fd54663` 修复；CI run `41270079204` 全绿。Platform Availability run `41270075211`（代码仍是 P04.55 前的 `a75359e`）通过 Linux/Windows 构建启动、Windows 桌面交互/辅助功能与 macOS 打包启动。此前 Clippy 失败未启动应用，因此没有证据说明它导致关闭崩溃；P15 运行时复验仍单独 pending。
- 下一步拆 EDT-10 剩余多光标空选区剪切、clipboard metadata / rich text；平台 TargetPlatform fixture 不代替原生 P15 验收。

### 上一片进展（2026-11-01，P04.54 / EDT-10b 完成）

- 完成空选区剪切当前行：Ctrl+X/Cmd+X 先复制 Rust 当前逻辑行并附加平台/文件 EOL，再通过已有 Rust 权威删除行事务删除该行。中间行删除后续分隔符，末行删除前置分隔符，单行文档变为空文档；剪贴板写入后重新核对版本、焦点、光标与可写状态。
- 新增 4 项 Windows/Linux/macOS `TargetPlatform` fixture，覆盖 Windows 强制 CRLF、emoji 中间行、单行文档、Linux 无末尾换行末行、macOS CRLF 文件空行；验证 clipboard、Rust 全文、dirty、undo/redo 和显式保存前磁盘不变。定向 4 项通过。
- 完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0：Rust workspace、Clippy、build_core、Flutter 555；`cargo fmt --all -- --check` 与 `flutter analyze --no-pub`（0 issues）通过。报告：`docs/diagnostics/2026-11-01-p04/p04.54-empty-selection-cut-line.md`。
- EDT-10 剩余多光标空选区与 clipboard metadata / rich text 仍待拆分；P15 原生设备与辅助功能验收保持 pending。

### 上一片进展（2026-11-01，P04.53 / EDT-10a 完成）

- 完成空选区复制当前行：单光标空选区按 Ctrl+C/Cmd+C 复制 Rust 文档当前逻辑行并附加 EOL；Windows clipboard 强制 CRLF，Linux/macOS 遵循文档行尾元数据。读取通过 Rust `lineBoundary` 与版本校验的有界范围读取；复制不改文档、selection、dirty 或磁盘。
- 新增 Windows/Linux/macOS `TargetPlatform` 集成 fixture，覆盖无末尾换行的末行、Windows CRLF、Linux LF、macOS CRLF，并确认文本/磁盘字节不变；定向 3 项通过。
- 完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0：Rust workspace、Clippy、build_core、Flutter 551；`cargo fmt --all -- --check` 与 `flutter analyze --no-pub`（0 issues）通过。报告：`docs/diagnostics/2026-11-01-p04/p04.53-empty-selection-copy-line.md`。
- EDT-10 后续剪切、多光标空选区、clipboard metadata 与富文本仍待拆分；P15 原生设备与辅助功能验收保持 pending。

### 上一片进展（2026-11-01，P04.52 / EDT-09e 完成）

- 对照固定 Code-OSS `editor.action.insertFinalNewLine` 注册无默认快捷键的命令面板项。每次在全文 EOF 插入一个当前 EOL；已有末尾换行时仍会追加另一个。由于 Alula 文档缓冲统一为 LF，通过 Rust 权威 TextOps 插入 LF，保存时沿用文档 EOL 元数据。
- 命令检查只读与 IME 状态，按独立撤销帧提交；插入前后版本校验、映射 selection（EOF 光标右移，前置选区不变）、刷新输入窗口与分屏，接通 dirty、Find、undo/redo 和保存回读。ABI 未改。
- 新增 4 个 Flutter 用例：Windows/Linux/macOS `TargetPlatform` 下覆盖 UTF-8 BOM、CRLF、emoji、中间/EOF 选区、分屏、保存、撤销/重做、重复执行；空文件也能执行。定向测试全过。最终完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 548）；`cargo fmt --all -- --check` 通过，`flutter analyze --no-pub` 0 issues。报告：`docs/diagnostics/2026-11-01-p04/p04.52-insert-final-newline.md`。
- Code-OSS 保存设置 `files.insertFinalNewline` 与 `files.trimFinalNewlines` 尚未实现；本次只交付显式命令。P15 原生 Windows UIA/关闭/主题/DPI、Linux DRM 与 macOS 验收保持 pending。

### 最新进展（2026-11-01，P04.51 / EDT-09d 完成）

- 新增 `editor.action.indentationToSpaces` 与 `editor.action.indentationToTabs` 命令面板项。Rust Rope 规划器只转换全文每行的前导空格/tab，绝对偏移使用 UTF-16；转 tab 保留不足 tabSize 的余数，保留 BOM、行尾与 CR/LF/CRLF。Rust/Dart FFI 升至 ABI v37，界限为 32 Mi UTF-16 扫描、10,000 行编辑、2,000,000 UTF-16 undo payload、5 MiB 响应和 tabSize 1–32。
- 工作台校验 Rust 版本与每段原文后一次性 TextOps 提交，接通选区映射、undo/redo、dirty、Find、分屏与 BOM+CRLF 保存回读。同文档分屏共享 transient `insertSpaces`；后续 Tab、行缩进/反缩进及括号内自动缩进使用该模式。当前 tabSize 固定为 4，设置持久化/UI 留 P07，状态栏缩进选择器尚未接入。
- Rust 定向 buffer 2 项、FFI 1 项与 Flutter 三平台 `TargetPlatform` fixture 3 项通过。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 544），`cargo fmt --all -- --check` 通过，`flutter analyze --no-pub` 0 issues。报告：`docs/diagnostics/2026-11-01-p04/p04.51-indentation-conversion.md`。
- Windows 11 exact artifact run `41109679662` 的自动原生回放记录在 P03.7 报告：客户区和双视图编辑同步、保存回读、Microsoft Pinyin 通过；关闭时 Flutter 崩溃，UIA/Narrator 标签与布局未通过。该证据仍只覆盖暗色 125% DPI；主题切换、100%/150%、原生 DRM Linux 和 macOS 保持 P15 pending。

### 最新进展（2026-11-01，P04.50 / EDT-09c 完成）

- P04.50 完成固定 Code-OSS `editor.action.trimTrailingWhitespace`：Windows/Linux `Ctrl+K Ctrl+X`，macOS `Cmd+K Cmd+X`。Rust Rope 版本化 UTF-16 planner 只删除行尾 ASCII 空格/tab，保留 CR/LF/CRLF 与 NBSP；扫描、edit 数、删除/undo payload 和 FFI JSON 响应均设上限。ABI 双侧升至 v36，工作台校验删除全文与版本，批量接入 selection 映射、undo/redo、dirty、Find、双视图及 BOM+CRLF 保存回读；双段键位解析也接入当前注册的多键序列。
- Rust buffer/core/FFI、Dart bridge、KeybindingSet 与三平台 TargetPlatform fixture 通过；定向 Flutter 27 项通过。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 541）；`cargo fmt --all -- --check` 与 `flutter analyze --no-pub` 均通过（0 issues）。
- 本片只实现显式命令；Code-OSS 保存设置 `files.trimTrailingWhitespace`（默认关闭）和 auto-save 光标行跳过尚未接入。32 Mi UTF-16 扫描/2,000,000 UTF-16 删除上限会安全拒绝超限文档；极大文档与原生平台行为尚未对照。报告与 GitNexus 结果：`docs/diagnostics/2026-11-01-p04/p04.50-trim-trailing-whitespace.md`。P15 原生 Windows/Linux/macOS 验收仍 pending。

### 上一片进展（2026-11-01，P04.49 / EDT-09b 完成）

- P04.49 完成固定 Code-OSS Toggle Block Comment：Rust UTF-16 planner、NUL-safe FFI ABI v35，Windows/macOS Alt+Shift+A、Linux Ctrl+Shift+A。Rust/JS/TS 配置 `/*` 与 `*/`，接入空 caret pair、选区包围/取消、Code-OSS selection mapping、版本/全文一致性校验、undo budget、undo/redo、dirty、Find、分屏与 BOM+CRLF 保存回读。planner 限制 10,000 选区、endpoint line 64 Ki UTF-16、总扫描 2,000,000 UTF-16、token 16 visible ASCII；超限与重叠选择原子拒绝。Rust 66、FFI/core 44，Flutter 定向 25 与全量 535 通过；cargo fmt 和 Flutter analyze 0 issues。Python/plaintext 及其他语言的 block token 暂未接入，P15 原生 Windows/Linux/macOS 验收仍 pending。证据：`docs/diagnostics/2026-11-01-p04/p04.49-toggle-block-comment.md`。

### 上一片进展（2026-11-01，P04.48 / EDT-09a 完成）

- P04.48 完成固定 Code-OSS Toggle Line Comment：Rust UTF-16 planner、NUL-safe FFI ABI v34、Windows/Linux Ctrl+/ 与 macOS Cmd+/，接通 Rust/Python/TypeScript/JavaScript token、版本/全文一致性校验、撤销预算、selection、undo/redo、dirty、Find、双视图与 BOM+CRLF 保存回读。Rust 和 FFI 用例覆盖空白行、行尾 column-1、emoji/CRLF 与边界；三平台 workbench 测试覆盖快捷键、分屏、保存、撤销重做、Python 与 plaintext。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 通过（Rust workspace、Clippy、build_core、Flutter 530），cargo fmt 与 Flutter analyze 0 issues。重叠多选区采取保守整批拒绝；未知语言安全 no-op；块注释与 EDT-09 其余清理项仍待后续切片。证据：`docs/diagnostics/2026-11-01-p04/p04.48-toggle-line-comment.md`。P15 原生 Windows/Linux/macOS 验收仍 pending。

### 上一片进展（2026-11-01，P04.47 / EDT-08g 完成）

- P04.47 完成固定 Code-OSS Emmet 六项数值变换：Rust UTF-16 bounded planner 与 NUL-safe FFI ABI v33，工作台按版本校验并单批提交，接通 selection、undo/redo、dirty、Find、分屏与 BOM+CRLF 保存回读。Rust/FFI/bridge/工作台覆盖六种步长、舍入/格式边界、多光标和无数字 no-op。完整 `init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 525），cargo fmt 和 Flutter analyze 0 issues；详细差异与 GitNexus 限制见 `docs/diagnostics/2026-11-01-p04/p04.47-emmet-numeric-transform.md`。超长 token 窗口边界与重叠多光标差异已登记；P15 原生验收仍 pending。

### 上一片进展（2026-11-01，P04.46 / EDT-08f 完成）

- 新增固定 Code-OSS `editor.action.transposeLetters` 命令，macOS Ctrl+T、Windows/Linux 无默认键位；Rust UTF-16 计划支持 LF、CRLF、CR、Unicode scalar 与 NUL-safe FFI ABI v32。工作台复用有版本门控的单批 TextOps，接入独立多光标、selection 跳过、重叠范围原子取消、undo/redo、dirty、Find、分屏和保存。
- Rust buffer/FFI 转置定向 5 项与 Flutter bridge/工作台定向 34 项通过；最终完整 `init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 520），`cargo fmt --all -- --check` 和 `flutter analyze --no-pub` 通过（0 issues）。报告：`docs/diagnostics/2026-11-01-p04/p04.46-transpose-letters.md`。
- 交叠多光标编辑范围采用全批次取消；固定版 Code-OSS 在该冲突场景尚无原生自动化对照。P15 原生 Windows/Linux/macOS 验收仍 pending。

### P15 Windows 11 自动回放（2026-11-01 归档）

- 自动运行 GitHub Actions [41221325692](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/41221325692)，下载并运行指定 artifact run 41109679662。Windows 11 Enterprise build 26200 ARM64/x64 emulation 在 96 DPI 下完成可见客户区、MSAA、双视图和保存回读；独立源码交互 job 的 14 项 Flutter Windows 桌面测试全部通过。
- Release artifact 仍未过验收：light registry 设置下渲染仍为暗色；runner 没有 IMM context，不能验证真实 Pinyin；Narrator UIA 只有窗口/FlutterView，没有四项必需语义节点；`WM_CLOSE` 与无无障碍查询对照都以 `0xC000041D` 退出。截图、metadata、Narrator/关闭诊断与 source log：`docs/diagnostics/2026-11-01-p03/p03.7-windows11-hosted-artifact-41221325692.md`。
- P03.7 / EV-P03-WIN11-UI-A11Y-DPI 与 P15 保持 pending。真实 x64 Windows 11 的 125%/Pinyin 结果仍以既有 exact-artifact 报告为准；本次 96 DPI ARM64 emulation 不替代原生 x64、语音采集或 DPI 矩阵。


### 最新进展（2026-11-01，P04.44 / EDT-08d 完成）

- 新增固定 Code-OSS `editor.action.transformToSnakecase` 命令，无默认快捷键；Rust 实现 Unicode lower→upper/acronym 边界和完整 lowercase，并经 ABI v30 NUL-safe JSON FFI 调用。沿用既有 UTF-16 选区/caret 事务、撤销/重做、多视图同步和保存路径。
- Rust buffer/FFI、Dart ABI 握手、三平台 TargetPlatform 工作台测试通过；工作台 fixture 保留用户给出的 `fn main() { println!("linux-save-ok"); }`，并覆盖 selection、caret、双视图、undo/redo、BOM+CRLF 保存回读。完整 `init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 510），cargo fmt 通过，Flutter analyze 0 issues。报告：`docs/diagnostics/2026-11-01-p04/p04.44-snake-case.md`。
- JS `toLocaleLowerCase` 的 locale-sensitive 行为和运行时 Unicode 数据版本仍有差异；TargetPlatform fixture 不替代 P15 原生验收。P04.43 已推送；GitNexus staged/all/compare 检查均为 CRITICAL，索引全局截断保留且未作无影响解释。

### 最新进展（2026-11-01，P04.43 / EDT-08c 完成）

- 新增固定 Code-OSS `editor.action.transformToCamelcase` 命令，无默认快捷键。Rust 按固定规则分别处理单行与多行分隔符、Unicode 首词大小写边界、ECMAScript whitespace，以及后续片段首 UTF-16 code unit；通过 ABI v29 的 NUL-safe JSON FFI 调用。编辑事务沿用 P04.41/42 的 Rust 权威范围、selection/caret 映射、版本/预算检查、undo/redo、dirty、Find、双视图与保存。
- 三平台 TargetPlatform 用例以 `fn main() { println!("linux-save-ok"); }` 为夹具，覆盖选词与 caret 下划线转换、分屏、undo/redo、BOM+CRLF 保存回读；Rust/FFI 覆盖 acronym、emoji、Deseret 字母、CRLF、NUL、NEL/BOM/Unicode line separator。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 506）；cargo fmt check 与 app Flutter analyze 0 issues。报告：`docs/diagnostics/2026-11-01-p04/p04.43-camel-case.md`。
- 保留与 JS `toLocale*` 的系统 locale 和 Unicode 数据版本差异；TargetPlatform fixture 不代表 P15 原生平台验收。下一项按 EDT-08 拆解 Snake Case，仍一次只处理一个功能。

### 最新进展（2026-11-01，P04.42 / EDT-08b 完成）

- 新增固定 Code-OSS `editor.action.transformToTitlecase` 命令，无默认快捷键；先 Rust full lowercase，再按上游 Unicode letter/number/apostrophe 边界把首字母 full uppercase。沿用 P04.41 的 Rust UTF-16 范围事务、selection 扩展映射、undo/redo、dirty、Find、分屏与保存路径，Rust JSON FFI ABI 升至 v28。
- 三平台 TargetPlatform 测试验证选区/caret、`ß→SS` 长度变化、ASCII/curly apostrophe、Unicode letter/number、组合符、双视图、BOM+CRLF 保存回读及 undo/redo。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 502）；cargo fmt check 通过，app Flutter analyze 0 issues。报告：`docs/diagnostics/2026-11-01-p04/p04.42-title-case.md`。
- 已登记 JS locale-sensitive case 与 Rust locale-independent mapping 的差异、Unicode 数据版本边界；Windows 11 UIA/Narrator、DPI/主题和原生 IME 仍在 P15。P04.41 commit `12987d0` 已推送。

### 最新进展（2026-11-01，P04.41 / EDT-08a 完成）

- 新增 Uppercase/Lowercase 固定命令，无默认快捷键。选区原样转换；caret 使用 VS Code 默认词分隔符和小数 token 定位，空白/空行不变；多光标范围去重后一次 Rust TextOps 事务提交。Rust 负责 Unicode full case mapping，通过 ABI v27 暴露 NUL-safe JSON 转换；选区长度随 `ß→SS` 扩展，undo/redo、dirty、保存和兄弟视图同步均覆盖。
- 三平台工作台测试覆盖 UTF-16 emoji 偏移、Turkish-like 字母、sharp-s expansion、Alt+Click 多光标、selection/caret、空白 no-op、BOM+CRLF 保存回读、撤销/重做与分屏。Rust buffer/FFI 转换用例和核心 ABI 握手通过。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 498）；`cargo fmt --all -- --check` 通过；`app/ flutter analyze --no-pub` 0 issues。
- 已登记差异：未接入语言专属 wordPattern；Rust full Unicode 映射不模拟 VS Code `toLocaleUpperCase/LowerCase` 的系统 locale 特例。title/camel/snake/transpose/numeric transforms 继续分 slice。证据：`docs/diagnostics/2026-11-01-p04/p04.41-case-conversion.md`。GitNexus 调用图风险与索引截断保留；P15 原生平台验收 pending。

### 最新进展（2026-11-01，P04.40 / EDT-07g 完成）

- P04.39 `c62917d` 已推送并核对 `origin/codex/vscode-parity-p00`。随后完成 Code-OSS `editor.action.removeDuplicateLines`：单 caret/单行 selection 作用于全文，多选范围分别去重、末行含列 1 端点，精确行文本去重并保留首次出现；走 Rust UTF-16 有界读取、预算/版本/重叠门控和一个 TextOps 事务，涵盖 undo/redo、dirty、Find、分屏与保存。无 ABI 变化。
- 新增 6 项 Windows/Linux/macOS TargetPlatform 工作台测试，覆盖大小写/空白/空行、BOM+CRLF、选区边界、保留行 caret、undo/redo、分屏及保存回读。基于 `HEAD c62917d` 的隔离 stage 完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 通过（Rust workspace、Clippy、build_core、Flutter 494），cargo fmt 与 app Flutter analyze 0 issues。证据：`docs/diagnostics/2026-11-01-p04/p04.40-delete-duplicate-lines.md`。
- 固定 Code-OSS 对单 caret 全文去重使用 `executeEdits` 内部 tracked-selection 映射；Alula 显式映射到首次保留行，重复行内部 caret 的原生 marker-collapse 仍待比较。GitNexus WorkbenchPage upstream impact CRITICAL，刷新图谱有未排名入口和 walk 截断，保持风险不降级。P15 原生平台/读屏/IME/DPI/主题/发行门继续 pending；500 MiB 留 P14。

### 最新进展（2026-11-01，P04.39 / EDT-07f 完成）

- 完成升序/降序 Sort Lines 命令，按固定 Code-OSS 行为处理单行选区全文排序、列 1 排除末行、全选区原子 no-op、降序反转、多选计划、版本/重叠/撤销预算与 100,000 行上限；Rust TextOps 单批提交并同步 selection、undo/redo、dirty、Find、输入窗和兄弟视图。无 ABI 改动。区域排序仍有已登记差异：Dart code-unit comparison 不能匹配上游 runtime `Intl.Collator` 的语言/大小写/重音结果。
- 三平台 TargetPlatform 工作台测试 6 项通过，覆盖升降序、全文 caret、列 1 端点、分屏、undo/redo、BOM+CRLF 保存回读与多光标原子取消。精确 detached `HEAD bd24edf` 快照的 `bash init.sh` 通过：Rust workspace、Clippy、build_core、Flutter 488；cargo fmt 检查通过；`app/` Flutter analyze 0 issues。报告：`docs/diagnostics/2026-11-01-p04/p04.39-sort-lines.md`。
- GitNexus 编辑前 WorkbenchPage impact 为 CRITICAL，命令注册与 KeybindingSet 为 LOW；fresh index 为 8,715 nodes / 27,433 edges / 389 reported flows，但 713/913 入口未排名、341 callees 跳过、9 walks 达预算。检测结果保留 CRITICAL/截断，不降级。

### 最新进展（2026-11-01，P04.38 / EDT-07e 完成）

- 完成固定 Code-OSS Join Lines 命令。macOS 用 Ctrl+J，面板切换改 Cmd+J；Windows/Linux 继续用 Ctrl+J 切面板，合并行从命令面板调用。Rust UTF-16 行范围和撤销预算内文本读取，经版本校验后一次 TextOps 批量应用，保持 undo/redo、dirty、Find、分屏同步和保存路径，无 ABI 变化。
- 三平台 targetPlatform fixture 覆盖单光标、选区、多 occurrence 光标、空行、EOF、undo/redo、双视图及 BOM+CRLF 保存回读；定向 22 项通过。detached `HEAD ad7063a` 精确功能快照 `bash init.sh` 通过，Flutter 482、Rust workspace、Clippy、build_core；cargo fmt 检查通过，Flutter analyze 0 issues。报告：`docs/diagnostics/2026-11-01-p04/p04.38-join-lines.md`。本地 Windows 11 精确旧 artifact 自动回放结果已记录在 `docs/diagnostics/2026-10-31-p03/p03.7-exact-windows-artifact-41109679662.md`；编辑/IME 一组通过，主题/布局/读屏焦点/关闭门失败，保持 P15 pending。
- GitNexus 编辑前 `_registerCommands` / `WorkbenchPage` CRITICAL、`KeybindingSet` LOW；提交前 staged（9 files）、all（46 files）和 compare `main`（1350 files）均 CRITICAL。重复检查的符号/流程计数有波动，不作为风险边界；fresh index 有 712/912 入口候选未排名、340 callees 跳过和 9 次 walk 达预算，风险不降级。只包含 P04.38 的提交推送待完成。P04 其它 EDT-07 操作、P15 原生平台验收继续开放。

### 最新进展（2026-11-01，P04.37 / EDT-07d 完成）

- 固定 Code-OSS 默认 Move Line Up/Down 命令与三平台 Alt+↑/↓。Rust UTF-16 行地址解析；端点跟踪覆盖下一行第 1 列、反向选择、多光标相邻行和空行；首尾行为按源码 no-op。单次预算内 TextOps 事务接入撤销/重做、dirty、split view 与保存回读。
- 新增 7 项定向用例：三平台移动、空行和多 occurrence-selection；组合 keybinding + 行移动套件 27 项通过。全量 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 478）；`cargo fmt --all -- --check` 通过，`flutter analyze --no-pub` 0 issues。证据：`docs/diagnostics/2026-11-01-p04/p04.37-move-lines.md`。
- 差异保留：Code-OSS 根据语言 `indentRules` / `onEnter` 对移动行进行 autoIndent；Alula 目前保留原缩进，完整语言配置缩进行为仍待办。GitNexus 编辑前 `WorkbenchPage` 与 `_registerCommands` 为 CRITICAL（分别 67/111 flows/20 modules 与 48 项/44 direct/2 flows/6 modules），`KeybindingSet` LOW；风险不降级。detached `HEAD ca9f7b5` 精确暂存 9 文件补丁的完整 init.sh、cargo fmt 与 Flutter analyze 均通过。GitNexus staged（9 files）、all（45 files，含既有改动）和 compare `main`（1348 files）均 CRITICAL；重复检查 observed affected-process 范围分别为 169–389、173–389、388–389。图谱报告 710/910 入口候选未排名、340 callees 跳过、9 次 walk 到预算。文档映射噪声不用于降级。分阶段提交待执行。

### 最新进展（2026-11-01，P04.36 / EDT-07c 完成）

- 新增 Code-OSS `editor.action.copyLinesUpAction` / `editor.action.copyLinesDownAction`，Windows/macOS Alt+Shift+方向键、Linux Ctrl+Alt+Shift+方向键；保留 Linux Alt+Shift 列选并将 Windows 列选移至 Ctrl+Alt+Shift，macOS 不注册列选快捷键。Rust UTF-16 行范围、预算与版本校验后由 TextOps 单批提交，更新选择/撤销/重做/分屏同步。
- 三平台 fixture 覆盖向上/向下复制、emoji、结束于下一行第 1 列的选区、两个 occurrence caret、双视图、undo/redo 和 BOM+CRLF 保存回读。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Flutter 468、Rust workspace、Clippy、build_core）；cargo fmt 与 flutter analyze（0 issues）通过。报告：`docs/diagnostics/2026-11-01-p04/p04.36-copy-lines.md`。
- GitNexus `KeybindingSet` upstream LOW；命令注册、复制操作与 selection helper 查询为 UNKNOWN，源码调用点已确认；入口候选/跨语言属性边截断仍记录，风险不降级。精确暂存补丁应用于 detached `HEAD 25c5285` 的完整 init.sh 通过（Flutter 468、Rust workspace、Clippy、build_core），cargo fmt 与 Flutter analyze 0 issues；GitNexus 重复 detect-changes：staged 11 files / 3 symbols / 45–152 processes / CRITICAL；all-scope 47 files / 10–18 symbols / 144–152 processes / CRITICAL，风险保留。

### 最新进展（2026-11-01，P04.33 / EDT-06i 完成）

- Rust `< >` 现按固定语言配置仅作为 selection surrounding：选区输入 `<` 会成对包围；折叠光标输入 `<` 只插入一个字符，不自动闭合、不加 marker；`>` 保持普通输入。复用 UTF-16 TextOps、撤销/重做、dirty、双视图同步和保存。
- 新增 6 项工作台用例，覆盖三平台 TargetPlatform、Rust 示例、BOM/emoji/CRLF、普通 `>` 输入和 split view 保存回读。定向 bracket suite 24 项、P04.32–P04.33 组合回归 54 项通过；精确 `HEAD c816662 + staged patch` 隔离快照全量 init.sh EXIT=0（Flutter 456、Rust workspace、Clippy、build_core），cargo fmt 和 Flutter analyze 0 issues。报告：`docs/diagnostics/2026-11-01-p04/p04.33-rust-angle-selection-surrounding.md`。
- GitNexus staged 与 all-scope detect 均为 CRITICAL；流程数随文档文字变化，不据此降级编辑前 impact。`_applyRustBracketInput` upstream CRITICAL（66 symbols / 51 processes / 15 modules），`_focusNodeFor` UNKNOWN；源码调用点已核对，风险不降级。下一 slice 候选为 Rust 块注释 Enter 规则。

### 最新进展（2026-11-01，P04.32 / EDT-06h 完成）

- Rust `.rs` 双引号现按固定 Code-OSS 规则自动闭合：只在当前 Tree-sitter 快照的 `string` token 外配对；选区包围独立按 `surroundingPairs` 工作。Tree-sitter 本地刷新不要求启动 rust-analyzer，快照版本不匹配时按普通字符插入。只有仍由 marker 跟踪的右引号才会被跳过或与 Backspace 成对删除。
- 实现复用 Rust UTF-16 TextOps、既有 marker cap、撤销/重做、split view 和保存路径，无 ABI 变化。新增 9 项测试；定向回归 48 项通过，完整 `RUST_TEST_THREADS=1 bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 450），`cargo fmt --all -- --check` 通过，`flutter analyze --no-pub` 0 issues。证据：`docs/diagnostics/2026-11-01-p04/p04.32-rust-double-quote-pairs.md`。
- GitNexus `_applyRustBracketInput` 编辑前 upstream CRITICAL（53 reported processes / 9 modules），直接调用者为 `_focusNodeFor`；图谱其余映射异常不作降级依据。单引号配对、`<>` selection surrounding、块注释 Enter 与 P15 原生平台验收仍未覆盖；下一片从 `docs/03` / `docs/11` 拆解 P04.33。

### 最新进展（2026-10-31，P04.31 / EDT-06g 完成）

- Rust `.rs` 行注释现在按固定 Code-OSS 两条 `onEnterRules` 续写：Enter 左侧匹配行首/行内 `//` 内容且右侧仍有非空白文本时，在新行保留原缩进并添加 `// `；行尾、右侧纯空白和非折叠选区保持普通 Enter。此规则优先于 tracked bracket smart Enter。
- 实现使用 Rust UTF-16 行边界/范围，后缀检查计入既有操作预算；超过预算则安全回退，不改 ABI。新增 7 项用例，三平台、行内规则、tracked brace 优先级、尾部条件、选区、undo/redo 均覆盖。定向 27 项通过；完整 init.sh EXIT=0（Rust workspace、Clippy、build_core、Flutter 441），cargo fmt 与 `app/` Flutter analyze（0 issues）通过。证据：`docs/diagnostics/2026-10-31-p04/p04.31-rust-line-comment-enter.md`。
- GitNexus `_insertNewlineWithIndent` upstream CRITICAL（61 symbols / 44 direct / 3 flows / 3 modules）；真实 Enter 调用链已核对，图谱映射异常不作风险降级。接下来从 docs/03 / docs/11 继续 P04.32；quote pairing、块注释规则仍未覆盖，P15 原生平台验证 pending。

### 最新进展（2026-10-31，P04.30 / EDT-06f 完成）

- Rust `.rs` 中，Enter 现会将 Alula 自动插入且仍由 marker 跟踪的空 `()` / `[]` 展开为内层 +4 空格行与外层原缩进行，光标停在内层。非 Rust、源文件字面量括号、选区与 IME composition 继续走既有路径；复用 Rust 权威 UTF-16 TextOps 和共享 marker，无 FFI/ABI 变化。
- 新增 6 项 Flutter 用例，覆盖 Windows/Linux/macOS TargetPlatform 下两类括号、caret、undo/redo。智能回车与 Enter fallback 定向 20 项通过。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 434）；cargo fmt 通过，Flutter analyze 0 issues。GitNexus `_insertNewlineWithIndent` LOW（5 symbols / 2 reported flows，callable-value 关系 lower-bound），`_focusNodeFor` HIGH（6 / 3）；风险保留。报告：`docs/diagnostics/2026-10-31-p04/p04.30-rust-smart-enter-paren-square.md`。
- 下一项从 `docs/03` / `docs/11` 选取 P04.31；token-aware 源括号 Enter、注释续行、引号仍未覆盖。P15 原生 DRM Linux、Windows 当前包视觉/读屏/关闭/DPI 与 macOS 原生验证仍 pending。

### 最新进展（2026-10-31，P04.29 / EDT-06e 完成）

- Rust `.rs` 中，Enter 处于 Alula 自动插入并仍由 marker 跟踪的空 `{}` 内时，会展开为内层加 4 空格及外层原缩进两行，光标进入内层；非 Rust、源文件字面量括号、选区与 IME composition 继续沿原 Enter 路径。复用 Rust 权威 UTF-16 TextOps、版本检查、预算和共享 marker，无 FFI/ABI 变化。
- 新增 5 个 Flutter 用例，覆盖 Windows/Linux/macOS TargetPlatform、undo/redo、未标记源括号回退，以及在 split view 中插入并保存 `println!("linux-save-ok");`。Enter 定向回归 14 项通过；`bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 428），cargo fmt 与 Flutter analyze（0 issues）通过；精确 HEAD + 暂存补丁隔离快照的 init.sh（Flutter 428）、cargo fmt 与 analyze 也全绿。报告：`docs/diagnostics/2026-10-31-p04/p04.29-rust-smart-enter.md`。
- GitNexus `_insertNewlineWithIndent` upstream LOW（5 符号/2 流程，但 callable-value 关系仍 lower-bound）；`_focusNodeFor` upstream HIGH（6 符号/3 流程）。不使用 `riskSharedAxes` 降级。接下来继续 EDT-06；token-aware 源括号/注释规则、`()` / `[]` 与引号仍未覆盖，P15 原生验证保持 pending。

### 最新进展（2026-10-31，P04.28 / EDT-06d 完成）

- Rust `.rs` 文件现在仅在所有光标都位于已自动插入的 `()[]{}` 之间时，按一次 Backspace 成对删除；字面量括号、非 Rust、非空选区、组合输入和跨窗选区仍走原输入路径。使用 Rust 权威 UTF-16 范围、文档版本校验与单批 TextOps，已有 marker 重映射负责移除配对记录；无 ABI 变化。
- 新增 9 项测试，覆盖 Windows/Linux/macOS TargetPlatform、三类括号、普通字符和字面量回退、多光标、split view、undo/redo 与保存回读。`bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 423）；cargo fmt 和 Flutter analyze（0 issues）通过；精确 HEAD + 暂存补丁快照的 full init.sh（Flutter 423）、cargo fmt、Flutter analyze 也全绿。报告：`docs/diagnostics/2026-10-31-p04/p04.28-rust-paired-backspace.md`。
- GitNexus pre-edit `_focusNodeFor` 为 HIGH，共享文档状态为 CRITICAL；staged detect 重跑为 CRITICAL（7 文件/7–11 可映射符号/114–136 流程），all-scope 为 CRITICAL（42 文件/17 符号/114–136 流程）。新私有方法仍为 UNKNOWN，调用点已源码核查；`--limit 1000` 仍截断流程列表且风险不降级。P15 原生键盘/IME/读屏/DPI 验收保持 pending。

### 最新进展（2026-10-31，P04.27 / EDT-06c 完成）

- 固定 Code-OSS commit `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的 Rust `language-configuration.json`，加入 Rust `()[]{}` 自动闭合、选区包围、默认 autoCloseBefore 边界与只跳过编辑器已插入 closer 的行为。使用 Rust 权威 UTF-16 TextOps，无 ABI 改动；跨 split view 共享的 auto-close marker 上限 10,000，随文档操作重映射，版本失配或对应括号删除时清除。
- 12 项目标测试通过，覆盖 Windows/Linux/macOS TargetPlatform、multi-cursor、选区、undo/redo、dirty/save/readback、BOM/emoji/CRLF、普通编辑后 skip、字面量 closer、split view 与非 Rust 文档。完整 `bash init.sh` EXIT=0（Flutter 414、Rust workspace、Clippy、build_core）；`cargo fmt --all -- --check` 与 `flutter analyze`（0 issues）通过。报告：`docs/diagnostics/2026-10-31-p04/p04.27-rust-bracket-pairs.md`。
- GitNexus `_SharedOpenDocState` impact 为 CRITICAL（247 节点/76 流程/20 模块）；图谱缺失边、UNKNOWN 与遍历截断保留，未降级。P04 / feat-026 继续进行中；自动成对删除、引号配对与括号内智能回车留后续 EDT-06 切片。Windows 11 历史 artifact 自动回放已记入 P15；项目级 Windows 主题/布局、Narrator 与退出门仍未通过，原生 DRM Linux 和 macOS 仍 pending。

### 最新进展（2026-10-31，P04.26 / EDT-06b 完成）

- 普通 Enter/NumpadEnter 现在继承 selection.start 之前的行首缩进，处理多光标与选区替换；光标位于缩进中时仅复制光标前的空白，无缩进行则只插入换行。由 Rust `lineBoundary` / 有界 `readRange` 与既有 UTF-16 TextOps 完成，composition 继续交给 IME，无 ABI 变更。
- 新增 9 个测试；与 P04.25 缩进回归合计 19 项通过，覆盖三平台 TargetPlatform、multi-cursor、双视图、undo/redo、BOM/emoji/CRLF 和保存回读。完整 `init.sh` EXIT=0（Flutter 402、Rust workspace、Clippy、build_core），cargo fmt 与 Flutter analyze（0 issues）通过。证据：`docs/diagnostics/2026-10-31-p04/p04.26-enter-indent.md`。
- GitNexus 新方法 impact 为 CRITICAL；`_focusNodeFor` UNKNOWN、`lineBoundary` CRITICAL lower-bound，索引有跨语言漏连与过程截断，均未降级。P04 / feat-026 继续进行中；括号/引号配对与更高级智能回车仍待 EDT-06 后续切片；P15 原生键盘、IME、读屏/DPI 与 macOS 验收仍 pending。

### 最新进展（2026-10-31，P04.25 / EDT-06a 完成）

- EDT-06a 完成 Tab 制表位插入、单行局部选区替换、整行/多行缩进、Shift+Tab 反缩进及 `editor.action.indentLines` / `editor.action.outdentLines` 平台快捷键。新增可见列 helper，按 Unicode grapheme 与固定 Code-OSS 全角/emoji 宽度规则计算；Rust 仍为文本权威，通过既有 UTF-16 行边界/范围读取与 TextOps 提交，无 ABI 变化。composition、版本校验、多光标重叠拒绝、双视图、undo/redo、dirty 与保存回读均覆盖。
- 三平台 TargetPlatform 定向 15 项通过，含用户给出的 Rust `linux-save-ok` fixture 回读；`flutter analyze` 0 issues、cargo fmt 通过。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 393）。证据：`docs/diagnostics/2026-10-31-p04/p04.25-tab-indent.md`。
- GitNexus `_registerCommands` upstream LOW；`indentationVisibleColumn` impact CRITICAL（3 个符号/39 个流程/12 个模块），staged detect 多次 CRITICAL（16–25 个符号/69–151 个流程），all-scope 47 文件/27 符号/69–151 流程 CRITICAL。`_applyIndentation`、`defaultsFor`、`_focusNodeFor` 精确查询为 UNKNOWN，源码调用点已核对；不相关流程混入且索引丢弃 696/896 个入口候选、跳过 334 个 callee、9 条 walk 超预算，风险未降级，保留 `_focusNodeFor` 的 CRITICAL。P04 / feat-026 继续进行中；自动缩进和括号/引号配对留 EDT-06 后续切片，设置接入留 P07，P15 原生验收仍 pending。

### 最新进展（2026-10-31，P04.24 / EDT-05d 完成）

- EDT-05d 完成覆写模式粘贴：固定 Code-OSS 默认 `editor.overtypeOnPaste=true`；Rust Rope 批量解析最多 10,000 个绝对 UTF-16 覆盖范围，ABI v26 同步 Rust FFI 与 Dart，处理 BOM、emoji 代理对、CRLF、选区扩展和跨行边界。
- 显式 Ctrl/Cmd+V 在覆写模式下走 Rust 权威范围编辑；校验文档版本与 selection 快照，多光标按匹配行数分发、冲突重叠取消，undo/redo、dirty、双视图与保存回读接通。补齐 macOS Cmd+Z/Cmd+Y 到 Rust 文本历史。设置存储/UI 留 P07。
- Windows/Linux/macOS TargetPlatform 9 项覆写/多光标集成、Rust buffer 3 项、FFI 1 项、Dart↔Rust 1 项通过。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 378）；`cargo fmt --all -- --check` 通过，Flutter analyze 0 issues。证据：`docs/diagnostics/2026-10-31-p04/p04.24-overtype-paste.md`。
- GitNexus `_focusNodeFor` upstream 为 HIGH（6 节点/3 流程），跨语言调用仍含 CRITICAL/HIGH/UNKNOWN；风险未降级。P04 / feat-026 仍进行中，P15 原生平台验收保持 pending；下一切片从 `docs/03` / `docs/11` 选取。

### 阶段进展（2026-10-31，P04.23 / EDT-05c 完成）

- EDT-05c 完成行首/行尾删除：Rust Rope 一次解析最多 10,000 个绝对 UTF-16 选区；选区左删扩展到本行起点，右删保留选区，光标在行首/行尾时分别删除到前一行内容尾/下一行起点。覆盖 BOM、emoji、CRLF、重叠多光标、EOF/BOF；ABI v25 已同步 Rust FFI 与 Dart。
- 工作台命令保护 IME composition，按同一 Rust 版本合并并倒序提交，撤销载荷上限 2,000,000 UTF-16 单元；双视图、dirty、undo/redo、保存回读通过。Windows/Linux 无默认键位，macOS 为 `Cmd+Backspace`、`Ctrl+K` 和 `Cmd+Delete`，命令面板可执行。用户提供的 `fn main() { println!("linux-save-ok"); }` fixture 经真实 FFI 检查 dirty 与文件回读。
- Rust buffer 2 项、FFI 1 项、keybindings 1 项、core_sync 1 项、工作台 1 项定向用例通过。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 371）；`cargo fmt --all -- --check` 通过，Flutter analyze 为 0 issues；HEAD+index 隔离快照门禁也全绿。报告：`docs/diagnostics/2026-10-31-p04/p04.23-line-boundary-delete.md`。
- GitNexus 相关调用图仍含 CRITICAL/HIGH/UNKNOWN，索引有 683 个入口候选未排序、331 个 callee 被跳过、9 条遍历预算截断，未按低计数降级。P04 / feat-026 仍进行中；P15 原生平台验收继续 pending。下一切片依 `docs/03` 与 `docs/11` 选择并拆解尚未完成的 EDT 项。

### 阶段进展（2026-10-31，P04.19 / EDT-03d 完成）

- 跨输入窗矩形拖选接入 Rust ABI v23 批量绝对 UTF-16 行范围；主动行优先、emoji 安全吸附、CRLF 行尾排除、BOM 按文本保留，硬上限 10,000 行。边缘拖动复用 16ms / 3,600 px/s timer，靠近 2,048 UTF-16 窗口边缘重居中，继续编辑全部选中行并 Rust 保存回读。
- Rust buffer 2、FFI 1、Dart↔Rust 1、跨窗工作台 TargetPlatform 12 项通过（300×1,200 长文，Linux/Windows/macOS fixture）。工作树与精确 `HEAD + index` 隔离快照的完整 `bash init.sh` 均 EXIT=0（Flutter 351、Rust workspace、Clippy、build_core），两边 cargo fmt 和 Flutter analyze（0 issues）通过。报告：`docs/diagnostics/2026-10-31-p04/p04.19-cross-window-mouse-box-selection.md`。
- 重复 GitNexus 检查均为 CRITICAL 但计数波动：staged 14 files / 16–34 symbols / 101–180 processes；全树 50 files / 20–28 symbols / 109–180 processes。索引漏掉 659/859 process-entry candidates。CRITICAL/UNKNOWN 保持未降级，私有入口已源码交叉核查。P04 / feat-026 仍进行中，P15 原生平台验收未被 TargetPlatform 用例替代。

### P15 Windows 11 exact historical artifact 自动复验（2026-10-31）

- 指定的 run `41109679662` artifact `13003880930` 已重新下载并校验 ZIP/exe SHA-256；真实 Windows 11 build 26200 / AMD64 / 120 DPI（125%）下复验可见客户区、MSAA、原生 Microsoft Pinyin、双视图同步、保存回读。浅色系统 registry 值为 `1/1`，但产品仍呈暗色且编辑器仍挤在右侧窄窗。旧 binary `WM_CLOSE` 复现 `0xC000041D`。
- Narrator 探针只有两个 UIA 节点，无 LegacyIAccessible/预期语义，14 次 Tab 都落在 FLUTTERVIEW；未捕获语音。系统原始 dark theme 和 fixture SHA 已恢复。Windows 11 关闭/视觉/读屏门仍未通过；同机 100%/150% DPI 与语音证据仍 pending，详见 `docs/diagnostics/2026-10-31-p03/p03.7-exact-windows-artifact-41109679662.md`。

### 最新进展（2026-10-31，P04.18 / EDT-03c 完成）

- 实现 VS Code 鼠标矩形列选：Windows/Linux `Shift+Alt`、macOS `Shift+Option` 拖动按屏幕横坐标逐行命中；活动行作为主选区，并避免该组合误触发 `Alt+Click`。多行替换复用既有多光标和 Rust 保存路径。
- 多光标工作台定向测试 17 项通过；新用例覆盖 Linux/Windows/macOS TargetPlatform、emoji、CRLF、正反方向框选、逐行编辑和磁盘回读。完整 `bash init.sh` EXIT=0：Rust workspace、Clippy、build_core、Flutter 347 项全绿；`cargo fmt --all -- --check` 与 `flutter analyze --no-pub` 通过。
- 鼠标框选限定当前 64 Ki UTF-16 输入窗；跨窗矩形自动滚动仍待单独实现。GitNexus `RustTextInputFieldState`（80 symbols / 88 flows / 20 modules）与 `WorkbenchPage`（79 / 88 / 20）upstream 均为 CRITICAL；私有入口 UNKNOWN 经源码核对，风险未降级。证据：`docs/diagnostics/2026-10-31-p04/p04.18-mouse-box-selection.md`。

### 前一片进展（2026-10-31，P04.17 / EDT-03b 完成）

- 修复 `Ctrl+Alt+ArrowUp/Down` 在 Rust 有界输入窗里的绝对行列定位：目标行来自 Rust `lineBoundary` / `lineOffset`，目标附近读取不超过 64 Ki UTF-16 单元并在 grapheme 边界落点；跨窗重开后保留旧光标。
- 多光标工作台测试新增 3 项：30,000 单元两行分别向上/向下越过 16 Ki 窗口，插入后 Ctrl+S 磁盘回读正确；Emoji 代理对中间的目标列安全吸附。键位/多光标定向 25 项、Flutter analyze 0 issues、cargo fmt 通过。
- 完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0：Rust workspace、Clippy、build_core 和 Flutter 344 项全绿。精确 `HEAD + 暂存补丁` 隔离快照的完整 init.sh、cargo fmt 与 Flutter analyze 也全部通过。报告：`docs/diagnostics/2026-10-31-p04/p04.17-add-cursor-above-below.md`。
- GitNexus `_addCursorVertical` 为 UNKNOWN；外围 `WorkbenchPage` upstream 是 CRITICAL（66 symbols / 89 flows / 20 modules）。代码改动限于多光标命令；重复 staged detect 为 7 files / 7–8 symbols / 0 flows / LOW；全树 43 files 的检测从 0 / LOW（一次出现损坏路径）到 239–360 flows / CRITICAL 波动，保持高风险结论。

### 最新进展（2026-10-31，P04.16 / EDT-03a 完成）

- P04.16 修正“跳过匹配”行为为 VS Code 的 `editor.action.moveSelectionToNextFindMatch`：Ctrl/Command+K 后 Ctrl/Command+D 移动最后一个匹配选区，保留主选区；Ctrl/Command+D 仍添加下一个 occurrence。bounded Rust scanner 跳过已被其他选区覆盖的匹配，selection history 支持 Ctrl+U 撤销和 Ctrl+Shift+U 重做。
- `flutter test --no-pub test/keybindings_test.dart test/workbench_multi_selection_test.dart` 通过 22 项；`flutter analyze --no-pub` 0 issues，`cargo fmt --all -- --check` 通过；完整 `bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 341 项）。由 HEAD 和暂存补丁组成的隔离快照也完整 `bash init.sh` 通过，cargo fmt、Flutter analyze 均通过。报告：`docs/diagnostics/2026-10-31-p04/p04.16-move-last-occurrence-selection.md`。
- GitNexus `_selectNextOccurrence` 为 UNKNOWN（该工作树私有符号不在提交索引）；外围 `WorkbenchPage` upstream 为 CRITICAL（115 个符号、135 条流程、20 个模块）。代码路径经源码核对，风险和索引限制保留。P15 的原生键盘/IME/读屏/DPI 验收仍待验证。

### 前一片进展（2026-10-31，P04.15 / EDT-02f 完成）

- P04.15 实现跨窗鼠标拖选和边缘自动滚动：指针从有界输入窗拖至边缘后，选区端点以 Rust 绝对 UTF-16 坐标连续更新；窗口重居中后可继续跨页拖动。滚动计时器以 16 ms 节拍、最高 3,600 px/s 运行，并在松开、取消、失焦、dispose、返回视口或到达滚动边界时停止。绝对 selection 仍使用既有 range painter 与 Copy/Cut/Delete 路径。
- 新三平台 TargetPlatform fixture 9 项通过：正向/反向跨 16K 窗口、emoji、范围装饰、Copy/Cut/Delete 与保存回读；纯选区不改 Rust 文本/版本或磁盘。计时器松开/取消/失焦/销毁清理均有断言。跨窗行选择 18 项、鼠标选择 3 项、Rust 输入控件 7 项、输入窗 10 项通过。
- 完整 `bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 339 项）；`cargo fmt --all -- --check` 通过，`flutter analyze --no-pub` 0 issues。报告：`docs/diagnostics/2026-10-31-p04/p04.15-cross-window-mouse-drag.md`。GitNexus 对 `RustTextInputFieldState` / `RustTextInputField` / `OpenDoc` 报 CRITICAL，私有方法结果 UNKNOWN 且有路径损坏；源码引用已核对，限制记录在报告中。

### Windows 11 exact artifact automation (2026-10-31)

- Pushed commit `1359981` adds an isolated light/dark registry matrix and Narrator/UIA focus probe for the exact Release artifact from run `41109679662`.
- Windows 11 ARM64 runner (x64 emulation) run `41187736069`: both themes completed edit, dual-view save/read-back and Narrator probe. Both confirm the old artifact still exits `0xC000041D`; no-UIA close controls match. Narrator UIA exposes only the app root and `FLUTTERVIEW`; 14 Tab probes return the same window node and expected semantic names are missing. The separate source-SHA integration job passed 14 tests including simulated Flutter IME.
- Evidence: `docs/diagnostics/2026-10-31-p03/p03.7-windows11-theme-narrator-41187736069.md`. P15 remains pending for 125/150% DPI, native x64/native IME, actual Narrator speech, and visual review of the blank left split. This exact old binary's failure is not a result for later builds.
- P04 / feat-026 仍进行中；下一片按 docs/03 与 docs/11 选取尚未完成的 EDT 原子项。targetPlatform 合成鼠标不替代 P15 原生鼠标/辅助功能验收；Windows 11 视觉/读屏、原生 DRM Linux 与 macOS 原生验收仍待签收。

### 阶段进展（2026-10-31，P04.14 / EDT-02e 完成）

- P04.14 已完成跨窗选区普通输入、粘贴和 IME 替换：emoji 普通输入与粘贴、Backspace/Delete、中文预编辑更新/取消/提交都应用到 Rust 完整绝对范围；撤销/重做、dirty 和保存回读正确。Workbench 有界输入窗硬上限 16,384 UTF-16 单元，初始化读取预留 256 单元供 composition 使用。
- Windows/Linux/macOS Flutter TargetPlatform 定向跨窗测试 18 项、Rust 输入窗 10 项、输入控件 7 项通过。完整 `bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 330 项），cargo fmt 与 `flutter analyze --no-pub`（0 issues）通过。报告：`docs/diagnostics/2026-10-31-p04/p04.14-cross-window-ime-replacement.md`。
- P04.13 保持超长行跨 16K 输入窗的绝对 selection：三击整行、分块 Copy、Cut/Delete/Paste 通过 undo/dirty/save；40,000 UTF-16 单元测试证明窗外 selection 两端仍完整。报告：`docs/diagnostics/2026-10-31-p04/p04.13-cross-window-line-selection.md`。
- Flutter TargetPlatform 是合成事件，不替代 P15 原生键鼠、IME、读屏、DPI/主题验收。Windows 11 当前 artifact 的布局/读屏门仍待处理，既有记录见 `docs/diagnostics/2026-10-31-p03/p03.7-windows-11-artifact-41109679662/README.md`。下一片为 P04.15 鼠标拖选与边缘自动滚动。

### 阶段进展（2026-10-31，P04.12 / EDT-02c 完成）

- P04.12 对齐 Code-OSS 三击 LineSelect：Linux 用 Rust `lineBoundary` 补齐默认选择漏掉的行尾 LF；Windows/Linux/macOS targetPlatform 下 LF、CRLF 来源（Rust 文本当前归一化为 LF）、无终止符末行各通过，fixture 含 emoji。Flutter/Rust 全文与版本及磁盘字节不变。
- 定向 Flutter 9 项通过；完整 `bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 313 项），`cargo fmt --all -- --check` 通过，`flutter analyze --no-pub` 0 issues。报告：`docs/diagnostics/2026-10-31-p04/p04.12-mouse-triple-click.md`。
- P04.12 的整行跨窗缺口由 P04.13 处理。Windows 11 artifact 自动化结果及仍待处理的布局/读屏门见 `docs/diagnostics/2026-10-31-p03/p03.7-windows-11-artifact-41109679662/README.md`。

### 阶段进展（2026-10-31，P04.10 / EDT-02a 完成）

- P04.10 覆盖 Windows/Linux/macOS targetPlatform 下的普通鼠标点击、从同一 caret 起点的正向与反向 Shift+Click；使用 RenderEditable hit-test 坐标，fixture 含 emoji，并对照 Flutter 文本、Rust 权威全文、输入窗版本和磁盘内容均未改变。
- 定向 Flutter 3 项通过；完整 `bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 300 项），`cargo fmt --all -- --check` 通过，`flutter analyze --no-pub` 0 issues。报告：`docs/diagnostics/2026-10-31-p04/p04.10-mouse-click-anchor.md`。这些是 Flutter 自动化，不代表原生平台鼠标或辅助功能验收。
- P04 / feat-026 仍是唯一活动 feature；P04.10–P04.14 的鼠标单击、双击、三击、跨窗全行选择及输入替换已登记；下一步 P04.15 / EDT-02f 覆盖跨窗拖选和边缘自动滚动。

### 阶段进展（2026-10-31，P04.9 / EDT-01f 完成）

- P04.9 完成 PageUp/PageDown 与 Shift 选择：调用 Flutter 可视页 selection Action，macOS plain PageUp/PageDown 从默认纯滚动修正为 caret 分页。三平台 targetPlatform fixture 覆盖 viewport 移动与 anchor；4,000 行文件跨 16K 输入窗重居中，Rust 全文/版本不变。
- 定向 Flutter 4 项通过；完整 `bash init.sh` EXIT=0（Flutter 297 项、Rust workspace、Clippy、build_core），`cargo fmt --all -- --check` 与 `flutter analyze`（0 issues）通过。报告：`docs/diagnostics/2026-10-31-p04/p04.9-page-movement.md`。
- P04 / feat-026 仍是唯一活动 feature；EDT-01 移动项已完成，下一步按 docs/03 与总计划核对并登记 P04 剩余命令/查找/片段/diff/merge 切片。targetPlatform 不等同真实平台键盘/IME/读屏/DPI 证据，这些仍属 P15。

### 阶段进展（2026-10-31，P04.8 / EDT-01e 完成）

- P04.8 增加文件开头/末尾移动与 Shift 选择；Windows/Linux Ctrl+Home/End，macOS Command+Up/Down。命令读取 Rust 文档 UTF-16 总长度并通过受控 selection 路径跨 16K 输入窗重居中，不改文本或版本。
- 键位/工作台定向 Flutter 6 项通过，覆盖三平台键位、双向锚点与 4,000 行文档首尾跳转；完整 `bash init.sh` EXIT=0（Flutter 293 项、Rust workspace、Clippy、build_core）。`cargo fmt --all -- --check` 通过，`flutter analyze` 0 issues。报告：`docs/diagnostics/2026-10-31-p04/p04.8-file-boundary-movement.md`。

### 阶段进展（2026-10-31，P04.7 / EDT-01d 完成）

- P04.7 将 Home/End 行边界查询放在 Rust Rope 内，ABI v22 返回 UTF-16 行首、缩进后的首个非空白位置和排除 CRLF 的行尾。工作台实现 smart Home 来回、End 及 Shift 锚点；macOS 支持 Command+左右键与 Ctrl+A/E，Windows/Linux 使用 Home/End。
- Rust buffer 2 项、FFI 1 项和 Flutter 定向 25 项通过；覆盖 emoji/代理对边界、CRLF/空行、100K 空白缩进、20K 缩进行跨 16K 输入窗、三平台 targetPlatform、文本/版本不变。`bash init.sh` EXIT=0（Flutter 287 项、Rust workspace、Clippy、build_core）；`cargo fmt --all -- --check` 通过，`flutter analyze` 0 issues。报告：`docs/diagnostics/2026-10-31-p04/p04.7-home-end-smart-home.md`。
- P04 / feat-026 仍是唯一活动 feature。targetPlatform 不是原生键盘、IME、读屏或 DPI/主题证据；这些仍属 P15。

### 阶段进展（2026-10-31，P04.6 / EDT-01c 完成）

- 固定 Code-OSS `1.145.0-dev` commit `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` 的 word-part 行为已接入：macOS Ctrl+Option+左右方向键与 Shift 选择；Windows/Linux 不注册该默认 chord。Rust Rope 按绝对 UTF-16 偏移计算 camelCase、缩写、下划线/连字符和普通分隔符边界，跨输入窗时重居中，Rust 文本和版本保持不变。
- 新增 ABI v21 `alula_doc_word_part_offset`；Rust 子词单测 4 项、editor-core FFI 对拍 1 项、键位与工作台 Flutter 定向测试 16 项通过。`bash init.sh` EXIT=0（Flutter 280 项、Rust workspace、Clippy、build_core）；`cargo fmt --all -- --check` 通过，`flutter analyze --no-pub` 0 issues。报告：`docs/diagnostics/2026-10-31-p04/p04.6-word-part-movement.md`。
- P04 / feat-026 仍是唯一活动 feature。Flutter targetPlatform 测试不等同真实 macOS 键盘、IME 或辅助功能验收；这些仍属 P15。历史 Windows Release artifact 的 close crash 和其他 EV-P03 pending 门保持原记录。

### 阶段进展（2026-10-31，P04.5 / EDT-01b 完成）

- 新增 `app/test/workbench_word_navigation_test.dart` 与平台键位 fixture：Windows/Linux Ctrl+方向键、macOS Option+方向键完成双向词移动和 Shift 选择；覆盖 CRLF 读入后的 LF 文本、第二行边界及长文档重居中后的有界窗边缘，Rust 全文与版本不变。
- 修正历史导航默认键位与编辑器词移动冲突：Windows Alt+方向键；Linux Ctrl+Alt+- / Ctrl+Shift+-；macOS Ctrl+- / Ctrl+Shift+-。macOS Option+Shift+方向键留给原生词/段落选择，不再被列选择处理器吞掉。定向 14 项通过，完整 `bash init.sh` 通过（Flutter 278 项），`cargo fmt --all -- --check` 通过，Flutter analyze 0 issues。报告：`docs/diagnostics/2026-10-31-p04/p04.5-word-cursor-movement.md`。
- P04 / feat-026 仍是唯一活动 feature；下一项 P04.6 / EDT-01c 为 camelCase/下划线子词移动与选择。P03 外部平台门继续 pending；旧 Windows Release artifact close crash 保留为该二进制的失败证据，不能用新构建覆盖。

### 最新进展（2026-10-31，P04.3 / EDT-16c 完成）

- ABI v20 已接入异步 LSP definition（Location/LocationLink）、16 项在途上限、版本门控和文档关闭/LSP 停止或解绑/URI 改变/工作区关闭/Critical 压力取消；Rust 提供 BOM、CRLF、行尾和 surrogate 边界安全的 UTF-16 行列/绝对位置换算。
- 工作台先走 LSP 跨文件定义，保持同文件 Tree-sitter 回退；跨文件目标在源编辑组打开，已打开文档复用共享文档视图。back/forward 和 last-edit 历史各限 128 项，命名文件关闭后可重开，最终关闭的未命名文档从历史移除。
- Rust workspace/FFI 与 fake LSP tests 通过；临时真实 rust-analyzer 1.99.1 smoke 返回跨文件 Location。冷启动首次查询会短暂无结果，后续重试返回目标；工作台对快速 null 响应增加了一次版本受控重试。
- `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh --fast` 通过（Flutter 271 项）；`cargo fmt --all -- --check`、`cargo clippy --workspace --all-targets -- -D warnings`、Flutter analyze（0 issues）及导航/history 定向测试通过。完整边界、GitNexus 告警与验证限制见 `docs/diagnostics/2026-10-31-p04/p04.3-cross-file-definition-navigation.md`。
- `docs/03` 登记 P04.3 done；P04 / feat-026 仍 in-progress。下一受控切片以 docs/03 的后续 EDT 子项为准。P03 的 Linux native DRM、Windows 11 客户端读屏/IME/DPI主题与 macOS 原生门仍 pending；先自动化复验精确 Windows artifact 交互，再开展下一 EDT 切片。

### 阶段记录（2026-10-31，P04.2 完成）

- 按用户当前目标，把代码/自动化完成状态与外部平台/人工设备验收分开：P03 / feat-025 实现出口关闭；Linux native DRM、Windows 11 Release/读屏/DPI主题和 macOS 原生环境以 EV-P03-* 明确 pending。它们不阻塞 P04–P13 的架构实现；P15/公开发行仍不得视作通过。
- `docs/03` 的 P04 / feat-026 仍是唯一活动 feature。P04.1 / EDT-16a 与 P04.2 / EDT-16b 已完成：F12/命令面板与 Ctrl/Command+Click 同文件 Rust 定义导航；覆盖 Unicode XID、单字母边界、BOM/emoji/CRLF UTF-16、修饰键、点击后 selection、非零有界输入窗映射。P04.2 证据：`docs/diagnostics/2026-10-31-p04/p04.2-same-file-ctrl-click-definition.md`。下一受控切片为 P04.3 / EDT-16c（跨文件 definition provider 与导航历史）。工作树含其他 P04/P09 代码，阶段提交只暂存本片 hunks。
- `flutter test --no-pub test/workbench_navigation_test.dart` 通过（3 项）；完整 Flutter 测试 263 项通过。`RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace tests、Clippy、build_core、Flutter 263 项），`cargo fmt --all -- --check` 与 `flutter analyze --no-pub`（0 issues）通过。GitNexus staged detect 报 CRITICAL/139 flows；Dart 调用边误连跨语言探针，真实 Listener 入口与 staged hunks 已核对，残余图谱风险记在 P04.2 报告。500 MiB 目标留 P14。

### 最新进展（2026-10-31，P03.7 Windows hosted UI / MSAA）

- 修复 Windows PowerShell 5.1 采集 JSON 的默认 ANSI 编码，改为 UTF-8；提交 `1ea7037 ci(windows): preserve accessible names as UTF-8` 已推送到 `codex/vscode-parity-p00`。
- GitHub Actions runs `41153011276` 与 `41153994655` 的 Linux、Windows、macOS jobs 全部成功；后者加入 MSAA 必需字符串断言（打开文件夹、UTF-8、LF、欢迎编辑器文本）。Windows Release 可见窗口采集与 P03.7 自动交互套件通过；14 项覆盖共享文档双视图、恢复副本、50k 行尾编辑保存、多光标/剪贴板、窗口外搜索、emoji/CRLF、Flutter 模拟 IME 与 selection 隔离。WM_CLOSE 后 exit code 0。
- Windows runner 为 Windows Server 2025 Datacenter build 26100，不是 Windows 11 客户端；窗口 1028×711、96 DPI，主题注册表报告 light。MSAA child-window 树含中文菜单、工具栏、编辑器 welcome value、UTF-8/LF 与状态栏语义；截图与 UTF-8 JSON：`docs/diagnostics/2026-10-31-p03/p03.7-windows-hosted/`。仅为 hosted 可见 UI/MSAA 和自动化功能证据，不代表 Narrator 播报、系统 IME、Windows 11、多 DPI/主题矩阵、Linux native DRM 或 macOS 原生交互。
- P03.7 继续 in-progress。当前外部平台门：原生 DRM Linux；Windows 11 客户端的 Narrator/键盘遍历、native IME、DPI/主题和目标发行包；macOS 原生行为待验证。用户要求 Linux/Windows 可用后再提供 macOS 测试包；500 MiB 优化目标留待 P14。

### 最新进展（2026-10-31，P03.7 exact Windows artifact recheck）

- Validator fixes `2754b07`, `07b0542`, and `93092f0` are pushed. Exact artifact run `41161368714` passes visible-client, DPI/theme capture, UIA availability, MSAA traversal, and all four semantic-string assertions on Windows Server 2025 build 26100 (1028×711, 96 DPI, light system theme). Raw files are in `docs/diagnostics/2026-10-31-p03/p03.7-windows-artifact-41109679662/`.
- The historical Release binary fails `WM_CLOSE` with exit code `0xC000041D`; a second launch with no UIA/MSAA queries fails with the same code, showing that the capture procedure did not cause the close failure. Source-SHA run `41160604795` passed all 14 Windows interaction tests on a Debug runner, including save/read-back and Flutter-simulated IME; it does not prove those interactions on the downloaded Release binary. Rebuilt branch run `41160297066` passed its Windows visible capture, MSAA assertions, 14 desktop tests, and graceful close; its Linux hosted availability job passed. Neither is Windows 11 client or native DRM Linux evidence. Focused report: `docs/diagnostics/2026-10-31-p03/p03.7-exact-windows-artifact-41109679662.md`.
- Windows 11 Narrator/native IME/DPI-theme and Linux native DRM remain pending. Keep the historical artifact close failure visible; do not replace its result with a later build's result.

### 最新进展（2026-10-31，P03.6 Linux Release / WSLg）

- 当前工作树 `bash scripts/build_core.sh` 与 Flutter Linux Release build 均成功。以临时 HOME 和显式 Rustup/Cargo toolchain 启动 WSLg Release，窗口 1280×720，状态栏报告 rust-analyzer running、ABI v19；截图 `docs/diagnostics/2026-10-31-p03/linux-alula-release-wslg.png`。
- 运行时 EGL 报 DRI3 unavailable。窗口管理器关闭时进程 exit 0，但 GTK/GDK、FlutterEngineRemoveView 与 rust-analyzer improper shutdown 告警仍出现；仅视为 WSLg 启动证据，不代替原生 DRM 或 P03.7 生命周期验收。报告 `docs/diagnostics/2026-10-31-p03/p03.6-linux-wslg-release-smoke.md`。

### 最新进展（2026-10-31，P03.6 Windows 图形交叉检查）

- Windows 11 上 Alula Release 与 Debug 的捕获仍为白色客户区；Debug Dart 主 isolate/Workbench widget tree 正常、无 Dart 异常。
- 同机 Flutter 3.47.8 默认项目在 Impeller 与 Skia 下均白窗，Alula 关闭 Impeller/使用软件渲染仍白；Flutter 3.44.2 默认项目的旧版 Skia 路径也白窗。结果不支持“仅 3.47.8 回归”为唯一原因，但测试时 NVIDIA VRAM 为 14,739/16,303 MiB，资源因素尚未排除。
- Release 构建零警告/错误。测试截图和环境记录见 `docs/diagnostics/2026-10-30-p03/p03.6-windows-rendering-capture.md` 与 `docs/diagnostics/2026-10-31-p03/flutter-3.44.2-default-window.png`。P03.6 仍进行中；待释放显存或选择 AMD GPU 后复测，P03.7 未启动。用户豁免 v0.1.0 测试版 Apple Developer 证书/公证门槛。


### 最新进展（2026-10-30，P03.6 Windows rendering capture investigation）

- Windows Release 包旁 `alula_core.dll` 与 `app/native/alula_core.dll` 的 SHA-256 相同；Windows 11 125% DPI / 2560×1440 runner 上固定 Code-OSS 对照画面正常。
- 自动采集器已改用 Per-Monitor V2 DPI awareness 与 DWM 物理窗口边界。隔离启动 Alula Release 在初始、最大化和 `--lsp-auto` 场景均只得到白色客户区；该结果无法判定是产品绘制缺陷还是自动启动/采集环境问题，不登记为通过或失败。
- P03.6 跨 OS/DPI/主题像素对照待 Windows 桌面人工启动确认；详见 `docs/diagnostics/2026-10-30-p03/p03.6-windows-rendering-capture.md`。

### 最新进展（2026-10-30，P03.6 Rust 作用域折叠）

- Rust Tree-sitter scope folding 已接到 `.rs` 编辑器：gutter disclosure 支持嵌套折叠；隐藏行只压缩绘制高度，Rust 全文和 UTF-16 selection/IME 坐标不变；caret、selection 或 composition 进入范围即展开。
- 真实 Dart↔Rust 与 Flutter fixture 覆盖 emoji/CRLF、嵌套 scope、有界窗口中途切入、点击折叠、正文保持一致及 caret 进入首个隐藏行展开。全量 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 通过（Rust tests、Clippy、build_core、Flutter 254 项）；`flutter analyze --no-pub` 0 issues。
- 证据：`docs/diagnostics/2026-10-30-p03/p03.6-code-folding.md`。P03.6 仍待 folded viewport 下 minimap/sticky-scroll 几何校准和跨 OS/DPI/主题像素对照；Windows 自动采集的白色画面等待人工确认；500 MiB 数值优化留待 P14。

### 最新进展（2026-10-30，P03.6 sticky scroll）

- Tree-sitter 符号增加 1-based inclusive `end_line`，Rust/Dart ABI 握手升至 v19。工作台浮层按当前文档版本和无 pending 输入门控，最多显示 5 层仍包住视口的 Rust scope；滚动只用已取回的符号数据，点击标题跳至定义。
- Rust 与 Dart↔Rust fixtures 覆盖 BOM、emoji、CRLF 行范围；Flutter fixtures 覆盖范围筛选、最多层数、实际滚动与跳转。完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 通过（Flutter 250 项），`cargo fmt --all -- --check` 与 `flutter analyze --no-pub` 无问题。
- 证据：`docs/diagnostics/2026-10-30-p03/p03.6-sticky-scroll.md`。P03.6 仍待折叠及跨 OS/DPI/主题像素对照；500 MiB 数值优化留待 P14。

### 最新进展（2026-10-30，P03.6 syntax-colored minimap）

- ABI v18 的 Rust minimap sample 为每个代表逻辑行返回绝对 UTF-16 起点；Flutter 仅把当前文档版本中与 512×48 有界样本相交的 Tree-sitter/LSP token 绘成语法色段，并将输出段均匀采样限制在 8192。pending 输入和旧版本不绘制。
- Rust buffer/FFI 与 Dart↔Rust BOM、emoji、CRLF 起点对拍，Flutter UTF-16 裁剪、陈旧版本、全文件覆盖采样和 8192 上限 fixtures 通过。完整 `init.sh` 通过（Flutter 246 项），cargo fmt 与 Flutter analyze 0 issues。
- P03.6 尚余 sticky scroll、折叠和跨 OS/DPI/主题像素对照；500 MiB 数值优化留待 P14。

### 最新进展（2026-10-30，P03.6 minimap overview）

- Rust ABI v17 新增全文件有界 minimap sample：均匀采样最多 512 行，每行返回最多 48 UTF-16 单元的标量安全前缀，带完整行长度、文档长度、行数和版本；不物化 Rust 全文。
- Flutter minimap 在编辑区宽度至少 720 logical pixels 时显示中性线条概览，点击/拖动调用 Rust lineOffset 跳行；viewport marker 跟随当前有界输入窗和 ScrollController，版本变更后 120 ms 合并刷新。窄窗口隐藏地图保留正文点击空间。
- Rust editor-buffer/editor-core 51 项、Dart↔Rust 与 minimap widget fixture、responsive editor fixture 通过；完整门禁和最终测试数见报告 docs/diagnostics/2026-10-30-p03/p03.6-minimap-overview.md。
- minimap overview markers 已接入当前版本的 LSP severity 与选中 workspace-search 行；doc/version/pending 门控，总数上限 512。定向 minimap/diagnostic/search 9 项和完整 `bash init.sh`（Flutter 243 项）通过；报告 docs/diagnostics/2026-10-30-p03/p03.6-minimap-overview-markers.md。
- 本轮架构切片已完成；完整 `bash init.sh`（Rust tests、Clippy、build_core、Flutter 244 项）、cargo fmt 与 Flutter analyze 均通过，细节见 `feature_list.json` 的 feat-025。
- 后续条目按 docs/03 顺序继续；500 MiB 数值目标留待 P14。

### 最新进展（2026-10-30，P03.6 LSP semantic tokens）

- Rust LSP client 现在声明 semantic-token client capabilities，读取服务端 legend，并可取消地请求 `textDocument/semanticTokens/full`；Rust FFI ABI 升至 v16，按 Rust 文档版本将相对 UTF-16 token 转为绝对范围，关闭/编辑/URI 迁移/工作区关闭会取消旧请求。
- Workbench 仅在 Rust 文档、输入窗口版本相同且没有本地 pending 输入时选用 LSP token；unsupported、空结果或陈旧数据继续回退到 Tree-sitter（`.rs`）。请求最多 16 个挂起项，单文档最多 100,000 tokens。
- fake LSP roundtrip、Rust emoji+CRLF 绝对偏移、Flutter 当前版本选择与 stale/pending fallback fixture 通过；本机 rust-analyzer 临时 Rust workspace 返回并解码 20 个 semantic tokens。
- 完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 通过：Rust workspace tests、Clippy、build_core、Flutter 239 项；`cargo fmt --all -- --check` 与 `flutter analyze --no-pub` 0 issues。报告：`docs/diagnostics/2026-10-30-p03/p03.6-lsp-semantic-tokens.md`。
- 精确 staged source tree `ea407c35cc614a77e6cb43939a9ac4701750f527` 也通过 Rust workspace tests/Clippy/fmt/build_core、Flutter no-pub 239 项与 analyze 0 issues；该归档无 pub.dev 凭据，故 Flutter 使用已解析依赖离线验证。

### 最新进展（2026-10-30，P03.6 workspace-search 装饰 provider）

- workspace search 选中结果现可在目标编辑器行绘制；ripgrep JSON 子命中 UTF-8 byte offsets 转为 UTF-16 ranges，git grep 后端没有子范围时回退标记整行。跳转使用 Rust `lineOffset`，仅在已载入行内容仍与命中快照相同、文档 id/version 匹配且没有 pending input 时显示；编辑后旧装饰自动消失。
- 定向 `search_service_test.dart` 与 `workspace_search_decorations_test.dart` 共 17 项通过；`flutter analyze --no-pub` 0 issues。完整 `FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter RUST_TEST_THREADS=1 bash init.sh` EXIT=0，Rust workspace tests、Clippy、build_core 和 Flutter 237 项通过；`cargo fmt --all -- --check` 与最终 `flutter analyze --no-pub`（0 issues）通过。精确 HEAD+index tree `bd0aa159c0d99bab86b5925233161c7d3e39dbe6` 独立快照通过 cargo fmt、Rust tests/Clippy/build_core、Flutter 237 项 `--no-pub` 与 analyze 0 issues。GitNexus repeated refresh checks: staged/all 10/41 files，symbol count 18–30、affected-process 129–195，均 CRITICAL；all 含既存用户修改。图谱截断与跨语言误关联见阶段报告。
- 报告：`docs/diagnostics/2026-10-30-p03/p03.6-workspace-search-decorations.md`。此切片只绘制当前选中的搜索结果；minimap/overview、sticky scroll、fold 与像素对照仍待完成。

### 最新进展（2026-10-30，P03.6 编辑器绘制系统进行中）

- P03.5 完成并按 `docs/03` 关闭：全文 occurrence 通过 Rust `readRange` 以 64 Ki UTF-16 页面扫描；Ctrl+D 可跨输入窗继续/环绕，Ctrl+Shift+L 上限 10,000 selection。窗口外多选编辑、ZWJ emoji 字素退格、保存、撤销/重做和代理对中间选区拒绝均有 fixture。
- 之前已完成的插入/替换/退格、列选、IME overlay、复制/剪切、按行分配粘贴、独立 cursor history、Alt+Click 坐标与主 caret 保留证据继续有效；同一 DocumentId 多视图、屏幕阅读器和像素验收移交 P03.7。
- 定向集合 `flutter test --no-pub test/occurrence_search_test.dart test/workbench_multi_selection_test.dart test/rust_text_input_window_test.dart test/rust_text_input_field_test.dart`（`app/`）31 项通过。完整 `bash init.sh`：Rust workspace tests、Clippy、build_core 和 Flutter 217 项通过；`cargo fmt --all -- --check` 通过；`flutter analyze --no-pub` 0 issues。
- 变更前后 GitNexus 图谱索引范围、staged/all CRITICAL 风险与截断限制记录在 `docs/diagnostics/2026-10-30-p03/p03.5-multi-cursor-column-selection.md`；精确阶段快照门禁与检测待最终提交复核。
- P03.6 已开始：Rust-backed 输入控件内新增固定左侧的绝对行号 gutter，以 Rust `lineOffset` 二分映射有界输入窗起点；新绘制层增加缩进 guides 与 none/trailing/all 空白标记。未读取文档全文，也未改变 Rust delta/IME/ABI 路径。
- P03.6 新增默认 no-wrap 与显式 `wordWrap` 模式：按 bounded input window 的 TextPainter 度量建立横向滚动视口，仍使用 multiline TextField 并保留 LF；selection/caret 移动会用 ScrollPosition 轴方向自动显露，测试覆盖 LTR 与 RTL。
- renderer fixture 覆盖 CRLF/UTF-16 偏移、空末行、tab stop、CJK、组合字符、ZWJ emoji、RTL/gutter 顺序与编辑值更新；P03.6 定向输入/工作台集合 21 项通过，专用 renderer 集合 3 项通过，Flutter analyze 0 issues，cargo fmt 与 Rust/Clippy/core build 门通过。基础层提交前，工作树和 `HEAD + index` 精确 staged snapshot 的 `RUST_TEST_THREADS=1 bash init.sh` 均通过（Flutter 220 项）；staged snapshot 的 cargo fmt 与 Flutter analyze 0 issues。证据见 `docs/diagnostics/2026-10-30-p03/p03.6-editor-rendering.md`。
- P03.6 已加入版本化范围 decorations：以文档绝对 UTF-16 坐标提交，按 `RustTextInputWindow.version` 过滤陈旧装饰并裁剪到当前窗口；支持文字底层背景、边框和下划线。renderer 9 项 fixture 覆盖范围窗口裁剪、版本过期、实际像素与控件接线。
- P03.6 字体回退子切片：`RustTextInputField.fontFamilyFallback` 可字段级覆盖，默认提供多个跨平台等宽字体候选；EditableText 与 gutter/所有 renderer painter 复用同一解析样式。默认链和显式覆盖 fixture 均通过，未声称字体安装/OS 字形对照已验收。完整工作树与精确 HEAD+index snapshot 的 `bash init.sh` 均通过（Flutter 226 项），cargo fmt 与 Flutter analyze 0 issues 通过。
- 该范围装饰切片全工作树 `RUST_TEST_THREADS=1 bash init.sh` 通过（Flutter 226 项），精确 HEAD+index 快照完整 `bash init.sh` 也通过（Flutter 226 项）；两边 `cargo fmt --all -- --check` 与 `flutter analyze --no-pub` 均通过。
- P03.6 默认 no-wrap/wordWrap 子切片定向 renderer 6 项通过，保留多行 LF；全工作树 `RUST_TEST_THREADS=1 bash init.sh` 退出 0（Flutter 223 项）、`cargo fmt --all -- --check` 通过、`flutter analyze --no-pub` 0 issues。HEAD+index tree `914f6f1b45b34ea2ee2738bea93b9ca58d629ef3` 的独立解包快照也通过 `RUST_TEST_THREADS=1 bash init.sh`（Flutter 223 项）、cargo fmt 与 flutter analyze 0 issues。
- P03.6 尚未完成：字体回退配置、minimap/overview、sticky scroll、折叠、行级 decorations/provider 接线和视觉对照仍待做。P03.4 macOS/原生 DRM Linux IME 与屏幕边缘候选窗继续保留平台门；同文档多视图 selection 与屏幕阅读器/关闭生命周期留 P03.7。500 MiB 数值优化留 P14。

### 最新进展（2026-10-30，P03.4.2c Windows/Linux IME 部分平台证据）

- Windows 11 Alula Release + Microsoft Pinyin 已验证预编辑和光标附近候选条、Space 提交、追加组合后 Esc 取消、点击 Explorer 失焦。ABI v15，Release DLL 哈希与 `app/native/alula_core.dll` 一致；退出后隔离 journal 记录 `你好bei'jing`，未转换拼音在失焦时保留。
- 固定 Code-OSS 1.145.0-dev（`4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`，`scripts/code.bat`、隔离 user-data、禁用扩展）同样记录 `你好bei'jing`，候选、提交、取消和焦点离开行为与 Windows Alula 相符。微软拼音 Tab 是候选导航，不算离开编辑器的证据。
- WSLg Linux + Fcitx5 Pinyin 的 Alula Release 通过原生输入回放：候选条在插入光标附近，Space 写入 `你好`，追加 `zhongguo` 后 Esc 保留已提交文本，点击 Explorer 后文档 journal 为 `你好bei jing`。这是 WSLg/X11，不等于原生 DRM Linux。
- 证据与截图：`docs/diagnostics/2026-10-30-p03/p03.4.2c-native-ime-platform-evidence.md`、同目录下 `p03.4.2c-windows/` 与 `p03.4.2c-linux-wslg/`。`flutter build linux --release --no-pub` 通过；运行在隔离 profile，操作前逐次核验前台窗口，结束时进程退出且恢复 ChatGPT 前台。macOS runner 不可用；屏幕边缘候选窗夹取也未测。单独 Alt+F4 关闭 WSLg Release 实例退出码 0，但 Flutter 隐式 view 移除仍有 `kInvalidArguments` 与 GLib critical，留待 P03.7 生命周期门。
- P03.4.2c 记为 partial、P03.4 保持 in-progress；按“先整体架构”的优先级，下一片继续 P03.5 多光标/列选择，把 macOS IME 与原生 DRM Linux 留作 P03.7 平台签收门。500 MiB 数值目标仍留待 P14，本阶段不做内存优化。

### 最新进展（2026-10-30，P03.4.2b2/b3 工作台有界 Rust 输入）

- 完成 P03.4.2b2/b3：`OpenDoc` 移除全文 `TextEditingController`，工作台现在以 Rust 文档作为文本/dirty/savepoint 权威，`RustTextInputField` 只持有最多 16,384 UTF-16 单元的本地编辑窗口。绝对 selection、窗口重定位、切换/保存/关闭前 flush 与 IME composition 提交已接入。
- 输入增量携带前向/逆向 TextOps；UndoStack 对连续输入保留坐标有序的批次并把双向插入载荷计入共享预算。大粘贴被直接提交到 Rust 后重置到有界窗口；超大 journal 文本跨重启完整恢复。版本冲突仅在基窗及绝对坐标安全时可自动重试，否则草稿保留并可复制。
- Rust savepoint 驱动 dirty；journal、保存、查找/替换、大纲、外部文件状态和跨文档 WorkspaceEdit 已改为从 Rust 文档读取或写入。未脏时 journal 不持久化文本；需要查询、保存或记录脏 journal 时会按需临时读取全文。超预算程序化编辑沿用受共享历史预算限制的旧快照帧。
- 验证：`FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` EXIT=0（Rust workspace、Clippy、build_core、Flutter 全量 186 项）；`cargo fmt --all -- --check`、`flutter analyze --no-pub` 零问题。定向输入/恢复用例通过；2,000,001 UTF-16 journal fixture 确认重启后 Rust 文本完整，Flutter 窗口为 16,383 单元，并显式确认冲突后完整保存到磁盘。
- GitNexus 变更前 `RustTextInputFieldState` 为 CRITICAL（64 项/118 流程）；`enqueue` 为 UNKNOWN，源码检索确认字段 listener、FFI/widget tests 和工作台 flush 路径。提交前图谱为 6,015 节点/11,499 边/328 流程，但 422 个入口候选和 251 个 callee 被截断；重复 staged 检测为 14 文件/71 符号、受影响流程数 94–296；all 为 45 文件/76–78 符号、受影响流程数 273–294，均为 CRITICAL。一次 all 返回 PARTIAL 后重跑成功。all 包含既有用户工作树改动；计数存在波动，不能用空结果解释为无影响。
- P03.4.2b2/b3 已关闭；P03.4 仍进行中，P03.4.2c 的 Windows/macOS/Linux Alula 原生 IME 候选定位/提交/取消实测尚未完成。500 MiB 内存目标继续按用户要求排到 P14，本切片不做整机内存目标测量。
- 报告：`docs/diagnostics/2026-10-30-p03/p03.4.2b-workbench-bounded-rust-input.md`。

### 最新进展（2026-10-30，P03.4.2b1 Rust savepoint 合同）

- Rust `TextBuffer` 持有 Rope savepoint 快照；可在成功保存时将当前内容设为 savepoint，也能在 journal 恢复时单独指定磁盘基线。dirty 与外部磁盘文本比较逐字节精确，不从 Rust Rope 物化完整 String；savepoint 操作不改变文本版本。
- ABI 升至 v15，Rust FFI 与 Dart `AlulaDoc` 双侧新增 set/mark/isDirty/matches 接口；Dart↔Rust fixture 覆盖 CJK、emoji、BOM/CRLF、编辑回到 savepoint、恢复基线和版本稳定。
- 定向 Rust buffer/core/FFI 测试 48 项通过；新 Dart FFI 测试通过。完整 `bash init.sh` EXIT=0（Flutter 179 项；大文本 journal fixture 2,000,001 UTF-16 单元成功写入并恢复），`cargo fmt --all -- --check`、`flutter analyze --no-pub` 均通过。报告：`docs/diagnostics/2026-10-30-p03/p03.4.2b1-rust-savepoint-state.md`。
- GitNexus pre-edit：`TextBuffer` 与 `DocRegistry` impact 均为 CRITICAL，`AlulaDoc` MEDIUM；ABI 常量为 UNKNOWN，源码确认 Rust FFI 自测及 Dart 加载握手的消费点。最终 staged detect-change 为 11 files/48 symbols、CRITICAL；all 为 43 files/54 symbols、CRITICAL，含既存用户改动。索引 5,945 nodes/307 flows 仍丢弃 404 个入口候选、192 个 callees 并截断 5 个 walk；报告保留该限制。Rope savepoint 用共享 Rope 根保持回退快照；此切片不是整机内存测量或 P14 优化。
- 限制：本切片只建 Rust 文档状态合同，工作台依然有全文 `TextEditingController`；dirty/savepoint 目前尚未由工作台消费。P03.4.2b2 接入有界输入控件，b3 再处理 undo/journal/查找/大纲/跨文档与生命周期。

### 最新进展（2026-10-30，P03.4.2a Flutter 有界 EditableText 适配器）

- 新增 `RustTextInputField`，以 Flutter `EditableText` 作为有界 Rust input session 的系统文本输入客户端；窗口不超过 64 Ki UTF-16。超限平台更新恢复到最近接受值并通知宿主，版本/FFI错误留 pending 并显示错误状态。宿主可显式 flush、commit 或 cancel composition；替换/移除控件前需先 flush。
- Flutter TestTextInput channel fixture 验证 composing overlay 未提前进 Rust、候选提交最终增量、取消恢复、超限恢复/宿主通知，并记录到有尺寸和非零屏幕变换的 `setEditableSizeAndTransform` 调用。P03.4.1 + .2a 定向 10 项全过。
- `cargo fmt --all -- --check`、`flutter analyze --no-pub`、`bash init.sh` EXIT=0；Rust workspace、Clippy、native core build 及 Flutter 全量 178 项通过（含 2,000,001 UTF-16 journal 恢复夹具）。
- 新控件 class exact upstream impact 为 LOW（仅本切片测试 importer/caller）；其 State class 的 exact impact 报 CRITICAL，直接边仅 `createState` 与测试 import，但向上流程扩散到全仓同名 Flutter 方法。暂存检测 7 files/7 symbols/28 flows、CRITICAL；全工作树 39 files/87 flows、CRITICAL，后者含既有用户变更。未使用 shared-axis 降级；源码搜索确认 workbench 不导入该组件。图谱另报告 388 入口候选/186 callee 截断。报告：`docs/diagnostics/2026-10-30-p03/p03.4.2a-flutter-ime-field.md`。
- 未接入工作台；Transform 通道不证明原生候选窗实际位置或 Windows/macOS/Linux IME 行为。P03.4.2b 接线前，`workbench_page.dart` 和其他现存用户修改不得混入本阶段提交。

### 最新进展（2026-10-30，P03.4.1 有界输入会话合同）

- 新增 `RustTextInputWindow`：Rust 读取最多 64 Ki UTF-16 输入窗，Flutter 仅在窗口内计算 delta，并把局部 TextOp 偏移平移到文档绝对坐标；窗口总大小硬限，超限不写 Rust。
- IME composition 作为 Flutter 临时 overlay，不提前修改 Rust authoritative text；平台提交后一次性回写 TextOps，取消返回已提交值；composition selection/range 保持窗口坐标并携带对应 Rust 替换范围，已提交 selection 才映射到文档绝对 UTF-16。超限输入被拒绝，版本失配保留 pending 值。
- 待写回使用单槽最新快照，100 次输入事件仅写入最后的 TextOp；失败时 pending 不丢。合同可在保存或焦点转移前明确提交/取消组合态。
- 定向 Dart↔Rust FFI 测试 7/7、`flutter analyze --no-pub` 零问题、`cargo fmt --all -- --check` 通过；`bash init.sh` EXIT=0：Rust workspace、Clippy、native core 构建与 Flutter 全量 175 项通过；超大恢复夹具已运行完成。无 Rust/ABI 修改。
- GitNexus 刷新后暂存变更检测为 7 files / 12 symbols / 87 affected processes、CRITICAL；全工作树 39 files / 87 flows、CRITICAL，含既有用户改动。新类精确 upstream impact 为 LOW（仅测试 importer、0 流程）；图谱报告 379 个候选入口与 186 个 callee 截断，已如实登记，不以低风险结论覆盖全局 CRITICAL。
- 报告：`docs/diagnostics/2026-10-30-p03/p03.4.1-input-window-contract.md`。输入合同未接入工作台控件，也没有原生候选窗或 Windows/macOS/Linux 产品 IME 证据；P03.4.2 将继续完成控件接线与平台验收。旧 CodeForge Windows 探针不替代产品门。

### 最新进展（2026-10-30，P03.3 Rust 唯一文本所有权与有界视口原型）

- P03.3 已完成并通过完整门禁。ABI v14 `readLines` 一次最多 256 行且总响应最多 64 Ki UTF-16；视口原型按 32 行/页、2,048 UTF-16 单元/行、每视图最多缓存 3 页读取 Rust 文档。10k 行末页、50k 行真实 FFI 双视图滚动/选区/独立状态与 100k 单行从第 90k 列续读均有 fixture。
- ADR 选择 Rust 唯一完整文本 + Flutter 有界分页绘制/选择，CodeForge 完整 Rope 与当前 TextField 全文控制器不作为最终大文档文本所有者。该原型只读且未替换工作台控件；输入/IME、多光标、跨页选择、无障碍、三平台与帧时延留在 P03.4–P03.7。
- 验证：`cargo fmt --all -- --check`、`bash init.sh` EXIT=0（workspace tests、Clippy、build_core、Flutter 168 项）、`flutter analyze --no-pub` 零问题；真实 FFI 控件测试通过。报告：`docs/diagnostics/2026-10-30-p03/p03.3-bounded-viewport-adr.md`。
- 预编辑 GitNexus 将 `TextBuffer` 与 `DocRegistry` 标为 CRITICAL；提交前 staged/all 结果见 P03.3 诊断报告。P03.4 是下一唯一活动切片。500 MiB 数值目标仍留在 P14，本片不做内存调优或整机测量。

### 最新进展（2026-10-30，P02.6 崩溃 journal 与大文本恢复）

- P02.6 已完成：journal 使用版本、generation 与 checksum；流式写入同目录临时文件，保留有效备份，启动时可从已 flush 临时代或备份恢复。兼容 legacy journal；坏数据、未知版本和写入失败均有明确状态/提示。
- 移除了旧 2,000,000 UTF-16 单元 journal 阈值。端到端夹具接受 2,000,001 单元脏文本，journal 持久化后重启全文一致恢复，原磁盘文件保持不变。独立子进程在临时 journal flush 后被强杀，重启从该临时代恢复。
- 验证：journal 单测 12/12、journal 错误提示 widget 定向测试通过、大文本端到端 fixture 通过；`bash init.sh` 完整门禁退出 0，Flutter 156 项全通过。日志 `/tmp/alula-p02.6-init-20261030.log`，详见 `docs/diagnostics/2026-10-30-p02/p02.6-crash-journal-large-text.md`。
- GitNexus 暂存范围变更分析：11 files、59 symbols、4 affected flows、MEDIUM；全工作树：41 files、77 symbols、4 affected flows、MEDIUM（包含已有 README、keybindings 等变更）。无 HIGH/CRITICAL。下一唯一活动切片 P02.7 跨文档编辑事务。Rust + rust-analyzer 500 MiB 数值优化继续安排在 P14。

### 历史进展（2026-10-30，P02.5 外部变更/冲突/只读/孤儿文档）

- P02.5 已完成：ABI v10 显式返回只读目标错误；干净外部重载保留光标、选区与滚动位置；本地脏内容与磁盘更新、journal 恢复内容与当前磁盘均保留两侧并要求用户显式处理。删除/重命名后的旧文档保持可编辑，普通保存不会静默重建原路径，另存为可恢复内容。
- 六个 Flutter 行为用例覆盖视图保留、磁盘冲突取消/覆盖、journal 恢复冲突、删除后继续编辑/另存、重命名孤儿状态和只读保存原字节保护；Rust 测试覆盖只读目标在原子替换前拒绝。
- 验证：`cargo fmt --check`、`cargo test --workspace`、`cargo clippy --workspace --all-targets -- -D warnings`、`bash scripts/build_core.sh`、`flutter analyze` 与 `bash init.sh` 全部通过；完整 Flutter suite 为 147 项。完整行为、图谱影响与限制见 `docs/diagnostics/2026-10-30-p02/p02.5-external-changes-conflicts.md`。
- P02 / feat-024 继续 in-progress；下一唯一活动切片 P02.6 崩溃 journal 与大文本恢复。500 MiB 性能优化目标继续留到 P14。

### 最新进展（2026-10-30，P02.4 编码/BOM/EOL）

- P02.4 已完成并通过完整门禁：Rust/Dart FFI ABI 升至 v9，支持 UTF-8、UTF-16LE/BE、GBK 与 LF/CRLF；保存/重开保留编码、BOM、EOL，编辑缓冲区统一 LF；GBK 不可表示字符会在原子替换前报错。无 BOM UTF-16 可手动选择编码打开，并能在会话恢复、Revert、外部检查中继续按 UTF-16 解码。
- UI 增加状态栏编码/EOL 操作及文件菜单命令；EOL 元数据进入 dirty/savepoint 与有界 undo/redo。测试覆盖 BOM/CRLF FFI 往返、GBK 不可表示内容不覆盖目标、UTF-8 BOM 保存、CRLF 撤销重做与写盘、无 BOM UTF-16 打开/重启恢复、混合 EOL 归一和无末尾换行保留。
- `cargo fmt --check`、`cargo test --workspace`、`cargo clippy --workspace --all-targets -- -D warnings`、`build_core`、`flutter analyze`、完整 Flutter 141 项与 `FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 全通过。详细行为、GitNexus 图谱范围与限制见 `docs/diagnostics/2026-10-30-p02/p02.4-encoding-bom-eol.md`。
- P02 / feat-024 继续 in-progress；当前唯一活动切片转为 P02.5 外部变更、冲突、只读与孤儿文档。Rust + rust-analyzer 500 MiB 数值目标留在 P14 重定标，P02.4 未进行内存调优。

### 历史进展（2026-10-30，P02.1 每文档撤销/重做）

- 已完成 P02.1：撤销/重做状态、输入合并时间和程序化写回闸门改为按文档保存；命令上下文读取当前激活文档的历史。所有打开文档共享 100 条/2,000,000 UTF-16 code unit 历史预算，redo 帧也计入；关闭文档或工作台时释放对应历史。
- 验证通过：`cargo fmt --all -- --check`、`FLUTTER_BIN=/tmp/alula-flutter-serial bash init.sh`（Rust workspace tests、Clippy、build_core、Flutter 132/132）和 `flutter analyze --no-pub`；undo 栈与跨文档 widget 定向测试 20/20 通过。
- `P00.3 REF-07-UNDO-01` 夹具改为验证期望行为：两个文件交错编辑后，各自 undo 恢复本文件文本，redo 恢复本文件编辑。旧 P00 现状记录仅保留为历史证据。完整 impact、GitNexus 和验收边界见 `docs/diagnostics/2026-10-30-p02/p02.1-per-document-undo.md`。
- P02/feat-024 继续 in-progress；下一切片为 P02.2 savepoint、dirty 与 save/revert/save-as 生命周期。500 MiB 指标仍暂停，当前切片只保留历史容量和关闭释放约束。

### 最新进展（2026-10-30，P01.4 事件驱动工作区生命周期）

- P01.4 已完成：workspace watcher 增加 generation 防止旧根回调，attach/detach 串行切换并取消 pending debounce；语法只对打开/编辑/attach 的单文档防抖刷新，不再每 800ms 遍历所有 LSP 文档计算语法；关闭文档、工作区切换和退出时清理对应 timer/语法状态。
- 诊断快照保留轻量 800ms 轮询，但只在至少一个已 attach 的非 untitled LSP 文档时运行；没有此类文档就停止。该轮询只取诊断快照，不解析文档文本。
- `FLUTTER_BIN=/tmp/alula-flutter-serial bash init.sh` 最终退出 0：Rust workspace tests、Clippy、build_core、Flutter 130/130；`flutter analyze --no-pub`、`cargo fmt --check`、watcher/widget 聚焦测试也通过。首次完整运行中的 P00.3 双文档撤销夹具出现一次文档激活时序失败；夹具单项及第二轮完整串行门禁通过。
- GitNexus 与变更范围、未解析跨语言边、测试限制详见 `docs/diagnostics/2026-10-30-p01/p01.4-event-driven-workspace-lifecycle.md`。P01.1–P01.4 全部交付并阶段提交；下一项 P02 / feat-024。

### 最新进展（2026-10-30，P01.3 进程监督与资源状态）

- P01.3 已完成：新增 `editor-process` 统一监督 Rust LSP 与 Dart Git/搜索子进程，提供按需进程树快照、资源压力状态与临界态搜索回收；ABI 两侧同步到 v7，工作台只在工作区打开时每 30 秒采样并显示压力状态。
- 资源回收边界：Critical 转换取消待处理补全并结束 Search 进程树；Git 修改命令不会因压力被打断，编辑/保存路径不依赖压力状态。没有以 500 MiB 占用目标验收或做数值调优，完整压力注入 UI 验收留在 P14 场景矩阵。
- `FLUTTER_BIN=/tmp/alula-flutter-serial bash init.sh` 全部通过：Rust workspace tests、Clippy、`build_core`、Flutter 128/128。格式门、Flutter analyze、桥接/Git/搜索定向测试和进程树/临界回收测试也通过。
- 详细实现、验证与 GitNexus 限制记录：`docs/diagnostics/2026-10-30-p01/p01.3-process-resource-supervision.md`。P01.3 已阶段提交；当前唯一活动切片转为 P01.4 事件驱动工作区生命周期。

### 最新进展（2026-10-29，P01.2 命令与上下文引擎）

- SRV-06 已完成：`CommandService` 统一命令 ID/参数/条件/启用状态/执行结果；菜单、命令面板、键位、编辑器工具栏、面板标签与编辑器焦点链共用分发。Context expression 更新会立刻刷新 UI；`keybindings.json` 支持 `args` / `when`。
- `flutter analyze --no-pub` 零问题；全量 Flutter 测试串行 125/125 通过，widget 用例 15/15 通过。`cargo fmt --all -- --check` 与 `FLUTTER_BIN=/tmp/alula-flutter-serial bash init.sh` 均退出 0，后者完成 Rust tests、Clippy、build_core、Flutter 125/125。一次默认并行全量运行在既有 P00 双文档撤销 fixture 的断言失败，单项与串行复跑通过；详情见 `docs/diagnostics/2026-10-29-p01/p01.2-command-context-engine.md`。
- P01.2 已阶段完成，当前唯一活动切片转为 P01.3 进程监督与资源状态；500 MiB 数值验收继续暂停，架构阶段仍要求资源有界、关闭清理、压力下可编辑/保存。

### 最新进展（2026-10-29，用户调整复刻/优化顺序）

- 调度顺序改为先完成 P00–P13 的 VS Code 整体架构与默认功能复刻，再在 P14 做全功能性能/内存优化，P15 完成最终对照。Rust + rust-analyzer ≤500 MiB 暂停作为验收门；已有占用数据保留作基线，后续重新定标。
- P00 / feat-022 按阶段交付物签收：参考来源/构建差异、贡献项导出、golden/风险夹具和三项风险实验 ADR/证据已登记。真实 DRM/WPE GBM、Microsoft 官方服务身份/许可是 P12/P13/P14 后续风险，不再阻塞 P01。
- P01 / feat-023 继续进行：P01.1 异步请求/取消/版本契约与 P01.2 命令/上下文引擎已完成，当前唯一活动切片为 P01.3 进程监督与资源状态。架构阶段仍要求资源有界、服务按需启停、关闭后回收，并保证压力下可编辑/保存及无数据丢失；不提前做以数值占用达标为目的的优化。
- 启动基线首跑中，P00.3 `REF-07-UNDO-01` 曾因打开第二文件时的编辑时间戳落入 400ms undo coalescing 窗口而失败。测试在第二文件打开后增加 450ms 实时等待以隔离两次编辑；复跑 `bash init.sh --fast` 全通过（Rust workspace tests、build_core、Flutter 122/122），观测仍为双文档撤销串写这一既有夹具结果。
- 提交前 GitNexus `detect-changes --scope all` 覆盖工作树 38 个文件/11 个 symbols，报告 0 个受影响流程、low risk；staged 检查覆盖本次 7 个文件/1 个 AGENTS 文档 symbol、0 个受影响流程、low risk。索引报告既有流程图截断（417 个候选入口中 217 个未排名、130 个 callee 跳过、2 次 walk 达预算），因此 0 流程仅用于本次文档变更风险评估，不代表代码图完整。
- 本次变更文件：`AGENTS.md`、docs/03、docs/04、docs/10、`feature_list.json`、本文件与 `session-handoff.md`。

### 最新进展（2026-10-29，P01.1 异步请求/取消/版本契约）

- 按用户调整的顺序先做整体架构复刻；500 MiB 数值门槛暂时停用，资源有界、版本正确、关闭清理与压力下可编辑/保存仍是硬要求。P01 拆为四个有序切片；P01.1 已完成，当前唯一活动切片为 P01.2 命令与上下文引擎（权威状态见 docs/03 N.1）。
- editor-lsp 增加可轮询/取消的 JSON-RPC 请求句柄。editor-core 增加 async completion start/poll/cancel、32 项全局上限、版本校验；编辑、关闭文档、解除 LSP 挂接和工作区关闭会取消关联请求。ABI 两侧升为 v6；workbench 使用 Future 请求，版本变更或切换文档后的旧结果不更新面板。旧同步 ABI 与 API 保留兼容。
- 新增延迟 fake LSP 集成 fixture `crates/editor-core/tests/p01_async_completion.rs`，覆盖 start 非阻塞、编辑后取消、版本 2 返回、32 项上限及第 33 项背压、取消通知与工作区关闭；既有慢补全 fixture 继续验证同步兼容。
- 门禁全绿：`cargo fmt --all -- --check`、`cargo test --workspace`、`cargo clippy --workspace --all-targets -- -D warnings`、`bash scripts/build_core.sh`、app 下 `flutter analyze --no-pub`、`flutter test --no-pub`（122/122）及 `bash init.sh`。
- 契约与边界记录在 `docs/diagnostics/2026-10-29-p01/p01.1-async-completion-contract.md`。GitNexus staged 检查报 CRITICAL、35 条受影响流程；已展开 workspace shutdown/pending、同步 shutdown、文档 close 与 completion 等主路径，以逐符号 impact、源码调用点及全套 fixture/gates 核验，不用 riskSharedAxes 抵消。完整图谱仍截断（231 个候选入口未排名、135 个 callee 跳过、2 次 walk 达预算），因此保留风险记录而不宣称图谱完整。P01.1 已独立阶段提交；下一项为 P01.2 命令/context 影响分析。

### 最新进展（2026-10-29，第七十八轮，固定版 Code-OSS 30 分钟脚本编辑对照）

- 固定 Code-OSS 1.145.0-dev commit 4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e + rust-analyzer 0.3.3089/server 1.97.1，在隔离 profile/扩展/shared-data 与 rust-mini 副本上完成 1800.556 秒脚本编辑对照。临时 helper extension 用 VS Code TextEditor API 每 12 秒追加并保存一个 Rust 注释：150/150 次保存均读盘验证，最终标记齐全，源 fixture SHA-256 未变；RA 可见。
- 采集 1484 个进程树样本、首末跨度 1798.990 秒、中位间隔 1.197 秒。Private Bytes 峰值/尾段最后 40% 上中位/末值为 2223.14/1774.34/1788.38 MiB，末 Working Set 1853.30 MiB。尾段进程组中位 Private Bytes：Code-OSS 1327.12 MiB，rust-analyzer 431.38 MiB；统计包含临时 helper extension 开销。一次启动焦点恢复后无重复，关闭+30 秒所有观察 PID 退出，临时目录清理。
- 30 秒预检完成 6/6 次保存。首次纯窗口 API 恢复前台受 Windows 限制、未开始采样；改用短暂 Alt 授权恢复后预检和正式运行通过。该脚本编辑不是键盘延迟或 Alula 编辑体验验收；仍高于 500 MiB 产品目标，真实 DRM/WPE GBM、官方服务身份/许可与完整 docs/04 矩阵未完成。P00.4 仍 blocked/in-progress，P01 不启动。
- 证据：docs/diagnostics/2026-10-28-p00/p00.4-windows-code-oss-rust-lsp-edit-30m-20261029-181513092.json/.md、p00.4-windows-code-oss-rust-lsp-edit-30m.ps1；预检报告 p00.4-windows-code-oss-rust-lsp-edit-preflight-20261029-181116397.json/.md。
- bash init.sh、cargo fmt --check、flutter analyze 全部退出 0；Rust tests、Clippy、build_core、Flutter 122 项测试通过。GitNexus analyze/status 刷新完成；detect-changes --scope all 覆盖当前 43 个变更文件、20 个 symbols、0 个受影响流程、low 风险；范围包含工作树既有改动，本轮只提交限定证据文件和状态记录。

### 最新进展（2026-10-29，第七十七轮，Windows VS Code 同服务 idle 复跑 3）

- WSL 到 Windows PowerShell 的互操作已恢复。按用户授权，用新隔离 profile、rust-analyzer 0.3.3089 扩展副本、同服务 server 1.97.1 与 rust-mini fixture 完成 Microsoft VS Code 1.142.0 Stable idle 复跑：600 点、实际 858 秒、采样跨度 856.532 秒、中位间隔 1.422 秒；Private Bytes 峰值/尾段稳定/末值 1728.71/1431.09/1423.68 MiB，末 Working Set 1648.97 MiB。
- RA 在进程树可见。启动时焦点恢复一次；关闭+30 秒所有记录 PID 退出，profile、扩展副本和 shared-data 已清理。该样本只补充 idle 对照，不能替代固定 Code-OSS 1.145.0-dev、30 分钟编辑或 docs/04 全矩阵。
- 五轮 VS Code 同服务 idle 稳定值为 1267.18/1324.33/1298.38/1351.11/1431.09 MiB，中位数 1324.33 MiB；单轮间有明显差异。P00.4 保持 blocked/in-progress，P01 不启动。报告：`docs/diagnostics/2026-10-28-p00/p00.4-windows-vscode-rust-lsp-idle-rerun3-20261029-172235485.{json,md}`；日志与 runner 同目录。
- 第七十八轮继续完成了这组提交前门禁与 GitNexus 变更分析，结果见上文；其余既有未提交改动不纳入该轮提交。

### 最新进展（2026-10-29，第七十六轮，固定版 Code-OSS Rust+RA idle 对照完成）

- 复现并定位 Code-OSS 无 renderer 的根因：旧生成的 NLS-indexed `out/mainImpl.js` 与开发启动器 `VSCODE_DEV=1` 不兼容，主进程抛出 `NLS MISSING: 140`。Windows Node 24.22.1 重跑标准 dev transpile 后，30 秒隔离 smoke 在 6 秒内看到 renderer。
- 用户授权的固定 Code-OSS 1.145.0-dev / Electron 43.8.3 + rust-analyzer extension 0.3.3089 / server 1.97.1 idle 对照完成：600 个样本，实际跨度 888.565 秒（中位间隔 1.472 秒）；Private Bytes 峰值/尾段稳定/末值 2346.86/1702.66/1705.49 MiB，末 Working Set 1899.62 MiB。RA 在进程树中，焦点未变，关闭+30秒 PID 全退，隔离目录已清理。
- 报告和原始数据：`docs/diagnostics/2026-10-28-p00/p00.4-windows-code-oss-rust-lsp-idle-20261029-160631502.{json,md,log}`；旧失败诊断已补根因和修复记录。
- 此为 idle 参考，不能替代 Alula 的 30 分钟编辑或 docs/04 完整矩阵。Alula run3 稳态仍超 500 MiB；真实 DRM/WPE GBM 与 Microsoft 官方服务身份/许可未解决，故 P00.4/feat-022 保持 blocked/in-progress，P01 不启动。
- 提交前验证：`bash init.sh` 通过 Rust workspace tests、Clippy、`build_core` 和 Flutter 122 项测试；`cargo fmt --check` 与 `flutter analyze` 也通过（No issues found）。
- 阶段证据提交 `b6dd5f4` 已推送到 `origin/codex/vscode-parity-p00`。


### 最新进展（2026-10-29，第七十四轮，Windows LRU 内存筛选）

- 为评估 RA 缓存上限，完成 capacity 128/32/16 的三个 120 秒隔离筛选，并对 capacity 16 完成 1800 秒、150/150 次保存长测。配置均被 RA 读取且无校验错误；四轮采样关闭+30秒进程全退，长测前台恢复成功。
- capacity 16 短筛选稳定 593.06 MiB；长测峰值/稳定/末值为 858.18/659.96/236.84 MiB，stable 比既有默认配置 30 分钟 run3 的 657.93 MiB 高 2.03 MiB，仍超 500 MiB 目标 159.96 MiB。短时降幅未在长负载复现，不调整产品默认值。
- 详情与四轮原始文件：`docs/diagnostics/2026-10-28-p00/p00.4-windows-alula-rust-lsp-lru-capacity-screen-20261029.md`。P00.4 继续 blocked/in-progress；P01 不启动。


指标口径修正（2026-10-29）：同服务 VS Code idle 的稳定值按 `tools/mem-probe::summarize` 算法：取时间顺序最后 240 个样本，对这些值排序并取上中位数。四轮稳定值为 1267.18、1324.33、1298.38、1351.11 MiB，中位数 1311.36 MiB；新增第四轮尾段起始 t=436.187 s。原始采样均保留。

用户目标变更为：按现有 **Flutter + Rust** 栈，对固定版本VSCode默认无需用户安装扩展的
全部非外接AI功能与界面做1:1复刻。计划已完成，P00.1已完成，P00总包继续执行，**产品完整复刻未实施**。
当前唯一状态/DoD见docs/03新主线；计划在docs/10、逐项功能族在docs/11。
旧原型可复用，但done不继承为新等价验收；未完成旧项保留证据并退回not-started/legacy。
P00.1 固定 SHA 源码/发行物与构建路径、P00.2 原子贡献/运行时注册项导出器、P00.3 Golden 基线与现状故障夹具均已完成；2026-10-28 Windows Git Bash 复跑的四项 P00.3 命令与完整门禁全部通过。P00.4 三项实验均有 ADR 与证据：编辑器 Windows 探针完成；Web 有 Windows Flutter/WebView2（stable 6.1.5 原始结果与 beta 6.2.0 兼容性复跑）、Linux WebKitGTK 原生 GTK，以及 Flutter/WPE 2.52.6 源码构建后的 Xvfb MHTML/截图/销毁回放；基线回放依赖隔离容器关闭 WebKit sandbox 与 GBM；后续在 Docker `SYS_ADMIN` + `seccomp=unconfined`、UID 1000 下运行，sandbox-disable 变量保持 unset，采样含 bwrap/WPEWebProcess，原始无等待首帧 PNG 为全透明缓冲；插件截图 API 只复制当前像素缓冲、不等 WPE 帧回调。隔离探针现于 DOM 查询前轮询页面标题蓝色像素，三次默认 sandbox 冷启动均取得初始页与 MHTML 截图，最终版本一次重试后通过。此为探针级时序处理，不提供产品层帧同步保证；本地回放关闭 GBM，后续 CI 虽将 GBM-disable 变量 unset 但使用 Xvfb/software GL，硬件 GBM 仍未验证。Debian sid WPE 2.54.2 设置 API 不兼容和 Trixie 2.48.3 FDO WebKit API 缺失仍是发行包阻塞；Linux CDP 不支持；WPE 2.52.6 Remote Web Inspector HTTP target discovery/Main.html (HTTP 200) 与 WPE Inspector protocol command session 已验证；经 Target.sendMessageToTarget 调用 Runtime.enable/Runtime.evaluate 并返回页面 title/marker，Linux CDP 仍不支持；WSLg 宿主在 `GALLIUM_DRIVER=d3d12` 下成功创建 D3D12 EGL/GLES context；临时 Debian GBM probe 因缺 DRI driver 返回 null，不能推断 WPE GBM。随后 WPE 2.52.6 快照容器映射 WSLg 设备、GBM enabled 且 software GL unset 时，Flutter EGL context 失败、WPEWebProcess crash、90 秒内未到 initial-loaded；WSLg X11 :0 与 Wayland socket 的容器 EGL 检查都返回 EGL_NOT_INITIALIZED；Wayland socket 可连接但无 GLES2 config；直接 WPE 镜像 GBM probe 打开 render node 后 `gbm_create_device` 返回 null。记录在 `p00.4-linux-wpe-wslg-d3d12-run/` 与 `p00.4-wslg-egl-evidence.json`；这属于当前环境集成失败，WPE GBM 仍未验证。macOS WKWebView Web Archive 已由 macOS 15 runner 验证保存与同一视图重载（693 bytes，title/marker 正确，archiveParsed=true）；run 40647161201 又通过 Safari Web Inspector 页面级附着，截图可见目标 DOM。docs/04 产品内存仍未验收。官方服务实验发现 Marketplace 与 Code-OSS fork 的明确政策阻塞。P00.4 标记 blocked；feat-022/P00 仍 in-progress。2026-10-28 三轮 WPE 自动生命周期采样与三轮无截图 F5 复跑显示销毁+30s仍有残留，中位数见第三十一轮；这些探针样本不满足 docs/04 DoD。Heaptrack 单轮插桩峰值路径见第三十二轮。第三十三轮以 UID 1000 未插桩 smaps 复测得到 +40.9 MiB private/+43.2 MiB PSS；父进程 `[heap]`、WPE WebKit 文件映射与匿名映射驻留增加，但仍无法判断 live object、分配器保留或具体 owner，不能据此判定泄漏。P00.4 继续 blocked；同一 WPE 探针10轮创建/销毁后，第10轮 destroy+30s 比初始高81.2 MiB private/83.6 MiB PSS，匿名映射持续增加且有回落，不能证明泄漏或 owner；P01仍受P00依赖约束。Windows Rust+RA 三轮 10 分钟 idle 尾部稳定态为 589.09/589.27/589.09 MiB，中位数 589.09 MiB，较 500 MiB 目标高 89.09 MiB；未观察到 idle 增长或预算恢复。三轮关闭+30秒均未见残留 PID。用户确认暂无真实 DRM Linux 主机或获授权的 Microsoft 官方客户端身份；Windows Alula Rust+RA 30分钟编辑脚本的30秒预检保存6次编辑，稳定 Private Bytes 为645.64 MiB；当时关闭+30秒 PID 已退出，但 stderr 报 `client exited without proper shutdown sequence`；第五十九轮已修复 Windows 原生 close 路径，真实 rust-analyzer 30 秒冒烟与完整 30 分钟复测 stderr 均不再出现该错误。此前三次启动编辑因前台切换中断（约291秒、171秒、732.329秒），未形成完整样本。之后 Windows Rust+RA 的 run1/2/3 三轮30分钟脚本化编辑均完成，每轮150次保存、1,800秒、1,808个一秒内存样本；稳定 Private Bytes 为676.20/672.36/660.81 MiB，中位数672.36 MiB，超过500 MiB预算172.36 MiB。三轮关闭+30秒后记录进程均退出，但 rust-analyzer 均报告非优雅关闭。run3正式完成前另两次重试分别在1654.929秒/137次和250.845秒/20次保存校验失败，均不计样本。P00.4 仍 blocked。同服务 VS Code 1.142.0 Stable + 相同 rust-analyzer 1.97.1 的隔离 idle 对照已完成四轮：稳定 Private Bytes 为 1267.18/1324.33/1298.38/1351.11 MiB，中位数 1311.36 MiB；最近两轮关闭+30秒进程全退，均发生一次启动焦点恢复后继续采样。版本不匹配固定 Code-OSS 1.145.0-dev，只作补充证据。VS Code 1.142.0 的隔离 profile/扩展副本经 PowerShell 最小化和 WSH `SW_SHOWMINNOACTIVE` 两种方式启动时都切换了前台；两次守卫均恢复原窗口并终止隔离实例，未采集内存数据；临时数据已清除。

### 最新进展（2026-10-29，第七十三轮，恢复 WSL 并完成 VS Code idle 对照）

- WSL interop 与路由检查已恢复；GitNexus 索引重建并显示 up-to-date。索引有 entry-point/callee/walk budget 截断，不能把空调用集合当成全量无影响结论。本轮 `bash init.sh --fast` 通过 Rust workspace tests、`build_core` 与 Flutter 122 项测试。
- 完成用户授权的隔离 Windows VS Code 同服务 idle 复跑：Microsoft VS Code 1.142.0 Stable + rust-analyzer extension 0.3.3089/server 1.97.1；独立 user-data、扩展和 shared-data，telemetry/自动更新关闭、未登录或 Sync。600 点覆盖 729.671 秒；Private Bytes 峰值/尾段稳定/末值 1630.83/1351.11/1343.63 MiB，末 Working Set 1556.62 MiB。RA 在树中；一次启动焦点恢复成功；13 个记录 PID 在关闭+30 秒全部退出，隔离目录已清理。
- 四轮 VS Code idle 稳定值为 1267.18/1324.33/1298.38/1351.11 MiB，中位数 1311.36 MiB。VS Code 版本不匹配固定 Code-OSS 1.145.0-dev，本轮也不是编辑场景。Windows Alula Rust+RA 30 分钟稳定态仍高于 500 MiB；真实 DRM/WPE GBM、Microsoft 官方服务身份/许可与完整 docs/04 产品/平台矩阵仍未完成。P00.4 继续 blocked、feat-022 保持 in-progress，P01 不启动。
- 报告：`docs/diagnostics/2026-10-28-p00/p00.4-windows-vscode-rust-lsp-idle-repeat2-20261029-024524.{json,md}`；运行日志：`p00.4-windows-vscode-rust-lsp-idle-20261029-134127345.log`；复跑脚本：`p00.4-vscode-rust-lsp-idle-repeat2-20261029-024524.ps1`。

### 最新进展（2026-10-29，第七十二轮，恢复后第二次复核）

- 再次确认 WSL interop 未恢复，旧 GitNexus 与 route-netlink D 状态进程仍在；直接启动 `cmd.exe /c echo WSL_TO_WINDOWS_OK` 仍返回 `UtilAcceptVsock:281: accept4 failed 110`。不启动新的 VS Code 或 GitNexus 进程。
- 已复核隔离脚本、`Code.exe`、user-data、扩展副本与 shared-data 目录均还在，无本轮采样输出；WSL 重启后可直接续跑。记录追加在 `docs/diagnostics/2026-10-29-p00/p00.4-windows-vscode-rust-lsp-idle-rerun-blocked-20261029.md`。P00.4 仍 blocked/in-progress，未提交。

### 最新进展（2026-10-29，第七十一轮，恢复后复核）

- 当前 goal 恢复后重新核对，WSL 未重启：interop/distro 环境变量仍为空；之前 GitNexus 和 route-netlink 进程保持 D 状态。一次安全的 `ip route show` 重试仍挂起，随后只终止 timeout 包装进程，D 状态的内核等待进程仍在。
- 从独立 Node REPL 尝试启动 Windows PowerShell，也返回 `UtilAcceptVsock:281: accept4 failed 110`。没有 Code.exe、焦点变化或内存样本；不继续制造 route-netlink/GitNexus 等待进程。证据补入 `docs/diagnostics/2026-10-29-p00/p00.4-windows-vscode-rust-lsp-idle-rerun-blocked-20261029.md`。
- 需要先在 Windows 宿主终止并重启当前 WSL 发行版；恢复后检查 route/GitNexus，继续已授权的隔离采样。P00.4 保持 blocked，feat-022 in-progress，P01 不启动；不提交，因为 GitNexus pre-commit 检查仍不可用。

### 最新进展（2026-10-29，第七十轮）

- 用户授权重跑隔离 VS Code + 相同 rust-analyzer 1.97.1 的 10 分钟 idle 对照。执行前确认 Linux 基线：`init.sh --fast` 中 Rust workspace tests、`build_core` 与 Flutter 122 项全部通过。
- Windows PowerShell 从 WSL 启动失败：`UtilAcceptVsock:281: accept4 failed 110`；显式设置两个现有 WSL interop socket 也失败。本轮没有启动 Code.exe、没有窗口焦点变化、没有内存样本。隔离 profile/扩展/shared-data 和 timestamped runner 已准备，详见 `docs/diagnostics/2026-10-29-p00/p00.4-windows-vscode-rust-lsp-idle-rerun-blocked-20261029.md`。
- WSL `ip route show` 与 GitNexus `status/analyze` 均进入内核 D 状态（route-netlink dump），无法由信号结束。`dmesg` 显示 `kworker/0:1` 在 `hv_pri_chan vmbus_add_channel_work` 阻塞超 483 秒，多个请求等待其 mutex；需宿主侧终止/重启当前 WSL 发行版。GitNexus 新鲜度无法确认，本轮不提交。恢复 WSL 后先检查 `ip route show` 和 GitNexus，再运行隔离 runner。P00/feat-022 继续 in-progress，P00.4 blocked，P01 不开始。

### 最新进展（2026-10-29，第六十八轮）

- 按用户授权，再次运行隔离 Windows VS Code 1.142.0 + rust-analyzer extension 0.3.3089 / server 1.97.1 idle 对照。独立 profile、扩展副本、shared-data 目录；未登录账号，遥测/自动更新关闭。600 个进程树样本覆盖 762.063 秒，Private Bytes 峰值/时间尾段40%上中位/末值为 1689.98/1298.38/1306.09 MiB，末 Working Set 1545.98 MiB；尾段起点 t=451.293 秒。RA 进程可见，启动焦点恢复一次，13 个记录 PID 关闭+30秒全退。三轮稳定值 1267.18/1324.33/1298.38 MiB，中位数 1298.38 MiB。固定参考仍是 Code-OSS 1.145.0-dev，此 1.142.0 Stable idle 样本只作补充对照。
- 做了隔离的 rust-analyzer `cachePriming.enable=false` 120 秒烟测；RA 日志确认项目配置已处理且无配置错误。对齐前 120 个活动样本后，稳定值 634.10 MiB 对 638.12 MiB，峰值 747.17 MiB 对 642.84 MiB；稳定差异约 4 MiB，启动阶段峰值更高约 104 MiB，证据不足以采用或推广此配置。没有改产品代码。报告：`docs/diagnostics/2026-10-28-p00/p00.4-windows-alula-rust-lsp-cachepriming-off-20261029-091012539.md`。
- P00.4/feat-022 仍 blocked/in-progress：Windows Alula Rust+RA 稳态仍超 500 MiB，且真实 DRM/WPE GBM、官方服务身份/许可和完整跨平台内存矩阵未完成。新对照不覆盖编辑负载或固定 Code-OSS 版本，P01 不启动。数据与脚本：`docs/diagnostics/2026-10-28-p00/p00.4-windows-vscode-rust-lsp-idle-repeat-20261029-011501.{json,md,ps1}`。

### 最新进展（2026-10-29，第六十六轮）

- 按启动守则复跑 `PATH=/home/vegetable/.cargo/bin:/home/vegetable/develop/flutter/bin:$PATH PUB_CACHE=/mnt/c/Users/Vegetable/AppData/Local/Pub/Cache bash init.sh --fast`：Rust workspace tests、`build_core` 和 Flutter 122 项全部通过。原临时 WSL Pub Cache 已不存在；使用已有 Windows Pub Cache 的包离线运行 `flutter pub get --offline --enforce-lockfile` 成功，tracked pubspec/lock 未因恢复而改动。
- 从 Windows Alula Rust+RA 第六十五轮的既有 activity JSON 计算进程明细：尾部13个完整快照的主 rust-analyzer 中位数425.05 MiB、Alula 226.11 MiB、launcher 3.21 MiB、proc-macro 2.86 MiB；同时间戳树合计中位数657.38 MiB，和逐秒稳定值657.93 MiB相符。500 MiB门仍未通过；若服务器不变，Alula只剩约68.88 MiB预算。该推导不作为无法优化的结论，也不改变预算或关闭语言服务。报告：`docs/diagnostics/2026-10-28-p00/p00.4-windows-alula-rust-lsp-edit-30m-run3-20261029-065714888-process-breakdown.md`。
- 下一步在保持 rust-analyzer 能力、编辑/保存可靠性与固定功能范围的前提下查找可测的内存优化点；真实 DRM/WPE GBM、官方服务身份/许可及完整 docs/04 跨平台矩阵仍未完成。P00.4 blocked，feat-022 in-progress，P01 不启动。

### 最新进展（2026-10-29，第六十五轮）

用户要求完整重试前台流程后，Windows Alula Rust+RA 编辑样本完成 1800.015 秒、150/150 次保存、1815 个采样；Private Bytes 峰值/稳定/最终 841.89/657.93/233.85 MiB，marker/hash 通过，关闭+30秒 6 个 PID 全退，隔离目录清理且原前台恢复。按授权完成的同服务 VS Code 1.142.0 idle 对照和 WSLg/Xvfb 主应用 Rust+RA 10 分钟 idle 单轮也已登记；VS Code 稳定 Private Bytes 1267.18 MiB，WSL memory.current/PSS 峰值 803.91/889.30 MiB、OOM=0。Windows 稳态超预算，VS Code 版本不匹配 pinned Code-OSS，WSL 仅软件渲染单轮；真实 DRM/WPE GBM、官方服务身份/许可及完整 docs/04 矩阵仍阻塞。P00.4 blocked，feat-022 in-progress，P01 不开始。证据索引见 docs/03 与下方第六十五轮。

2026-10-28 WSLg GBM follow-up：`libgbm-dev` 已安装，普通 uid 1000 可在 WSLg faux DRM 的 `card0` 分配/导出 GBM dma-buf；GBM EGL 无 GLES2 pbuffer config，surfaceless context 使用 llvmpipe 软件渲染。未运行 WPE，不满足硬件 GBM 验收；完整数据在 `docs/diagnostics/2026-10-28-p00/wslg-gbm-egl-evidence.json`。WSL Rust fmt/tests/clippy/release build 复验全通过；现已在 WSL ext4 安装 Flutter stable 3.47.8/Dart 3.13.7，离线 pub 依赖解析成功，WSL 的 cargo fmt、完整 bash init.sh、flutter analyze 与 flutter test 均通过。另已安装 clang、CMake、Ninja、pkg-config、GTK、libstdc++-12-dev、Epoxy、libsecret、GBM 开发依赖，`flutter doctor -v` 确认 Linux desktop toolchain 可用；Flutter bin 已加入 Bash PATH。原生 runner 证据见 `docs/diagnostics/2026-10-28-p00/wsl-flutter-validation.md`。

## 今日会话（2026-10-29 第六十三轮）：恢复前台验收并完成 WSL cgroup 探索

- 用户报告前台进程误关闭后，已重新完整执行 Windows 隔离 HOME/`rust-mini`/Release Rust+RA 编辑流程：1800.011 秒、150/150 次保存、1817 个一秒样本；Private Bytes 峰值/稳定/最终值 846.68/661.44/233.00 MiB。稳定值仍高于 500 MiB 目标 161.44 MiB；4 个观察 PID 关闭+30 秒后均退出，临时数据清除、原前台恢复。报告：`docs/diagnostics/2026-10-28-p00/p00.4-windows-alula-rust-lsp-edit-30m-run3-20261029-043806492.{json,md}`、`-activity.json`、`-probe.stderr.log`。
- 从 WSL 中断点恢复，`bash init.sh --fast` 退出 0（Rust tests、core build、Flutter 122 项）。安装 Xvfb/xdotool/netpbm 并在隔离 fixture 下完成 Linux 主应用 cgroup 交互探索：512 MiB 无 LSP 单轮保存通过；512 MiB 含真实 Rust Analyzer 被 OOM killer 终止；1 GiB 含 Rust Analyzer 单轮保存通过，采样峰值 903,749,632 bytes，OOM=0。
- 1 GiB 与 512 MiB 无 LSP 成功关闭返回 0，但仍有 Flutter `FlutterEngineRemoveView returned kInvalidArguments` warning。各场景仅单轮，不满足 docs/04 的完整多档重复及长时进程树矩阵；真实 DRM/WPE GBM 与官方服务授权仍阻塞。P00.4 保持 blocked，P01 不启动。完整限制与原始证据见 `docs/diagnostics/2026-10-29-p00/p00.4-wsl-linux-cgroup-interaction.md`。
- 随后完成 cgroup v2 重复矩阵：Xvfb、Linux Release 主应用和子服务同处 scope，swap=0；64/128/256/512/1024 MiB、no-RA/RA 每档 3 次，no-RA 256 MiB 因 1 次 marker 校验失败追加第 4 次，保留原始失败。31 次中 no-RA 256/512/1024 MiB 保存并关闭为 3/4、3/3、3/3；RA 1 GiB 3/3 成功，RA 64–512 MiB 均 3/3 OOM。旧单轮的 Xvfb 实际在 scope 外，已更正交互报告。该短时 WSLg/Xvfb 软件渲染矩阵仍不等于 docs/04 长时产品验收，P00.4 blocked、P01 不启动。证据：`docs/diagnostics/2026-10-29-p00/p00.4-wsl-main-app-cgroup-matrix.md` 与同名 JSON。
- 追加 1 GiB RA cgroup 长时编辑：1800.000 秒、150/150 次磁盘保存、1 秒采样 1838 个；峰值 `memory.current` 837.59 MiB，scope PSS 924.75 MiB，OOM=0。产品进程树尾部 10 分钟 PSS 中位数 870.53 MiB，比 500 MiB 目标高 370.53 MiB；前后 10 分钟中位数上升约 13 MiB。关闭+30.002 秒 Alula 退出码 0、无 RA/proc-macro；仍有 watcher 与 FlutterEngineRemoveView 告警。该 WSLg/Xvfb/software-GL 单轮不覆盖 10 分钟 idle、模型负载或 VS Code 对照。证据：`docs/diagnostics/2026-10-29-p00/p00.4-wsl-rust-ra-30m-cgroup-1024-20261028-223917.md` 与同名 JSON。
- 提交 `e0256b2` 已按既有授权推送，GitHub CI run `40772304233` 全绿：Harness、Ubuntu/Windows Rust fmt/Clippy/tests，Flutter analyze 与 122 项测试通过。
- 按会话收尾要求再次运行本机完整 `PATH=/home/vegetable/.cargo/bin:/home/vegetable/develop/flutter/bin:$PATH PUB_CACHE=/tmp/alula-pub-cache bash init.sh`，退出 0：workspace tests、Clippy、build_core 和 Flutter 122 项通过；超大 recovery fixture 2:36。

## 今日会话（2026-10-29 第六十二轮）：Windows 前台 Rust+RA 编辑验收复跑

- WSL `PATH=/home/vegetable/.cargo/bin:/home/vegetable/develop/flutter/bin:$PATH PUB_CACHE=/tmp/alula-pub-cache bash init.sh --fast` 从中断点恢复并退出 0：Rust workspace tests、`build_core` 与 Flutter 122 项测试均通过。
- 按用户要求从隔离 HOME/`rust-mini` fixture 到退出清理重跑 Windows Release 前台编辑流程。1800.011 秒、150/150 次保存、1817 个一秒 mem-probe 样本；Private Bytes 峰值/稳定/最终值 846.68/661.44/233.00 MiB。稳定值比 500 MiB 目标高 161.44 MiB，不能据此关闭内存门。
- Marker/hash 校验通过；关闭+30 秒后 4 个观察 PID 均退出，临时 HOME/fixture 删除且原前台恢复。stderr 有两条 watcher-path 告警，没有 `client exited without proper shutdown sequence`。这是额外 follow-up，不并入原三轮中位数。
- P00.4 仍 blocked，P01 不启动；主应用 UI/cgroup 限额交互、完整 docs/04 矩阵、真实 DRM/WPE GBM、官方服务身份/许可和 VS Code 对照仍缺证据。报告：`docs/diagnostics/2026-10-28-p00/p00.4-windows-alula-rust-lsp-edit-30m-run3-20261029-043806492.{json,md}`、`-activity.json`、`-probe.stderr.log`。

## 今日会话（2026-10-29 第六十一轮）：WSL 主应用 Linux runner

- 为 P00.4 主应用验证新增并纳入源码控制 `app/linux/` Flutter runner；Linux release bundle 将 `libalula_core.so` 放到可执行文件旁。修正 `build_core.sh` 根据 Rust host triple 选择库，避免共享 WSL/Windows 工作树时把旧 DLL 复制给 Linux；WSL 与 Windows Git Bash 两端复制验证通过。
- `flutter pub get --offline --enforce-lockfile`、`flutter build linux --release --no-pub` 成功；bundle 含正确 ELF Rust 核心。`flutter test --no-pub test/core_sync_test.dart` 的 6 项真实 FFI 测试通过。`cargo fmt --check`、workspace Clippy、`flutter analyze --no-pub` 与修正后的 `bash init.sh --fast` 均通过，Flutter 122 项全绿。
- 主应用 Linux 目前只验证了 Release build 与 FFI；隔离桌面 UI smoke、docs/04 产品内存矩阵/cgroup 限额交互尚未通过。WSLg 软件渲染不能替代 DRM/WPE GBM/DMABUF。P00.4 保持 blocked，P01 不启动。证据：`docs/diagnostics/2026-10-29-p00/p00.4-wsl-linux-main-runner.md`。

## 今日会话（2026-10-29 第六十轮）：WSL 快速门禁与跨平台 CI 复验

- 当前分支 `5e6e0ce` 已按既有授权推送。远端 CI run `40758401730` 全绿：Windows/Ubuntu Rust fmt、Clippy、workspace tests，Flutter analyze/122 项 tests 与 harness 校验通过；Flutter job 用时 6m12s。macOS Web Engine Probe `40758401692` 与 Linux WPE Web Engine Probe `40758401773` 的 analyze/test/build/replay jobs 也全绿。
- WSL 重跑 `PATH=/home/vegetable/.cargo/bin:/home/vegetable/develop/flutter/bin:$PATH PUB_CACHE=/tmp/alula-pub-cache bash init.sh --fast` 退出 0，包含 Rust workspace tests、build_core 与 Flutter 122 项默认并行测试。此前并行 Undo fixture 单次失败后，本次并行全套、隔离 fixture 与此前串行全套均通过；根因未定位。fixture 输出仍刻画预期的当前 Undo/recovery 行为，不代表这些已知产品缺口已修复。
- CI 只验证本次已提交的关闭路径代码与独立 Web Engine probes。macOS/Linux probe 不是主应用跨平台 build；Linux runner 使用 Xvfb/software GL，不验证真实 DRM GBM/DMABUF。P00.4 的内存、服务身份/许可与对照门未解除，P01 不启动。证据：`docs/diagnostics/2026-10-29-p00/p00.4-cross-platform-validation-followup-20261029.md`。

## 今日会话（2026-10-29 第五十九轮）：Windows 原生关闭路径与真实 LSP 重跑

- 前一轮 post-fix 30 秒/30 分钟 Rust+RA 运行仍有 `client exited without proper shutdown sequence`。源码追踪确认 `window_manager` 0.5.2 的 Windows `WM_CLOSE` 在默认 `preventClose=false` 时不会等待 Flutter `dispose()`；fake-server 测试没有覆盖原生窗口关闭边界。
- 主入口现启用 `setPreventClose(true)`；标题栏实现 `onWindowClose`，在销毁窗口前调用 `_shutdownLspWorkspace`。Flutter `dispose()` 仍调用同一 helper 作为回退路径。
- Windows `flutter analyze --no-pub`、`flutter test --no-pub`（122 项）及 `flutter build windows --release --no-pub` 均通过。30 秒真实 rust-analyzer 冒烟的 stderr 不再包含非优雅 shutdown 错误；两条 watcher-path 警告仍出现。
- WSL 用显式 Cargo/Flutter PATH 与 `PUB_CACHE=/tmp/alula-pub-cache` 恢复本地 package config；Rust workspace tests 和 `build_core` 通过。`bash init.sh --fast` 的并行 Flutter suite 有一次 `REF-07-UNDO-01` 文本落错文件；该 fixture 单独复跑和整套 `flutter test --concurrency=1`（122 项）均通过。并行失败根因未定位，未修改该未暂存编辑器功能。
- 新的完整 1800.011 秒运行保存 150/150 次编辑，采集 1815 个一秒样本，峰值/稳定/最终 Private Bytes 798.17/657.82/232.52 MiB；稳定值仍比 500 MiB 目标高 157.82 MiB。6 个观察 PID 关闭+30秒退出，marker/hash 通过，临时 HOME/fixture 清除，前台恢复。详细原始证据见 `docs/diagnostics/2026-10-28-p00/p00.4-windows-alula-rust-lsp-edit-30m-run3-20261029-030127104.*` 和 `...030253128.*`。
- P00.4 仍 blocked；缺口包括完整产品内存门、真实 DRM/WPE GBM、Microsoft 官方身份/许可和同服务 VS Code 对照。未启动 P01。GitNexus impact 显示 `WorkbenchPage` 与 `AlulaTitleBar` 均为 LOW，dispose 为 UNKNOWN（5 个接收者类型调用未解析）；已将原生事件边界列为图谱限制。

## 今日会话（2026-10-29 第五十八轮）：LSP 工作区优雅关闭与门禁复验

- 新增 ABI v5 工作区 LSP shutdown FFI/Dart 包装；tab close 发 didClose 但保留共享服务，workbench dispose 通知全部附着文档、等待 shutdown response 后发送 exit 并有界回收进程。Fake LSP trace 验证完整消息顺序与进程退出。
- `cargo fmt --check`、`cargo test --workspace`、Clippy、`build_core`、`flutter analyze --no-pub` 与完整 `bash init.sh` 全通过；Flutter 122 项全绿。
- 跟进发现工作区原有未提交 Ctrl+Click 监听会在 pointer-down 时同步 rebuild 并夺走 P00.3 Undo fixture 焦点；验证时改为帧后处理后 fixture 与完整门禁复绿。该 workbench hunk 与用户的其他既存修改保持未暂存，不纳入本次提交。
- 当前 fake-server 通过尚不等于真实 Windows rust-analyzer 复验；既有 Rust+RA 稳态内存 661.77 MiB，仍高于 500 MiB。真实 DRM WPE GBM、官方服务身份/许可、同服务 VS Code 与完整产品跨平台门仍阻塞，P00.4 继续 blocked、P01 不启动。
- GitNexus staged detect-changes 为 HIGH、9 条受影响流程；fresh graph 仍有 201/401 entry candidates 未排名、123 个 callees 跳过、2 次 walk 到预算。已在证据文件列出具体 flow 与文本搜索补核，不能把图谱当作完整影响证明。
- 详细记录：`docs/diagnostics/2026-10-29-p00/p00.4-lsp-graceful-shutdown.md`。

## 今日会话（2026-10-29 第五十七轮）：前台意外关闭后的完整重跑

- 按用户要求从隔离 HOME/fixture 启动到关闭清理，再完整重跑 Windows Release Rust+RA 编辑态流程；编辑 1800.015 秒，150/150 次保存成功，mem-probe 记录 1808 个一秒样本。Private Bytes 峰值/稳定/最终值为 683.19/661.77/665.47 MiB，稳定值仍超 500 MiB 目标 161.77 MiB。
- 32 个进程树快照、128 条 PID 记录；最后 40% 的主 rust-analyzer、Alula、launcher、proc-macro server Private Bytes 中位数为 429.00/226.94/3.05/2.88 MiB。marker 与 SHA-256 校验通过；关闭+30 秒 4 个观察 PID 均退出，临时 HOME/fixture 已清理，前台已恢复。两条 watcher-path 告警与非优雅 LSP shutdown 警告仍存在。
- 前一轮 VS Code 版本预检中，`Code.exe --version` 意外启动默认 profile 并初始化应用共享存储；已停止观察到的进程树，没有采样，也未检查或回滚共享存储。后续对照仍需独立前台授权，隔离启动参数正在加强。
- P00.4 仍 blocked；同服务 VS Code 对照、真实 DRM/WPE GBM、Microsoft 官方身份/许可和完整产品跨平台内存门未完成；P01 不启动。无 app/ 或 crates/ 产品代码改动。
- 证据：`docs/diagnostics/2026-10-28-p00/p00.4-windows-alula-rust-lsp-edit-30m-run2-20261029-011542390.json`、`-activity.json`、`.md`、`-probe.stderr.log`、`p00.4-windows-alula-rust-lsp-summary.md`。

## 今日会话（2026-10-29 第五十六轮）：重跑 Rust+RA 编辑态完整验收

- 按用户要求从隔离 HOME/fixture 启动到关闭清理完整重跑 Windows Release Rust+RA 编辑态流程；1800.011 秒内 150/150 次保存，mem-probe 记录 1808 个一秒样本。Private Bytes 峰值/稳定/最终值 679.95/657.55/661.45 MiB，稳定值仍超 500 MiB 目标 157.55 MiB。
- 额外 32 个进程树快照、128 条 PID 级数据；编辑末 40% 的 13 组快照中位数为主 rust-analyzer 427.02 MiB、Alula 223.49 MiB、launcher 3.05 MiB、proc-macro server 2.86 MiB；匹配快照 Private Bytes 和的中位数 656.36 MiB。最终 marker 与 SHA-256 校验通过，关闭+30 秒 4 个观察 PID 均退出，临时 HOME/fixture 清除，前台恢复。两条 watcher-path 与非优雅 LSP shutdown 警告仍存在。
- PowerShell 5.1 解析通过；`cargo fmt --check`、完整 `PATH=/home/vegetable/.cargo/bin:/home/vegetable/develop/flutter/bin:$PATH bash init.sh`（Rust tests、Clippy、build_core、Flutter 122 项）与 `flutter analyze` 均通过。没有修改 app/ 或 crates/ 产品源代码。P00.4 仍 blocked；VS Code 对照、真实 DRM/WPE GBM、Microsoft 官方身份/许可和完整产品跨平台内存门未完成，P01 不启动。
- 证据：`docs/diagnostics/2026-10-28-p00/p00.4-windows-alula-rust-lsp-edit-30m-run1-20261029-002641395.json`、`-activity.json`、`.md`、`p00.4-windows-alula-rust-lsp-summary.md`、`p00.4-windows-alula-rust-lsp-edit-interrupted-attempts.md`。

## 今日会话（2026-10-29 第五十五轮）：Rust+RA 编辑态进程内存归因

- 在此前三轮 30 分钟编辑验收样本外，额外完成一轮 1800 秒 Windows Release/隔离 HOME/rust-mini 编辑；150/150 次保存通过，mem-probe 1809 个一秒样本，Private Bytes 峰值/稳定/最终值为 853.50/660.29/664.63 MiB。稳定值仍超 500 MiB 预算 160.29 MiB。
- 诊断脚本现在在编辑起点、每 5 次保存及编辑结束时采集进程树明细，共 32 个快照/128 行。尾部 40% 的逐进程 Private Bytes 中位数：主 rust-analyzer 428.68 MiB、Alula 227.75 MiB、RA launcher 3.14 MiB、proc-macro server 2.88 MiB；这是单轮归因数据，不替代原三轮汇总。所有观察 PID 在关闭+30 秒后退出；两条 watcher-path 告警与非优雅 LSP shutdown 警告仍存在。
- Windows PowerShell 5.1 解析检查和实际脚本执行均通过。没有修改 app/ 或 crates/ 产品源代码。PATH=/home/vegetable/.cargo/bin:/home/vegetable/develop/flutter/bin:$PATH bash init.sh --fast 通过；默认 shell 的 PATH 不含 WSL 工具链，未带 PATH 的初次启动失败不作为产品失败。
- P00.4 仍 blocked；同服务 VS Code 前台对照的授权请求待回复，真实 DRM/WPE GBM 与 Microsoft 官方身份/许可也仍未解决。P01 不启动。原始证据见 docs/diagnostics/2026-10-28-p00/p00.4-windows-alula-rust-lsp-edit-30m-run1-20261028-235126746-activity.json、同名 .json 与 .md。

## 今日会话（2026-10-28 第五十四轮）：Windows Rust+RA 三轮 30 分钟编辑采样

- 按 `docs/03` 的三次重复要求，在隔离 HOME 与 `rust-mini` fixture 上完成 Windows Release `--lsp-auto` 三轮 1,800 秒编辑，每轮150/150次保存，mem-probe 各记录1,808个一秒样本。峰值/稳定/末样本中位数为858.16/672.36/674.20 MiB；稳定态分别676.20/672.36/660.81 MiB，均超过500 MiB目标。每轮关闭+30秒后所有记录 PID 均退出。
- 两次 run3 重试分别在1654.929秒/137次编辑、250.845秒/20次编辑时保存校验失败，前台变为浏览器 HWND 267254；均无完整内存报告。失败截图显示 File 菜单仍打开，随后将正式保存路径改为 Ctrl+S，并在磁盘标记等待期间检查焦点；最终 run3 完成。两次失败证据与全部原始成功数据登记在 `p00.4-windows-alula-rust-lsp-edit-interrupted-attempts.md` 和 `p00.4-windows-alula-rust-lsp-summary.md`。
- 三轮都出现两条 rust-analyzer watcher-path 警告及 `client exited without proper shutdown sequence`。所有 PID 退出不证明 LSP 优雅关闭；稳定内存中位数仍比预算高172.36 MiB，P00.4 保持 blocked。真实 DRM/WPE GBM、官方服务身份/许可、VS Code 同服务对照及完整产品跨平台门仍未解决。没有修改产品源代码。
- WSL shell 本轮未自动继承 Rust/Flutter PATH，且 Windows Pub 生成态 package config 覆盖了 WSL 配置；设置 WSL 原生工具 PATH、使用 `/tmp/alula-pub-cache` 离线恢复后，`bash init.sh --fast` 与完整 `bash init.sh` 均通过；完整门禁包含 Rust workspace tests、Clippy、`build_core` 与 Flutter 122 项测试。GitNexus 在最终状态更新后重新建索引；detect-changes all/staged 均为 risk=low（0 条受影响流程）；all 范围也包含工作区未暂存的 app/、README 等修改。阶段提交只包含 P00.4 证据/状态与测试脚本，没有产品源码。process graph 仍截断：202 flows，396个入口候选有196个未排名、123个callee跳过、2次walk达预算；缺失流程不能视为无影响证明。

## 今日会话（2026-10-28 第五十三轮）：Windows Alula Rust+RA 第三次脚本编辑被抢焦点中断

- 使用已修正的前台守卫脚本重跑 run 1；约 732.329 秒、保存 61 次编辑后，前台从 Alula 切到 Windows Sandbox（HWND 12781196，`WindowsSandboxRemoteSession.exe`，PID 46760）。守卫立即停止继续输入。
- 脚本成功生成 abort JSON，记录每次已保存编辑、观察到的进程 PID、焦点句柄及中止原因。mem-probe 未留下完整内存报告；Alula/RA/mem-probe 进程树及临时 HOME/fixture 已由脚本清理。本轮不计入 docs/04 验收。
- 证据见 `docs/diagnostics/2026-10-28-p00/p00.4-windows-alula-rust-lsp-edit-30m-run1-20261028-204339106-abort.json`、对应 `-probe.stderr.log` 与 `p00.4-windows-alula-rust-lsp-edit-interrupted-attempts.md`。P00.4 仍 blocked；下次需在 Windows 前台可持续留给 Alula 30 分钟的时段重跑。真实 DRM/WPE GBM 与官方服务身份/许可仍阻塞，不启动 P01。

## 今日会话（2026-10-28 第五十二轮）：Windows Alula Rust+RA 脚本编辑预检与中断记录

- 安装/验证所需 WSL 依赖已在此前完成；本轮没有修改产品源代码。Windows Release 在隔离 HOME 与临时 `rust-mini` 副本上通过 30 秒前台预检，6 次编辑保存；40 个一秒样本的 Private Bytes 峰值/稳定/结束为 653.84/645.64/608.53 MiB，稳定值超 500 MiB 目标。
- 两次正式编辑尝试约在 291 秒与 171 秒时切到 Windows File Explorer（HWND 201794，PID 8696）。焦点守卫停止输入并终止隔离进程树；两轮都没有完整 mem-probe 报告，故不作为验收轮次或产品失败证据。预检、运行脚本与中断详情见 `docs/diagnostics/2026-10-28-p00/p00.4-windows-alula-rust-lsp-edit-preflight.md`、`p00.4-windows-alula-rust-lsp-edit-interrupted-attempts.md` 和 `p00.4-windows-alula-rust-lsp-edit-30m.ps1`。
- 脚本已修正编辑计时边界，并在中断时输出单独 abort JSON。需在 Windows 桌面可连续保持 Alula 前台 30 分钟的时段重跑；既有 Alula 前台测试授权有效。真实 DRM/WPE GBM、官方服务身份/许可、完整产品内存门仍阻塞；不启动 P01。

## 今日会话（2026-10-28 第五十一轮）：WSL依赖复验与 Rust LSP watcher 告警归因

- 在 WSL 复跑 `bash init.sh --fast`，Rust workspace tests、`build_core` 与 Flutter 122 项测试通过。完整门禁证据仍见 `docs/diagnostics/2026-10-28-p00/wsl-flutter-validation.md`。
- 独立 rust-analyzer 1.97.1 LSP 初始化复现两条 watcher path 告警；确认它们来自 rust-analyzer stderr。上游 notify-rs 错误条件指向缺失或非文件/目录的请求路径，但具体失败路径未知；经 WSL Windows-interop pipe 的 `RA_LOG=trace` 补充尝试未完成握手，已停止本次隔离进程。没有改产品代码。
- 详细记录：`docs/diagnostics/2026-10-28-p00/p00.4-windows-ra-notify-warning.md`。P00.4 仍 blocked/in-progress；真实 DRM WPE GBM、官方服务身份/许可、完整产品内存门和获批的前台编辑对照仍未解决，不启动 P01。

## 今日会话（2026-10-28 第四十一轮）：WSL 原生 Flutter 与全门禁复验

- 在 WSL ext4 安装 Flutter stable 3.47.8/Dart 3.13.7，并复用现有 pub mirror 缓存离线按锁文件解析依赖；未修改 pubspec 或 lockfile 内容。安装 clang、CMake、Ninja、pkg-config、GTK、libstdc++-12-dev、Epoxy、libsecret 与 GBM 桌面开发依赖；`flutter doctor -v` 的 Linux desktop toolchain 检查通过，Flutter bin 已加入 `.profile` 和 `.bashrc` PATH。
- `cargo fmt --check`、`cargo clippy --workspace --all-targets -- -D warnings`、app `flutter analyze --no-pub`、`flutter test --no-pub --concurrency=1` 与完整 `bash init.sh` 全部 EXIT=0；Rust tests、Clippy、build_core、Flutter 122 项和静态分析全绿。2,000,001 UTF-16 单元恢复夹具按预期记录旧行为。
- 初始并行 Flutter 单次出现 P00.3 Undo fixture 失败；该测试单独、完整串行和随后完整默认并行 `init.sh` 复跑均通过，根因未确认，未改产品代码或测试。验收记录：`docs/diagnostics/2026-10-28-p00/wsl-flutter-validation.md`。
- P00.4 仍 blocked/in-progress，真实 DRM WPE GBM、官方服务身份/许可和 docs/04 完整产品内存门未解决；P01 不启动。WSL Linux 桌面开发依赖已从临时 Ubuntu Aliyun apt 源安装；临时 apt 源配置文件已移除。

## 今日会话（2026-10-28 第四十二轮）：WSL Linux 桌面目标构建检查

- 在登录 shell 中运行 `bash scripts/build_core.sh` 成功；随后主应用 `app/` 的 `flutter build linux --release --no-pub` 在编译前返回 `No Linux desktop project configured`。Flutter host toolchain 已就绪，但主应用没有 Linux runner scaffold。
- `tools/web-engine-probe/` 自带 Linux runner，P00.4 WPE CI 已有独立 Linux 构建与回放证据；不把该探针证据当作主应用 Linux 构建通过。本轮不新增 `app/linux` 文件。
- 将主应用 Linux runner 缺失登记为后续跨平台阶段事项；P00.4 的真实 DRM WPE GBM、官方服务身份/许可、docs/04 产品内存门仍阻塞，P01 不启动。诊断见 `docs/diagnostics/2026-10-28-p00/wsl-flutter-validation.md`。

## 今日会话（2026-10-28 第四十三轮）：Windows 主应用 Release 构建验证

- Windows Git Bash 下 `bash scripts/build_core.sh` 成功；首次 `flutter build windows --release --no-pub` 因生成插件链接目录缺失而未生成 CMake 项目。
- 在 `app/` 执行 `flutter pub get --enforce-lockfile` 后，Windows Release build 通过，产物为 `app/build/windows/x64/runner/Release/alula_app.exe`。lockfile 相对 HEAD 仅有行尾差异、无语义内容变化。
- P00.4 的真实 DRM WPE GBM、官方服务身份/许可和 docs/04 完整产品内存门仍未解决；主应用 Linux runner 亦未配置，记录为后续跨平台阶段事项。没有修改产品源文件。

## 今日会话（2026-10-28 第五十轮）：VS Code 同服务对照前台安全预检

- 本机安装 VS Code 1.142.0 Stable，rust-analyzer 扩展 0.3.3089；隔离 profile 与扩展副本配置为使用和 Alula 相同的 rust-analyzer 1.97.1 二进制。PowerShell 采样脚本通过解析检查。
- PowerShell `WindowStyle Minimized` 和 WSH `SW_SHOWMINNOACTIVE` 两种最小化启动均触发前台守卫；每次都恢复之前的前台并终止隔离实例。进程查询确认没有使用临时 profile 的进程；临时 profile 和扩展副本已删除。没有开始内存采样，也没有访问登录、Sync 或 Marketplace 服务。该 VS Code 版本不是锁定的 Code-OSS 1.145.0-dev。
- 预检证据和脚本见 `docs/diagnostics/2026-10-28-p00/p00.4-vscode-rust-lsp-preflight.json`、`p00.4-vscode-rust-lsp-idle.ps1`。同服务 VS Code 采样与 30 分钟编辑仍需前台窗口；Alula 测试的用户授权请求尚待回复，VS Code 对照另需用户许可。P00.4 保持 blocked/in-progress。

## 今日会话（2026-10-28 第四十九轮）：Windows Rust + rust-analyzer 第三轮 10 分钟 idle 采样

- Windows Release/`rust-mini` fixture 与全新隔离 HOME 采样 600 秒，共 600 个一秒样本：Private Bytes 峰值/尾部稳定态/结束值为 608.72/589.09/591.70 MiB。三轮 idle 稳态中位数 589.09 MiB，仍比 500 MiB 目标高 89.09 MiB；未观察到显著 idle 增长或预算恢复。
- 启动重现两条 watcher path 告警。关闭+30秒后 Alula、两个 rust-analyzer 和 proc-macro server 四个 PID 均退出，隔离 HOME 已删除。用户确认暂无真实 DRM Linux 主机或获授权的 Microsoft 官方客户端身份；30 分钟编辑、同服务 VS Code 对照和完整产品服务场景仍未完成。
- 原始证据：`docs/diagnostics/2026-10-28-p00/p00.4-windows-alula-rust-lsp-idle-run3.json`、`.md` 与 `p00.4-windows-alula-rust-lsp-summary.md`。P00.4 保持 blocked/in-progress，P01 不启动。

## 今日会话（2026-10-28 第四十八轮）：Windows Rust + rust-analyzer 第二轮 10 分钟 idle 采样

- Windows Release/`rust-mini` fixture 与全新隔离 HOME 采样 600 秒，共 600 个一秒样本：Private Bytes 峰值/尾部稳定态/结束值 603.16/589.27/590.77 MiB。稳定态比首轮 idle 高 0.18 MiB，仍超 500 MiB 目标 89.27 MiB；未观察到显著 idle 增长。启动仍有两条 watcher path 告警。
- 关闭+30秒后 Alula、两个 rust-analyzer 和 proc-macro server 的四个 PID 均退出，隔离 HOME 已删除。用户确认暂无真实 DRM Linux 主机或获授权的 Microsoft 官方客户端身份；此两项仍阻塞 P00.4。第三轮 idle 样本正在进行，30 分钟编辑和同服务 VS Code 对照未完成。
- 原始数据和范围限制见 `docs/diagnostics/2026-10-28-p00/p00.4-windows-alula-rust-lsp-idle-run2.json`、`.md` 与 `p00.4-windows-alula-rust-lsp-summary.md`。P00.4 保持 blocked/in-progress，P01 不启动。

## 今日会话（2026-10-28 第四十七轮）：Windows Rust + rust-analyzer 10 分钟 idle 采样

- 同一 Windows Release/`rust-mini` fixture 使用隔离 HOME 做一轮 600 秒/1 秒间隔 idle 采样，共 600 个样本；Private Bytes 峰值 600.08 MiB、尾部 40% 中位数 589.09 MiB、结束 588.11 MiB。相较此前三轮 1 分钟样本稳定值中位数低 0.75 MiB，但仍比 500 MiB 预算高 89.09 MiB；未见明显空闲增长。
- 启动时重现两条 `notify error: Input watch path is neither a file nor a directory.` 告警。结束+30 秒后本轮四个记录 PID 均不存在，临时 HOME 已删除。无脚本化编辑；这是单轮 idle 子场景，不关闭 docs/04 完整内存门。
- 数据与限制见 `docs/diagnostics/2026-10-28-p00/p00.4-windows-alula-rust-lsp-idle-10min.json`、同名 Markdown 和 `p00.4-windows-alula-rust-lsp-summary.md`。P00.4 仍 blocked/in-progress；真实 DRM WPE GBM、官方服务身份/许可、30 分钟编辑与完整对照仍未完成。

## 今日会话（2026-10-28 第四十六轮）：Windows Rust + rust-analyzer 内存三轮采样

- GitNexus CLI status 发现 analyzer runtime fingerprint 变化后，使用缓存 CLI 执行 `analyze --index-only`，索引刷新到当前 `c5f89a5`。过程图提取仍有候选入口与调用裁剪；本次用 `context` 和源码确认了 session restore 早于 autoFolder 的启动顺序。
- 前一轮 `--lsp-auto` 只有主进程的原因已确认：Windows profile session 有 workspace 字段且目录存在，恢复逻辑使自动 fixture 打开分支跳过。未输出原路径或文档内容；profile session LastWrite 早于探针。以隔离临时 HOME 重跑，rust-analyzer 和 proc-macro server 均稳定出现。
- 三轮 Windows Release 1 分钟采样的稳定 Private Bytes 为 589.84/593.10/588.58 MiB，中位数 589.84 MiB；峰值中位数 598.40 MiB。稳定态超过 docs/03 的 500 MiB Rust+RA 目标约 89.84 MiB。每轮有两条 watcher path 告警；末轮关闭+30 秒后 Alula/RA/proc-macro 进程均为 0。汇总及 raw reports：`docs/diagnostics/2026-10-28-p00/p00.4-windows-alula-rust-lsp-summary.md` 与同目录 JSON/Markdown。
- WSL 跨 OS `.dart_tool` 修复后 `bash init.sh --fast` 通过 Rust tests、build_core、Flutter 122 项测试（跳过 Clippy），日志见 `p00.4-wsl-init-fast-recovery-2026-10-28.log`。P00.4 仍缺长时编辑/idle/对照、真实 DRM 和服务身份/许可证据；feat-022 仍 in-progress，P01 不启动。

## 今日会话（2026-10-28 第四十五轮）：WSL 门禁复跑与 Windows LSP 自动启动采样

- Windows `pub get` 曾将共享忽略文件 `app/.dart_tool/package_config.json` 写成 Windows Pub Cache URI，WSL 因此无法解析 `package:ffi`。用现有 WSL 离线缓存重建生成文件后，`bash init.sh --fast` 通过 Rust workspace tests、`build_core` 与 Flutter 122 项测试；该快速门跳过 Clippy，完整 Clippy/格式/analyze 证据仍见 `wsl-flutter-validation.md`；本次完整复跑输出保存于 `docs/diagnostics/2026-10-28-p00/p00.4-wsl-init-fast-recovery-2026-10-28.log`。
- Windows Release app 从 `app/` 工作目录以 `--lsp-auto` 启动并采样 45 秒。45/45 个进程树读数只有 `alula_app.exe`，未观察到 rust-analyzer 子进程；峰值/稳定态 Private Bytes 为 202.3/190.3 MiB。此为启动尝试，不是 Rust+LSP 样本，原因未确认。原始报告：`docs/diagnostics/2026-10-28-p00/p00.4-windows-alula-lsp-autostart-attempt.json` 及同名 Markdown。
- P00.4 仍缺真实 DRM WPE GBM/DMABUF 主机证据、官方服务身份/许可和完整产品 1/10/30 分钟内存验收；feat-022 保持 in-progress，P01 不启动。

## 今日会话（2026-10-28 第四十四轮）：Windows 空工作台三轮内存样本

- Windows Release app（HEAD `2235402` 加预先存在的 unstaged app 修改）用 Windows `mem-probe` 连续冷启动采样三次，每次 45 秒、间隔 1 秒，每份报告 45 个样本，进程树只有 `alula_app.exe`。
- Peak Private Bytes：202.60/201.72/200.63 MiB；稳态/结束 Private Bytes：188.38/187.46/186.38 MiB；中位数分别为 201.72/187.46 MiB。第三轮结束后等待 30 秒，`Get-Process alula_app` 返回 0。与旧空窗口样本相近，不作版本回归结论。
- 该采样没有 workspace、LSP、terminal、WebView 或编辑负载，不覆盖 docs/04 的长时多场景完整产品门。原始报告和限制见 `docs/diagnostics/2026-10-28-p00/p00.4-windows-alula-current-empty-summary.md`。P00.4 仍 blocked/in-progress，P01 不启动。

## 今日会话（2026-10-28 第四十轮）：Safari Web Inspector 页面附着验证

- macOS 15 Actions run 40647161201 在 HEAD `5da053b` 通过 probe analyze/test、Release build、Web Archive 保存/重载和 Safari Web Inspector 页面级附着。日志显示 Web Inspector 窗口标题匹配 `webarchive.invalid — p00.4-web-probe.webarchive`；附着截图可见 `html > body data-ready="true"`。
- 693-byte Web Archive SHA-256 为 `f99cd79f8edec867378f55eeceb2182627ca14904e60099119feaf094afc9a0d`。该 probe 的单轮 footprint 不等于 docs/04 完整产品进程树、多场景和 1/10/30 分钟验收；Web Archive/Inspector 也不证明 CDP/MHTML 兼容。
- WSL 已安装 libgbm 并完成 WSLg faux DRM 探针：card0 GBM dma-buf 导出成功，render node 分配失败；EGL/GLES renderer 为 llvmpipe。WPE 硬件 GBM 仍未验证。Rust 格式、workspace tests、clippy 与 editor-core release build 已通过。
- 更新 docs/03、P00.4 ADR、探针 README、feature_list.json、本进度和 session handoff；P00.4 仍 blocked/in-progress，P01 不启动。原始 runner 文件与汇总在 `docs/diagnostics/2026-10-28-p00/p00.4-web-macos-run-40647161201/`。

## 今日会话（2026-10-28 第三十九轮）：WSL GBM/EGL 依赖与能力复测

- WSL 安装 `libgbm-dev=25.2.8-0ubuntu0.24.04.4`，将当前账号加入 `video` 与 `render`；以刷新后的 uid 1000 进程复测，card0 dumb buffer/dma-buf 成功，render node dumb-buffer ioctl 仍失败。
- 在 GBM EGL display 上创建 surfaceless GLES2 context 后，renderer 报告 `llvmpipe (LLVM 20.1.2, 256 bits)`；无 GLES2 pbuffer config，确认该 WSLg 路径是软件渲染，不能替代真实 DRM 主机的 WPE GBM/DMABUF 验收。未运行 WPE，也未改 feature 状态。
- WSL Rust fmt、workspace tests、clippy 与 `editor-core` release build 再次全部通过。完整版 Flutter Linux SDK 下载约 1.58 GB，当前镜像连接慢且被 Ubuntu X11 header 下载阻塞，因此没有安装；Flutter 完整门禁继续使用已通过的 Windows Git Bash runner。
- 证据：`docs/diagnostics/2026-10-28-p00/wslg-gbm-egl-evidence.json`、`docs/diagnostics/2026-10-28-p00/wsl-rust-validation.md`。P00.4 仍 blocked，feat-022/P00 仍 in-progress，P01 不启动。

## 今日会话（2026-10-28 第三十八轮）：WSL Rust 工具链与跨 runner 门禁复验

- WSL 安装 rustup stable 1.99.1、rustfmt 与 clippy；rustup-init SHA-256 对照官方 checksum 文件通过。WSL `cargo fmt --check`、`cargo test --workspace --locked`、`cargo clippy --workspace --all-targets --locked -- -D warnings`、`cargo build -p editor-core --release --locked` 全部 EXIT=0。
- Windows Git Bash 使用现成 Flutter 3.47.8 复验 `cargo fmt --check && bash init.sh` 与 `(cd app && flutter analyze)`，全部 EXIT=0；Rust tests、clippy、build_core、Flutter 122 项和 analyze 全绿。P00.3 超 2M UTF-16 恢复夹具再次观测到旧磁盘内容恢复，仍是 characterization，不是修复。
- WSL 已有 GCC/make/pkg-config；未安装 apt GUI 开发包，也未下载 1.58GB Linux Flutter SDK。Flutter gate继续走已授权的 Windows Git Bash runner。证据：`docs/diagnostics/2026-10-28-p00/wsl-rust-validation.md`。
- 没有改产品代码或 feature 状态；P00.4 仍 blocked，feat-022/P00 仍 in-progress，P01 不启动。剩余 gate 见本文件 Current State 与 `docs/03`。

## 今日会话（2026-10-28 第三十七轮）：macOS 与 Linux WPE CI 回放完成

- macOS 15 Actions run 40616364760 在 HEAD `51fe0cd` 通过探针 analyze/test、Release build 与 WKWebView Web Archive 保存/同一视图重载；693 bytes，title/marker 正确且 `archiveParsed=true`。Safari Web Inspector 人工附着与 docs/04 产品内存验收仍未完成。
- Linux Debian sid WPE run 40616364735 在同一 HEAD 通过依赖核验、analyze/test、Release build、memory sampler build 和默认 WebKit sandbox MHTML 回放。使用 WPE 2.52.6 + WPEBackend-FDO 1.16.1，sandbox-disable/GBM-disable 变量均 unset、观察到 bwrap；容器 security label 为 unconfined 且 capabilities 增强，故不代表产品安全 profile。页面 title/marker 正确；初始截图第4次/465ms、MHTML 第1次/50ms，archive 2,587 bytes。销毁+30s进程树 private 406.8 MiB（比创建 WebView 前高117.4 MiB），WebProcess 与 bwrap 退出但 NetworkProcess 留存。单轮探针样本不证明 leak，也不满足 docs/04。
- root CI run 40616364863 全绿。最新 run artifacts、流程、页面截图、归档和内存采样归档于 `p00.4-web-linux-run-40616364735/` 与 `p00.4-web-macos-run-40616364760/`；之前 Linux 包、namespace、network、mount sandbox 失败记录也保留。P00.4/feat-022 仍 blocked/in-progress：GBM、Safari Inspector、官方服务身份/许可、完整产品内存验收仍开放；P01–P15 不启动。
- 本环境启动门禁 `bash init.sh --fast` 因 WSL 无 Cargo 且挂载的 Windows Flutter shell 有 CRLF 失败；Windows Git Bash 2026-10-28 完整门禁 EXIT=0 的日志仍是跨平台门禁证据。本轮只更新诊断和状态文档，没有产品代码变更。

## 今日会话（2026-10-28 第三十六轮）：macOS Web Archive 与 Linux WPE CI

- macOS 15 Actions run 40614141265（commit d47543d）通过探针 analyze、tests、Release build 与 Web Archive replay。693-byte Web Archive 在同一 WKWebView 重载成功，title=`Alula Web Probe`、marker=true、`archiveParsed=true`，截图没有 bplist 原始内容；证据目录为 `docs/diagnostics/2026-10-27-p00/p00.4-web-macos-run-40614141265/`。这不证明 CDP/MHTML 等价，也未完成 Safari Web Inspector 手动附着或 docs/04 产品内存验收。
- Linux WPE run 40614141322 的包版本检查通过，但 Release configure 发现插件需要的 `wpebackend-fdo-1.0` pkg-config 模块未安装（既无 WPEPlatform 也无 FDO fallback），未进入编译。工作流现补 `libwpebackend-fdo-1.0-dev` 并把后端版本写入环境证据；`bash -n`、`git diff --check` 通过，提交/推送 `e853999`。重跑 40614659876 正在执行。
- CI run 40614141412 的 Linux/Windows Rust fmt、clippy、tests 与 Flutter analyze/test 均通过。P00.4 仍 blocked：Linux WPE 重跑、GBM/DMABUF、Safari Inspector、官方服务身份/许可和 docs/04 仍未关闭；P01 不启动。

## 今日会话（2026-10-28 第三十五轮）：复核官方服务策略

- 重新打开 Microsoft VS Code FAQ 与 Settings Sync 官方页面，确认 Code-OSS fork 无权访问 Visual Studio Marketplace；内置 Settings Sync 使用专用服务且不支持自定义后端。没有登录、调用 Marketplace 或写入远程服务。
- 将当前来源与结论登记到 `p00.4-services-evidence.json` 的 `currentPolicyCheck` 并更新 `p00.4-services-adr.md`。服务端许可/身份仍是 P00.4 外部阻塞；macOS workflow 的推送授权仍待用户答复，P01 不启动。

## 今日会话（2026-10-28 第三十四轮）：WPE 同进程十轮内存采样

- 通过 `/mnt/c/Program Files/Git/bin/bash.exe` 从 WSL 调用 Windows Git Bash 执行 `bash init.sh --fast`，EXIT=0：Rust workspace tests、`build_core` 与 Flutter 122 项测试通过；用户 Git Bash `.bashrc` 有 BOM 告警，不影响命令。当前 WSL 直接调用仍因缺 Cargo/Windows Flutter CRLF 失败。
- 在 UID 1000、WPE 2.52.6、Xvfb/software GL、sandbox/GBM disabled 的独立 Release 探针进程里，无截图/MHTML/Inspector 连续创建/销毁 10 次，每次销毁+30s采样。进程树基线 177.57/231.80 MiB private/PSS，第十轮 258.77/315.43 MiB（+81.20/+83.63）；增量在父进程，NetworkProcess PSS 基本稳定，WPEWebProcess 销毁后退出。
- 父进程 `[heap]`、匿名映射、WPE WebKit 文件映射 PSS 分别比基线高 35.17/32.48/14.66 MiB（文件页增量为 15,008 KiB）。周期内有回落，不能由映射数据证明 live leak 或具体 owner；单轮软件渲染探针不满足 docs/04。原始证据和限制见 `p00.4-linux-wpe-multi-cycle-evidence.json` 与 `p00.4-linux-wpe-multi-cycle-run1/`。P00.4 继续 blocked。

## 今日会话（2026-10-28 第三十三轮）：WPE 父进程 smaps 映射 follow-up

- 在 UID 1000 的 Debian 12/WPE 2.52.6/Xvfb 软件 GL 容器中，以无截图自动模式复跑一轮并保存 baseline、WebView open、destroy、destroy+30s 的进程 `smaps`/maps/status；无 MHTML、截图或 Inspector 操作。
- 本轮进程树 private/PSS 从 WebView 前 177.46/231.68 MiB 到销毁+30s 218.36/274.91 MiB，增量 40.90/43.23 MiB；WPEWebProcess 退出，WPENetworkProcess 留存。
- 父进程最大映射组增量为 `[heap]` +21.11 MiB PSS、WPE WebKit 文件映射 +14.62 MiB PSS（主要 private-clean）、匿名映射合计 +7.30 MiB PSS。映射数据不能区分 live object、malloc 保留页或具体库/图形 owner，不构成 leak 证明；sandbox 与 GBM 关闭，单轮探针，不满足 docs/04。
- 原始压缩快照、采集脚本和汇总见 `p00.4-linux-wpe-parent-smaps-run1/`、`p00.4-linux-wpe-parent-smaps-evidence.json` 与更新后的 `p00.4-web-adr.md`。P00.4 继续 blocked，P01 不启动。

## 今日会话（2026-10-28 第三十二轮）：WPE 父进程 heaptrack 探查

- 探针增加 `P00_4_WEB_NO_CAPTURE=1` 路径：复用 WebView 加载和 dispose，但跳过截图、MHTML 与 Inspector 操作。`flutter analyze --no-pub`、`flutter test --no-pub`、Linux Release build 均通过；普通 analyze 因容器 pub.dev 凭据拒绝而无法做联网解析。
- Heaptrack 1.4.0 插桩下一轮销毁+30s父进程比同轮基线多 98.2 MiB Private Bytes / 101.7 MiB PSS；插桩会改变内存行为，不能和此前未插桩的约 41 MiB直接对比。WPEWebProcess退出、NetworkProcess留存。
- 峰值栈有 51.25 MiB 经过 `InAppWebView::InitWpeBackend` 进入 software `swrast_dri.so`，另有 93.52 MiB 调用点未解析。峰值并非销毁后保留量；SIGTERM后的 154.50 MiB `leaked` 报告也不视作泄漏证据。仍未解释原始约40 MiB父进程残留，P00.4保持blocked。
- 证据：`p00.4-linux-wpe-parent-heaptrack-evidence.json`、`p00.4-linux-wpe-parent-heaptrack-run3/`、更新后的 `p00.4-web-adr.md`。

## 今日会话（2026-10-28 第三十一轮）：WPE 无截图生命周期三轮复验

- WPE 2.52.6 source-built Flutter Release 探针在 Debian 12/Xvfb/software GL 下，再以独立进程手动 F5 创建/销毁三次；没有调用截图、MHTML 或 Inspector，三份 TMPDIR 均为空。
- 三轮 WebView 前 Private Bytes/PSS 中位数为 177.1/231.5 MiB；打开时 287.9/390.1 MiB；销毁+30s为 217.3/274.0 MiB。相对基线的三轮增量中位数 40.2/42.5 MiB。
- 三轮销毁后 WPEWebProcess 均退出、WPENetworkProcess 均留存；父进程私有/PSS 内存增量中位数 41.2/42.3 MiB，来源仍未归因。容器元数据采集最初漏设 PKG_CONFIG_PATH，随后确认同一 /work/install 前缀为 WPE 2.52.6；初始 environment.txt 已补全。
- 这是探针级短时周期，不等同 docs/04 的 10min idle、30min edit、工作区关闭场景；P00.4 仍 blocked。汇总及原始文件见 p00.4-linux-wpe-memory-repeat-evidence.json 与 p00.4-linux-wpe-manual-f5-repeat-run1/ 至 run3/。

## 今日会话（2026-10-28 第三十轮）：Windows Git Bash 完整门禁复验

- WSL 启动门禁 bash init.sh --fast 因没有 cargo，且 /mnt/e/flutter/bin/internal/shared.sh 的 CRLF 行在 Bash 报错而失败；这是 runner 限制，不是产品代码失败。
- 按用户选定的 Windows Git Bash 执行 cargo fmt --check、bash init.sh 与 app 下单独 flutter analyze，全部退出 0。Rust workspace tests、Clippy -D warnings、build_core、Flutter 122 项测试全部通过；恢复 P00.3 2,000,001 UTF-16 fixture 耗时 2:11。
- 完整终端输出：docs/diagnostics/2026-10-27-p00/p00-full-validation-windows-gitbash-2026-10-28.log。Git Bash 的用户 .bashrc 有 UTF-16 编码告警，不影响命令结果。没有改产品代码。
- P00.4 外部阻塞未变化；macOS workflow 推送/运行授权问题已单独发给用户，未推送。

## 今日会话（2026-10-28 第二十九轮）：P00.3 fixture 复跑与 WPE 生命周期内存 follow-up

- 按用户选择使用 Windows Git Bash 重放 P00.3 build_core、Flutter risk fixtures 与两个 Rust integration tests，四项命令均通过；超大恢复 fixture 耗时 2 分 10 秒，所有结构化输出与已登记现状一致。完整日志：docs/diagnostics/2026-10-27-p00/p00.3-windows-gitbash-rerun-2026-10-28.log。
- WPE 2.52.6 source-built Flutter Release 探针在 Debian 12/Xvfb/software GL 下连续三轮自动执行页面/MHTML/销毁周期。销毁+30s Private Bytes/PSS 中位数 249.7/308.4 MiB，相对空 WebView 基线高 72.2/76.7 MiB。
- 为排除截图影响，另外手动 F5 创建/销毁一次，不执行 screenshot/MHTML，独立 TMPDIR 为空。WebProcess 退出、NetworkProcess 留存；销毁+30s进程树 218.7 MiB Private Bytes / 275.5 MiB PSS，比空载高 41.9/44.2 MiB，额外内存主要计在 Flutter 父进程，但未归因到具体分配者。
- 结果是探针级探索样本，不满足 docs/04 三轮长时/编辑/关闭要求，不能作为产品预算结论；P00.4 继续 blocked，P01 不启动。总结及原始记录见 p00.4-linux-wpe-memory-repeat-evidence.json 和三个自动/手动 run 目录；ADR 已更新。

## 今日会话（2026-10-28 第二十八轮）：WPE Inspector protocol command session

- WPE 2.52.6 Remote Inspector WebSocket endpoint 握手返回 101，收到 multiplexing page target，并通过 Target.sendMessageToTarget 成功执行 Runtime.enable 与只读 Runtime.evaluate；返回 title=Alula Web Probe、marker=true。
- 初次将 Page/Runtime 直接发送到外层 multiplexing endpoint 得到 domain-not-found；改用 WPE 的 Target.sendMessageToTarget 嵌套路由后命令成功。此为 Web Inspector Protocol，不是 CDP。
- 探针完成 initial-loaded、MHTML reload 与 WebView destroy。运行显式禁用了 sandbox 与 GBM，UID 1000、Xvfb、WPE 2.52.6 source build；不代表产品集成、默认安全配置、硬件渲染或 docs/04 内存 DoD。
- 证据：docs/diagnostics/2026-10-27-p00/p00.4-linux-wpe-inspector-protocol-evidence.json 与 p00.4-linux-wpe-2.52.6-inspector-protocol-run/。P00.4 继续 blocked，P01 not-started。

## 今日会话（2026-10-28 第二十七轮）：macOS workflow dispatch 预检

- 复核当前分支 codex/vscode-parity-p00（HEAD 3b3c7f0）在 origin 上没有对应 branch ref；GitHub workflow 列表仅返回 CI 与 Release；查询 p00-web-engine-macos.yml 明确返回默认分支 404。
- 没有推送，也没有尝试 dispatch；因此没有 macOS runner 或平台通过证据。待用户授权后才可发布当前分支以运行已准备的 macOS workflow。记录在 docs/diagnostics/2026-10-27-p00/p00.4-macos-dispatch-preflight.json。
- P00.4 继续 blocked，feat-022/P00 in-progress，P01 not-started；未改产品代码。

## 今日会话（2026-10-28 第二十六轮）：WSLg Wayland EGL follow-up

- 按启动门禁复核，`bash init.sh --fast` 在当前 WSL shell 因 Cargo 不存在、Windows Flutter 脚本 CRLF 而失败；不代表产品门禁结果。Windows Git Bash 的完整 DoD 与 P00.3 fixture 通过记录保持有效。
- WPE Debian 12 容器以 UID 1000、render supplementary group、`/dev/dxg` 和 `/dev/dri/renderD128` 访问 WSLg Wayland socket；`wl_display_connect` 成功，但 Mesa `eglInitialize` 返回 `EGL_NOT_INITIALIZED`，没有 GLES2 config，因此没有运行 WebView。
- 临时镜像已删除，原 WPE 容器仍运行；没有产品代码改动。WPE GBM 仍未验证，P00.4 blocked。证据：`p00.4-linux-wpe-wslg-d3d12-run/wayland-egl.log` 与 `p00.4-wslg-egl-evidence.json`。

## 今日会话（2026-10-28 第二十五轮）：WSLg D3D12 EGL 与 GBM capability check

- 用户选择 Windows Git Bash 作为 P00.3 runner；四个 fixture 的重放及门禁已记在第二十三轮，当前 WSL shell 没有 `cmd.exe`，本轮没有声称重新运行。
- WSLg EGL/GLES surfaceless probe 在 `GALLIUM_DRIVER=d3d12` 下报告 `D3D12 (AMD Radeon(TM) Graphics)`，context 创建成功。
- 临时 Debian Bookworm 容器可打开 `/dev/dri/renderD128`，但 `gbm_create_device` 返回 null；容器缺 Mesa DRI drivers，结果对 WPE GBM 不确定。
- WPE 2.52.6 容器快照映射 `/dev/dxg` 和 DRM nodes、启用 GBM 并关闭软件 GL 后，Flutter EGL context 失败、WPEWebProcess crash；Xvfb 与容器 X11 `:0` 都未能初始化 EGL。随后 Wayland socket 可连接，但容器 Mesa 的 `eglInitialize` 仍失败且无 GLES2 config。随后直接调用 WPE 镜像 `gbm_create_device` 也返回 null、没有分配 GBM buffer。未到 initial-loaded，也没有 GBM buffer/frame，不能作 WPE 支持结论。
- 未改产品代码或原 WPE 容器；临时镜像已删除，P00.4 仍 blocked。日志与环境见 `p00.4-linux-wpe-wslg-d3d12-run/`、`p00.4-wslg-egl-evidence.json`。

## 今日会话（2026-10-28 第二十四轮）：验证 WPE Remote Inspector HTTP endpoint

- WPE 2.52.6 source build 的 Flutter Linux/WPE Release 探针配置 loopback `WEBKIT_INSPECTOR_HTTP_SERVER=127.0.0.1:9231`；服务 target list 列出 `Alula Web Probe` 和 `/socket/1/1/WebPage`，`/Main.html` HTTP 200、2,680 bytes。同一回放 initial/MHTML 页面 marker、截图、销毁与 30 秒回收采样通过，退出码 0。
- 确认 pinned Linux 插件 capability JSON 仍报 `callDevToolsProtocolMethod=false`、`isInspectable=false`；但 Linux 原生插件源码默认 `enableDeveloperExtras=true` 并调用 WPE setting setter。因此把“Inspector 不支持”改为“WPE Remote Inspector endpoint/target/frontend bootstrap 已验证，命令会话未验证”；CDP 仍不支持。
- 此次 Inspector 回放显式禁用 WebKit sandbox 与 GBM，仍为 Xvfb/source-built WPE 诊断结果；没有 Inspector UI attach 或 protocol command response，不能推断安全发布或 CDP 等价。证据见 `p00.4-linux-wpe-inspector-evidence.json`、`p00.4-linux-wpe-2.52.6-inspector-http-run/` 和 ADR。
- 启动门禁 Windows Git Bash `bash init.sh --fast` EXIT=0；Flutter 122 项测试通过。未改产品 `app/` 或 `crates/`，P00.4 仍 blocked，feat-022 in-progress，P01 not-started。

## 今日会话（2026-10-28 第二十三轮）：重放 P00.3 并处理 WPE 首帧截图时序

- 按用户选择的 Windows Git Bash 与 Flutter wrapper，重跑 `build_core.sh`、P00.3 Flutter characterization test、workspace-close 与 slow-completion Rust tests；全部退出码 0，四个 JSON 观测与既有证据一致。2,000,001 UTF-16 单元恢复夹具约 2 分 03 秒完成。
- 提交前根目录门禁：Windows Git Bash `cargo fmt --check`、完整 `bash init.sh`、单独 `app/ flutter analyze` 全部退出码 0；Rust workspace tests、Clippy、core build 与 Flutter 122 项测试均通过。
- GitNexus 增量索引后 `detect-changes --scope all` risk=medium（91 files/14 symbols/1 flow，包含既有 workbench 改动），staged risk=medium（62 files/4 symbols/1 flow，唯一 flow 为 Build→`_hasProbeHeadingPixel` 探针截图路径）；无 HIGH/CRITICAL。流程索引警告 190 个候选入口未入选、123 个 callee 因预算跳过、2 次 walk 达预算，不能视为无影响证明。
- 解码旧默认-sandbox 首屏 PNG：1280×572 RGBA 的 732,160 像素全部为透明零值；DOM marker 虽存在，但没有页面像素。检查 pinned Linux plugin 发现 `takeScreenshot()` 只复制当前 buffer，不等待 WPE frame callback。
- 独立探针现在在 DOM 查询前轮询截图，最多 30 次、间隔 100ms，要求检测页面标题的蓝色像素。Flutter analyze、test 与 Linux Release build 通过。三次 UID 1000 默认-sandbox 新冷启动均生成可见初始页/MHTML 截图；两次预备 alpha-check 首试通过，最终 heading-check 版本第 2 次（199ms）通过。运行仍将 sandbox-disable 变量保持 unset、GBM disabled，并观察到 bwrap 与 WPEWebProcess。
- 新证据目录为 `p00.4-linux-wpe-2.52.6-frame-poll-run/`、`run2/`、`run3/`；判定为探针级捕获时序处理，不是产品帧同步修复。P00.4 仍因 macOS、官方服务身份/许可、GBM、发行包 API、Linux CDP/Inspector 等未决项 blocked；feat-022 继续 in-progress，P01 not-started。
- 未改 `app/`、`crates/` 或产品依赖；仅改独立 WPE 诊断探针及 P00.4 报告/状态文档。工作区原有的 harness、workbench、docs09 与 parity-plan 改动仍未暂存。

## 今日会话（2026-10-28 第二十二轮）：WPE 默认 sandbox 受限容器复核

- 按启动流程用 Windows Git Bash 重跑 `bash init.sh --fast`，退出码 0；Rust workspace 测试、核心库构建与 Flutter 122 项测试通过。GitNexus 在本次提交前状态 fresh。
- 标准临时容器的 seccomp profile 阻止 bwrap 创建 user namespace。为判断是否是 WPE 本身不支持 sandbox，使用本地一次性镜像启动验证容器，运行参数为 `--cap-add SYS_ADMIN --security-opt seccomp=unconfined`，探针进程仍为 UID/GID 1000；`unshare --user --map-root-user true` 退出 0。
- 在该容器中保持 `WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS` unset、设置 `WEBKIT_DMABUF_RENDERER_DISABLE_GBM=1` 后，探针完整经过 initial-loaded、mhtml-loaded、webview-destroyed 与销毁后 30 秒采样，退出码 0。WebView 打开时进程树含两个 `bwrap`、`WPEWebProcess` 和 `WPENetworkProcess`；销毁后 WPEWebProcess 退出，NetworkProcess 留存。
- 首次页面 JSON marker 为 true，但 PNG 只有背景色；MHTML 重载页面的 JSON marker 与截图正常。500ms、2 秒等待都没能修好干净配置的首帧截图，因此撤回了探针中的临时延迟变更，产品/探针源码最终无改动。GBM 硬件渲染仍未验证。
- 默认 sandbox 运行证据在 `p00.4-linux-wpe-2.52.6-default-sandbox-run/`；单轮 Private/Working Set/PSS MiB：基线 227.0/341.9/281.5，view open 314.9/600.7/422.8，MHTML 332.8/622.2/441.4，destroy 255.3/382.5/315.5，destroy+30s 258.5/382.1/317.3。该轮不是 docs/04 三轮与长时产品验收。
- WPE 默认 sandbox launcher 已在具备额外 namespace 能力的隔离 Docker 环境运行；这不证明常规 Docker/GitHub runner/生产主机可用。首帧截图、GBM 硬件、macOS 与官方服务仍是 P00.4 阻塞；feat-022/P00 继续 in-progress，P01 继续 not-started。
- 本轮没有保留探针源代码改动；只更新 P00.4 ADR/证据、README、状态索引与会话交接。提交前需重新 analyze GitNexus、对暂存集跑 detect-changes，并验证 MHTML hash 与 JSON。

## 今日会话（2026-10-28 第二十一轮）：WPE 2.52.6 源码构建与回放

- 使用官方 WPE WebKit 2.52.6 release archive（SHA-256 `b2bafef2751625b7fdf530f230ff0f542ff0eeba3590c3a989d931b2a55c858e`）在临时 Debian Bookworm Docker 容器源码构建；WPEPlatform、Headless、MHTML 均开启，9,421 个 Ninja 步骤与 install 均成功。编译有 15 条 `-Wrestrict`、7 条 `-Wuse-after-free` 警告。构建参数、日志和源码限制见 `p00.4-linux-wpe-2.52.6-build.md`。
- Flutter 3.47.8 / Dart 3.13.7 的 probe `pub get`、`analyze`、1 项 test、Linux Release build 均通过；Rust 1.90.0 下 mem-probe release build 通过。Clang14 的 CMake 探测需设置自定义 WPE `LDFLAGS`；插件的 `-Wno-deprecated-literal-operator` 在本机 Clang14 未知，临时 `CXXFLAGS` 只屏蔽该选项诊断，没有改插件/产品源。
- 默认 WebKit sandbox 因容器禁止非特权 user namespace 无法启动；禁用 sandbox 后，GBM/DMA-BUF 路径不产出 CPU screenshot；设置 `WEBKIT_DMABUF_RENDERER_DISABLE_GBM=1` 后，初始页面、MHTML 重载、PNG、销毁和 30 秒内存采样全部通过。最终回放同时设 `WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1`，只作为隔离软件渲染实验，不证明默认安全或硬件渲染。
- 单轮 Private/Working Set/PSS MiB：空 WebView 176.9/290.7/230.9；WebView open 282.5/553.9/384.8；MHTML reload 289.5/564.4/392.5；destroy 219.8/342.3/278.2；destroy+30s 219.3/341.8/277.7。WPEWebProcess 已退出但 NetworkProcess 留存；不满足 docs/04 多轮与长时协议。页面 JSON 仍记录 Linux CDP/Inspector 不支持。
- 更新 smoke runner，使 source-built WPE 不在 dpkg 中时仍可记录 pkg-config 版本，并将 WebKit 安全/GBM overrides 写入 environment.txt。GitNexus 对脚本文件的 impact 为 UNKNOWN；文本检索确认仅 README、Linux Actions workflow 和证据 JSON 引用该脚本。P00.4/feat-022 保持 blocked/in-progress，P01 仍 not-started。未修改 `app/`、`crates/` 或产品依赖。
- 本轮启动时 Windows Git Bash `bash init.sh --fast` 完整退出码 0；Rust/Dart 全门禁与 122 项 Flutter 测试通过。新增变更只涉及探针脚本和文档/实验数据；提交前仍需跑 Bash 语法、JSON/证据校验和 GitNexus graph change analysis。

## 今日会话（2026-10-28 第二十轮）：WPE API 兼容边界复核

- 官方 WPE 2.54 迁移说明确认 `WPE_SETTING_DISABLE_ANIMATIONS` 已替换为 `WPE_SETTING_REDUCED_MOTION`；pub.dev 当前只有 `flutter_inappwebview_linux 0.1.0-beta.1`，仍引用旧名。
- 测试 Debian Trixie `libwpewebkit-2.0-dev=2.48.3-1` 与插件声明的 WPEBackend-FDO legacy fallback。该包没有 WPEPlatform pkg-config/header；为继续检查 FDO 分支，在临时容器补空 include 目录后，干净 `flutter clean` + Release build 仍因 `webkit_web_view_get_theme_color` 未声明失败。容器为 Bookworm 衍生/混合 Debian，不是干净 Trixie；无 WPE runtime 证据。细节见 `p00.4-linux-wpe-trixie-compat.log`。
- 未加编译宏、未改插件源码、未把临时目录 workaround 写入仓库。WPE 2.53.92 是官方开发版，需单独评估是否值得从源码构建；P00.4 仍 blocked，P01 仍 not-started。
- GitNexus 在提交 `5d8b795` 后重建索引：201 flows；188 个入口候选未进入排名、123 个 callee 因分支预算跳过、2 次 walk 达预算；缺失 flow 不能视为无影响。
- 提交前 GitNexus `detect-changes --scope all` risk=low（37 files/33 symbols/0 processes），staged risk=low（8 files/17 symbols/0 processes）。

## 今日会话（2026-10-28 第十九轮）：Flutter Linux/WPE 构建尝试与阻塞

- 本地临时 Debian sid 包环境下，Flutter 3.47.8 / Dart 3.13.7 的 probe `flutter analyze` 与 `flutter test` 通过；Release 构建失败在 `flutter_inappwebview_linux 0.1.0-beta.1`，`in_app_webview_settings.cc:405` 引用了 WPE 2.54.2 头文件不存在的 `WPE_SETTING_DISABLE_ANIMATIONS`（头文件提供 `WPE_SETTING_REDUCED_MOTION`）。没有修改插件源码或加兼容宏。
- 首次 CMake 配置发现遗漏 `libsecret-1-dev`，已补到 `.github/workflows/p00-web-engine-linux.yml` 和 probe README。完整环境、命令结果与编译错误见 `p00.4-linux-wpe-build.log`；更新静态证据 JSON 与 Web ADR。Xvfb runtime replay 未运行，无 WPE MHTML、截图和内存样本。
- 本地容器从缓存的 Bookworm 衍生镜像升级 sid 包，`/etc/os-release` 报 `forky/sid`，不是干净的 `debian:sid` workflow 环境；包版本已在证据中记录。GitNexus 索引在 Flutter 生成文件后重建为 up-to-date；`WebEngineProbePage` impact 为 LOW，1 个直接调用、0 流程；CMake 文件 impact 为 UNKNOWN，文本确认本轮只补构建依赖。
- 提交前 GitNexus `detect-changes --scope all` 为 risk=low（38 files/34 symbols/0 affected processes），staged 为 risk=low（9 files/18 symbols/0 affected processes）。索引仍有流程截断：186 flows、208 个入口候选未纳入、98 个 callee 被跳过、2 次 walk 达预算；不把缺失 flow 当作无影响。
- P00.4 仍 blocked：Mac、Microsoft 官方服务身份/许可未解决，Linux WPE 在该插件/API 组合上无法构建；P01 仍 not-started。没有修改 `app/` 或 `crates/`。
- 收尾门禁：Windows Git Bash `bash init.sh --fast` 与完整 `bash init.sh` 均通过；`cargo fmt --check`、`flutter analyze` 也通过。完整脚本覆盖 Rust 测试、Clippy、核心 DLL 构建和 Flutter 122 项测试；2,000,001 UTF-16 单元恢复夹具约 2 分钟完成，结果符合现状预期。

## 今日会话（2026-10-28 第十八轮）：Linux WPE runner 与 beta 探针复验

- 为 Flutter Linux 加入生成的 Linux runner、Debian sid WPE 构建 workflow 和 Xvfb 生命周期采样脚本；锁定 `flutter_inappwebview 6.2.0-beta.3` / `flutter_inappwebview_linux 0.1.0-beta.1`，Linux WebKit 保存 MHTML 到 `.mht`，用插件 PNG API 截图并验证同 view 重载标记。Linux runner 尚未执行，不记为 runtime evidence。
- 所选插件的公开方法表将 `callDevToolsProtocolMethod` 限于 Windows WebView2；`isInspectable` 表未包含 Linux。静态契约与未运行边界见 `p00.4-linux-wpe-evidence.json`，P00.4 继续 blocked。
- Windows Git Bash Flutter 3.47.8：探针 `dart format`、`flutter analyze`、`flutter test` 通过；NuGet CLI 下载依赖后 Release build 退出码 0。beta.3 自动 WebView2 生命周期回放通过，1,438-byte MHTML 在同一 view 重载且两张截图均含页面标记；销毁后 30 秒单进程 203.2 MiB，探针退出。原始数据见 `p00.4-web-beta-run/` 与 `p00.4-web-beta-evidence.json`。
- Windows Git Bash `bash init.sh` 本轮退出码 0：Rust workspace tests、clippy、核心库构建与 Flutter 122 项测试通过；2,000,001 UTF-16 单元恢复夹具完成并保留预期现状。启动时 bashrc 有编码告警，不影响门禁结果。
- 新增 Linux Flutter/WPE workflow 仅在 PR/手动触发，未 push/dispatch；macOS workflow 也未运行。Marketplace/官方服务授权阻塞仍在，P01 不开工。没有修改 `app/` 或 `crates/`。

## 今日会话（2026-10-28 第十七轮）：补齐 macOS WebArchive 回放 runner

- Windows Git Bash 重验固定 SHA commit 下载 URL，HTTP 404；对官方 CLI 使用的语义版本解析端点发起 GET 也返回 404。微软维护的 `vscode-test` helper 与 VS Code CLI 更新服务源码都采用同一固定 commit URL。证据见 `reference-acquisition.md`；结论限于公开的官方路径，不推断所有内部/企业渠道。
- 给隔离 `tools/web-engine-probe/` 加入 Flutter macOS 工程骨架：macOS 使用 `WKWebView.createWebArchiveData()` 写出 `.webarchive`，在同一个 view 重新打开并验证页面标记。新增 Mac 重放脚本，采集 `footprint -targetChildren`、页面 JSON、Web Archive 和尽力截图；新增仅 `pull_request`/手动触发的 macOS 15 GitHub Actions 工作流。
- Windows Git Bash Flutter 3.47.8 下 `dart format`、探针 `flutter analyze`、`flutter test` 均通过；`cargo fmt --check && bash init.sh` 与单独 app `flutter analyze` 也通过。Mac 构建和运行尚未执行，Safari Web Inspector 附着仍需手动验证。Mac runner 是测试基础设施，不计平台 evidence，P00.4 仍 blocked。
- GitNexus staged 检查为 risk=medium，37 个文件/20 个符号/5 条受影响流程；五条均为隔离探针的 build、导出、重载、销毁与自动回放路径。all scope 还包含工作区用户既存改动。`_captureMhtml`、`_captureRenderedPage`、`_openMhtml`、`_runAutomaticReplay` 的 impact 为 LOW。`_toggleWebView` 显示 HIGH，因此撤回该方法内的状态文案改动并保持方法原样；`State.build` 图谱为 UNKNOWN，源码检索确认它是 Flutter 覆写且动态回调位于该方法内，调用边界已人工复核。流程索引自身存在截断，缺失流程不视作无影响。
- 未修改 `app/` 或 `crates/` 产品代码；P01 未开始。

## 今日会话（2026-10-28 第十六轮）：P00 完整门禁复验

- Windows Git Bash 执行 `cargo fmt --check && bash init.sh` EXIT=0；Rust workspace tests、core 构建、clippy 零警告、Flutter 122 项测试全绿。RECOVERY-01 实际接受 2,000,001 个 UTF-16 单元，重启恢复内容仍只有磁盘上的 5 个单元，夹具符合预期。
- 单独执行 Flutter `analyze` EXIT=0，`No issues found!`。本轮没有改动 `app/`、`crates/` 或产品依赖。
- GitNexus 状态在提交 `7a67d8f` 时 up-to-date；本次仅更新状态/交接文档。只提交本轮文档，不包含工作区已有的其它用户改动。
- P00.4 的 macOS、Linux Flutter/WPE/CDP 与 Microsoft 官方服务身份/许可阻塞仍未解除；feat-022/P00 保持 in-progress，P01 未开始。

## 今日会话（2026-10-28 第十五轮）：复核官方发行物与 Linux WPE runner 前提

- Windows Git Bash 重查 Code-OSS 固定 SHA 的微软发行地址：`latest/win32-x64-archive/insider` 当前回到 1.144.0 Insiders、revision token `abc2b20cb3e724689f78f5d2a3c231589b25483c`；固定 SHA 与 1.145.0 下载 URL 仍 404。P00.1 继续以已启动的 pinned Code-OSS 源码构建为参考，不替换版本，也不把其它版本当等价发行物。
- 重新核对微软 FAQ 与 Settings Sync 文档：Marketplace 限 Visual Studio 产品家族且不允许 Code-OSS fork；Settings Sync 不支持自定义后端。未登录、未请求 Marketplace 或写入服务，P00.4 服务身份/许可阻塞保持。
- 调查 Linux Flutter 路径：上游插件 v6.2.0-beta.3 才加入 Linux，依赖独立 WPE 实现；Ubuntu 24.04 WSL 当前没有 Linux Flutter/Dart SDK 或 WPE 开发包，主机只有 Windows Flutter SDK。Debian sid WPE 2.54.1 包是可选 runner 路线，但本轮未构建/运行 beta 插件；GTK 原生探针不替代该验收。
- GitNexus `detect_changes` all/staged 均 risk=low；staged scope 为 5 个文档文件、0 条受影响流程。返回对象未带 `partial`/`truncated` 字段；分析器流程索引仍有截断（187 flows、406 个入口候选中 206 个未入选、98 个 callee 被跳过、2 次 walk 达预算）。
- Windows Git Bash `bash init.sh --fast` EXIT=0，Flutter 122 项通过。无 app/、crates/ 或产品依赖改动。P00.4 仍 blocked，feat-022/P00=in-progress，P01 依赖未满足。

## 今日会话（2026-10-28 第十四轮）：补充 Linux WebKitGTK 原生引擎证据

- WSL2/WSLg 上运行 GTK 3.24.41 + WebKitGTK 2.52.6 原生探针；离线 HTML 渲染、页面快照、MHTML 保存及同一 view 重载均通过，Web Inspector 成功附着并留存截图。此结果不代表 Flutter Linux/WPE 集成，也不证明 Chrome CDP 兼容。
- 单次 Private_Clean + Private_Dirty 进程树样本：空壳 1 个进程 / 22.7 MiB，页面加载 3 个 / 170.0 MiB，MHTML 重载 3 个 / 199.2 MiB，Inspector 完成 5 个 / 449.8 MiB，销毁 30 秒后 2 个 / 69.6 MiB；NetworkProcess 仍在，且非 docs/04 的三轮及 1/10/30 分钟产品验收。WSLg 报告 DRI3 不可用。
- 新增可重放 runner `tools/web-engine-probe/linux/run-webkitgtk-probe.sh` 和探针 `webkitgtk_probe.py`；原始阶段 JSON、PNG、MHTML 与聚合摘要位于 `docs/diagnostics/2026-10-27-p00/p00.4-linux-webkitgtk-run/` 和 `p00.4-linux-webkitgtk-evidence.json`。不安装依赖包，runner 将所需 typelib/Cairo bridge 解到临时目录。
- Windows Git Bash `bash init.sh --fast` EXIT=0；`bash -n`、Python `py_compile` 与相对输出路径的 Linux runner 重放 EXIT=0，九个阶段均产出；MHTML 两次重放均有 MIME 头/页面标记，截图一致。MHTML MIME boundary 随次生成，哈希不同；归档摘要只记录提交的规范样本哈希。没有修改 app/ 或 crates/ 产品代码。
- GitNexus 本轮 `detect_changes` 的 all 与 staged scope 均为 risk=high；staged scope 覆盖 22 个文件与 8 条受影响流程，流程均落在独立 WebKitGTK GTK 探针的生命周期/采样路径。all scope 还包含未暂存的用户既存 README/app/workbench 修改。检测返回结构未带 `partial`/`truncated` 字段；索引构建报告 process graph 本身被截断（187 flows、406 个候选入口中 206 个未入选、98 个 callee 被跳过、2 次 walk 达预算），所以不把缺失流程视为无影响。
- P00.4 仍 blocked：Flutter Linux 插件/CDP、macOS 和 Marketplace/官方服务条件仍未解决；P01 依赖 P00，不开工。

## 今日会话（2026-10-27 第十三轮）：P00.4 Web 与官方服务风险实验

- Web 实验使用独立 `flutter_inappwebview 6.1.5` Windows Release 探针；按生命周期阶段标记采样，CDP `Page.captureSnapshot(format=mhtml)` 导出 1,438-byte MHTML，并在同一 WebView2 中重载；`Page.captureScreenshot` 导出的初始页与 MHTML 页均含 `WEB_ENGINE_PROBE_OK`。
- 单次进程树 Private Bytes：挂载前 1 进程 / 198.1 MiB，初始 WebView 7 进程 / 369.3 MiB，MHTML 阶段 7 进程 / 404.1 MiB，销毁后 1 进程 / 211.0 MiB，30 秒后 1 进程 / 203.9 MiB。探索样本不是 docs/04 三轮和 1/10/30 分钟验收。
- Windows `flutter analyze` 零问题、`flutter test` 1 项通过、Windows Release 构建通过；当前 MSVC 需 NuGet 和临时 coroutine 弃用宏。没有修改 app/ 或 crates/。
- macOS 无测试设备；WSL 没有 Linux GUI/Flutter Linux/WebKitGTK/WPE，跨平台 Web/CDP/MHTML 仍未验证。
- 固定 Code-OSS 1.145.0 `product.json` 缺少正式版 auth/Sync/gallery/tunnel 配置；本机另装 Microsoft VS Code 1.142.0 Stable 有独立产品身份字段，凭据值未复制。官方 FAQ 明确 Marketplace 不允许 Code-OSS fork 使用，Settings Sync 不支持自定义后端；无账号登录、OAuth 注册、Marketplace 请求或隧道创建。
- 阶段提交门禁：Windows Git Bash `cargo fmt --check`、`bash init.sh` 与单独的根目录 `flutter analyze` 均 EXIT=0；完整 Flutter 测试通过（122 项）。
- GitNexus 索引更新后，完整 `detect-changes --scope all` 无 `partial`/`truncated`：107 files / 271 symbols / 17 flows，risk=critical，包含工作区其它既存改动。仅 staged scope 也无 `partial`/`truncated`：78 files / 255 symbols / 17 flows，risk=critical；受影响项来自两个独立 Flutter 探针的通用 Win32Window 生命周期模板，以及 Web 探针自动回放路径，未涉及 app/ 或 crates/。Analyzer 本身仍报告 process graph 截断（187 flows；393 个候选入口中 193 个未入选、98 个 callee 被跳过、2 次 walk 达到预算），缺失 flow 不视为无影响。
- 证据：`p00.4-web-adr.md`、`p00.4-web-evidence.json`、MHTML/PNG/进程树 JSON、`tools/web-engine-probe/`；`p00.4-services-adr.md`、`p00.4-services-evidence.json`。
- P00.4 记为 blocked，feat-022/P00 保持 in-progress；P01 依赖 P00，当前不能签收或开工。

## 今日会话（2026-10-27 第十二轮）：P00.4 实验1编辑器风险探针

- 独立 Flutter Windows 探针运行 CodeForge 11.3.0；未改 Alula 产品工作台或 Rust 文档模型。
- Windows 11 Microsoft Pinyin 实测 composition/candidate commit/Escape cancel/Latin incremental input。Flutter widget characterization 验证 composing 文本未提前改权威文本、提交后单次撤销恢复；Delta 插入分发到主光标和三次光标并可一次撤销；10,000 行视口滚动。
- Windows Git Bash flutter analyze 与 flutter test 均 EXIT=0，4 项测试通过。Debug混合输入累计帧/按键采样仅作探索记录，不作为延迟或性能验收。
- 决策：CodeForge 11.3.0 保留为 P03 候选，不直接集成；Rust DocumentModel 仍须是唯一权威文本。三平台IME、Rust往返/背压、Release内存/时延、Emoji/ZWJ/组合字符/CRLF/BOM、多视图/无障碍等未验证。
- 证据：docs/diagnostics/2026-10-27-p00/p00.4-editor-adr.md、p00.4-editor-evidence.json、PNG 截图及 tools/editor-ime-probe/。
- P00.4 状态改为 in-progress；下一项顺序执行 Web/CDP/MHTML/按需内存实验，之后才做官方服务/注册前提实验。

## 今日会话（2026-10-27 第十一轮）：P00.3 现状风险夹具验收

- 新增 Flutter 双文件交替撤销、超 2M UTF-16 单元未保存恢复测试；新增 Rust 关闭工作区进程、1.2s 延迟补全测试及专用 fake LSP。
- Windows 11 Git Bash 运行四个现状夹具：撤销跨文件串写；超 2,000,000 UTF-16 单元正文未写入 journal，重启后读回磁盘 `seed\n`；关闭全部文档后 LSP 子进程仍存活；1.2s provider 令调用方等待 1.2s。固定 Code-OSS 1.145.0 的隔离运行再验证双文件分别撤销各自内容。
- 采集真实 Alula 空工作区页面图 `docs/diagnostics/2026-10-27-p00/alula-welcome.png`。与固定参考同为 1505×1005、1204×804 逻辑视口、DPI/DPR 1.25、深色主题；Alula 为 zh-CN、参考为 en-US，文字视觉配对留到 P05。
- DoD 全绿：`bash init.sh --fast`、`bash init.sh`、`cargo fmt --check`、`flutter analyze` 均 exit 0；Rust workspace tests/clippy/build_core 通过；Flutter 122 项通过。Windows 工具链/fixture 输出见 `p00.3-environment.json` 与 `p00.3-current-state.json`。
- `docs/03` 将 P00.3 标为 done，P00.4 仍 not-started。三项限时实验尚未开始；P00 整体仍 in-progress。

## 今日会话（2026-10-27 第十轮）：P00.2 原子贡献与运行时登记导出

- 固定源码 AST、95 个扩展 manifest、`product.json` 和隔离运行时 registry 导出为 12,958 条唯一登记记录；导出器验证 pinned commit/tree，保留运行时独有 ID、无稳定 ID、无目录路由和无 feature 路由等未决项。
- 运行时快照：2,684 条命令、5 种语言、1,289 个配置键；client-only 宿主未加载随附扩展 payload，静态 95 个 manifest 与运行时 0 个产品扩展的差异单独记录。运行时配置候选 1,289/1,289 可查。
- 检查发现并修正对账逻辑，防止把运行时独有项误计为源码项；注册记录 ID 现在唯一。当前尚有 6,828 条未决注册/路由，不计作覆盖率，留待后续逐项复核。
- 证据：`docs/diagnostics/2026-10-27-p00/atomic-contributions.md` 与 JSON ledger；可用 `node tools/vscode-parity/export-atomic-contributions.mjs --source=<pinned-checkout>` 重放。
- P00.2 导出器子项完成，P00 总包继续 in-progress；下一项为 P00.3 黄金基线/故障夹具。`bash init.sh`、`cargo fmt --check`、`flutter analyze` 均 EXIT=0，详见 `docs/diagnostics/2026-10-27-p00/p00.2-validation.log`。
- GitNexus `detect-changes --scope all` 报告 risk=critical（48 files/264 symbols/20 flows），包含此前已有的 README 和 app 修改；staged scope 为 19 files/248 symbols/17 flows，命中本阶段新导出器流程与文档，无 Alula 产品源码。记录于 `docs/diagnostics/2026-10-27-p00/atomic-contributions.md`。

## 今日会话（2026-10-27 第九轮）：P00.1 固定参考构建与启动

- 固定 SHA `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e` Code-OSS client-only build 成功；Electron `43.8.3` 生成并成功启动 Workbench。构建输出 `client=full, extensions=skip, copilot=skip`，未编译外接 AI lane。
- 使用独立 user-data/extensions 目录启动，无账号登录；CDP 导出 viewport/DPI/locale/主题和 `product.json` 内置扩展清单，并保存 Workbench 欢迎页截图。
- 官方微软精确 SHA 发行物仍未找到；只把 Code-OSS 源码作为参考构建。remote 子树 postinstall 为非桌面 client 依赖，构建取证后停止；不将 remote 依赖视为已安装。
- 仓库 DoD：`bash init.sh` EXIT=0（Rust test、clippy、build_core、Flutter 120 tests）；另跑 `cargo fmt --check`、`flutter analyze` 均通过。Git Bash 启动有 `.bashrc` UTF-16 BOM 提示，但命令继续并全绿。
- 证据：`docs/diagnostics/2026-10-27-p00/reference-acquisition.md`、`capture-reference.mjs`、`runtime-evidence.json`、`reference-workbench.png`。P00.1 已验收，P00 总包仍 in-progress。

## 今日会话（2026-10-27 第八轮）：P00.1 固定参考获取（历史进度）

- 切到 `codex/vscode-parity-p00` 分支，保留工作区既存改动；没有整仓暂存或提交。
- GitHub 官方 commit API 核实 pinned SHA、tree、parent 与签名；`package.json` 为 1.145.0，`product.json` blob 已核验。
- 官方 Insider 最新归档落在 1.144.0 / 不同 commit；精确 SHA 与 1.145.0 的测试下载 URL 返回 404。本地 `code` 为 1.142.0，不能代替固定参考。
- Git smart-protocol 在 WSL 与 Windows Git Bash 均挂起；固定源码后续改用限制目标的 Git 协议 v2 relay 获取，commit/tree 已核验。该轮结束时构建和启动尚未完成。
- 基线：WSL `init.sh --fast` 因无 cargo 及 Flutter shell CRLF 失败；Windows Git Bash 的同命令退出 0，Rust 测试/build_core 与 Flutter 120 项通过。Node 24.22.1、npm 12.0.2、cargo 1.97.1；npm registry ping 17.7 秒成功。
- 证据：`docs/diagnostics/2026-10-27-p00/reference-acquisition.md`。本轮没有产品实现变更，不做内存或 UI 等价结论。

## 今日会话（2026-10-27 第七轮）：完整复刻计划

- 固定上游：vscode `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`（1.145.0开发快照）；
  docs `da213552439825628e0ab958dbde1e413dbc36bf`。通过官方GitHub connector实查目录、
  90个非AI产品manifest/74个language ID/89个grammar贡献及3个下载式预置调试扩展。
- 总计划16实施包P00–P15，含架构/依赖/风险/资源/跨平台界面及行为验收；矩阵342条功能族
  与14项边界决策。功能族仍须P00展开为原子注册项，不声称已完成100%语义覆盖。
- 范围包括内置扩展、终端、默认JS调试、Notebook宿主/输出、Markdown rich/math/Mermaid、
  集成浏览器、Profiles/Sync、Cloud Changes、公网Ports等非AI外部服务。外部服务互通前提单列，
  不能因联网删需求，也不冒称额外Python/Jupyter/Remote等provider已默认提供。
- 修正旧计划只要求结构等价、历史状态过期、空窗内存被当同功能−50%已通过的问题。
  现有全局UndoStack/大文档备份/同步FFI/800ms轮询/LSP回收等静态风险列入P00/P01/P02。
- 按Startup规则复验发现当前工作树Flutter编译失败：`_findRenderEditableOf`递归误调用
  接收BuildContext的方法；GitNexus impact LOW（2个上游方法、Ctrl+点击流程），仅一行改为
  正确RenderObject递归辅助方法。保留其余用户既存代码/skill改动。
- 验证：Windows Git Bash执行cargo fmt --check + bash init.sh + flutter analyze，EXIT=0；
  Rust workspace测试全绿、Flutter120测试通过，clippy零警告/analyze零问题。
  证据：docs/diagnostics/2026-10-27-parity-plan/full-validation.log；前后fast日志同目录。
- 当前WSL无cargo且Windows Flutter shell为CRLF，不能直接据WSL失败判业务错误；使用现有
  Windows工具链复验。原Windows GitNexus元数据在WSL无效，隔离索引在
  `/tmp/alula-plan-gitnexus`，不改原`.gitnexus`缓存；过程发现截断不可推断缺失调用不存在。
- 计划结构/链接/依赖自检通过，harness100/100；全工作树graph change analysis记录于同目录。
  最终证据见verification.md。feat-021计划完成；P00–P15未开始，未提交、未推送。

## 今日会话（2026-10-27 第六轮）：feat-outline 大纲视图（首个 Rust 侧功能）

- **全栈贯通**：editor-lang.symbols()（tree-sitter 遍历 10 类定义节点，impl 取
  「Trait for Type」，UTF-16 偏移/行号，嵌套+深度保险）→ editor-core.doc_symbols
  → FFI alula_symbols（**ABI 3→4** 双侧握手）→ Dart core.lsp.symbols →
  大纲侧栏视图（类别徽章/行号/点击跳定义）+ 编辑后防抖刷新（版本去重）。
- **顺修真实 UX bug**：外部刷新重建文件树丢展开状态（git status 写 .git 即
  触发监视刷新，用户展开被抹掉）→ _refreshTree 快照并恢复展开态。
- CI Format 门抓了新代码格式（cargo fmt 补齐）。
- 测试：3 Rust 单测 + 1 端到端 widget；全量 120 绿 + CI 全绿。

## 今日会话（2026-10-27 第五轮）：feat-filewatch 文件监视

- WorkspaceWatcher：Directory.watch(recursive)（Windows/Linux 原生递归，零新
  依赖），600ms 防抖收敛，错误静默降级；先探测本平台递归可用性再动工。
- 外部变更后：文件树刷新（根+已展开目录保留展开态）、Git 状态刷新、
  打开文档检测——干净文档自动重载、脏文档仅提示（不覆盖本地编辑）。
- analyzer info 清零（5 项字符串插值 lint）——init.sh 不含 analyze 的盲区
  被 CI 抓到一次，注意提交前跑 analyze。
- 测试：3 watcher 单测 + 1 端到端（外部写盘→自动重载）；全量 119 绿 + CI 全绿。

## 今日会话（2026-10-27 第四轮）：feat-search 搜索视图

- **SearchService**：后端探测 rg --json → git grep --untracked → 不可用提示；
  流式命中（StreamController + 取消订阅终止子进程）；上限 500。
- **三个实战坑**：① rg 在 stdout 管道化且无显式路径时等待 stdin（补 '.'）；
  ② git grep 默认不搜未跟踪文件（补 --untracked）；③ pattern 必须在
  '--' pathspec 之前。CI 又抓到一个：rg 探测要捕 ProcessException（可执行
  文件不存在直接抛异常，不只是非零退出码）。
- **UI**：活动栏搜索图标激活（侧栏第三视图）+ Ctrl+Shift+F 命令/键位 +
  搜索框（Enter/大小写切换）+ 命中列表；点击命中打开文件并跳转到对应行。
- 测试：10 服务测试 + 1 端到端 widget（runAsync）；全量 115 绿 + CI 全绿。

## 今日会话（2026-10-27 第三轮）：feat-git Git 面板

- **GitCli**（Dart CLI 封装）：status --porcelain -z 解析（rename/中文路径/
  未跟踪目录归一化）、add/reset/commit/diff/log；默认 runner 显式 UTF-8
  （Windows 码表乱码坑）；runner 可注入。6 假 runner 单测 + 4 真 git 集成测试
  （临时仓库全流程，局部 user 配置）。
- **UI**：活动栏双视图切换（资源管理器/源代码管理，重复点折叠）；Git 面板
  （分支/暂存区与工作区分组/单文件暂存取消/提交框/错误展示）；点击更改文件
  → 底部面板「Git Diff」标签看差异。
- **踩坑**：widget 测试假 async zone 里真实 git 子进程永不完成 → tester.runAsync
  包裹；ListTile 在彩色容器内触发框架断言 → 透明 Material 包裹。
- 测试：104 全绿 + init.sh + CI 全绿。

## 今日会话（2026-10-27 第二轮）：feat-010a 撤销/重做 + 查找替换

- **决策**：Flutter 内建 UndoHistory 探测死锁（测试环境）且绑死 TextField
  （组件选型会失效）→ **自研 UndoStack**（文本快照制：400ms 打字合并、
  100 帧/200 万字符双上限淘汰、新变更作废 redo）。撤销 = 快照写回 controller
  经 diff→FFI 同步，一致性天然成立。
- **关键机制**（两条都踩过）：① 每文档 FocusNode onKeyEvent 在事件分发第一站
  拦截 Ctrl+Z/Shift+Z/Y/F/H——原生 UndoHistory 在焦点链更下方注册同键；
  ② 撤销快照基线必须在 savedText 前移之前捕获（先写反过一次，端到端测试抓住）。
- **查找替换**：find_replace.dart 纯逻辑（非重叠匹配/大小写切换/从后向前
  全部替换，UTF-16+Emoji 用例）+ 编辑器右上角浮层（计数 x/y、上下导航、
  替换/全部替换）；标题栏新增「编辑」菜单。
- 测试：16 纯逻辑 + 1 端到端；全量 93 绿 + init.sh + CI 全绿。

## 今日会话（2026-10-27）：W3-2 键位注册表

- **KeybindingSet**：默认表 10 键位（逗号分隔多键位）、parseChord 解析、
  用户 keybindings.json 覆盖（追加 = 同命令重绑定、'-command' 移除、损坏逐条忽略）、
  KeybindingsStore 可注入。
- **页面接入**：全局 CallbackShortcuts 由注册表生成；编辑器级快捷键全部并入；
  F1-F3 命令化；菜单键位提示动态化（用户重绑定后菜单自动跟随）。
- **踩坑记录**：SingleActivator 没有重写 ==/hashCode（Shortcuts 走 accepts()
  分发），不能当查询键——值查询用 KeyChord。
- 用户交互复验通过（W2）；CI 两轮推送全绿。
- DoD：init.sh 全绿（Rust 41 + Flutter 76）。

## 今日会话（2026-10-26 第七轮续）：W3-1 命令面板 + CI 首跑修复

- **git push 首次执行**（8477ecc..ca26c07），CI 首跑**失败并抓到两个真问题**：
  ① mem-probe linux.rs 在返回 u64 的函数里用 `?`（Linux 路径首次被真实编译）；
  ② 5 个 widget 测试依赖 Windows 绝对路径 fixture。已修复：仓库相对 fixtureRoot
  + linux.rs and_then 归零 + 顺修侧栏标题混合分隔符切分 bug。
- **W3-1 命令面板**：CommandRegistry（11 条命令注册）+ fuzzyScore 模糊打分
  （子序列/连续/词首加权）+ QuickInput 浮层；Ctrl+Shift+P / Ctrl+P / Ctrl+B /
  Ctrl+J 全局键位（autofocus Focus 保证无焦点可达）；快速打开用有界文件索引
  （2000 上限，跳过 .git/target 等；同步 FFI 遍历大仓库会卡 UI，已知限制）。
- CI 复跑已触发（40355417691）。

## 今日会话（2026-10-26 第六轮）：W2-3 面包屑 + W2-4 会话 journal + 冒烟

- **W2-3 面包屑**：工作区相对路径段（根以下，对标 VS Code），点文件夹段唤起
  侧栏并沿祖先链展开文件树；多组各自有面包屑。
- **W2-4 会话 journal**：SessionStore（session.json 原子写盘，损坏回退）；启动恢复
  组/标签/焦点/文件树/未保存文本（journal 文本优先于磁盘；脏标记不跨重启保留，
  内容优先）；单文档文本上限 2M 字符。**顺手修正隐性 bug**：原 isDirty 是同步
  基线差值（每次 apply 后基线前移 → 脏点永不显示），新增 dirtyDisk 真磁盘脏标记。
- **实机冒烟**：W2 Release 稳态 189.9 MiB（+1.8% < 5% 护栏，≤200 线内），
  docs/baselines/2026-10-26/alula-w2-empty.md；启动级验证了两笔 Risk high 提交。
- ⚠️ 仍需人工交互复验：拆分/拖标签/强杀后 journal 恢复（真窗口操作）。
- DoD：init.sh 全绿（Rust 41 + Flutter 58）。

## 今日会话（2026-10-26 第五轮）：W2-2 编辑器组拆分

- **W2-2a 布局树分裂原语（commit 7a9d33a）**：splitLeaf（叶子→嵌套分割，权重交接，
  防重名）/removeLeaf（摘除 + 单子 split 自动折叠沿用权重；根直接子节点拒摘）+
  控制器转发 + 7 项模型测试。
- **W2-2b 编辑器组（commit 31b2ba6）**：EditorGroup（region+docs+activeDocId）替代
  全局文档列表；焦点组路由（拆分后新组获焦；点标签/编辑器切焦点；保存/补全/
  快捷键/新开文档进焦点组）；跨组跳转激活；空组自动摘除并组；「拆分编辑器」按钮。
- ⚠️ GitNexus 对 W2-2b 评 Risk high（2 文件 11 符号）——缓解：52 测试全绿含多组
  全链路 widget 测试；**待实机复验**。
- 清理：共享 _editorFocus 删除（多组下不成立）。
- DoD：init.sh 全绿（Rust 41 + Flutter 52）。

## 今日会话（2026-10-26 第四轮）：W1-3 补完 + 内存验收 + W2-1

- **W1-3 无边框窗口（完成，commit 007594a）**：开发者模式开启后接入 window_manager
  0.5.2；TitleBarStyle.hidden + DragToMoveArea + 双击最大化 + 窗口按钮；
  windowControls 开关隔离测试与插件通道。
- **W1 验收内存复测（通过，commit e633955）**：Release 实机 mem-probe 45s：
  **稳态 186.6 / 峰值 197.1 MiB**（≤200 线过；较 MVP +4.0% < 5% 护栏），
  docs/baselines/2026-10-26/alula-w1-empty.md。**feat-015 → done。**
- **W2-1 标签条交互（commit 后续）**：溢出横向滚动、中键关闭（kMiddleMouseButton）、
  Draggable/DragTarget 邻位拖动排序；widget 测试用鼠标指针拖 tab-3 到首位断言。
- **下轮首任务 W2-2 编辑器组拆分**：布局树 editor 叶子可分裂为组分割（复用
  WorkbenchGrid 引擎）；文档模型从全局 _openDocs 改为按组持有 + 焦点组路由快捷键；
  触点面大，需整轮专注做。

## 今日会话（2026-10-26 第三轮）：W1 布局骨架落地（docs/09 开始执行）

- **既有成果分 4 笔提交入库**（clippy/fmt 清理 → harness → CI → docs/09 计划）。
- **W1-1 布局树模型**：WbNode/WbSplit/WbLeaf 分割树（固定/弹性/折叠三形态）、
  moveDivider 拖拽数学（min 钳制 + 退化区间保护）、像素⇄权重双向换算无漂移、
  JSON 序列化 + defaultLayout。18 单测。commit `W1-1`。
- **W1-2 网格渲染 + 五大区**：WorkbenchGrid（分割条只在相邻弹性节点间、内置监听）、
  WorkbenchLayout 控制器（折叠记忆/唤起）；原 EditorPage 全逻辑迁 workbench_page.dart，
  旧工具栏动作拆入标题栏菜单/侧栏头部/编辑器动作区；诊断/补全/语法移入底部面板；
  main.dart 瘦身。38 测试。commit `W1-2`。
- **W1-4 布局持久化**：LayoutStore（原子写盘 + 损坏回退）、启动恢复、500ms 防抖落盘、
  dispose 冲写；layoutStore 注入点隔离测试与真实用户目录。42 测试。commit `W1-4`。
- **W1-3 无边框标题栏（已完成）**：用户开启开发者模式后接入 window_manager 0.5.2：
  TitleBarStyle.hidden + DragToMoveArea 拖拽移动 + 双击切换最大化 + -/□/× 窗口按钮
  （WindowListener 跟踪最大化态）；windowControls 显式开关隔离测试与插件通道。
- **W1 验收内存复测（已过）**：Release 实机 mem-probe 45s 采样，
  **稳态 186.6 MiB / 峰值 197.1 MiB**（≤200 验收线），较 MVP 基线 179.2 **+4.0%**
  （低于 5% 护栏，归属 = 工作台外壳），报告 docs/baselines/2026-10-26/alula-w1-empty.md。
- **feat-015 关闭（done）**：W1 全项完成。
- **决策微调**：Riverpod 推迟到 W3（命令/键位系统）引入；W1 用 ChangeNotifier +
  ListenableBuilder 已满足细粒度重建，少一个依赖。
- DoD：init.sh 全绿（Rust 41 + Flutter 43）。

## 上一会话（2026-10-26 第二轮）：工程化建设

| 项 | 结果 | 证据 |
|---|---|---|
| GitNexus 代码图谱 | ✅ 索引完成 | 796 符号 / 1681 关系 / 34 簇 / 66 执行流；`.gitnexus/run.cjs status` 报 up-to-date；CLAUDE.md / AGENTS.md 注入使用规则 |
| harness-creator 文档 | ✅ 五件套就位，validator 100/100 | AGENTS.md + CLAUDE.md（守则）、feature_list.json（14 项状态机）、progress.md（本文件）、init.sh（一键验证）、session-handoff.md |
| CI/CD | ✅ 工作流就位 | `.github/workflows/ci.yml`：Rust（fmt+clippy+test，Windows/Linux 矩阵）× Flutter（analyze+test，走真实 FFI）× harness 校验；`release.yml`：tag 触发 Windows/Linux 打包；YAML 语法已校验，**Actions 首跑待推送后确认** |
| VSCode 工作台复刻计划 | ✅ 计划成文 | `docs/09-VSCode工作台Flutter复刻计划.md`（W1–W6 里程碑 + 内存护栏） |
| 附带清理 | ✅ clippy/fmt 清零 | 修复 16 处 clippy 警告 + 全仓 cargo fmt；`build_core.sh` 补 Windows dll 支持；修复两处 init.sh 缺陷（flutter 路径解析、shell 语法） |
| 本机 DoD 复验 | ✅ init.sh 全绿 | EXIT=0：cargo test / clippy -D warnings / build_core / flutter analyze+test 全过 |

## 上一会话（2026-10-26 第一轮）：Phase 0 收尾 + Phase 1 增量 1

- 0-3 完成：rust-analyzer 全链路（诊断 7 条 / 补全 62 项 / 语法 40 token），
  截图 `docs/diagnostics/2026-10-26-lsp-demo/`。
- 0-4 完成并否决原型 A 路线（省 1.5% 内存，无竞争力），`docs/08`。
- 0-5 完成：mem-probe + bench + 首批基线 **alula 179.2 vs VS Code 959.5 MiB（−81.3%）**，
  `docs/baselines/2026-10-26/`。
- 0-7 完成：VS Code 卡死根因 = 系统提交内存耗尽，`docs/07`。
- 增量 1：文件夹→文件树→多标签→编辑→Ctrl+S 原子保存 + RA 多文件，
  截图 `docs/diagnostics/2026-10-26-phase1/`。

## 验证记录（本机，2026-10-26）

```
cargo test --workspace   → 10+12+3+2+3+1+3+4 全部 ok（41 passed, 0 failed）
flutter test (app/)      → 15 tests passed（含随机对拍 100 组与真实 FFI 闭环）
```

## Next（下一步，按 docs/03）

- #468 的 CI 49766254940 首次运行又遇到 Problems 第 250 行未找到首页按钮。本地单文件 2/2 和相同 SHA 重跑 11/11 通过。读取分页响应时快照变化会回到首页，失败日志未记录快照版本，原因待核实。另见该项 Windows 本地 JSON 缓存文件计数间歇失败，整组复跑通过。

- #467 的 CI 49756591971 首轮在 Problems 分页断言间歇失败，Windows 单文件复测 2/2 和原 SHA 重跑 11/11 通过。保留断言，若再现应核对根目录发布与分页时序。

- #466 为 Linux CI 补齐搜索依赖，实际运行时发现 SRC-06 夹具把含查询的 session.json 写进搜索目录。已隔离测试工作区并用延迟启动探针验证 499/500/501 边界，见 #466 记录。

- #464 的 [Release 49719294283](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49719294283) 仍有五个平台阻于既有 bundled_grammars/catalog.json 包校验。与 PR #554 的 CI 分开记录，待独立修复。

- Release 预览的 packaged grammar catalog 校验失败已在 #394 和 #409 复现。#409 保持语法目录和校验脚本原样，主 CI 通过。[#394 Linux ARM64](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49083048246/job/150982222008) · [#409 Linux ARM64](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/49149074133/job/151191626732)

- SRC-06 搜索上限测试将 `session.json` 放在搜索根目录。若会话写入先于 ripgrep 枚举，搜索词会出现在额外文件中。#255 的复验将该测试单独运行，后续维护测试时可把会话状态放到搜索根外。

- 大纲标签提示短时间再次悬停的固定版延迟差异，见 P05.466 的位置补充记录。


- P05.366 已复验长文件行号与正文对齐和输入窗口切换。
- LAY-15 Windows 和 X11 共用 Hold 键的切窗恢复、继续按住和真实重新按下均通过。
- 编号键位、现存组跨窗和主窗顺序建组均已在两端验收。辅助窗内创建下一组仍需 LAY-12 的同窗多组，方向配置归 P07。
- 默认单行多标签标题已对齐固定版高度，70 像素组的正文达到 16 像素。其他标签模式的高度继续按各自固定版状态验收。
- 大纲聚焦命令已在默认主侧栏验收。接下来按 docs/03 核对标题动作和树操作。
- 大纲标题的递归折叠和展开已验收。接下来按 docs/03 核对视图设置菜单与树操作。
- 大纲排序与工作区恢复已验收。接下来按 docs/03 核对跟随光标和列表揭示。
- 大纲跟随光标、视口外揭示和工作区恢复已验收。
- 大纲树内查找、筛选、高亮和工作区模式恢复已验收。
- 大纲树键盘焦点、方向键、Home/End、Space/Enter 已验收。
- 大纲查找输入交接、空结果、模式切换和焦点恢复已验收。
- 大纲查找历史的草稿恢复与到结果树的键盘交接已验收。
- 大纲树分页、视口边缘、首尾限位和筛选结果导航已验收。
- 大纲键入前缀、首尾回绕、超时和查找结果树焦点已验收。
- 大纲滚动固定祖先、分支推离和点击揭示已验收。
- 大纲普通行单击选择与源定位、查找结果点击和退出筛选恢复已验收。
- 大纲普通行的双击完整选区、源焦点和 UTF-16 范围已验收。
- 大纲默认单行行高与字号已在普通、聚焦、折叠和筛选状态验收。
- 大纲的三级缩进、行首折叠和筛选对齐已完成双平台验收。
- 大纲的默认分支引导线已完成悬停、焦点、选中、折叠及筛选的双平台像素对照。
- 大纲默认符号图标已按十种 Rust 类型验证，并核对 Windows 和 Linux 的字体与许可证打包。
- 大纲默认诊断标记已在真实 Rust 快照上验收。Linux 最终构建带读取日志直连复验收到完整快照，早期部分发布记录已保留。
- 大纲默认行焦点和选中配色已验收，查找输入与编辑器切换已保留原生对照。
- 大纲行已按固定版调整左右留白、圆角和列表底色，双平台原图与原生输入记录已登记。
- 大纲普通行悬停及焦点和选中优先级已通过固定版和双平台原生验收。
- 大纲名称和类型提示已验收，点击关闭和重新进入均有两端原生证据。
- 普通大纲标签提示已完成鼠标锚定，真实指针坐标和截图边界通过复核。
- Linux Xfwm4 隔离复验中，关闭辅助窗后有一处命令面板 Enter 未被接受，同项原生点击已验证回绕。后续独立复验输入事件与焦点。

- CMD-02 连续键入跨提供程序丢字已在 P05.214 修复，Windows 和 Linux 均验证 12 和 60 毫秒输入节奏。[证据](docs/diagnostics/2026-11-23-p05/p05.214-quick-access-stream.md)
- CMD-04 待复验：Windows 系统 Ctrl+Shift+O 仍待在终键可送达的环境复验，应用定向组合键与原生前缀入口已通过。[P05.213 记录](docs/diagnostics/2026-11-23-p05/p05.213-symbol-guidance.md)

- CMD-02 空工作台 Quick Open 前台确认焦点已在 P05.212 修复并原生复验。[证据](docs/diagnostics/2026-11-23-p05/p05.212-quick-open-focus.md)

1. P04.119 / EDT-19i 是唯一活动切片；planner 和 CI test-gate amendment 已实现。等待新 SHA PR CI 与 Platform Availability，记录最终结论后再关闭切片。
2. 新增的 Git panel 状态等待仅在现有 widget test 中，最大 10 秒；若 hosted 仍失败，先读取 runner/test 日志，不扩大到生产 Git/Workbench 代码，除非另行登记并重做 impact。完成该切片后再注册下一片 FFI/action。
3. 保留 P15 的 Windows 11/Narrator/DPI/主题、Linux native DRM、macOS Apple Silicon/native 输入门；Release 前跟进 macOS Bundle Identifier 警告与可发布架构包。P00–P13 完成前不恢复 500 MiB 优化目标。


## 今日会话（2026-10-29 第六十五轮）：完整复跑与同服务空闲对照

- 按用户要求重新完成 Windows Release Alula + Rust Analyzer 前台编辑验收。有效样本 1800.015 秒、150/150 次保存、1815 个一秒 mem-probe 样本；Private Bytes 峰值/稳定/最终 841.89/657.93/233.85 MiB，稳定值仍高于 500 MiB 目标 157.93 MiB。最终 marker/hash 通过，6 个观察 PID 在关闭+30 秒后全部退出，隔离 HOME/fixture 已删除、前台恢复。stderr 有两条 watcher-path 警告，没有非优雅 LSP shutdown 警告。原始报告：`docs/diagnostics/2026-10-28-p00/p00.4-windows-alula-rust-lsp-edit-30m-run3-20261029-065714888.{json,md}`、`-activity.json`、`-probe.stderr.log`。
- 一次零输入的启动尝试因独立 PowerShell 状态查询抢焦点而在首个编辑前中止（0 保存、0 样本）；对应 abort JSON 保留在 `...run3-20261029-065645804-abort.json`，不计为有效样本。有效复跑期间没有另开窗口。
- 按用户授权完成隔离 Microsoft VS Code 1.142.0 Stable + rust-analyzer extension 0.3.3089 / server 1.97.1 idle 对照。600 个进程树 Private Bytes 样本覆盖 759.872 秒（首末样本跨度 759.341 秒，中位采样间隔 1.249 秒）；峰值/时间尾段40%上中位/最终为 1655.61/1267.18/1265.46 MiB，final Working Set 1541.28 MiB；RA 可见，关闭+30 秒所有记录 PID 退出。启动时发生一次窗口前台切换，脚本恢复原窗口并最小化 VS Code 后继续，采样期间未再恢复。该样本使用隔离 profile/extensions/shared-data、未登录/Sync；VS Code 版本不是 pinned Code-OSS 1.145.0-dev，仅为补充对照。证据：`docs/diagnostics/2026-10-28-p00/p00.4-windows-vscode-rust-lsp-idle.{json,md}`、同目录 timestamped `.log`。脚本的前台布尔字段已由事件列表校正，600个采样数据未改。
- WSLg/Xvfb 主应用 1 GiB cgroup / swap=0 的真实 Rust Analyzer 10 分钟 idle：600 秒无输入，memory.current 峰值 803.91 MiB、scope PSS 峰值 889.30 MiB、单核归一 CPU 8.036%，OOM/OOM-kill=0/0；关闭+30秒 RA/proc-macro 退出。该单轮软件渲染样本不代表 DRM 主机。证据：`docs/diagnostics/2026-10-29-p00/p00.4-wsl-rust-ra-10m-idle-cgroup-1024-20261029-065450.{json,md}`。
- P00.4 仍 blocked：Windows Rust+RA 稳态超过 500 MiB，真实 DRM/WPE GBM/DMABUF 和 Microsoft 官方服务身份/许可仍不可用，VS Code 对照有版本差异，完整 docs/04 产品跨平台矩阵未完成；feat-022/P00 继续 in-progress，P01 不开始。没有提交产品代码。
- P00.4 阶段证据提交 `c7f0d9b` 已推送到 PR #1。GitHub 检查全绿：CI run `40791174980`（Flutter analyze/test、Ubuntu/Windows Rust、Harness）、macOS WKWebView/Safari run `40791174984`、Linux WPE run `40791174974`。

## 最新进展（2026-10-29，第六十九轮）

- 按授权继续 P00.4 本地 WSL idle 观察：在既有 WSLg/Xvfb Rust+RA 10 分钟样本基础上新增两轮；每轮 1 GiB cgroup、swap=0、无输入 600 秒。峰值 `memory.current` 为 809.56/821.54 MiB，scope PSS 峰值 880.26/892.16 MiB，OOM=0，应用退出码 0，关闭+30秒 RA/proc-macro 均退出，隔离 HOME/fixture 清除。三次观察汇总见 `docs/diagnostics/2026-10-29-p00/p00.4-wsl-rust-ra-idle-3run-summary-20261029.md`。
- 修正采样器以焦点 XTest 键盘输入打开 `rust-mini/src/main.rs`，短截图预检已看到该文件（`docs/diagnostics/2026-10-29-p00/p00.4-wsl-rust-ra-idle-ui-check-src-main-20261029.png`）；修正按空闲边界前样本归因进程 CPU。两个新样本中 Alula 分别消耗约 154.79/146.97 CPU 秒，RA 低于 10 秒快照分辨率；旧样本单核归一 CPU 为 8.036%，和新样本差异明显。当前归因提示 WSLg/Xvfb software-GL 路径需要单独调查，不能外推真实桌面。另一次短截图检查的 UI 关闭未在限时内退出（SIGTERM，exit -15），已从有效内存样本中排除，失败预检见 `docs/diagnostics/2026-10-29-p00/p00.4-wsl-rust-ra-idle-ui-preflight-20261029.{json,md}`；三轮正式样本均为 exit 0。
- 这三次 WSLg 观察的 scope PSS 峰值中位数 889.30 MiB，高于 500 MiB Rust+RA 目标；它们不覆盖真实 DRM/WPE GBM/DMABUF、完整 docs/04 多场景压力矩阵或同版本编辑负载。P00.4/feat-022 仍 blocked/in-progress，P01 不启动。本轮未改产品源代码。
- 阶段提交 `07515f3` 已推送至 `codex/vscode-parity-p00`；GitHub CI `40806485257`、Linux WPE `40806485215`、macOS Web Engine `40806485341` 均成功。它们不替代原生 DRM/GBM 与完整 docs/04 产品矩阵。

## 今日会话（2026-10-29 第七十五轮）：固定版 Code-OSS 同服务 idle 启动诊断

- 用户授权的版本匹配对照尝试未进入 Workbench：固定 Code-OSS 1.145.0-dev / Electron 43.8.3，配置同一 rust-analyzer 1.97.1 与隔离 profile、扩展、shared-data、fixture；脚本先前的直接启动和随后上游 `scripts/code.bat` 启动均未观察到 renderer/RA，没有产生有效内存样本。最后一轮在30秒 renderer 快速门失败并清理；确认没有隔离进程或临时目录遗留，也没有 Marketplace/账户登录。
- 前面一次直接启动在4个 Code-OSS 进程下记录至240/600点后中止，另一次正确批处理入口等待180秒未见 RA；这些均无效，不与 Alula 内存比较。完整尝试、限制和日志索引见 `docs/diagnostics/2026-10-28-p00/p00.4-code-oss-rust-lsp-idle-startup-failure-20261029.{md,json}`，可重放的 fail-fast runner 为同目录 `p00.4-code-oss-rust-lsp-idle-10min.ps1`。
- 有效的 Microsoft VS Code 1.142.0 同服务 idle 对照仍是单独补充证据，版本与固定 Code-OSS 不匹配且不含编辑负载；Windows Alula 30分钟/150次保存编辑重跑已在既有进度中记录，稳定 Private Bytes 657.93 MiB，超过500 MiB目标。P00.4/feat-022 继续 blocked/in-progress，P01 不启动；没有产品代码改动。
- 提交前完整 `bash init.sh` EXIT=0：Rust workspace tests、Clippy、`build_core` 与 Flutter 122 项测试通过；PowerShell runner AST parse 和 evidence JSON 校验也通过。


## 本轮（2026-10-29）：固定版 rust-analyzer 配置审计

- 检查本机 0.3.3089/server commit `5ec20d044d`：扩展 schema 暴露 per-query LRU 设置，但固定源码中的应用函数为 Salsa 迁移留空；不运行该无效实验，也不削减语言能力。报告：`docs/diagnostics/2026-10-29-p00/p00.4-rust-analyzer-query-lru-config-audit.md`。
- P00.4/feat-022 保持 in-progress/blocked；P01 不启动。

## 今日会话（2026-10-30）：P02.2 dirty/savepoint

- 完成 P02.2：拆分磁盘 savepoint savedText 与 Rust diff 基线 syncText；undo/redo 跨已保存文本时 dirty 正确清除/恢复，Rust resync 不覆盖磁盘 savepoint。Widget fixture 覆盖 Ctrl+S、undo、redo、标签 dirty 点及磁盘内容。
- 完整门禁 FLUTTER_BIN=/tmp/alula-flutter-serial bash init.sh 通过：Rust workspace tests、Clippy、build_core、Flutter 133/133；另有 cargo fmt --all -- --check、Flutter analyze（0 issues）、定向 19 项测试通过。细节和风险边界：docs/diagnostics/2026-10-30-p02/p02.2-savepoint-dirty-undo.md。
- Rust + rust-analyzer ≤500 MiB 目标已按用户调整暂时移出当前目标，历史测量仅作基线，P14 重新定标；下一项 P02.3 Save As/Revert。现有工作树包含无关用户改动，阶段提交会按文件及内容精确选择。

## 今日会话（2026-10-30）：P02.3 Save As/Revert

- 完成 P02.3：新增 file.saveAs/file.revert、Save As 快捷键及 File 菜单；路径迁移更新 URI/名称/savepoint/journal，并检查重复打开路径和覆盖确认；Revert 读取当前路径磁盘内容、同步 Rust/controller、确认丢弃脏文本并清空撤销历史。
- 增加保留 Rust 缓冲区的 didClose FFI，Dart/Rust ABI v8 双侧握手；fake-LSP 集成测试覆盖旧 URI didClose、新 URI didOpen 与关闭次序。平台原生文件选择器未纳入本切片，使用路径输入对话框。
- 最终门禁：cargo fmt、Flutter analyze 0 issues、FLUTTER_BIN=/tmp/alula-flutter-serial bash init.sh EXIT=0；Rust workspace、Clippy、build_core、Flutter 135/135 全绿。详见 docs/diagnostics/2026-10-30-p02/p02.3-save-as-revert.md。
- 500 MiB 数值优化继续放在 P14；下一切片 P02.4 编码/BOM/EOL。工作树仍有其它用户未提交改动，按 staged snapshot 精确提交。

## 今日会话（2026-10-30）：P02.7 跨文档 WorkspaceEdit 事务

- 完成 P02.7 并关闭 P02/feat-024：ABI v11 增加 Rust 多文档事务 API，所有文档版本、编辑范围均验证成功后再替换 live buffers；任一文档版本/范围错误、重复 ID 或空事务均原子拒绝。
- Dart planner 将 LSP UTF-16 行列映射到原文偏移，处理 LF/CRLF、emoji 代理对、重叠与多位置编辑；工作台提交后同步 Rust 版本、controller、selection、dirty/journal 状态。各文件有独立撤销帧并关联 transaction ID。
- 证据：`docs/diagnostics/2026-10-30-p02/p02.7-workspace-edit-transaction.md`。`bash init.sh` EXIT=0，Rust workspace / Clippy / build_core / Flutter 163 项通过；`cargo fmt --check`、`flutter analyze --no-pub` 0 issues。服务端主动 `workspace/applyEdit` 接收留待 P12。
- 用户确认架构与默认功能优先，500 MiB 数值目标继续安排到 P14。下一阶段 P03 编辑器输入与绘制，开始前按 docs/03 拆分受控子项。提交只含 P02.7 快照，既有工作区改动保留。

## 今日会话（2026-10-30）：P03.1 Rust 有界范围读取

- P03 已按 docs/03 拆分 P03.1–P03.6；当前只完成 P03.1。CodeForge 11.3.0 本机候选控制器拥有完整 Rope 且 `text` getter 物化全文；P03.1 没有选择最终控件。Rust 文档模型继续为权威，组件选择和可视区原型留到 P03.2。
- Rust `TextBuffer` 新增 UTF-16 范围切片与版本/总长度/行数/起点元数据；请求上限 64 Ki units，校验代理对边界，保留 BOM/CRLF，能分页读取 100k 单行。ABI v12 双侧增加 `alula_doc_read_range` / `AlulaDoc.readRange`，没有改变现有写入/保存入口。
- 变更前 GitNexus 影响：TextBuffer CRITICAL（11 符号/8 流程）、DocRegistry CRITICAL（19/13）、AlulaFfi CRITICAL（44/18）。风险未按共享轴豁免；本片仅新增读 API，并由 FFI 对拍和完整门禁回归。
- 定向 Rust（buffer 13/core 19）与 Linux FFI 对拍（Flutter 13）通过；`cargo fmt --all -- --check`、workspace Clippy、build_core、flutter analyze 及 `bash init.sh` EXIT=0，完整 Flutter 165 项通过。详细边界见 `docs/diagnostics/2026-10-30-p03/p03.1-bounded-rust-range-read.md`。
- 工作树里的 workbench、harness、app 配置和其他文档改动未纳入 P03.1。下一切片 P03.2：控件/文本所有权 ADR 与 Rust 分页可视区原型；500 MiB 数值优化继续留 P14。

## 今日会话（2026-10-30）：P03.2 Rust 按行 UTF-16 地址

- 完成 ABI v13 `alula_doc_line_offset` / `AlulaDoc.lineOffset`；Rust Rope 直接将 0-based 行映射为绝对 UTF-16 起点，返回版本/全文长度/行数，Dart 无需扫描全文。BOM、emoji、CRLF、末尾空行和非法行均由 Rust 与 Linux Dart↔Rust 动态库对拍。
- 变更前 GitNexus：TextBuffer CRITICAL（14 符号/10 流程）、DocRegistry CRITICAL（19/13）、AlulaFfi CRITICAL（45/16）；AlulaDoc MEDIUM lower-bound（14 符号，callable value 检查 unavailable）。源码搜索未发现将 AlulaDoc 句柄保存为函数值；风险没有以 shared-axis 结果降低。
- Rust 定向 15 buffer/20 core tests 与 Flutter 14 项 FFI 测试通过；fmt、Clippy、build_core、Flutter analyze 与完整 `bash init.sh`（166 项）全绿。2,000,001 UTF-16 恢复 fixture 约运行 5 分 22 秒后通过。报告 `docs/diagnostics/2026-10-30-p03/p03.2-rust-line-offset-api.md`。
- 下一切片 P03.3：使用 Rust 行地址 + 有界范围读取做编辑控件/文本所有权 ADR 与可视区原型；工作台全文 TextField 仍在，三平台 IME、无障碍和多视图还未通过。P14 才重新制定和开展整机内存数值优化。


## 今日会话（2026-10-30）：P03.6 Rust Tree-sitter 正文着色

- Rust syntax provider 的版本化 UTF-16 tokens 已接到 `.rs` 正文：只在 syntax.version 与 Rust 有界输入窗版本一致、且 Flutter 当前输入文本等于已提交窗口文本时绘制；用二分定位后只建立当前窗口内的 TextSpan。旧版本或尚未 flush 的本地文本保持普通文本；IME composing 下划线与 selection/input controller 状态不改。该子片没有修改 Rust/FFI/ABI/delta 合同。
- 新增 renderer widget fixture 覆盖 token 着色、陈旧版本降级、待提交本地文本降级、composition 下划线。`flutter test --no-pub test/editor_rendering_test.dart` 10 项通过；`flutter analyze --no-pub` 0 issues；完整 `RUST_TEST_THREADS=1 bash init.sh` 退出 0，Rust tests/Clippy/build_core 与 Flutter 227 项通过。精确 staged snapshot `e9b481509a7cade3971e3bbc429dd1fe364ce9f2` 也通过相同全量门禁（Flutter 227 项）；GitNexus 刷新后 staged 为 8 files/18 symbols/0 processes/LOW，全工作树 39 files/24 symbols/299 processes/CRITICAL（含既存修改），图谱遗漏/截断与编辑前共享控件 CRITICAL 风险均已记入阶段报告。
- GitNexus 编辑前 `RustTextInputFieldState`、Workbench `_buildEditor`、`_scheduleSyntaxRefresh` 均为 CRITICAL；`_buildEditor` 影响结果 partial，真实 LSP syntax 方法名 UNKNOWN。源码调用链已核对为 `AlulaLsp.syntax` → Rust LSP/Tree-sitter → Workbench 版本化 cache → `.rs` bounded field；输入/IME/FFI 路径未改。图谱 CRITICAL/partial/UNKNOWN 不作为豁免。
- 本阶段只暂存 syntax feature 的控件、测试、报告与 Workbench 精确 hunk；保留 Workbench 既有用户改动和其它工作树改动。下一步继续 P03.6 绘制架构（minimap/overview 等）；500 MiB 指标按用户调整继续留 P14。


## 今日会话（2026-10-30）：P03.6 当前文档 Find 装饰 provider

- 将已有 Find 结果接入版本化 range painter。WorkBench 对活动 Rust 文档 id/version 记录结果；编辑器视图要求 Rust doc、input window 版本精确一致且无 pending/IME 文本，防止旧装饰误画。二分跳过窗口之前的 UTF-16 命中，只为当前有界窗口建立 decoration。
- Workbench fixture 验证 emoji 前缀后的 `[3,9)`、`[12,18)` 命中与版本门控，并确认切换到另一文档时不会显示原文档命中；lower-bound 纯逻辑用例通过。定向 Find + bounded Workbench 25 项通过；工作树与精确 staged tree `ede714dc8ef6be1af009fa800856e9907d8a7c5d` 的完整 `RUST_TEST_THREADS=1 bash init.sh` 均退出 0（Flutter 229 项），cargo fmt 与 Flutter analyze 0 issues。GitNexus staged 9 files/11 symbols、all 40 files/16 symbols，均为 CRITICAL；增量图谱 affected-process 计数观测范围为 139–325，all 包含既存改动，风险与截断已记录。
- 本次没有重写既有 `_refreshMatches` 全文 Find 算法；renderer 仅拿当前输入窗相交装饰。后续 slices 已分别接入 LSP diagnostic、semantic-token 与 workspace-search providers；Find match enumeration 仍待单独改为 Rust `readRange` 分页。


## 今日会话（2026-10-30）：P03.6 LSP 诊断范围 provider

- LSP publishDiagnostics 缓存保留可选 UTF-16 结束位置与 publication version；对 alula_diagnostics 的 C 签名和 ABI 版本没有改动。Workbench 将当前文档诊断位置映射为 Rust 绝对 UTF-16 ranges，要求 Rust/input/LSP 版本一致并排除 pending/IME 输入；按可见行过滤后复用已有 range painter 绘制 severity 下划线。
- fake-LSP roundtrip 验证新增 JSON 字段；Dart provider fixture 覆盖 emoji UTF-16、跨行范围、severity、stale/unversioned/empty/invalid 与窗口外过滤。定向 Flutter 13 项、`cargo test -p editor-lsp --test roundtrip`、cargo fmt、Flutter analyze 0 issues 通过；完整工作树 `RUST_TEST_THREADS=1 bash init.sh` 全绿（Flutter 232 项）。精确暂存 source tree `06a8c1645aa00eb6d401962830c59b0e0c214560` 的 Rust tests/Clippy/build_core 与离线 `flutter test --no-pub`（232 项）、Flutter analyze（0 issues）也通过。
- GitNexus 编辑前 Diagnostic exact CRITICAL（134 symbols/123 processes/20 modules），reader_loop exact CRITICAL（35/34 direct/7 processes/5 modules）；`_pollLanguageServices` 未入图，已用源码检索并逐段复核真实调用路径。保持 P03.6 in-progress；semantic 与 workspace-search providers 已在后续子切片接入，minimap、sticky scroll、folding 与像素基线仍待完成。报告 `docs/diagnostics/2026-10-30-p03/p03.6-lsp-diagnostic-decorations.md`。


### 最新进展（2026-10-30，P03.6 折叠后的 minimap/sticky viewport）

- 新增零基左闭右开绝对折叠行区间与统一投影，归并嵌套/重叠范围；RustTextInputField 版本化回报折叠范围，Workbench 将同一范围传给 minimap 和 sticky scroll。Minimap viewport marker 按折叠后的可见行比例定位，sticky scope 使用映射回的绝对源行；导航和 UTF-16 文本坐标不变。
- 定向 folding/minimap/sticky 测试 15 项通过；完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 通过，Flutter 256 项；`flutter analyze --no-pub` 0 issues。`cargo fmt --all -- --check` 通过；精确 HEAD+index 快照 Rust tests/Clippy/build_core、Flutter 256 项 `--no-pub` 与 analyze 0 issues 均通过。
- P03.6 仍未完成：尚需跨平台、多 DPI、主题下的绘制像素对照。报告：`docs/diagnostics/2026-10-30-p03/p03.6-folded-viewport-projection.md`。

### 最新进展（2026-10-30，P03.6 Windows 启动调查与 WSL 基线复核）

- GitNexus 索引刷新后以 `Alula_Code` 为目标查询；Windows runner 的 `OnCreate` 可见，但 Dart `main` 的图谱 impact 为 `UNKNOWN`，已用源码与依赖包搜索核实启动路径。锁定的 `window_manager` 0.5.2 Windows handler 对 `waitUntilReadyToShow` 立即返回，不支持“等待首帧导致挂起”的解释；白屏原因仍未定位，也未改产品源码。
- WSL 下 `RUST_TEST_THREADS=1 PUB_CACHE=/mnt/c/Users/Vegetable/AppData/Local/Pub/Cache bash init.sh --fast` 全绿：Rust workspace tests、`build_core`、Flutter 256 项。起初 `.dart_tool/package_config.json` 指向 Windows SDK，离线 `pub get --enforce-lockfile` 重建后恢复；使用锁文件强制模式。并行 Rust FFI 测试单次失败，串行复跑全绿。
- P03.6 继续 in-progress。Windows Release 的白色客户区仍需桌面手动确认；跨 OS/DPI/主题像素对照未完成。调查报告：`docs/diagnostics/2026-10-30-p03/p03.6-windows-rendering-capture.md`。


## 最新进展（2026-10-31，P03.6 Linux 前台编辑保存复验）

- 在 WSLg Release Alula 中打开隔离 rust-mini 副本，前台将 `main.rs` 替换为 `fn main() { println!("linux-save-ok"); }`，Ctrl+S 后应用状态栏显示已保存；从临时 fixture 回读精确匹配该代码并带末尾换行，SHA-256 `1573fc4d16e7d13ab400d8f58b8ddb89756d59b39fe7b000983d1d1807ecd159`。仓库 fixture 未修改。截图 `docs/diagnostics/2026-10-31-p03/linux-alula-release-edited.png`，报告 `docs/diagnostics/2026-10-31-p03/p03.6-linux-wslg-release-smoke.md`。
- 该结果仅是 WSLg 单次编辑/保存 smoke，不代表原生 DRM、多 DPI/主题像素、IME 或关闭生命周期通过。窗口退出码 0，但 GTK/GDK、FlutterEngineRemoveView 与 rust-analyzer improper-shutdown 告警复现，进程树已退出。P03.6 继续 in-progress。Windows 白窗复测需等显存降低或指定 AMD GPU 后继续。


## 最新进展（2026-10-31，启动门禁修复与字体环境基线）

- 初次 `bash init.sh --fast` 在 `editor-core` 并行 FFI 测试中重现 savepoint 状态异常。GitNexus 刷新后目标测试函数未入图（impact 为 UNKNOWN）；源码检索确认 `rust_owned_savepoint_roundtrip_over_ffi_keeps_document_version` 使用 ID 92,814，而 `bounded_line_windows_over_ffi_share_a_rust_snapshot` 将 92,813 + 1 分配给长行文档，形成并行共享全局注册表碰撞。将 savepoint fixture ID 改为 92,850；未改产品逻辑。单测、串行 workspace tests 和修复后的并行 `bash init.sh --fast` 均通过；后者 Rust workspace tests、build_core、Flutter 256 项全部通过，`cargo fmt --check` 通过。
- WSLg 字体/显示基线登记于 `docs/diagnostics/2026-10-31-p03/p03.6-linux-wslg-release-smoke.md`：X11 2560×1440、96 DPI；monospace/Cascadia/Consolas fontconfig 映射、中文 glyph fallback 以及截图窗口尺寸已记录。仅为 WSLg 环境数据，不是原生 Linux 或跨平台像素对照。
- Windows 显存只读复查为 RTX 5080 14,668/16,303 MiB，空闲 1,310 MiB，未满足降低 2–4 GiB 的复测条件；没有更改 GPU 选择或关闭进程。Windows 渲染结果仍未定论，P03.6 保持 in-progress。

## 最新进展（2026-10-31，P03.6 固定 Code-OSS WSLg 参考）

- 从固定 Code-OSS commit `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`（1.145.0 / Electron 43.8.3）建立临时 detached worktree；同一 WSLg 2560×1440、96 DPI 下将窗口设为 1280×720，打开含 `fn main() { println!("linux-save-ok"); }` 的隔离 rust-mini 文件。参考截图为 `docs/diagnostics/2026-10-31-p03/code-oss-1.145.0-linux-wslg.png`，SHA-256 `cd1b0217b2f93003089364eb5dcb62db86efef97deab036c353acab564b9ef9a`。
- 与同尺寸 Alula WSLg 截图相比，Code-OSS 显示菜单/命令区、活动栏、Explorer、文件 breadcrumb、gutter 与状态栏；Alula 当前截图缺少这层 workbench chrome。这是明确的架构和绘制差距，不是像素验收通过。Code-OSS 为源码开发版且未完整构建内置扩展，扩展禁用、未登录；因此只登记为工作台 shell 参考。
- Code-OSS 窗口正常关闭，临时进程、user-data、扩展目录与 Git worktree 已清理。P03.6 保持 in-progress；Windows 渲染需待显存释放 2–4 GiB 或用户指定 AMD GPU 后复测，原生 DRM 和多 DPI/主题像素门仍未完成。

## 最新进展（2026-10-31，P03.6 WSLg Windows 字体解析）

- WSLg 默认 fontconfig 未检索 `/mnt/c/Windows/Fonts`。建立临时进程级配置后，`fc-match` 将 Cascadia Code 解析为 `CascadiaCode.ttf`、Consolas 解析为 `consola.ttf`；没有复制字体或修改系统配置。以该配置、隔离 HOME 启动当前 Linux Release 并打开原有 rust-mini fixture，磁盘内容 hash 未变；截图 `docs/diagnostics/2026-10-31-p03/linux-alula-cascadia-wslg.png`，SHA-256 `8a9239e55039a34781f0387f2686b86d8b827cbb3b4509988c5b97973558b57e`。
- 这只验证当前 WSLg 进程可以用到 Windows 字体，不是 DRM、多 DPI 或像素等价证据。关闭 exit code 0，但 `notify error: No path was found`、GLib/GDK critical 与 `FlutterEngineRemoveView` 告警再次出现；P03.6 保持 in-progress。

## 最新进展（2026-10-31，P03.6 WSLg 2× GTK 缩放）

- Linux Release 在独立 HOME 下用 `GDK_SCALE=2` / `GDK_DPI_SCALE=1` 启动，窗口 1280×800 物理像素，目标文件仍为 `fn main() { println!("linux-save-ok"); }` 且 SHA-256 不变。截图 `docs/diagnostics/2026-10-31-p03/linux-alula-gdk-scale-2x-wslg.png`（SHA-256 `9b73988e6fa04280a38d03e52038dc360437ba483cc344c348a0c4ca294c85a2`）。
- WSLg integer-scale 2× 视口绘制正常；不是 125% fractional DPI、Windows/macOS、native DRM 或跨平台像素验收。关闭仍有 `No path was found` 与 GTK/Flutter teardown 告警。报告已登记，P03.6 保持 in-progress。

## 最新进展（2026-10-31，P03.6 WSLg 折叠/viewport/sticky 实窗）

- 建立 48 行隔离 Rust fixture 并用 xwd 按 Alula window id 直接采集 1280×720 客户区。折叠 `main` 后正文只显示折叠头和尾部行 45–49，minimap viewport tint 由 y=104–436 扩展到 y=104–686；继续在函数内滚动后 sticky header 显示 `main` / `Function`。折叠前后 fixture hash 均为 `594da06828d91c2dd8deca8a5b6d8e30dae58326d08f06266e4435c920a11295`。PNG 与 hash 见 `docs/diagnostics/2026-10-31-p03/p03.6-linux-wslg-release-smoke.md`。
- 该实窗证据加强 WSLg 几何验证，但不能代替 Windows/macOS/native DRM、多 DPI/主题或无障碍验证。窗口关闭 exit 0，`No path was found` 及 GTK/Flutter teardown 告警仍在。P03.6 保持 in-progress。

## 会话基线复核（2026-10-31）

- 按启动守则重跑 `bash init.sh --fast`，EXIT=0：Rust workspace tests、`build_core`、Flutter 256 项通过。
- 当前 WSL 会话没有 `nvidia-smi`，且没有 `powershell.exe` / `pwsh.exe` / `cmd.exe` 互操作命令，因此无法刷新 Windows GPU 空闲量；未重跑 Windows 白窗诊断。P03.6 仍需在 Windows 释放 2–4 GiB 显存或指定 AMD GPU 后复测；该手动平台门未由旧显存样本替代。


## P03.6 implementation close / P03.7 start（2026-10-31）

- 本轮完整 RUST_TEST_THREADS=1 bash init.sh EXIT=0（Rust workspace tests、Clippy、build_core、Flutter 256 项）；cargo fmt --all -- --check 与 flutter analyze --no-pub 也通过。P03.6 的实现与本地自动化门关闭。

- 按用户要求，设备依赖验收作为待验证项继续登记，不记作通过：Windows Release 客户区（历史自动捕获白窗且同机 Flutter 默认窗口也白窗）、原生 DRM Linux、macOS 原生交互以及跨 OS/DPI/主题像素对照移交 P14/P15。

- P03.7 已启动，当前目标是同一 DocumentId 多视图的共享文本/savepoint 与独立 view state、无障碍语义，以及已有 10k/50k/长行与关闭释放的证据审计；需逐项按 docs/03 补实现和证据。

## P03.7 shared-document views and editor semantics（2026-10-31）

- Workbench uses one shared Rust document/savepoint/undo/LSP model for matching `DocumentId`s while each editor view owns its bounded input window, selection history, fold state, scroll controller, and group-specific focus node. All document mutation paths refresh sibling windows and map sibling UTF-16 selections through the edit operations.
- Session restore now rebuilds repeated matching IDs as shared views. Conflicting duplicate journal text/options are retained in a separate untitled recovery draft with a visible notice. Closing one view keeps the Rust document live; closing the last view sends `didClose` and releases the Rust document/undo state.
- Editor semantics now label a field with file and group; fold controls expose collapse/expand labels, state, line hints, and semantic tap actions. The existing gutter pointer path remains.
- `app/test/workbench_multi_view_test.dart` covers shared identity/content, per-view input/scroll/focus and selection, edit broadcast, save, single-view close, last-view close/reopen, same-ID session restore, conflicting journal recovery, and searching/editing/saving the tail of a 50,000-line fixture in two views. The provided `fn main() { println!("linux-save-ok"); }` is the first line of the large-file save fixture. The large-window rebase regression also catches and guards transient multiple scroll-position painting.
- `app/test/workbench_bounded_input_test.dart` now covers tail edit/save for a 50,000-UTF-16-unit single line in two views; `app/test/editor_folding_test.dart` covers semantic collapse/expand actions. Both large-file fixtures verify both views resolve to the same saved Rust text. Full `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` passed: Rust workspace tests, Clippy, build_core, Flutter 260 tests. `cargo fmt --all -- --check`, `flutter analyze --no-pub` (0 issues), and targeted `git diff --check` passed. Evidence: `docs/diagnostics/2026-10-31-p03/p03.7-multiview-accessibility.md`.
- P03.7 remains in progress. Windows Server 2025 hosted visible-client capture, Unicode MSAA, 14 desktop tests, simulated Flutter IME, and graceful close pass in run 41153011276; Windows 11 client-specific Narrator/native IME/DPI-theme/package gates and Linux native DRM remain pending. macOS native testing remains unavailable; first establish Linux/Windows usability, then prepare its test package without claiming native macOS verification. WSLg does not count as native DRM evidence.

## P03.7 CI stage-snapshot correction（2026-10-31）

- Commits `bfbdc2c` and `96872ca` were pushed to `codex/vscode-parity-p00`. GitHub Actions run `41108610038` failed on Linux, Windows, and macOS because the partial P03.7 snapshot retained a `Listener` call to `_onEditorPointerDown` while its definition remained in the unstaged P04 work. This is a phase-staging compile error, not evidence of an OS-specific failure.
- A follow-up correction removes that P04 pointer listener from the P03 snapshot; its staged diff is one `WorkbenchPage` symbol with low GitNexus impact. Local full `init.sh`, `cargo fmt --check`, and `flutter analyze` passed before the CI snapshot issue was found. The correction passed GitHub Actions run `41109679662`: Linux x64 and Windows x64 Release build/hosted launch smoke, plus macOS ARM64 analyze/tests/Release/ad-hoc sign/launch/zip. Artifacts: `alula-linux-x64-d5319369c5b5d569954e0d816daf325f3bc12a51`, `alula-windows-x64-d5319369c5b5d569954e0d816daf325f3bc12a51`, `alula-macos-ARM64-d5319369c5b5d569954e0d816daf325f3bc12a51`. Hosted smoke is not native Linux DRM or visible Windows UI validation; manual P03.7 device checks remain pending.

## P03.7 Windows 11 current Release artifact validation（2026-10-31）

- 在 x64 Windows 11 Pro for Workstations build 26200 上验证了 Actions run `41177214462`、commit `d3a7a56e8ebe48ae47c384618f3955b0516e3f57` 的当前 Release artifact。125% DPI、dark theme、2048×1152 桌面下客户区内容可见；Microsoft Pinyin composition/候选提交/取消、双视图同步编辑、样例保存与磁盘回读、编辑器 MSAA 节点检查、正常关闭均通过。双视图交互后的捕获图中编辑器位于偏右窄视图，左侧有大面积空白；Windows 视觉布局验收仍 pending。
- 复测用户指定的 run `41109679662` 精确历史 artifact：同一保存/IME/双视图交互通过，但关闭以 `0xC000041D` 结束；无 UIA/MSAA 查询的对照启动也复现。该结论只属于旧二进制；当前 `d3a7a56` artifact 关闭 exit 0。
- Narrator UIA 树未暴露预期控件，14 次 Tab 探针均未形成可验证焦点遍历，且未采集播报音频，因此读屏验收仍 pending。当前只覆盖 125%/dark，不代表 DPI/主题矩阵。复用脚本对当前构建输出的 `artifactArchitecture` 字段错误声称 ARM64 仿真；同机 WMI/CPU 确认为 x64（AMD Ryzen 7 9700X）。报告及筛选后的截图、metadata、日志、脚本：`docs/diagnostics/2026-10-31-p03/p03.7-windows-11-artifact-41109679662/README.md`。
- 测试 fixture `tests/fixtures/rust-mini/src/main.rs` 已恢复，SHA-256 与测试前相同；验证进程已退出。项目级平台验收继续 pending：原生 DRM Linux、Windows Narrator/焦点与多 DPI/主题、macOS 原生行为未通过。本机无法提供 macOS 环境；依用户要求先满足 Linux/Windows 可用性，再提供 macOS 测试包。

## P04.34 / EDT-07a：在上方/下方插入行（2026-11-01）

- 对齐固定 Code-OSS 1.145.0-dev 的 `editor.action.insertLineBefore` / `editor.action.insertLineAfter` 和 Ctrl/Cmd+Enter 键位；行位置、行首/行尾及 UTF-16 文本修改继续由 Rust 权威文档提供，工作台经 TextOps 单批提交。
- 三平台 Flutter targetPlatform 测试验证首行 insert-before 光标行为、上下插入、Rust 双视图同步、undo/redo，以及 `fn main() { println!("linux-save-ok"); }` 保存回读。定向 18 项通过；完整 `RUST_TEST_THREADS=1 FLUTTER_BIN=/home/vegetable/develop/flutter/bin/flutter bash init.sh` 在工作树与精确 `HEAD 1388175 + staged patch` 隔离快照均 EXIT=0（Rust workspace、Clippy、build_core、Flutter 460）；`cargo fmt --all -- --check`、Flutter analyze（0 issues）通过。
- GitNexus 编辑前风险：`WorkbenchPage` CRITICAL（295 affected symbols / 72 processes / 20 modules），`_insertNewlineWithIndent` CRITICAL（71 / 56 / 15），`KeybindingSet` LOW。Staged detect 为 9 files / 4 symbols / 140 processes / CRITICAL；all-scope 为 45 / 16 / 140 / CRITICAL，包含其它未暂存修改。更改未修改既有 Enter 实现；EDT-07 的移动/复制/删除/合并/排序/去重仍未完成。
- 证据：`docs/diagnostics/2026-11-01-p04/p04.34-insert-line-above-below.md`。targetPlatform 自动化不替代 P15 原生平台验收。

## P04.35 / EDT-07b：删除行（2026-11-01）

- 新增 Code-OSS `editor.action.deleteLines`，默认 Windows/Linux Ctrl+Shift+K、macOS Cmd+Shift+K。Rust 行位置/UTF-16 边界计算出多选删除范围，按预算执行单次 TextOps，保留 undo/redo、dirty、保存与分屏同步。
- 三平台定向 19 项全过，覆盖首行、emoji、相邻多光标、文件末尾空行、BOM/CRLF 保存回读。完整工作树 `bash init.sh` 通过：Rust workspace、Clippy、build_core、Flutter 464；`cargo fmt --all -- --check` 通过，`flutter analyze --no-pub` 为 0 issues。精确暂存 patch 已应用到 detached `HEAD a69cb36` 隔离 worktree，完整 `bash init.sh` 通过（Flutter 464，含 Rust workspace、Clippy、build_core）。
- GitNexus 编辑前 `_registerCommands`、`KeybindingSet` impact 为 LOW；partial FTS、UNKNOWN 与 broader graph risk 保持未降级。详见 `docs/diagnostics/2026-11-01-p04/p04.35-delete-lines.md`。EDT-07 其他行操作与 P15 原生设备验收仍开放。

## P04.45 / EDT-08e：Pascal Case 文本转换（2026-11-01）

- 注册固定 Code-OSS `editor.action.transformToPascalcase`（无默认快捷键），接入已有版本校验的 Rust UTF-16 selection/caret 规划、多光标事务、selection 映射、undo/redo、dirty、Find、双视图与保存路径。Rust 保留点号并在点后分段，仅拆 `_`、ASCII 空格、tab、连字符；处理全大写词尾、Unicode 和 supplementary UTF-16 starter。NUL-safe JSON FFI ABI v31，输入/输出限 8/16 MiB。
- 三平台 TargetPlatform fixture 验证 `linux-save-ok→LinuxSaveOk`、caret `HTTP→Http`、`foo.bar-baz→Foo.BarBaz`、分屏同步、BOM+CRLF 保存回读、undo/redo；Rust buffer/FFI 和 Dart bridge 覆盖 Unicode、emoji、CRLF、Unicode 行分隔符与 NUL。完整 `bash init.sh` 通过（Rust workspace、Clippy、build_core、Flutter 514），cargo fmt 和 Flutter analyze 通过。报告：`docs/diagnostics/2026-11-01-p04/p04.45-pascal-case.md`。
- GitNexus 编辑前 `WorkbenchPage`/`TextBuffer` 保持 CRITICAL，`AlulaCore` HIGH；全局图索引截断未降级。staged/all/compare-main 最终扫描结果登记在报告。P15 原生平台验收继续 pending。

- 2026-11-06：P05.15 / feat-067 / LAY-03f 已登记并进入实现：Activity Bar 四个既有 view actions 的 Keep/Hide pin 切换、item/bar context menu 同步和 layout JSON 持久化；不含 badge、Accounts/Manage、Move To 或 Profile 隔离。Code-OSS 固定源、DoD、登记扫描与产品编辑前 GitNexus 复核（index b556ad3）见 docs/diagnostics/2026-11-06-p05/p05.15-activity-bar-pin-context-scope.md。产品改动及 focused/full/platform validation 进行中。

- 2026-11-06：P05.15 / feat-067 Activity Bar pin/unpin 已完成本地实现。Keep/Hide item menu 与 bar checklist 同步；当前 active unpinned view 留到切换后隐藏；最后一个 pin 禁止隐藏；根布局 JSON 支持旧值默认、规范化、持久化和重挂载。Focused ActivityBar 13/13、完整 init.sh（Rust 71+54、Clippy、build_core、Flutter 1,083/1,083）、cargo fmt、app Flutter analyze 0、Harness 100/100、JSON/diff 检查均通过。最终提交、PR CI 和 Linux/Windows/macOS hosted validation 待完成。范围和 GitNexus 限制：docs/diagnostics/2026-11-06-p05/p05.15-activity-bar-pin-context-scope.md。

- 2026-11-06：P05.15 产品 commit 7def397 的 PR CI 42229440013 通过；Platform Availability 42229430615 Linux/Windows 通过，macOS tests/build/clipboard/DnD/普通 launch 通过，native-titlebar Quit 两次失败（menu bar Invalid index；NSRunningApplication 未发现 process）。已修复 hosted macOS 启动方式与 bundle identity 进程发现，等待新的 hosted 验证；详见 docs/diagnostics/2026-11-06-p05/p05.15-activity-bar-pin-context-scope.md。
- 2026-11-07：PR CI `42239892251` 全绿；Platform Availability `42239881628` Linux/Windows 全绿，macOS build/tests/clipboard/普通 launch 通过。macOS DnD 的 Flutter `open` 返回 1，故尚未执行 pointer-route 可用性判断；native Quit 日志证实相对 `.app` 路径无法定位。已将 Quit bundle 路径改为绝对路径，并把无效的 `com.alula.alula_app` macOS Bundle ID 改为有效稳定值 `com.alula.alula-app`。本机 `bash init.sh --fast` Rust 71+54、Clippy、build_core、Flutter 1,083/1,083 通过；修正仍待 hosted macOS 重验。详见 docs/diagnostics/2026-11-06-p05/p05.15-activity-bar-pin-context-scope.md。
- 2026-11-07：P05.15 / feat-067 / LAY-03f 完成。最终代码 `105dd0d` 的 PR CI `42247690393` 四 job 全绿；Platform Availability `42247679502` Linux/Windows/macOS Intel x64 全绿。Linux/Windows 原生 move/copy/external-text DnD artifacts `13518828194` / `13517959875` 通过；macOS hosted DnD artifact `13520746528` 明确 skip（`CGEventPostToPid pointer route: false`，不计原生 DnD 通过）。System Events native Quit / startup artifact `13519877671` 成功。平台包 artifacts Linux/Windows/macOS `13518847799` / `13517929845` / `13520786704`；macOS ZIP SHA-256 `a4440c1599025e07537cc98c004ab3e11a0574a11e231b002da71e3b27977301` 匹配 sidecar 且 ZIP 完整。Bundle ID / LaunchServices 路径修正与完整证据见 docs/diagnostics/2026-11-06-p05/p05.15-activity-bar-pin-context-scope.md。P05/LAY-03 仍开放：badge、Accounts/Manage 未包含于此 slice；下一步从 LAY-03 剩余矩阵需求单独登记，不跳过到 LAY-04。

## P05.39 / feat-091 / LAY-09b 完成（2026-11-08）

- 产品提交 `54b090285482cc6951c391cec17934a203529163` 已推送到 PR #3（保持 draft/open）。本地完整 `bash init.sh`、focused widget/keybinding tests、cargo fmt、Flutter analyze、Harness、JSON 与 diff 检查通过；sticky tab 前缀、Pin/Unpin、session/split/move、键盘 Close、显式 Close 和批量关闭语义完成。
- PR CI `42459619842` 全绿：Rust Ubuntu/Windows、Flutter analyze 0 issues、1,188 tests、Harness。Platform Availability `42459616642` Linux x64、Windows x64、macOS Intel x64 build/test/launch/package job 全绿。Packages Linux/Windows/macOS `13609033353` / `13608548961` / `13610340345`；macOS ZIP SHA-256 `bdd85848c6133a0e7fdc1455cd8db61f71cf9003f56f4c7597d44ccbcdfee15f` 与 sidecar 匹配，`unzip -t` 通过。
- Linux/Windows native DnD artifacts `13608863795` / `13609382640` 的 same-document move、cross-document copy、external text 均通过；macOS DnD artifact `13610070935` 因 `CGEventPostToPid pointer route: false` 明确 skip。macOS startup/native Quit artifact `13609966099` 显示 Release app 激活且通过 Accessibility 选择原生 Quit。完整差异与 GitNexus 风险见 `docs/diagnostics/2026-11-08-p05/p05.39-sticky-editors-scope.md`。
- P05/feat-027 不关闭；之后按 N.2 登记下一项剩余 LAY/CMD 矩阵子任务。500 MiB 数值目标仍按用户指令移至架构复刻后优化阶段。

## P05.40 / feat-092 / LAY-09c 登记（2026-11-08）

- 按 Code-OSS 1.145.0 固定源登记 `workbench.editor.pinnedTabsOnSeparateRow` 双行视图。此开关默认 false；multiple mode 下上行 sticky、下行 ordinary，类别为空时只显示一行；关闭时保留 P05.39 单行表现。固定版使用两个过滤后的编辑器 tab 控件，只有 sticky/ordinary 同时存在才形成双行；选项变化会重建控件。
- P05.40 产品已在 84515da 推送，交互覆盖在 0667652 推送。固定标签 multiple 模式按组分成 sticky/ordinary 两行，缺少一类时合并；session 开关默认 false，single/none 保留值但不拆行。测试覆盖 legacy journal、宽度/换行、独立滚动与活动标签露出、跨分区拖放限制、双编辑器组、Pin/Unpin 保留编辑视图/文本/selection/focus/dirty。完整本地 bash init.sh Rust 71+54、Clippy、build_core、Flutter 1,189/1,189 全绿；cargo fmt、Flutter analyze 0、Harness 100/100、JSON/diff 通过。PR CI 42465276090 四项全绿；Platform Availability 42465270934 Linux/Windows/macOS Intel x64 全部通过。包 artifacts Linux/Windows/macOS 13611278492 / 13611363930 / 13612200992；macOS ZIP SHA-256 24cee731e5f7f7e6b12606ecaffe9f8067452ccd78ca2b84931a2fc1bd2c87cb 匹配 sidecar 且完整性通过。Linux/Windows DnD artifacts 13611079025 / 13611712088 通过；macOS DnD artifact 13611762859 因 hosted pointer route unavailable 明确跳过；native Quit/startup artifact 13611484845。feat-092 / P05.40 标记 done，P05/feat-027 仍 in-progress。GitNexus CRITICAL/coverage 限制和完整证据：范围报告。

## P05.41 / feat-093 / LAY-10a 登记（2026-11-08）

- P05.40 / feat-092 已完成并推送证据提交 33ec3bd；其 docs-head PR CI 42467085704 的 Harness、Flutter analyze/test、Rust Ubuntu、Rust Windows 四项全绿。
- 按固定 Code-OSS 1.145.0 登记 group-local Close、Close Others、Close to Left/Right、Close Saved 与 dirty-safe close。标签按钮、中键、Ctrl/Cmd+W、Close All Editors/Groups 共用 Save/Don’t Save/Cancel；关闭需先完成 dirty/savepoint 检查。Close Saved 只关闭 clean 非 sticky；方向/others 按目标标签和组计算；显式 Close 可关闭 sticky。
- 范围、上游 source anchors、N.2 DoD、预编辑影响和 GitNexus HIGH/CRITICAL/UNKNOWN 限制：docs/diagnostics/2026-11-08-p05/p05.41-editor-tab-close-menu-scope.md。该段记录功能登记时的状态；实现证据见下节。

## P05.41 / feat-093 / LAY-10a 本地实现（2026-11-08）

- 已实现组内 Close、Close Others、Close to Left/Right、Close Saved，并将标签按钮、中键、Ctrl/Cmd+W、Close All Editors/Groups 汇入 dirty-safe 流程。保存/放弃/取消、失败与另存为取消均按范围报告保护候选标签；sticky、共享视图、Merge、Compare 有专项回归覆盖。
- `bash init.sh` EXIT=0：Rust workspace、Clippy、build_core、Flutter analyze 与 Flutter 1,198 项全绿；`git diff --check` 通过。未启动本机 GUI。
- GitNexus 把 739 KB workbench 源纳入索引后，all-scope 为 7 个 tracked files / 5 symbols / 184 affected processes / CRITICAL；compare-main 为 170 files / 416 symbols / 199 processes / CRITICAL。保留风险，不将历史分支差异或图谱覆盖缺口当作通过；具体 581 cross-language sites、1,277 unranked entry candidates、639 dropped callees、17 budget cuts 和 depth cap 见范围报告。
- 当前仍为 in-progress；推送后须等待最新 PR CI 与 Linux、Windows、macOS Intel x64 Availability。macOS hosted DnD 若 pointer route 不可用继续明确记作 skip。

## P05.41 hosted 首轮 macOS native Quit 失败与修正（2026-11-08）

- PR CI `42471060818` 全绿。Platform Availability `42471055955` 的 Linux x64、Windows x64 全绿；macOS Flutter tests、Release bundle、clipboard、launch、package 均完成，但 native-titlebar Quit helper 找到正确 Release PID 后，`NSRunningApplication.activate` 8 秒仍 `active=false`，最终检查失败。该日志是前台激活失败，不是崩溃证据。
- macOS artifacts：package `13614655168`、DnD diagnostics `13614310823`、startup diagnostics `13613698624`。DnD probe 明确 `CGEventPostToPid pointer route: false` 且 `All tests skipped`，不计作 native DnD 通过。helper 日志显示 DnD 使用的 Debug app PID 29649 曾 active；Quit helper 后来指向 Release PID 30676。遗留 Debug 实例可能竞争前台是推断，scope 报告保留证据边界。
- 修正 workflow：DnD integration test 结束后有界清理遗留 `alula_app`；Quit helper 记录 NSRunningApplication 激活结果和 frontmost PID，并在仍 inactive 时继续尝试 PID 定向 Accessibility/System Events 菜单操作。YAML parse、该 bash step `bash -n`、`git diff --check` 均通过；本机无 Swift/macOS SDK，编译与前台验证等 hosted rerun。
- 修正的 GitNexus 编辑前影响：`quitThroughNativeMenu` exact LOW 10 symbols/1 process/1 module；`quitThroughAccessibilityMenu` LOW 3 symbols。workflow YAML target 返回 UNKNOWN/not found，文本搜索确认唯一 helper 调用。修正后 staged 前 all-scope 2 files/2 symbols/186 processes/CRITICAL；compare-main 172 files/404 symbols/199 processes/CRITICAL。覆盖限制详见范围报告。P05.41 仍 in-progress，等待新提交的 Linux/Windows/macOS Availability 和 PR CI。
- 含状态文档的 repeated staged scans：all-scope 7 files / 2–3 symbols / 61–179 affected processes / CRITICAL；一个 Markdown Section 符号显示为损坏文本/`?`，保持 unresolved。compare-main 172 files / 403–416 symbols / 199 processes / CRITICAL。完整信息见范围报告。


## P05.41 第二次 hosted macOS Quit 探针失败与本地化修正（2026-11-08）

- PR CI `42473835034` 在 `857b2fd` 上四项全绿；Platform Availability `42473829849` 的 Linux x64、Windows x64 全绿。macOS Flutter tests、Release bundle、clipboard、helper compile、app launch 和 package 均通过，但 native-titlebar Quit 仍失败。此次 Release app 已 active（PID 48751）；Accessibility 与 System Events 都找不到英文前缀 `Quit`。错误输出含本地化菜单标签 `查看`（View），因此怀疑是 probe 只按英文标题识别而漏掉本地化 Quit；这是基于日志的推断，不是崩溃证据。
- artifacts：Linux/Windows/macOS packages `13615095525` / `13615110711` / `13616100434`；native DnD diagnostics `13614861707` / `13614364632` / `13615368156`；macOS startup diagnostics `13615338504`。macOS DnD artifact 明确 `CGEventPostToPid pointer route: false` / `All tests skipped`，不计通过。
- 修正 `tools/vscode-parity/macos-native-dnd-input.swift`：保留 Quit 文本匹配，并用 Accessibility `AXMenuItemCmdChar=q`、modifier mask 为 0 识别本地化的 Command-Q 原生菜单项；System Events fallback 使用相同元数据后再点击菜单项。它仍实际选中系统菜单并等待 app 退出，不直接终止应用。Apple 对快捷键字符和 modifier mask 属性的定义见 P05.41 范围报告。
- 修正前 GitNexus：`quitThroughNativeMenu` exact LOW (10 symbols)，`quitThroughAccessibilityMenu` 与 `quitThroughSystemEvents` exact LOW (各 3 symbols)；`AlulaTitleBar` exact CRITICAL (592 symbols/92 processes/20 modules)，未修改该产品类。覆盖截断仍保留在范围报告。本地 Harness 100/100、JSON/YAML 与 `git diff --check` 通过；WSL 无 swiftc/macOS SDK，等待 hosted 编译、PR CI 与三平台 Availability 重跑。GitNexus repeated staged scans 均为 CRITICAL：all-scope 6 files/3–8 symbols/60–185 processes；compare-main 172 files/404–405 symbols/191–199 processes。损坏的 Markdown Section 名称保持 unresolved，覆盖限制不豁免。P05.41 不标记完成。


## P05.41 hosted menu探针二次失败与 Command-Q fallback（2026-11-08）

- 提交 `871abc7` 的 PR CI `42477499695` 四项全绿；Platform Availability `42477495964` Linux/Windows 全绿。macOS Flutter tests、Release、clipboard、helper compile、launch、package 通过；native Quit 仍以 Code 29 失败。Release PID 50490 已 active，但 AX 菜单节点为 unnamed，`AXMenuItemCmdChar/Modifiers` 不可见；System Events 只返回 Apple 后报 -2700。此前本地化文本假设不足以解释现象；当前日志无法区分菜单缺失与辅助功能不可见。Startup artifact `13616249036` 只有正常 Impeller 日志，无崩溃证据。
- artifacts packages Linux/Windows/macOS `13616036845` / `13616151620` / `13616338692`；DnD `13616645438` / `13615809664` / `13616707362`；startup `13616249036`。macOS DnD 明确 pointer route false / all tests skipped，不计通过。
- 新修正仅在 AX 与 System Events 无法定位菜单后，向已校验的 Release PID 投递原生 Command-Q keyboard event；Availability workflow 仍等待 `open -W` 成功退出，避免把未退出误报为通过。该步骤改为描述 Quit action，不声称 AX 点击成功。Apple API 依据、GitNexus exact LOW/UNKNOWN 与覆盖限制在范围报告。
- 本地 Harness 100/100，YAML 与 helper workflow `bash -n`、JSON、`git diff --cached --check` 均通过；WSL 无 swiftc/macOS SDK。GitNexus staged all-scope scans 为 7 files/12–15 symbols/2 processes/MEDIUM；compare-main 为 172 files/454–460 symbols/191–199 processes/CRITICAL，图谱覆盖限制详见范围报告。此修正尚未提交；只有 PR CI、Linux/Windows/macOS Intel x64 全绿才可结束 P05.41。


## P05.41 hosted helper 编译错误与 Swift API 修正（2026-11-08）

- 提交 `8c6eece` 的 PR CI `42479933824` 全绿；Platform Availability `42479929149` Linux/Windows 全绿。macOS Flutter tests、Release bundle、clipboard、应用普通启动均通过，但 helper 编译失败：当前 Swift SDK 要求 `CGEvent.postToPid(_:)`，不接受全局 `CGEventPostToPid`。因此 Quit helper 与 DnD 交互都未运行，本轮不能作为 Quit 行为结果。Startup artifact `13617717626` 只含 helper 缺失错误与 Impeller 日志，无崩溃证据。Packages Linux/Windows/macOS `13616789520` / `13617381762` / `13617418096`；Linux/Windows DnD `13617256701` / `13617103270`。
- 已将 Command、Q keydown/keyup 四个事件的投递改为实例方法 `postToPid`。编辑前 GitNexus 在 `8c6eece` 刷新：`postCommandQ` exact LOW/3 symbols，`quitThroughNativeMenu` exact LOW/10；索引覆盖限制详见范围报告。
- WSL 无 Swift/macOS SDK；本地 Harness/YAML/JSON/shell/diff 静态检查将针对该修正复跑。P05.41 继续 in-progress，等待 hosted helper 编译、真正的 Quit 退出、最新 PR CI 与三平台 Availability。


## P05.41 hosted final verification and P05.42 registration（2026-11-08）

- P05.41 product commit `50ace27` and helper fix `b57a168` are fully verified. PR CI `42482838361` and Platform Availability `42482833049` passed every job. Linux/Windows/macOS x64 packages: `13617904838` / `13618452059` / `13618994341`. Linux/Windows DnD artifacts `13618361760` / `13619005354` passed; macOS DnD `13619342292` explicitly reports pointer route unavailable and all tests skipped. macOS native Quit/startup artifact `13619009173`; hosted log confirms the Release app closed after Command-Q. ZIP SHA-256 `8cb04e8107953c4a454eb45c40619f6fedd548bedb12f3051960795ab325434a` matches the sidecar and `unzip -tq` passes. P05.41 / feat-093 is done; P05 remains in progress. Full record: `docs/diagnostics/2026-11-08-p05/p05.41-editor-tab-close-menu-scope.md`.
- Registered P05.42 / feat-094 / LAY-10b: move one tab by dragging it onto a tab in another non-empty editor group, preserving document/editor state, sticky order, destination insertion, and session persistence. Same-group reorder and directional commands remain regression paths. Copy/duplicate, empty-group drop, new-window drag, and overflow/MRU remain separate. Scope and fixed upstream semantics: `docs/diagnostics/2026-11-08-p05/p05.42-cross-group-tab-drag-move.md`.
- GitNexus refreshed at `b57a168`: 12,250 nodes / 31,295 edges / 375 clusters / 458 flows. Pre-edit impacts are CRITICAL for `_buildTab` (413 symbols/52 processes/9 modules), `_moveDoc` (102/9/3), and `_moveFocusedEditorToGroup` (108/10/4). Graph cross-language and process-truncation warnings are recorded and not waived.
- Next: implement and test P05.42 only; first inspect whether moving arbitrary source tabs can share the existing group move state-transition safely. Then rerun required local DoD and hosted PR/platform gates.


## P05.42 LAY-10b 跨编辑器组标签拖放移动实现与本地验收（2026-11-14）

- 在 `codex/vscode-parity-p05`（PR #3）完成 P05.42：`_tabDragSourceRegion` 在拖动开始记录源组 region（`OpenDoc.id` 是共享文档标识，多组同视图同 id，必须在拖起时消歧）；标签 `DragTarget` 经 `Builder` 捕获目标标签 RenderBox，以 `details.offset` 与标签中点比较决定 before/after；`onWillAccept` 放宽同文档跨组 drop；新增 `_moveDocAcrossGroups` 移动同一 OpenDoc 视图（Rust 文本/脏标/存档点/撤销/选区/滚动保留，焦点节点按 `_focusKeyFor` 迁移），插入位置按目标组 sticky 划分 clamp，激活被移动文档与目标组，干净预览转为普通标签（对齐上游 pinned 行为；方向移动命令保留 preview 的既有行为不变），目标组已有同文档视图时激活既有视图并经 `_closeDocNow` 移除源重复视图，空源组经 `_layout.removeRegion` 摘除，持久化走既有 `_scheduleStateSave`。
- 新增 `app/test/editor_tab_cross_group_move_test.dart` 六个 focused tests（双向+指针侧插入、同文档去重激活、末标签清空源组、脏/选区/滚动/焦点/撤销保留、sticky 划分规则、干净预览转普通），先红后绿全绿；同组重排与方向命令回归经既有套件保持通过（focused 回归集 25/25）。
- 本地 DoD：cargo fmt --check、clippy -D warnings、cargo test --workspace 全绿；flutter analyze 0 issues；全量 flutter test `+1174 -30`，30 个失败与干净 HEAD 基线逐条一致（本机 Explorer 树在 widget 测试不渲染的预存在环境问题，hosted CI 全绿口径不变）；`git diff --check` 干净；feature JSON 有效。日志：`docs/diagnostics/2026-11-14-p05/p05.42-full-flutter.log`、`p05.42-baseline-failing-set.log`。
- 测试基建发现：三组布局 1600px 窗口下，各组『拆分编辑器』按钮固定位于组右缘内侧 ~130px，窄组标签延伸至按钮下方时 drop 被工具栏 IconButton 截获（命中路径实证）；跨组测试窗口放宽至 2400px。该命中布局为既有行为，未在本切片改动。
- GitNexus：worktree 索引刷新至 `5558e5e`；`impact _moveDoc` 为 UNKNOWN（索引跳过 >512KiB 的 workbench_page.dart），已按规则以文本搜索核实唯一调用点；编辑前登记的 CRITICAL 影响全部保留未豁免；`detect-changes --scope all` 判 not clean（覆盖限制）。
- hosted PR CI 与 Linux/Windows/macOS Intel x64 Platform Availability 在推送后运行，结果与包 artifacts 回填 `feature_list.json` 与 docs/03。登记范围/上游语义：`docs/diagnostics/2026-11-08-p05/p05.42-cross-group-tab-drag-move.md`；实现与验收：`docs/diagnostics/2026-11-14-p05/p05.42-cross-group-tab-drag-move.md`。P05.42 done；P05 仍 in-progress。

## Flutter 3.50 material 弃用与 CI 版本固定（2026-11-14）

- P05.42 实现提交 `ea46295` 的 PR CI `43461120019` 在 Analyze 步骤失败：未固定版本的 `subosito/flutter-action` 拉到 20261111.196.1（Flutter 3.50 线），`package:flutter/material.dart` 触发 136 条 `deprecated_member_use`（上游已声明弃用，迁移目标是独立包 `material_ui`，见 flutter.dev 3.50 发布说明与 issue #181433）。本地 3.47.8 与其他已固定 `flutter-version: 3.47.8` 的 workflow（platform-availability.yml）不受影响。
- 修复：ci.yml 的 flutter-action 固定 `flutter-version: 3.47.8`，与本地 SDK 及其他 workflow 一致；原 Platform Availability run `43461111416`（该 workflow 本已固定 3.47.8，运行正常）随新推送作废重跑。
- 后续登记：全仓 `package:flutter/material.dart` → `material_ui` 迁移（136 处导入）+ release.yml / windows-artifact-validation.yml / p00-web-engine-*.yml 同步固定版本，属独立工作项，不在 P05.42 切片内。

## P05.42 hosted 门禁全绿与证据回填（2026-11-14）

- PR CI `43462799690` 四项全绿（ci.yml 固定 flutter 3.47.8 后；失败尝试 `43461120019` 与修复过程见上一节）。Platform Availability `43464279815`（workflow_dispatch @ `3b99d9d`）Linux 3m50s / Windows 10m38s / macOS attempt 2 38m40s 全绿；attempt 1 macOS 两个与本切片无关的时序敏感测试失败（watcher 订阅数、git 面板文本），按先例重跑通过并作为时序波动记录。
- 包 artifacts Linux/Windows/macOS `14058675797` / `14059195873` / `14063417573`；Linux/Windows DnD `14058480492` / `14058507242` 通过；macOS DnD `14062792311` pointer route false / all tests skipped（输入路由限制）；macOS startup `14063123037`；macOS ZIP SHA-256 `ae9844907a8693323c5a95c5859dd1e28b23f2776f0d54297dd2ee5633d99cc2` 与 sidecar 一致、`unzip -tq` 通过。
- P05.42 / feat-094 / LAY-10b done；P05 / feat-027 仍 in-progress（LAY-10 余项、LAY-11–20、CMD-01–12 按 N.2 逐条推进）。已登记后续项：Flutter 3.50 `material_ui` 导入迁移（136 处）与 release.yml / windows-artifact-validation.yml / p00-web-engine-*.yml 的版本固定。

## P05.43 LAY-10c 跨编辑器组标签复制拖放完成（2026-11-14）

- 实现 `e7a4c71`：drag accept 时按平台读取复制修饰键（Windows/Linux Ctrl、macOS Alt），文件文档（path != null）路由 `_copyDocAcrossGroups`——`OpenDoc.viewOf` 新视图按指针侧插入并 clamp 到普通分区、非 sticky/非 preview、激活复制视图并聚焦目标组、目标已有同文档时去重激活、源组完全不变、未命名文档回退移动（上游 Singleton 语义）；选区经 `viewOf` 随行；垂直滚动携带因新视图激活期既有视口同步重置（逐帧探针登记）而延后为后续项。
- 新增 `app/test/editor_tab_cross_group_copy_test.dart` 六个 focused tests（session/layout JSON 种子化两组文件文档，不依赖 Explorer 渲染）：双向+指针侧插入+源组不变、同文档去重激活、未命名回退移动+空源组摘除、脏文档共享文本复制+经复制视图撤销、sticky/preview 规则、平台修饰键映射（Windows Alt 移动；macOS Alt 复制/Ctrl 移动）+ 两组同 id 视图会话恢复；先红后绿全绿。
- 本地 DoD：cargo fmt/clippy/test 绿；analyze 0 issues；全量 `+1180 -30`，失败集合与 P05.42 基线逐条一致；回归集 25/25。日志 `docs/diagnostics/2026-11-14-p05/p05.43-full-flutter.log`。
- hosted：PR CI `43526231853` 四项全绿；Platform Availability `43526222287` Linux 3m52s / Windows 10m1s / macOS attempt 2 31m13s 全绿（attempt 1 一个 regex replace 时序敏感测试失败，按先例重跑）；包 artifacts `14085701199`/`14085113311`/`14088930789`；Linux/Windows DnD `14085666158`/`14085322762` 通过；macOS DnD `14087679848` pointer route false skip；macOS ZIP SHA-256 `e98450d7664a64aa03a7d2c767266156ae536934086b28932bcf73e2ef98684c` 与 sidecar 一致。
- P05.43 done；P05 仍 in-progress：LAY-10 余项（拖入空组、拖出建组/窗口、overflow/MRU）、LAY-11–20、CMD-01–12 按 N.2 逐条推进。

## P05.44 LAY-10d 拖入组区域完成（2026-11-14）

- 实现 `0e0c245`：组级 DragTarget 包裹编辑器组面板，拖到非标签区域（标签条空白/面包屑/编辑器正文）经 `_handleGroupAreaDrop` 移入该组末尾并激活/聚焦；复制修饰键复制追加、未命名回退移动、同组区域落点无操作；`_moveDocAcrossGroups`/`_copyDocAcrossGroups` 支持可空 targetTabId 的追加语义。
- 新增 `app/test/editor_group_area_drop_test.dart` 四个 focused tests（追加+激活+聚焦+会话恢复、同组 no-op+复制追加、未命名回退+空源组摘除、移动/复制去重），先红后绿全绿。
- 本地 DoD 全绿；全量 `+1183 -31`（唯一增量为本机 widget_test.dart 临时目录清理 flake，单跑通过，errno 145 环境时序问题）。
- hosted：PR CI `43537435255` 全绿；Platform Availability `43537430640` Linux 3m58s / Windows 9m16s / macOS 40m32s 首跑全绿；包 artifacts `14091010614`/`14090717792`/`14091498775`；Linux/Windows DnD 通过；macOS DnD pointer route skip；macOS ZIP SHA-256 `fd66c46ec60d68c562b787049e34f7fa5b9840a3c3394d00c134277237aca265` 与 sidecar 一致。P05.44 done。

## P05.45 LAY-10e 拆分落点建组完成（2026-11-14）

- 实现 `b5cb7ab`：body 级 DragTarget 按上游 10% 边缘带与三分/半分判定方向；边缘落点经 `splitRegion` 建相邻新组并把被拖文档移入/复制入（可空 targetTabId 索引 0）；Windows/Linux Alt、macOS Shift 拖动期间禁用拆分区域；空源组摘除、激活、持久化复用既有路径；中心带维持 P05.44 追加。
- 新增 `app/test/editor_split_drop_test.dart` 五个 focused tests（右缘水平拆分布局/会话断言、左/上/下方向含父分裂层级与折叠后断言、中心带回归、toggle 修饰键禁用、复制与未命名回退、拆分布局会话恢复），先红后绿全绿。测试基建记录：窄组最后一个标签中心被组工具栏覆盖（P05.42 发现）导致拖动无法启动，改用首个标签；下缘落点需留在可见工作台内（dyFraction 0.95）。
- 本地 DoD：analyze 0 issues；全量 `+1189 -30` 失败集合与基线一致；cargo 无 Rust 改动。
- hosted：PR CI `43540285378` 全绿；Platform Availability `43540279332` Linux 4m13s / Windows 6m44s / macOS 40m47s 首跑全绿；包 artifacts `14092160846`/`14091917079`/`14093007643`；Linux/Windows DnD 通过；macOS DnD pointer route skip；macOS ZIP SHA-256 `0ada53614f25e2e7b357bef0d830ee2cd0abf6ac61448a93bfd0daac7ede2c32` 与 sidecar 一致。P05.45 done。

## P05.46 LAY-10f 关闭组 MRU 激活完成（2026-11-14）

- 实现 `fb11af1`：`_mostRecentlyActiveRegion({excluding})` 按 `lastActivationOrder` 取最近活动剩余组；`_closeDocNow` 摘除焦点组后落焦 MRU 组（上游 doRemoveEmptyGroup）；`_adjacentEditorRegion` 完全等距时 MRU 最终决胜（保留跨轴中心偏好，上游纯 MRU 排序差异登记）。
- 新增 `app/test/editor_group_mru_close_test.dart` 两个 focused tests（关闭焦点组落焦 MRU、连续关闭走 MRU 链），先红后绿全绿。
- 本地 DoD：analyze 0 issues；全量 `+1191 -30` 集合与基线一致；回归集 29/29。
- hosted：PR CI `43546577773` / `43546193275` 全绿；Platform Availability `43546188540` 三平台首跑全绿；包 artifacts `14093728801`/`14094213629`/`14095217944`；Linux/Windows DnD 通过；macOS DnD pointer route skip；macOS ZIP SHA-256 `d92ab967026b03d91e1fccd38ad70cff1f0feac0b1219c0bad33c2bae9677e21` 与 sidecar 一致。P05.46 done。

## P05.47/48 实现推送与 LAY-12 拆分登记（2026-11-14）

- P05.47 Open Editors（`a546401`）与 P05.48 面包屑 picker（`d6ef4e2`）实现并推送；各自全量失败集合与基线一致。P05.48 实现：面包屑文件夹段 → 目录 picker（未展开目录现场 listDir）、选文件打开/选文件夹 reveal 展开；文件段 → 符号 picker（点击时直查 LSP symbols，选中激活并跳转偏移，空态显式）。测试基建记录：窄组最后标签中心被组工具栏覆盖（拖动源改用首个标签）；`_revealInExplorer` 末段守卫假定文件名，picker 传空尾段绕过；explorer 节点键含原生分隔符，测试用后缀匹配。
- hosted：P05.46 PA `43546188540` 全绿并回填；P05.47 PA `43548021157` 与 P05.48 CI/PA 运行中，完成后回填证据。
- LAY-12 按基础设施体量拆分：P05.49 / feat-101 / LAY-12a（desktop_multi_window 依赖、辅助入口分流、移入新窗、关闭恢复入口）已登记 in-progress，基础设施评估见 `docs/diagnostics/2026-11-14-p05/p05.49-auxiliary-window-scope.md`；LAY-12b（组/焦点同步、compact/pin-top、移回、跨窗拖拽）另列。Rust FFI core 每进程一份 → 文档按 path 重开 + journal 文本传递（savepoint/撤销不跨进程，差异登记）。
- 后续：实现 P05.49（先验证 desktop_multi_window 三平台编译），然后 LAY-13–20、CMD-01–12 逐片推进。

## P05.47 LAY-11a Open Editors 侧栏视图完成（2026-11-14）

- 实现 `a546401`：`_buildOpenEditorsSection` 按组分组树、活动行高亮、脏计数徽章、每行脏安全关闭（复用 `_closeDoc`）、点击/Enter/Space 激活（`_activateOpenEditorsRow` 镜像标签 tap 语义）、右键复制路径（Clipboard.setData + 状态栏提示）、`openEditorsCollapsed` 会话持久化。行标签 RichText 渲染以不改变既有 `find.text` 计数断言持有语义（widget_test/bracket_pair/auto_indent/close_action_visibility 套件原样通过）。
- 新增 `app/test/open_editors_view_test.dart` 四个 focused tests（分组渲染+脏徽章、点击激活+剪贴板复制、键盘 Enter 激活+脏安全关闭、折叠持久化），先红后绿全绿。
- 本地 DoD：analyze 0 issues；全量 `+1195 -30` 集合与基线一致；回归集 27/27。
- hosted：PR CI `43548589301` 全绿；Platform Availability `43548021157` 三平台首跑全绿；包 artifacts `14094652383`/`14095287068`/`14096606182`；Linux/Windows DnD 通过；macOS DnD pointer route skip；macOS ZIP SHA-256 `0c25389b8e87f1ca0fc21a6cc296fdcc7b87b2d91c24a44eb174f61325a4ee8a` 与 sidecar 一致。P05.47 done。

## P05.48 LAY-11b 面包屑 picker 完成（2026-11-14）

- 实现 `d6ef4e2`：`_onBreadcrumbSegmentTap` 路由；文件夹段 → 目录 picker（未展开目录现场 `core.workspace.listDir`，选文件 `_openTreeFile` 打开、选文件夹 `_revealInExplorer` 空尾段展开到所选子目录）；文件段 → 符号 picker（点击时直查 `core.lsp.symbols`，选中激活文档并按 startUtf16 `_setDocSelection` 跳转，空态显式「未发现符号」）；picker 打开激活所属组；showMenu 自带方向/Enter/Esc 键盘。
- 新增 `app/test/breadcrumb_picker_test.dart` 三个 focused tests（目录 picker 列子项+选文件打开、符号 picker 键盘选择跳转非零偏移、目录 reveal 展开+分隔符无关节点断言），先红后绿全绿。
- 本地 DoD：analyze 0 issues；全量 `+1198 -30` 集合与基线一致。
- hosted：PR CI `43549908069` 全绿；Platform Availability `43549903926` 三平台首跑全绿；包 artifacts `14096110427`/`14096016357`/`14096153694`；Linux/Windows DnD 通过；macOS DnD pointer route skip；macOS ZIP SHA-256 `50ad8b313d521b28b0b6727f025c4ebe59a7861071b580a3c2d7c8daff475ef3` 与 sidecar 一致。P05.48 done。LAY-11 整行完成（11a Open Editors + 11b picker）。

## P05.49 step 1 desktop_multi_window 依赖三平台验证（2026-11-14）

- 提交 `ee21419`：新增 `desktop_multi_window ^0.3.1`（LAY-12a 基础设施第一步）；Windows debug 构建本地通过。
- hosted：PR CI `43553756719` 全绿；Platform Availability `43553752557` Linux 4m28s / Windows 9m15s / macOS 35m18s 全绿（attempt 1 macOS CocoaPods CDN clone 瞬态故障——新依赖首次触发 pod install，按先例重跑通过）。三平台编译前提成立，P05.49 入口分流与「在新窗口打开」实现可继续。

## P05.49 LAY-12a 浮动辅助窗口完成（2026-11-14）

- 实现 `f29c3bc`（依赖 `ee21419`、三平台验证 `2cf23d9`）：main() 按 `fromCurrentEngine` 载荷分流辅助引擎 → `AuxiliaryEditorApp`（自有 AlulaCore；按 path 从磁盘重开或以 journal 文本呈现脏文档；savepoint 脏语义；RustTextInputField 正向应用增量；标题行脏标 + 关闭按钮经窗口通道通知主窗并销毁自身）。主窗：命令 `workbench.action.moveEditorToNewWindow` + 右键「在新窗口打开」菜单项 + `_moveEditorToNewWindow`（载荷捕获 → 创建 → `_closeDocNow` 源视图移除，状态随窗口迁移无脏确认丢失）；`_setupAuxiliaryWindowHandlers` + `_reopenAuxiliaryDocument` 关闭恢复（干净文件按 path 重开、脏/未命名以传递文本对照磁盘基线恢复脏态）。
- 新增 `app/test/auxiliary_window_test.dart` 四个 focused tests（载荷往返、主窗参数非辅助判定、命令驱动创建载荷+源视图移除+会话更新），先红后绿全绿。
- 本地 DoD：analyze 0 issues；Windows debug 构建通过；全量 `+1201 -31` 唯一基线增量为单跑通过的 merge-editor 时序 flake。
- hosted：PR CI `43550219144` / `43563107338` 全绿；Platform Availability `43553752557`（依赖）与 `43563101735`（step 2）Linux/Windows/macOS 全绿（依赖首跑 macOS CocoaPods CDN 瞬态故障重跑通过）；包 artifacts `14101012506`/`14101446957`/`14102121611`；Linux/Windows DnD 通过；macOS DnD pointer route skip；macOS ZIP SHA-256 `4a0b6faa6e4ce4244d29266e74761714d62668817641a1fb66c15bfe28dcbd35` 与 sidecar 一致。P05.49 done。

## P05.50 LAY-13a Modal 编辑器基础设施完成（2026-11-14）

- 实现 `37d9b0a`：`workbench.editor.useModal`（off/some/all，默认 some）经会话 journal 承载（文件存储类保留为工具类，偏差登记）；`isConfigurationEditorPath` 判定 settings.json/keybindings.json；`ModalEditorDialog`（移回标签/最大化/关闭标题行、Esc、FocusTraversalGroup 焦点陷阱、barrier 外点关闭）；`_openFileByPath` 将配置路径打开路由为脱离 OpenDoc 的模态渲染（正向增量应用、Ctrl+S 经 `_saveDocToPath` 落盘、移回标签同视图入组、关闭即丢弃、同路径模态激活时阻断重路由防预览/固定交互泄漏标签）。
- 新增 `app/test/modal_editor_test.dart` 七个 focused tests，先红后绿全绿；回归集 43/43。
- 本地 DoD：analyze 0 issues；全量 `+1211 -30` 集合与基线一致。
- hosted：PR CI `43565763446` / `43565508836` / `43567482106` 全绿；Platform Availability `43567477181` 三平台首跑全绿；包 artifacts `14102293709`/`14102668093`/`14103767897`；Linux/Windows DnD 通过；macOS DnD pointer route skip；macOS ZIP SHA-256 `fd1c96657bd19f4ea2090d3c9bbe0b32c5b14833f04af706a6939af16cbcbdef` 与 sidecar 一致。P05.50 done。LAY-13 剩余 13b（Settings/Keys/Profiles/Trust/Extensions 内容接入）。

## P05.51 LAY-14 Zen 模式完成（2026-11-14）

- 实现 `93004be`：`workbench.action.toggleZenMode` 命令 + View>外观菜单项（checked 联动）；进入 zen 保存侧栏/面板折叠态后 `setRegionCollapsed` 折叠 activity/sidebar/secondarySidebar/panel，标题栏与状态栏 build 条件隐藏，WorkbenchGrid 包 Center/ConstrainedBox(maxWidth 1100) 仅渲染编辑器组（`_buildZenGrid`）；Scaffold 级 CallbackShortcuts 在 zen 下绑定 Esc 退出并恢复折叠态与标题栏；会话 journal `zenMode` 字段持久化。window zoom（P15）、zenMode.compact 与细粒度 zen 设置（P07）为差异登记。
- 新增 `app/test/zen_mode_test.dart` 三个 focused tests（toggle 隐藏 chrome+居中限宽+Esc 退出、zen 会话恢复+Esc 退出、命令往返），先红后绿全绿；回归集 46/46。
- 本地 DoD：analyze 0 issues；全量 `+1214 -30` 集合与基线一致。
- hosted：PR CI `43571911894` 全绿；Platform Availability `43571908099` 三平台首跑全绿；包 artifacts `14104737408`/`14105176539`/`14106110290`；Linux/Windows DnD 通过；macOS DnD pointer route skip；macOS ZIP SHA-256 `d1151eb1a18d9eb8b1bde02ba3c3e07aeaf5db45c1a4eba766a8af6530a6490e` 与 sidecar 一致。P05.51 done。

## P05.52 LAY-15 跨编辑器锁定滚动完成（2026-11-14）

- 实现 `8f8e00b`：`workbench.action.toggleLockedScrolling` + 状态栏锁定图标；锁定时任一编辑器纵向滚动按 offset/maxScrollExtent 比例同步其他组活动文档（`_onLockedScroll` + `_scrollSyncInProgress` 防反馈环）；Hold 模式 Alt 按住临时同步（`HardwareKeyboard.isAltPressed`）；同步监听 build 时幂等挂载（`_ensureScrollSyncListeners`/`_attachScrollSyncListener`）、回调内判断开关；会话 journal `lockedScrolling` 持久化。横向/跨窗口同步延后。
- 新增 `app/test/locked_scrolling_test.dart` 三个 focused tests（两文档长度不同的比例同步+关闭不同步、Alt-held 无 toggle 同步、状态栏指示+会话持久化），先红后绿全绿；回归集 49/49。
- 本地 DoD：analyze 0 issues；全量 `+1217 -30` 集合与基线一致。
- hosted：PR CI `43576370660` / `43576346720` 全绿；Platform Availability `43576366280` 三平台首跑全绿；包 artifacts `14106279486`/`14106965584`/`14106534084`；Linux/Windows DnD 通过；macOS DnD pointer route skip；macOS ZIP SHA-256 `eab93b3b8f924177ae73de676691ef5602bc88183c6be007ace83b9f8a34e3ae` 与 sidecar 一致。P05.52 done。

## P05.53 LAY-16a Explorer 树 type navigation 完成（2026-11-14）

- 实现 `84a4ebb`（const 修正 `f4c9e3b`）：文件树 ListView 包 Focus（`explorer-tree-focus` + 显式 `_treeFocusNode`）；树获焦后字母 KeyDown/KeyRepeat 追加 500ms 空闲缓冲，`_visibleExplorerFiles` 前缀命中项经 `_selectExplorerFile` 选中（多选高亮）；修饰键组合忽略交还系统；缓冲 Timer 随 workbench dispose 取消（避免测试 pending-timer 不变量失败）。
- 新增 `app/test/explorer_type_ahead_test.dart` 三个 focused tests（键入选中首匹配项、缓冲超时重置、修饰键组合忽略），先红后绿全绿；节点键分隔符归一化后缀匹配（P05.48 已知）。测试基建记录：树获焦采用显式 FocusNode 直驱（单击会打开预览并把焦点移给编辑器，不能依赖 InkWell 焦点）。
- 本地 DoD：analyze 0 issues；全量 `+1220 -30` 集合与基线一致。
- hosted：PR CI `43581278183` 全绿（早期 `43580532650` 因 CI analyze 缺 const 失败已修）；Platform Availability `43581273926` 三平台首跑全绿；包 artifacts `14108028949`/`14108169539`/`14109472798`；Linux/Windows DnD 通过；macOS DnD pointer route skip；macOS ZIP SHA-256 `34036b54cf81bd4e845286de2839072f3ef07c2c51f7ecf3e5547ace3a0e6a3a` 与 sidecar 一致。P05.53 done。

## P05.54 LAY-17a QuickInput 步骤/返回、item 按钮与焦点恢复完成（2026-11-14）

- 实现：`QuickItemButton`（icon/tooltip/onRun）经 `QuickItem.buttons` 渲染为行尾 14 px `IconButton`（`qi-button-<label>-<index>`），点击标记 handled → pop → 执行按钮动作，不触发候选项 `onRun`；`QuickInput.show` 增加 `onBack`，过滤行头部（输入框左侧同一行）返回箭头 `quick-input-back` pop 后由调用方重显上一步；取消焦点恢复 = `restoreFocus` 显式锚点 / `QuickInput.externalFocus()`（静态 `_panelFocusNodes` 跳过面板输入框）+ `handled` 标记（执行/按钮/返回不恢复）+ `context != null` 挂载校验；`_showMoveSidebarViewPickerStep`/`_showMoveSidebarViewDestination` 接线真实两步 flow 并透传流程外锚点，`workbench.action.moveView` 保持无参注册。
- 新增 `app/test/quick_input_steps_test.dart` 7 个 focused tests（返回箭头回上一步+输入框保焦+取消回流程前节点、行尾按钮不触发 item、Esc/屏障取消恢复焦点、执行后焦点由候选项决定、工作台两步 flow 仅第二步有箭头/返回后 hint 复原/返回后仍可移动搜索视图并落盘），先红后绿全绿；`p05.54-focused-red.log`（实现前编译期缺 API）与 `p05.54-focused-green.log` 留存。
- 测试基建：`testWidgets` 内直接 `await Directory.systemTemp.createTemp` 会在 fake-async zone 静默挂起，临时目录/store 必须放 `setUp`/`tearDown`（已记录）。
- 本地 DoD：analyze 0 issues；`cargo fmt --check`/`cargo test --workspace`/Clippy `-D warnings`/build_core 步骤 exit 0；`dart format` 对 quick_input.dart 与新测试 0 changes，`workbench_page.dart` 与 HEAD 一样非 formatter-clean（未做整文件重排）；全量 Flutter `+1225 -32`（第一轮并发 cargo 时 `+1224 -33`），30 项与基线一致 + 2 项 `workbench_merge_editor_open_test.dart` 轮换时序 flake（单跑通过），无 quick_input/sidebar-view 失败。
- `scripts/build_core.ps1` 在 Windows PowerShell 5.1 下因 UTF-8 无 BOM + 中文串解析失败；按脚本内容逐条执行 `cargo build -p editor-core --release` + 拷贝 `app/native/alula_core.dll`，日志 `p05.54-build-core.log`。
- hosted：PR CI `43597695692` 全绿（Rust windows 首跑 `p01_async_completion` 的 LSP exit 1s 超时 flake，`--failed` 重跑通过并作为结果；Rust ubuntu / Flutter analyze+test / Harness 首跑即绿）；Platform Availability `43597691956` Linux/Windows/macOS Intel x64 build/test/launch/package 首跑全绿；包 artifacts `14114643330`/`14115124198`/`14115743698`；Linux/Windows DnD `14115410019`/`14115233619` 通过 move/copy/external text（21/12 pointer events）；macOS DnD `14116476425` pointer route false + `input-route-unavailable` 明确 skip；macOS startup/native Quit `14115968285` 通过；macOS ZIP SHA-256 `b48432585544126105659193d7ce279213e0fb9c529359fdb8afe5e596a007a6` 与 sidecar 一致且 `tar -tf` 81 项。P05.54 done。
- 已登记 P05.55 / feat-107 / LAY-17b（QuickInput 分组分隔符、多选、`description`/`detail` 分工与 `validationMessage`；输入历史与 item 按钮 hover/键盘可达为 LAY-17c），范围：`docs/diagnostics/2026-11-14-p05/p05.55-quick-input-groups-multi-select.md`；实现未开始。P05/feat-027 继续 in-progress。

## P05.55 LAY-17b QuickInput 分组分隔符、多选与描述/校验消息完成（2026-11-14）

- 实现：`QuickItemKind {defaultItem, separator}` + `QuickItem.kind/picked/description`；分隔行渲染为分组标题（`qi-separator-<label>`），不进可选列表、方向键与 Enter 跳过、查询时隐藏；构造函数去掉「必须有动作」断言，让分隔行与多选条目成为纯数据行；过滤打分覆盖 label/description/detail，同分按原始索引稳定排序（空查询保持声明顺序，分组不被打散）；`show(canSelectMany: true, onAccept:)` 行首勾选（`qi-check-<label>`）、`picked` 初始态、Space/点击切换、Enter 按视觉顺序回传已选集合（不触发 item 动作）、多选输入框拒绝空格；`description` 同行右侧（命令面板快捷键/快速打开路径/粘贴格式 id 迁入）、`detail` 第二行；`validationMessage` 过滤行下（`quick-input-validation`）；选中行改用 `Scrollable.ensureVisible`（GlobalKey）替代固定行高滚动；「移动视图」第一步按当前侧栏分组且空组不渲染。
- 新增 `app/test/quick_input_groups_test.dart` 6 个 focused tests，先红后绿全绿（红：`p05.55-focused-red.log` 编译期缺 API；绿：`p05.55-focused-green.log` 6/6）。
- 回归定向：quick_input_steps + 移动视图 + widget_test + panel/activity/secondary + editor tab + 键位 + 导航 + paste-as 共 96 项，唯一失败为基线既有 `workbench_paste_as_test` 环境用例。
- 本地 DoD：analyze 0 issues；`dart format` 对 quick_input.dart 与新测试 0 changes；Rust fmt/test/Clippy 全绿（`p05.55-rust-gates.log`）；全量 Flutter `+1233 -30`，失败集合与 `p05.53` 基线逐条一致（Compare-Object 空差集），新增 13 项全部通过。
- GitNexus：`QuickItem` 与 `_showMoveSidebarViewPickerStep` 均 UNKNOWN（0 resolved callers / 大文件不入图），已用源码检索核对 5 处构造点；detect-changes 7 files/17 symbols/0 processes，risk low。
- hosted：PR CI `43602681711` 四项首跑全绿（Rust ubuntu/windows、Flutter analyze+test、Harness）；Platform Availability `43602675844` Linux/Windows 首跑通过，macOS attempt 1 仅 native-titlebar Quit 探针失败（Accessibility 菜单栏无 Quit 项、Command-Q 兜底 20 秒未退出；测试/DnD/打包步骤均通过），`gh run rerun --failed` 后 attempt 2 全绿；包 artifacts `14117216955`/`14116799270`/`14119581440`；Linux/Windows DnD `14116967906`/`14117306446` 通过 move/copy/external text（22/13 pointer events）；macOS DnD `14118892556` pointer route false 明确 skip；macOS startup/native Quit `14118678139` 通过；macOS ZIP SHA-256 `df061a6d348b4cecc461dcd1bc69626c99b397c44a547155e904ec4d538127ac` 与 sidecar 一致且 `tar -tf` 81 项。P05.55 done。
- P05/feat-027 继续 in-progress；LAY-17c（输入历史、item 按钮 hover/键盘可达、多选产品接线）为下一步。

## P05.56 LAY-17c QuickInput 历史（命令面板 MRU）与 item 按钮显隐/键盘可达完成（2026-11-15）

- 实现：`CommandHistory`（最近在前、`record` 去重前移、上限 50、空/超长 id 忽略、`order` 历史优先→其余原顺序、JSON 过滤非法项）+ `CommandHistoryStore`（`SessionStore` 原子 journal、`format/version` 校验、主/`.bak`/`.tmp` 超 64 KiB 视为损坏回退空历史）；`QuickInput.show` 新增 `onCommandExecuted(commandId)`，只有命令面板接受会写历史（菜单/键位不记），面板空查询按历史排序、输入查询仍由相关度接管、跨重启恢复；`AlulaApp`/`WorkbenchPage` 增加 `commandHistoryStore` 注入点（默认 `<session.json>.command-history`）；item 按钮只在选中/悬停行渲染，每个按钮持显式 `FocusNode`，`Tab` 从输入框进入活动行第一个按钮、`Enter`/`Space` 触发，隐藏行按钮不在树中不可误点。
- 新增 `app/test/command_history_test.dart`（8 个 test：模型去重/前移/上限、非法 id、`order`、JSON 过滤、store 往返/缺文件/损坏与异格式/未知版本/超大 journal）与 `app/test/quick_input_history_test.dart`（3 个 widget test：面板接受写历史+重开重排+重挂载恢复、`Ctrl+B` 键位不写历史、按钮仅活动行显示且 Tab+Enter 触发不跑 item onRun）；先红后绿 11/11（`p05.56-focused-red.log`/`p05.56-focused-green.log`）。
- 回归定向：命令面板历史/QuickInput 三步/移动视图/widget_test/panel/editor tab/键位/导航共 94 项全绿。
- 本地 DoD：analyze 0 issues；新增/重写 5 文件 `dart format` 0 changes（workbench_page/main 保持既有风格）；Rust fmt/test/Clippy 全绿（`p05.56-rust-gates.log`）；全量 Flutter `+1242 -32`（30 项与基线一致 + 2 项 merge-editor 轮换 flake；单跑该文件仍只失败基线那两项），新增 11 项全部通过。
- GitNexus：`AlulaApp` LOW（1 direct）、`QuickInput.show` UNKNOWN（0 resolved callers，源码核对）、detect-changes 8 files/7 symbols/0 processes，risk low。
- hosted：PR CI `43710612479` 四项首跑全绿（Rust ubuntu/windows、Flutter analyze+test、Harness）；Platform Availability `43710607607` Linux/Windows/macOS Intel x64 首跑全绿（macOS lane 构建约 43 分钟但无失败/重跑）；包 artifacts `14159813908`/`14160870158`/`14160939110`；Linux/Windows DnD `14159908129`/`14160680775` 通过 move/copy/external text（19/12 pointer events）；macOS DnD `14161812286` pointer route skip；macOS startup/native Quit `14161487803` 通过；macOS ZIP SHA-256 `1ebf59543fa766fd34d8e2f0ef0d4ce98a0190108fe8300f1fb016a4c1035263` 与 sidecar 一致且 `tar -tf` 81 项。P05.56 done。
- P05/feat-027 继续 in-progress；LAY-17 验收面已全部交付，下一步 LAY-18 通知与进度。

## P05.57 LAY-18a 通知中心与 toast 基础设施完成（2026-11-15）

- 实现：`NotificationCenter`（新到旧、列表上限 100、toast 上限 3、未读、`dismissToast` 只移 toast、`dismiss`/`clearAll`、`markRead`/`markAllRead`、DND 抑制 toast 但保留列表、`sources`/`filtered` 来源过滤）+ `WorkbenchNotification`/动作模型；`notification_widgets.dart` 右下角 toast（severity 图标、来源、动作、关闭、live region）与通知中心面板（未读数、DND、全部清除、关闭、来源下拉、空态、逐条清除/动作）；`AlulaStatusBar` 增加铃铛入口 `status-notifications` 与未读 badge；`WorkbenchPage` 持有可注入中心、body 包 `Stack` 叠加通知层（中心展开时隐藏 toast、zen 隐藏）、打开中心标记已读/关闭清空过滤；命令 `showNotifications`/`clearNotifications`/`toggleNotificationsDoNotDisturb`。
- 新增 `app/test/notification_center_test.dart` 9 个 test 与 `app/test/notification_ui_test.dart` 4 个 widget test（注入中心），先红后绿 13/13（`p05.57-focused-red.log`/`p05.57-focused-green.log`）。
- 回归定向：通知 + QuickInput 三步/分组/历史 + 命令历史 + 移动视图 + widget_test + 键位共 96 项全绿。
- 本地 DoD：analyze 0 issues；新增 4 文件 `dart format` 0 changes（status_bar/workbench_page/main 保持既有风格）；Rust fmt/test/Clippy 全绿（`p05.57-rust-gates.log`）；全量 Flutter `+1253 -34`（30 项与基线一致 + 4 项轮换 flake：merge-editor 3 + smart_enter 1，后者单跑两次 18/18），新增 13 项全部通过。
- hosted：PR CI `43713492886` 四项首跑全绿；Platform Availability `43713488195` Linux/Windows/macOS Intel x64 首跑全绿；包 artifacts `14161079618`/`14161188536`/`14162062521`；Linux/Windows DnD `14161239272`/`14161329548` 通过 move/copy/external text（17/13 pointer events）；macOS DnD `14162336688` pointer route skip；macOS startup/native Quit `14162775877` 通过；macOS ZIP SHA-256 `de16627258b11729ddf6c0e6e66f6dfcbdbd33746f284fc8bb44ef5fdc3f51f0` 与 sidecar 一致且 `tar -tf` 81 项。P05.57 done。
- P05/feat-027 继续 in-progress；下一步 LAY-18b（进度通知/banner）与 LAY-18c（产品接线）。

## P05.58 LAY-18b 进度通知与 banner 完成（2026-11-15）

- 实现：`NotificationProgress`（total/worked/infinite、fraction 钳制、percent、report 变更才通知、cancel）+ `WorkbenchNotification.progress/banner`；`notify(progress:, banner:)`：banner 进 banner 集合（上限 3）且不产生 toast、进度通知在列表/toast 保留、列表上限裁剪与 dismiss/clearAll 同时清理 banner、DND 只抑制 toast 不影响 banner；`_NotificationProgressLine`（ListenableBuilder 直连进度、`notification-progress-<id>`、百分比、三段独立取消 key）复用于 toast/中心/banner；`WorkbenchNotificationBanners` 横幅层位于标题栏与编辑器网格之间（动作、关闭、live region），空态零高度、zen 隐藏。
- 新增 `app/test/notification_progress_test.dart` 7 个 test 与 `app/test/notification_progress_ui_test.dart` 3 个 widget test，先红后绿 10/10（`p05.58-focused-red.log`/`p05.58-focused-green.log`）。
- 回归定向：通知四套 + QuickInput 三步/分组/历史 + 命令历史 + 移动视图 + widget_test + 键位 + zen + 锁定滚动共 112 项全绿。
- 本地 DoD：analyze 0 issues；新增 4 文件 `dart format` 0 changes（workbench_page 仅新增 5 行横幅层）；Rust fmt/test/Clippy 全绿（`p05.58-rust-gates.log`）；全量 Flutter `+1266 -31`（30 项与基线一致 + 1 项 widget_test git 面板轮换 flake，单跑两次 1/1），新增 10 项全部通过。
- hosted：PR CI `43717289132` 四项首跑全绿；Platform Availability `43717284222` Linux/Windows/macOS Intel x64 首跑全绿；包 artifacts `14163420702`/`14163321820`/`14164380775`；Linux/Windows DnD `14163425642`/`14163685672` 通过 move/copy/external text（23/13 pointer events）；macOS DnD `14163434604` pointer route skip；macOS startup/native Quit `14164485222` 通过；macOS ZIP SHA-256 `1423aafa0d9d31a951c890fe82a0660c0b3cf3bb7c19f3023b46bf1e6e9eb345` 与 sidecar 一致且 `tar -tf` 81 项。P05.58 done。
- P05/feat-027 继续 in-progress；下一步 LAY-18c（保存失败、LSP/工作区错误、工作区信任 banner 等产品来源接线）。

## P05.59 LAY-18c 通知产品接线完成（2026-11-15）

- 实现：会话 journal 写入失败在「正常→失败」跃迁发一条 warning 通知（source 工作台、动作「重试保存会话」→ `_scheduleStateSave`），`_journalFailureNotified` 去重、成功保存后重置；文档保存失败在 `on AlulaException` 分支按 `documentId:code` 跃迁发 error 通知（source 文件、动作「另存为…」→ 既有 `_saveAsDoc`），成功保存 `_clearSaveFailureNotification` 清除记录；既有 `journal-save-error-banner`/状态栏/`external-save-as`/另存为对话框与 P02 只读保存行为全部保留。
- 新增 `app/test/notification_wiring_test.dart` 2 个 widget test（journal 失败去重+重试动作；只读保存失败通知+动作打开另存为+再次失败不重复），语义红→绿（`p05.59-focused-red.log` 两条均为 `Expected: <1>` 失败；绿：`p05.59-focused-green.log` 2/2）。
- 回归定向：通知五套 + QuickInput 三步/分组/历史 + 命令历史 + widget_test + 移动视图 + 键位共 108 项全绿（含 P02.5/P02.6）。
- 本地 DoD：analyze 0 issues；新测试 `dart format` 0 changes；Rust fmt/test/Clippy 全绿（`p05.59-rust-gates.log`）；全量 Flutter `+1269 -30`，失败集合与基线逐条一致（Compare-Object 空差集），新增 2 项全部通过。
- hosted：PR CI `43717815102` 四项首跑全绿；Platform Availability `43717810444` Linux/Windows 首跑通过，macOS attempt 1 仅 native-titlebar Quit 探针 flake（其余步骤通过）、`--failed` 重跑 attempt 2 全绿；包 artifacts `14163775562`/`14162919367`/`14165977230`；Linux/Windows DnD `14163356720`/`14162674565` 通过 move/copy/external text（19/13 pointer events）；macOS DnD `14165123118` pointer route skip；macOS startup/native Quit `14165643113` 通过；macOS ZIP SHA-256 `52d83c0684eb217dbd1c0e32cbfd659f6afa7f0e3274c2a9be3ae09440d45d2c` 与 sidecar 一致且 `tar -tf` 81 项。P05.59 done。
- LAY-18 验收面（toast/center/banner/DND/来源过滤/actions/取消/loading/error/可访问提示）已全部交付；P05/feat-027 继续 in-progress，下一步 LAY-19（Welcome/Walkthrough）。

## P05.60 LAY-19a Welcome 页与空编辑器组 watermark 完成（2026-11-16）

- 实现：`WelcomePage`（开始：新建文本文件/打开文件夹…/快速打开文件…/命令面板；帮助：关于 Alula Code；`welcome-action-<commandId>`、`welcome-section-<名称>`、`welcome-close`、`welcome-page`，不可见命令不渲染）+ `workbench.action.welcome`（帮助类别、无默认键位）+ 帮助菜单「欢迎」项；`_welcomeVisible` 为真时编辑器区整页替代 `WorkbenchGrid`（zen 同样），`_runWelcomeCommand` 先收起再执行真实命令，`_dismissWelcomeForOpen` 在新建/打开文件夹/文件树/`_openFileByPath` 时收起；会话 journal `welcomeVisible` 持久化恢复；`EmptyEditorGroupWatermark`（`empty-group-watermark`、`watermark-action-<id>`、`watermark-show-welcome`）替换原单行提示。
- 新增 `app/test/welcome_page_test.dart` 4 个 widget test（命令打开/关闭恢复网格、条目执行真实命令并收起、会话恢复、空组 watermark 三入口），语义红→绿 4/4（`p05.60-focused-red.log`/`p05.60-focused-green.log`）。
- 回归定向：欢迎页 + 通知四套 + widget_test + zen + 锁定滚动 + 模态编辑器 + Open Editors + 组 MRU + 移动视图 + 键位共 93 项全绿。
- 本地 DoD：analyze 0 issues；新文件 `dart format` 0 changes（workbench_page 新增 46 行）；Rust fmt/test/Clippy 全绿（`p05.60-rust-gates.log`）；全量 Flutter `+1271 -32`（30 项与基线一致 + 2 项 merge-editor 轮换 flake，单跑验证），新增 4 项全部通过。
- hosted：PR CI [43726743775](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/43726743775) 四项全绿；Platform Availability [43726740538](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/43726740538) attempt 2 三平台全绿（attempt 1 的 macOS SIGTERM cleanup failure 未复现）。Artifacts：Linux 14166513148、Windows 14167316082、macOS 14169372166；macOS ZIP SHA-256 `21df2666c015af270c80b2691b53dac131abc9bbed3ba8e7b961a7ed81a93962` 与 sidecar 一致，`unzip -t` 通过，81 files。Linux/Windows DnD 通过；macOS DnD artifact 14168769933 标记 pointer route unavailable 并跳过；macOS startup/native Quit artifact 14169173665 通过。启动日志中的 `FlutterEngineSendPlatformMessage ... Invalid engine handle` 未阻断 app 启动/退出，后续如复现再诊断。P05/feat-027 继续 in-progress；下一步 LAY-19b（最近项目）。


## P05.61 LAY-19b 最近项目 MRU 本地完成（2026-11-16）

- 实现 `RecentHistoryStore`：文件/文件夹分开的版本化 checksummed journal（每类 50、路径 2048 字符、记录 512 KiB）；同路径去重并移到 MRU 头部；成功打开文件/文件夹/modal 文档即记录；跨重启恢复；腐损/超限安全回退；失效路径清理与通知。
- Welcome「最近」分区支持打开文件或工作区；File >「打开最近」始终存在，工作区在文件之前，各组最多 10 项；空历史显示禁用占位；命令面板也可打开最近历史。
- 新增 `recent_history_store_test.dart` 3 项、扩展 `welcome_page_test.dart` 5 项；与 `title_bar_test.dart` 回归合计 33/33 通过。覆盖 MRU/上限/重启/损坏与超限/路径清理/Welcome 和菜单打开/菜单封顶/失效通知。
- 上游固定源：Code-OSS 1.145.0 `4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`。MenubarControl 最多列 10 个工作区和 10 个文件；WorkspacesHistoryMainService 的总上限为 500。
- 实现前 GitNexus：CommandHistoryStore/FindReplaceHistoryStore LOW；SessionStore MEDIUM；WelcomePage/TitleMenuItem UNKNOWN，WorkbenchPage 私有打开入口未入图。已对 UNKNOWN 做源码搜索确认；`workbench_page.dart` 超 512 KiB，另有跨语言属性与 flow truncation 警告。详见 `docs/diagnostics/2026-11-16-p05/p05.61-recent-history.md`。
- 本地 DoD：`cargo fmt --check` 通过，`bash init.sh` 四阶段通过（Rust tests、Clippy、core build、Flutter 全集 1311/1311），`flutter analyze` 为 0 issues。最终 `workbench_page.dart` 仅新增 191 行，无全文件 formatter diff。
- hosted：PR CI [43737761143](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/43737761143) 四项全绿；Platform Availability [43737756490](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/43737756490) Linux/Windows/macOS 全绿。包 artifacts Linux/Windows/macOS `14170923319` / `14170799214` / `14172426384`；macOS ZIP SHA-256 `f16a0f38c6bf111ecc54181ac46c563a0a3996129b3f41257da9409ac09112d4` 匹配 sidecar、`unzip -tq` 通过（81 项）。Linux/Windows DnD `14170684184` / `14171327685` 通过；macOS DnD `14172052518` 明确因 pointer route unavailable 跳过；macOS startup/native Quit `14172282072` 通过。
- 状态：P05.61 / feat-113 已完成；下一项按 N.2 登记 LAY-19c Walkthrough。详情见 `docs/diagnostics/2026-11-16-p05/p05.61-recent-history.md`。

## P05.62 LAY-19c Walkthrough 完成（2026-11-16）

- P05.61 / feat-113 hosted closeout 已完成并登记。下一项按 `docs/03` N.2 启动 P05.62 / feat-114 / LAY-19c。
- 固定 Code-OSS 1.145.0 源码确认 Walkthrough 列表、QuickPick 打开命令、步骤 checkbox 完成/撤销与用户级持久化/reset；Alula 无扩展宿主，当前 slice 只交付内置 Alula 向导，不实现扩展贡献点和扩展 completionEvents。
- GitNexus：`WelcomePage` 与 `TitleMenuItem` upstream impact 均为 UNKNOWN；源码检索确认挂载点在超 512 KiB、未入图的 `workbench_page.dart`，测试直接构造点在 `welcome_page_test.dart`。索引另有大文件、跨语言属性与 flow truncation 覆盖限制。完整来源、风险和验收：`docs/diagnostics/2026-11-16-p05/p05.62-walkthrough.md`。
- 实现：Welcome Walkthroughs 列表/进度卡、步骤页、可访问 checkbox、已有命令链接；一个内置 Alula 入门 walkthrough。进度用独立、16 KiB 上限、checksummed atomic journal 恢复；Reset 写入空状态。命令入口含 `workbench.action.openWalkthrough` 的 id / `{category,step}` 路由、`welcome.showAllWalkthroughs` QuickInput、mark complete/incomplete 和 reset；Help 菜单提供打开与重置。
- 新增 store/widget focused tests 4/4，通过打开/返回、checkbox 完成/撤销、重启恢复、reset、指定步骤路由、QuickInput 和 checked 语义。
- 本地 DoD：`cargo fmt --check` 通过；`flutter analyze` 0 issues；`bash init.sh` 四阶段全绿，Flutter 1315/1315。日志：`p05.62-cargo-fmt.log`、`p05.62-init.log`。
- `workbench_page.dart` 因新版 Dart formatter 会重排超大历史文件，保持局部 diff（208 行）并未运行写入式 formatter；其余 5 个触及 Dart 文件 `dart format --set-exit-if-changed` 通过。
- hosted：PR CI [43745604458](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/43745604458) 四项全绿；Platform Availability [43745600249](https://github.com/Eternal-Wanderer-Vegetable/Alula_Code/actions/runs/43745600249) attempt 2 Linux/Windows/macOS 全绿。attempt 1 macOS native Quit 因 Accessibility `AXError -25204`、System Events 超时而失败；attempt 2 Accessibility 菜单选择与 app 退出通过。Linux/Windows 原生 DnD 通过，macOS DnD artifact `14176931762` 因 hosted pointer route unavailable 明确跳过。Artifacts Linux/Windows/macOS `14174097410` / `14174168620` / `14177250117`；macOS ZIP SHA-256 `f77f8da1c65e5d36b9e9595d590572bb3efafc15c460e68fb1af070092b02f50` 匹配 sidecar，`unzip -tq` 通过（81 项）；macOS startup diagnostics `14176658932`。PR #3 保持 OPEN/DRAFT。详见 `docs/diagnostics/2026-11-16-p05/p05.62-walkthrough.md`。
- 状态：P05.62 / feat-114 已完成；下一子项按 N.2 在后续 slice 选择，P05 总阶段保持 in-progress。PR #3 保持 OPEN/DRAFT。


## P05.69 LAY-12b4 主窗拖入已存在辅助窗（本地与 hosted N.2 完成，2026-11-17）

- 实现 bounds event registry 与主窗→既有辅助窗的 prepare/commit/abort/status 交换；辅助旧文档返回主窗，只有确认 commit 后才移除源 view。失败/不确定结果保留源文档与可恢复目标快照。焦点协议仍只同步活动 window/group 标识。
- 定向测试 32/32；覆盖边界/重叠/容量/序号、移动/缩放事件、脏文档 CRLF 与 emoji、事务失败恢复、closed-bounds 清理和迟到旧输入回调。`bash init.sh` 全四阶段通过（Rust 125、Flutter 1,360）；`cargo fmt --check`、`flutter analyze` 0、Harness 100/100、JSON/diff checks 通过；完整日志：`docs/diagnostics/2026-11-17-p05/p05.69-init.log`。
- Hosted closeout：PR CI `43941953054` 四 job 全绿；Platform Availability `43941942416` Linux/Windows/macOS Intel x64 全绿。App artifacts Linux/Windows/macOS `14264550521` / `14264616080` / `14265886712`；Linux/Windows 通用原生 DnD diagnostics `14265025133` / `14263916308` 通过，macOS `14266081126` 因 `CGEventPostToPid pointer route: false` 明确 skip；macOS native Quit 通过，startup diagnostics `14266101279`。通用 fixture 不启动 auxiliary，P05.69 专属 OS 跨窗交换仍未验证。GitNexus final all-scope 11 files/41 symbols/418 processes/CRITICAL；compare-main 309 files/448 symbols/421 processes/CRITICAL，均截断且保留图谱缺口。P05.69 标记 done；PR #3 保持 OPEN/DRAFT。范围与证据见 `docs/diagnostics/2026-11-17-p05/p05.69-auxiliary-window-cross-window-drop.md`。

## P05.92 / feat-144 LAY-11/CMD-06 Breadcrumb 长路径视口完成（2026-11-19）

- Exact head `0175c36d1e64c62c9f25ae3a080cf1b8d5d7878f` 的 PR CI `44358043167` 四 job 全绿；Platform Availability `44358027833` 的 Windows/Linux job 全绿。macOS job cancelled，按无设备政策暂留，不计通过。
- Windows/Linux app artifacts `14453373952` / `14452813329`，native DnD diagnostics `14452269138` / `14453103148`。完整摘要：`docs/diagnostics/2026-11-19-p05/p05.92-hosted-verification.json`。P05.92 / feat-144 已 done；LAY-11/CMD-06 与 P05 父阶段仍 open。


## P05.93 / feat-145 Breadcrumb当前符号祖先路径完成（2026-11-19）

- 产品 commit 88319f98c84f2ae604203cef15a8c8dd42a2686a 已推送，PR #3 仍 OPEN/DRAFT；提交前确认目标分支父 SHA 未变化。主工作区另有大量未提交变更，保持原样。
- Breadcrumb 在文件路径后显示光标所在的当前版本符号祖先链；符号 picker 选择后回编辑器焦点，Space reveal 子符号保留 Breadcrumb 焦点；缓存按组仅保存轻量身份/名称/UTF-16 起点记录，版本失效时先回退文件路径。没有 ABI/Rust crate 变更。
- 专项 Flutter 40/40，5万行尾部编辑保存和 Outline 同名用例通过。完整 bash init.sh：Rust workspace、Clippy -D warnings、release core build、Flutter 1551/1551 全绿；cargo fmt --check、app/ 下 flutter analyze 0 issues。
- 精确 SHA hosted PR CI 44458105550 四 job 全成功。Platform Availability 44458098337 的 Linux/Windows 全部通过 clipboard、DnD、启动/生命周期；app artifacts Linux 14499066375、Windows 14499032569，DnD diagnostics Linux 14498902887、Windows 14498649717。macOS hosted job 记录时仍运行且未等待；macOS 实机验证按政策暂留，不计通过。
- GitNexus 产品扫描为 18 files/18 symbols、MEDIUM、1 条映射流程；CLI 省略 3 项，editorSegmentIndex 的 context 有错配。Closeout 文档 latest fresh-index 扫描为 6 files/1 symbol、MEDIUM/1 flow；重复增量重建曾为 LOW/0。累积 compare-main 最后 fresh-index 是 740 files/1755 symbols/76 flows、CRITICAL 且 LISTING CAPPED；重复 fresh reindex 的符号数在 1465–1755 间变化。风险保留，详见 p05.93-breadcrumb-symbol-path.md 与 p05.93-hosted-verification.json。
- P05.93 / feat-145 已 done；LAY-11/CMD-06 与 P05 父阶段仍 open。feature_list 当前没有其他 P05 子项，P06 依赖 P05；下一步先从 docs/03 的剩余差异定义一个有验收标准的 P05 子切片，再开工。

## P05.514 / feat-614 工作台字体族与字号对齐（2026-12-12）

- 问题：Alula 只有中文界面，而此前对照只核对了拉丁文本；中文字形落到操作系统回退（本机为 Noto Sans SC），并且 30 处 `fontFamily: 'monospace'` 在 Windows/macOS 上不被 Flutter 解析，静默回落为比例字体。
- 参考实测：固定 Code-OSS 4bda7217，中文包 MS-CEINTL.vscode-language-pack-zh-hans 1.131.0 只含翻译、不含字体；字体由核心 `style.css` 的 `:lang(zh-Hans)` 决定。CDP 实测 UI 中文为 Microsoft YaHei、编辑器中文为 NSimSun；各部位字号（基准 13、状态栏 12、视图标题 12/600、键帽 11、菜单 13）见 `docs/12-字体规范.md`。
- 实现：`app/lib/theme/workbench_typography.dart` 为唯一字体来源，主窗与辅助窗主题套用；编辑器、差异/合并/预览、比较与模态编辑器、Explorer 标题、标签、状态栏、菜单与窗口标题改用 token；菜单栏按钮内边距按参考改为 8。守护测试 `app/test/workbench_typography_test.dart` 禁止在 `app/lib` 写字面字体族名。
- 验证（Windows，`bash init.sh`）：cargo fmt --check、cargo test、clippy -D warnings、build_core 全部通过；flutter analyze 0 issues；flutter test 2,896 通过、56 跳过、2 失败（parity_cfg_07 窗口标题模板与 parity_thm_08 产品图标字体源顺序；未修改的 main 在本机同样 3/3 失败，main CI 通过，属本机环境问题）。未改 Rust/ABI。
- 待验证：macOS/Linux 参考实测、预览类界面字号、Release 像素复拍；菜单栏缺少溢出折叠；`editor.fontFamily` 设置尚未接入渲染（见 docs/12 §5）。
