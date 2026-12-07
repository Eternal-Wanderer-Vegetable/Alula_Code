# P05 连续完成目标与执行顺序

2026-11-17 用户明确要求：整体完成 P05，中间无需停止报告。按 docs/03 N.2 与 docs/11 的 LAY-01–20、CMD-01–12 逐行完成；PR #3 保持 OPEN/DRAFT，不合并。既有 child done 不等于整行 done，不以占位、mock provider、generic DnD 或其他 OS 替代真实结果。

## 执行约束

2026-11-18 用户更新：目前没有 macOS 设备，原生交互、视觉、设备验收及既有平台缺口暂留未验证；继续 P05 实现，不以 macOS 实机检查或新增探针排障作为推进前置。已有 hosted 结果保留为其准确范围的证据，不能替代设备实测。Windows/Linux 与本地完整门禁继续执行。

一次只推进一个产品 feature；调研/评审可服务于当前阶段盘点。单片实现→定向/全量→图谱→提交→hosted→证据登记后继续下一项。500 MiB 数值目标后置；数据安全、资源上限与退出清理持续生效。原 E:/Alula_Code 和 E:/temp/alula-pr3-p05 脏工作区保留。

## 剩余交付顺序

1. P05.80已收尾：最新产品6e529d4本地Flutter1446/1446与全部门禁通过，CI44222976491四job和Platform44222968734三平台通过；macOS nativeQuit/package通过，DnD pointerroute不可用明确skip。mac包14393775629已核对81项/sidecar。历史9117a06/e865b11失败保留、不以最终成功抹除。P05.70–76准确SHA证据已补，P05.75仍保留macnativeDnD失败。下一项按docs/03单独登记SCM多选/范围，不关闭P05父阶段。
2. LAY-16：Explorer find/filter/评分/键盘导航P05.71、范围P05.78，SCM导航P05.80、多选P05.81、上下文宿主P05.83已完成限定子项；83本地1472与准确CI/WinLinux证据已登记。完整SCM贡献/batch归P09；实际表格resize、完整树分组及原生visual保留，macOS设备缺口暂留。
3. LAY-17/18：P05.72已交付QuickInput输入历史、异步validation、过滤隐藏已选保留与命令面板MRU分节；P05.183已交付主窗 workbench.action.showCommands 的 F1、平台主键和旧键位兼容；P05.184已交付确认清除命令历史，主记录与备份清空及重启恢复验证已登记；P05.185已交付 Quick Access 帮助前缀，条目选择、前缀跳转、查询和焦点已经 Windows/Linux 原生验证；P05.79已交付通知progress完成/取消状态，P05.84已交付分级校验（full1478与准确CI/WinLinux），P05.85已交付deadline toast生命周期（full1495与准确CI/WinLinux）。P05.54–59已登记步骤/按钮/多选、通知宿主及部分产品错误接线。P05.100/feat-152 已交付 Clear All 对活动进度的保留规则和按钮状态。P05.101/feat-153 已交付活动进度期间 toast 与通知中心行的关闭按钮显隐和完成恢复。P05.102/feat-154 已交付按平台键位清除获焦通知，含活动进度、焦点失效和用户重绑回归。P05.103/feat-155 已交付 toast 和中心行的鼠标中键清除，覆盖活动进度、取消、行外释放、已收起 toast 和其他行焦点。P05.104/feat-156 已交付有效清除的原生播报和系统提示音，Linux AT-SPI 状态门控和实清除计数经原生探针验证。P05.105/feat-157 已在 Windows 11 实机验证三种有效清除只播报和响铃一次，退出 Narrator 后三个入口静默。P05.106/feat-158 已完成默认通知中心和 toast 与固定版的四组 Windows 视觉对照并修正共用布局。P05.501 补齐 QuickInput 返回、取消和焦点恢复。P05.502 / Issue #16 记录产品通知、进度和错误接线。业务提供程序及信任横幅和 ACC-02 按所属阶段验收。
4. LAY-11 与 CMD-06/07：P05.86/feat138已推3c1efd9实现Open Editors editorOrder/fullPath显示排序，定向18/full1509及复审通过，准确CI44290357627/PA44290348170 WinLinux证据齐全、限定子项done。P05.97/feat149现已完成 alphabetical locale/numeric 名称排序及 fullPath 无资源条目名称排序，本地完整门禁、CI44501865076四job与 Platform Availability44501856661 Linux/Windows通过；内存见 `docs/diagnostics/2026-11-19-p05/p05.97-memory-comparison.md`，托管与GitNexus限制见 `docs/diagnostics/2026-11-19-p05/p05.97-hosted-verification.json` 和 `p05.97-open-editors-alphabetical-sort-scope.md`，P07正式配置仍后续。P05.98/feat-150 已完成非零 Open Editors dirty count 可访问快捷按钮，按当前显示顺序打开首个脏编辑器；专项10/10、完整本地门禁、精确 SHA PR CI 44512676524（四项全绿）及 Platform Availability 44512666184 Linux/Windows jobs 通过。macOS hosted job 未等待且无设备验证；产物与限制见 docs/diagnostics/2026-11-19-p05/p05.98-hosted-verification.json。实现与测试范围见 `docs/diagnostics/2026-11-19-p05/p05.98-open-editors-dirty-counter-scope.md`。P05.87/feat139组标题CloseSaved/CloseAll已推36e4db2，真实菜单7/full1516及review通过，准确CI44295956176/PA44295946254 WinLinux证据齐全、限定子项done。P05.88/feat140六个Breadcrumb键盘focus/select命令已推16a22f3，keyboard9/keybindings32/旧picker3/full1528与review、CI44304287547/PA44304274319 WinLinux通过；WithPicker/reveal/fullsymbolpath/provider仍后续。P05.89/feat141已独立复现并修正closeAllGroups disposedScrollController，产品6dd3048，四项释放时序+相关28/full1532与父侧review通过，准确CI44311176344/PA44311162250 WinLinux通过、限定修复done。P05.90/feat142路径段reveal已推22612d3，新5/组合49/full1537与review/CI44320717951/PA44320705616 WinLinux通过，目录列表/选filefocus/preview保存已验。P05.91/feat143组标题inline关闭已推adffce0，新7+merge嵌套race/full1545/review/CI44350097917/PA44350075665 WinLinux通过，含工作区代次/写盘前veto。P05.92已修复absoluteBreadcrumb溢出，P05.93完成Breadcrumb符号祖先路径跟随，P05.94完成picker侧开，P05.95完成picker打开期间焦点导航；P05.96/feat-148已完成Open Editors行中键关闭及本地/hosted closeout（CI44488427815四项全绿，Platform Availability44488418388 Linux/Windows全绿；macOS未等待），详见p05.96-open-editors-middle-click-close-scope.md与p05.96-hosted-verification.json。其他Open Editors批量动作、P07正式配置继续作为独立差异登记。P05.75已交付版本化Outline层级/过滤/排序/折叠/follow cursor，继续补剩余交互与视觉对照，真实语言provider覆盖归P08，不重复列为全未实现、不关闭父行。
5. LAY-07–10：P05.131–135 已交付组均分/最大化、整组移动/复制、锁定、扩展及同组文本拆分与合并。P05.136 已交付同组标签多选与批量关闭。P05.137 已交付组内与跨组 MRU 切换。P05.138 已交付同组已选标签批量排序。P05.139 已交付跨组已选标签批量移动。P05.140 已交付跨组已选标签批量复制，复验普通未命名文本可复制。P05.141 已交付固定标签尺寸。P05.142 已交付固定标签水平停靠。P05.143 已交付固定标签关闭保护，并沿用整批取消。普通尺寸的绝对宽度差异并入标签视觉对照。
6. LAY-04/05/06：P05.144 已交付内置视图移入面板与复位。P05.145 已交付面板内置视图拖回侧栏。P05.146 已交付活动栏视图拖到面板标题区的独立入口。P05.147 已交付活动栏视图拖入标准面板正文分组。P05.148 已交付分组视图拖回侧栏的独立入口。P05.149 已交付主侧栏正文分组。P05.150 已交付次侧栏正文分组。P05.151 已交付侧栏分组视图分隔线调整。P05.152 已交付侧栏分组分隔线双击复位。P05.153 已交付侧栏分组窗格折叠和展开。P05.154 已交付侧栏分组标题拖动排序。P05.155 已交付标准面板分组窗格分隔线调整。P05.156 已交付标准面板分隔线双击复位。P05.157 已交付标准面板分组窗格折叠和展开。P05.158 已交付标准面板分组标题排序。P05.159 已交付侧栏分组窗格标题拖入标准面板正文。P05.160 已交付既有面板分组的目标窗格插入。P05.161 已交付既有侧栏分组接收面板成员的目标窗格插入。P05.162 已交付分组侧栏成员跨侧栏正文拖放。P05.163 已交付分组侧栏成员拖入面板标题区形成独立入口。P05.164 已交付分组侧栏成员拖至对侧独立视图入口。P05.165 已交付分组成员拖到同侧独立入口。P05.166 已交付 Search 显示命令的输入焦点与重复调用行为。P05.167 已交付主侧栏分组容器拖到次侧栏标题。P05.168 已交付次侧栏分组容器拖回活动栏。P05.169 已交付活动栏落点插入。P05.170 已交付主侧栏整组拖入面板标题。P05.171 已交付独立面板分组拖回活动栏。P05.172 已交付独立面板分组容器拖至次侧栏标题。P05.173 已交付次侧栏整组拖入面板标题。P05.491 补齐四种已注册视图的容器分组、拆出、跨区域入口和标题排序，并验收布局与会话恢复。统一缩放几何仍按 LAY-06 与 N.2 验收。 [Issue #5 矩阵](../diagnostics/2026-12-02-p05/p05.491-view-container-matrix.md)。
7. LAY-12/15/20：P05.174 已补 P05.69 主窗标签拖入既有辅助窗的专属 Windows/Linux 原生交换验收，修复文档 ID、几何及 Windows 关闭。P05.175 已完成固定版视觉对照和 Windows/Linux xfwm4 紧凑交互验收。P05.176 已完成 Linux xfwm4 辅助窗关闭生命周期与 Windows 回归。P05.177 已完成活动标签与紧凑恢复，Windows 11 同机与 Linux xfwm4 验证已登记。P05.178 已完成辅助窗活动文本标签回拖主窗已有编辑器组并登记 Windows/Linux 原生结果。P05.179 已完成边缘建组、Alt 中心回退与 Windows/Linux 原生验证。P05.180 已完成正常关闭的脏文档确认交接与平台复验。P05.181 已完成 Windows 11 普通及贴靠主窗 Alt+F4 接收焦点和后台前台保持，Linux xfwm4 回归与 Windows/Linux 托管验证已登记。 P05.182 已补辅助窗紧凑模式的三个固定命令，Windows/Linux 原生和托管证据已登记。辅助窗口 tabs/groups 与文档共享、双向/aux间移动复制和关闭恢复，保留用户已选择的 window/group-only focus channel；P05.99/feat-151 已完成：完整本地 N.2、PR CI 四项和 Linux/Windows Platform Availability jobs 全绿，两平台原生焦点 smoke 均通过；Linux/Windows/macOS 子引擎插件注册已补齐，macOS Release build 编译通过。Platform Availability macOS job 的 native DnD pointer route / native Quit checks 失败，macOS 原生焦点仍未验证且无设备。跨窗滚动、跨应用文件与资源 drop/IME/快捷键完整链路仍是独立剩余范围。 P05.355 已登记通用面板隐藏后恢复焦点和双平台 Problems 重开。 P05.363 已登记同窗纵向锁定滚动、可见视图起点和并排拆分复验。 P05.364 已登记同窗横向位移、两轴同步和监听生命周期复验。 P05.365 已登记同窗 Hold 在单键、组合键、释放和失焦场景的复验。 P05.366 已登记长文件混合字体下行号和正文对齐的原生回归。 P05.367 已登记主工作台锁定状态栏显隐和点击切换。 P05.368 已登记主辅窗口共用有效锁定状态、辅助窗状态栏及命令面板入口、紧凑模式和开关窗口。 P05.369 已登记三窗横纵滚动位移、较短文档限位与回转、解锁及两端原生结果。 P05.370 已登记辅助窗限定键位的 Hold 及两种键位实测，并保留 X11 跨引擎重复触发的待修复复现。 P05.371 已登记 Windows 和 Linux X11 共用 Hold 键的切窗重复抑制和真实重新按下。P05.372 已登记辅助窗打开时先移交、关闭辅助窗并保存会话，再关闭主窗。Windows 和 Linux 的正常关闭和冲突保留均已复验。
8. LAY-01/02/03/13/14/19：完整已支持菜单/Command Center/layout controls/activity context menu，Modal 内容宿主与 lifecycle、Zen/fullscreen/center/zoom/compact、Welcome 普通 editor lifecycle 与 Walkthrough/help。依赖 P06/P07/P08/P13/P14 的业务 provider 不伪造，逐项写明 owning phase 与 P05 宿主合同。 P05.353 已登记通用面板与状态栏方向同步。 P05.354 已登记窄窗标题栏控件与恢复宽度的原生验证。
9. CMD-01–12：P05.72–77已分别登记命令面板分节、行列/偏移预览与取消、分页异步Quick Open、版本化Outline、文档符号preview/取消/侧开及异步工作区符号。P05.186 已交付 Quick Open 文件侧开，按钮与 Alt+Enter 在 Windows/Linux 验证。P05.187 已交付空查询最近文件与结果分组，Windows/Linux 原生验证覆盖查询重置和方向键。P05.188 已交付从 Quick Open 直接输入前缀切换到现有提供程序，Windows/Linux 原生验证覆盖查询和焦点。P05.189 已交付编辑前缀时继续切换入口，Windows/Linux 验证查询保留、预览回滚和取消焦点。P05.190 已交付先呈现最近文件再补齐工作区结果，Windows/Linux 帧轨迹均通过。P05.191 已交付原位移除最近文件，Windows/Linux 原生验证保留查询和输入焦点、文件菜单历史及重新打开恢复。P05.192 已交付未保存标签、最近行常显圆点与悬停动作，利用 Windows/Linux 原生键鼠复验移除、焦点和撤销。P05.193 已交付文件位置后缀和区间、UTF-16 边界及长选区，Windows/Linux 复验同组和侧开。P05.194 已交付位置后缀变化时复用文件候选与进行中的请求，按最新位置接受和侧开。P05.195 已交付固定版默认 Ctrl/Cmd+Enter 侧开，保持普通 Enter 及 Alt+Enter 行为。P05.196 补齐 Ctrl/Cmd 和 Alt 加单击的侧开路径，原生复验确认普通单击保留及侧组复用。P05.197 已交付右方向键后台打开，保留查询、选择器焦点和原活动组，Windows/Linux 原生通过。P05.198 补齐中键后台打开，验证取消、行外释放及修饰键侧开后的查询和焦点恢复。P05.199 已登记规范命令、平台键位、起始参数与旧 ID 的原生复验。P05.200 补齐文件选择器正反循环与松键接受，验证首次打开、无结果和焦点恢复。P05.201 补齐文件查询多个独立词项全部匹配，并复验最近文件、工作区结果、精确路径和行列后缀。P05.202 补齐引号词项的连续匹配，原生复验闭合引号、删除引号、空引号及文件位置。P05.203 补齐查询中的修饰符规范化，保留闭合引号的连续匹配与字面精确路径。P05.204 对齐单根工作区的文件行目录描述，并复验嵌套文件与工作区外文件的原路径打开。P05.205 已完成可见文件名与目录的查询高亮，并通过 Windows/Linux 原生结果行验证。P05.206 已完成当前结果页的文件名前缀、名称和路径命中排序，复验最近文件及原路径打开。P05.207 已完成同一匹配查询的最近文件分页快照，Windows/Linux 验证后台打开、往返翻页、新查询和显式移除。P05.208 已登记 Go to Offset 规范命令和独立双冒号帮助入口，并复验位置模式切换、取消与零基偏移。P05.209 已交付位置选择器 Alt+Enter 右侧打开及源视图恢复，并核对共享文档和右组复用。P05.210 已补齐无文本编辑器时的行列与偏移提示，复验帮助、取消和恢复正常定位。P05.211 已完成位置选择器默认 Ctrl/Cmd+Enter 侧开，右侧保留标签，源保存预览和位置。P05.212 已修复空工作台 Quick Open 普通确认后的编辑器焦点并复验后台打开。P05.213 已交付空工作台文档符号指引，两平台分组前缀和真实 Rust 定位通过；连续键入跨提供程序的差异已由 P05.214 修复，两平台均验证两种输入节奏。P05.215 已交付文档符号默认侧开快捷键、右侧标签保留与既有组复用。P05.216 已交付文档符号全局类别分组和当前候选计数。P05.217 已交付普通文档符号筛选总数和两类空态提示。P05.218 已交付名称模糊匹配、组内分数排序与稳定同分次序。P05.219 已交付名称命中高亮及共享 Unicode 范围映射。P05.220 已交付文档符号名称与容器的组合匹配和双列高亮。P05.221 已交付文档符号首次打开时的光标定位、可视区滚入与取消恢复。P05.222 已交付工作区符号空态、焦点行为和 Windows/Linux 真实提供程序跨文件复验。P05.223 已交付工作区符号起点定位及三个侧开入口，复用右组。P05.224 已交付工作区符号空查询首帧说明、清空取消和迟到结果保护，复验 Windows 重开。P05.225 已交付工作区符号首词查询、名称和容器路径组合匹配及分列高亮。P05.226 已交付工作区符号后台当前组及右组定位，支持右方向键和中键。P05.227 已交付两种路径分隔符及同分名称、类别排序。P05.228 已交付无活动编辑器时的工作区符号查询，Windows/Linux 原生验证定位和服务回收，Linux 同时验证工作区切换。P05.229 已交付面包屑显示开关、外观菜单同步和默认快捷键重新开启，Windows/Linux 原生及会话验证通过。P05.230 已交付按所属编辑组与所选段放置选择器，Windows/Linux 原生验证点击、键盘打开和 Esc 焦点恢复。P05.231 已交付选择器的横向宽度与窗口边界，Windows/Linux 原生验证宽窗右展开与窄窗限位。P05.232 已交付选择器随相邻段更新内容和锚点，Windows/Linux 原生验证切换、边界、Esc 与 Enter。P05.233 已交付文件段的同级文件列表和当前文件初选，Windows/Linux 原生验证文件与符号独立入口及同级文件打开。P05.234 已交付目录段的同级项和当前目录初选，Windows/Linux 原生验证相邻段切换、Esc 和根目录同级文件打开。P05.235 已交付路径选择器目录优先、数字名称排序与平手消歧，Windows/Linux 原生核对可视行序、初选和正确文件打开。P05.236 已交付路径选择器内目录展开、收起和父子键盘导航，Windows/Linux 原生验证同一弹层及原编辑组焦点。P05.237 已交付路径选择器的六个默认排除项，Windows/Linux 原生验证初始列表、子项过滤和本地提供程序大小写规则。P05.238 已交付符号段打开时初选对应符号，Windows/Linux 原生验证父子段切换、Esc 恢复及 UTF-16 定位。P05.239 已交付符号行焦点预览和窗口外的有界预览，Windows/Linux 原生验证整行高亮、视口位置、Esc 恢复和 Enter 确认。P05.240 已交付符号选择器的层级、祖先初选及分支状态，Windows/Linux 原生验证父子键盘导航、展开箭头和父子符号确认。P05.241 已交付符号树的 Space、Alt 递归折叠及叶节点留在弹层的行为，登记 Windows 和隔离 Xfwm 对 Alt+Space 的投递边界。P05.242 已交付文件和符号选择器按名称前缀定位，验证回绕、展开行、符号预览与文件确认。P05.243 已交付定义多目标与 LocationLink 的 ABI 42 传输，Windows/Linux 真实提供程序验证跨文件 UTF-16 范围。P05.244 已交付定义 Peek、多目标列表、范围高亮及 Esc/Enter。P05.245 已验证 Windows/Linux 后退与前进恢复历史编辑器焦点，实际编辑及撤销已登记。P05.246 已登记真实 References 查询传输和 ABI 43，两端真实 rust-analyzer 结果及旧 ABI 拒绝均通过。P05.247 已登记 Shift+F12、显式引用速览、多引用预览、单引用直跳和首行 BOM 坐标复验。P05.248 已登记多文件结果分组、单文件平铺、排序去重、子项焦点和已解析行列标签。P05.249 已登记速览前后项、第二键位、跨文件与单文件回绕、展开组保留和实际焦点复验。P05.250 已登记两类速览树和只读预览的 Ctrl/Cmd+K F2 焦点切换、跨文件预览焦点保持和 Esc。Windows 以已提交 Unicode 文本复验只读，并记录原始字母扫描码的投递差异。P05.251 已定位 VK_PROCESSKEY 和组合状态，验证只读速览原始扫描码与宿主中文输入恢复。P05.252 已登记定义与引用速览的初始最近结果、来源光标及下一项起点。P05.253 已登记定义速览共用结果树和循环导航。P05.254 已登记速览循环定位复用同组预览标签。P05.255 已登记显式接受时保留目标标签。P05.256 已登记速览树默认键位侧开、右侧组复用和来源组焦点。P05.257 已登记侧开命令注册、用户重绑及结果焦点门控。P05.258 已登记速览结果树鼠标侧开、右侧预览标签与来源光标。P05.259 已登记速览内容双击与实际点击位置。P05.260 已登记预览和结果树横向分隔、双向限位及同窗重开。P05.261 已登记速览高度拖动、布局偏好及两端重启读回。P05.262 已登记固定速览、显式关闭、侧开及损坏设置回退。P05.263 已登记 ABI 44 与声明、实现、类型定义实测。P05.264 已登记定义空结果、无提供程序及迟到结果边界。P05.265 已登记定义规范命令、侧开、预览复用和双平台原生结果。P05.266 已登记 ABI 45 的调用与类型层级传输和双平台原生桥接。P05.267 已登记调用层级入口、首层传入与传出、调用点预览和双平台原生导航。P05.268 已登记调用子节点展开、焦点和分页。P05.269 已登记类型层级速览、双向切换、树和跨文件导航，以实际 clangd 复验。P05.270 已修复用户报告的主编辑器文本与行号错位，双平台原生复验已登记。P05.271 已登记调用与类型层级方向持久化、写入恢复和双平台重启读回。P05.272 已登记层级重定位、原提供程序复用及跨文件返回。P05.273 已登记分方向树的展开、分页、选中和滚动恢复。P05.274 已登记按语言服务能力显示编辑器右键层级入口、ABI 46 及双平台原生复验。P05.275 已登记命令面板和默认键位的层级能力条件、服务退出后的重验证及实机证据。P05.276 已登记 Problems 行打开诊断范围、POSIX 文件 URI 修正和双平台原生复验。P05.277 已登记 F8 与 Shift+F8 跨文件诊断导航和键位验证。P05.278 已登记 Alt+F8 与 Alt+Shift+F8 当前文件诊断导航和双平台原生验证。P05.279 已登记 Problems 面板入口、聚焦、收起与状态栏同步验证。P05.280 已登记 Problems 文本过滤及双平台原生验证。P05.281 已登记 Problems 严重级别过滤及真实和协议夹具双平台验证。P05.282 已登记 Problems 活动文件筛选、组合标签及双平台原生验证。P05.283 已登记 Problems 清除筛选的鼠标、键盘入口及双平台原生验证。P05.284 已登记 Problems 筛选框与结果列表的键盘焦点切换及双平台原生验证。P05.285 已登记 Problems 筛选计数、空态和两端原生验证。P05.286 已登记 Problems 前导 ! 文本反选与两端原生验证。P05.287 已登记 Problems 来源筛选、真实语言服务与多来源协议验证。P05.288 已登记 Problems 文件路径模式筛选及双平台原生验证。P05.289 已登记 Problems 一基行列、精确导航和双平台原生验证。P05.290 已登记 Problems 文件分组、计数和双平台原生验证。P05.291 已登记 Problems 文件组收起、展开与双平台原生验证。P05.292 已登记 Problems 批量折叠、筛选范围、焦点和双平台原生验证。P05.293 已登记 Problems 文件组左右方向键折叠与展开、筛选保留和双平台原生验证。P05.294 已登记 Problems 已渲染的组标题和诊断行间方向键焦点及原生验证。P05.295 已登记 Problems 跨视口定位所属组并恢复键盘焦点及双平台原生验证。P05.296 已登记 Problems 结果上下键、首尾边界和滚动到目标的双平台原生验证。P05.297 已登记 Problems 结果首尾与翻页导航、筛选框键位和双平台原生验证。P05.298 已登记 Problems 表格、诊断代码和双平台同一会话重启验证。P05.299 已登记 Problems 三个列分隔线的拖动、复位及双平台原生验证。P05.300 已登记 Problems 树表诊断代码筛选、真实诊断和整数协议复验。P05.301 已登记 Problems 表格鼠标多选、范围选择和双平台原生验证。P05.302 已登记 Problems 表格键盘选择、键位作用域及双平台原生验证。P05.303 已登记 Problems 表格 Escape 双阶段状态、范围锚点及双平台原生验证。P05.304 已登记 Problems 表格单选跟随焦点、范围锚点及双平台原生验证。P05.305 已登记 Problems 表格键盘诊断预览、视口外揭示、焦点保留和双平台原生验证。P05.306 已登记 Problems 表格鼠标单击预览、双击打开与固定预览标签和双平台原生验证。P05.307 已登记 Problems 表格上下文菜单、诊断复制和双平台系统剪贴板验证。P05.308 已登记 Problems 树菜单、文件组复制及双平台系统剪贴板验证。P05.309 已登记 Problems 树追加与范围选择、复制范围和双平台原生验证。P05.310 已登记 Problems 树分层全选、键盘范围调整和双平台原生验证。P05.311 已登记 Problems 树 Escape 选择、焦点恢复及双平台原生验证。P05.312 已登记 Problems 树普通导航同步选择、范围锚点及双平台原生验证。P05.313 已登记 Problems 树键盘诊断预览、视口外范围及双平台原生验证。P05.314 已登记 Problems 树鼠标单击预览、双击打开及双平台原生验证。P05.315 已登记 Problems 筛选框进入结果区的焦点目标及双平台原生验证。P05.316 已登记 Problems 结果区键入聚焦筛选及双平台原生验证。P05.317 已登记 Problems 树与表格视觉对照及双平台原生验证。P05.318 已登记 Problems 树诊断消息行显示切换及双平台原生验证。P05.319 已登记 Problems 结果筛选匹配高亮及双平台原生验证。P05.320 已登记 Problems 诊断悬停状态及双平台原生验证。P05.321 已登记 Problems 树表模式命令及双平台原生验证。P05.322 已登记 Problems 筛选选项命令及双平台原生验证。P05.323 已登记 Problems 折叠全部命令及双平台原生验证。P05.324 已登记 Problems 全局消息行显示命令及双平台原生验证。P05.325 已登记 Problems 清除筛选文本命令及双平台原生验证。P05.326 已登记 Problems 显示与切换命令及双平台原生验证。P05.327 已登记 Problems 状态栏诊断分级计数及双平台原生验证。P05.328 已登记 Problems 视图标题计数徽标及双平台原生验证。P05.329 已登记 Problems 标题徽标显隐与恢复及双平台原生验证。P05.330 已登记 Problems 标签键盘菜单入口及双平台原生验证。P05.331 已登记编辑器诊断导航详情浮层及双平台原生验证。P05.332 已登记诊断详情标记锚点、视野外滚动揭示和双平台原生验证。P05.333 已登记普通诊断行的行内占位及双平台原生复验。P05.334 已登记后续行 Tab 缩进的行内占位及双平台坐标验证。P05.335 已登记诊断消息行数与可用视口的占位高度及双平台原生验证。P05.336 已登记诊断同范围刷新、撤回和恢复。P05.337 已登记普通末行和末尾空行的占位与临时滚动范围。P05.338 已登记诊断范围变化后的锚点刷新与过期恢复。P05.339 已登记未打开文件诊断的 ABI 47 有界读取。P05.340 已登记 F8 和 Shift+F8 打开未打开文件，包含版本确认、回绕与导航历史。P05.341 已登记工作区诊断序号和总数，并核对双向、回绕和本文件范围。P05.342 已登记未打开文件诊断的 ABI 49 有界分页、分级计数和快照失效。P05.343 已登记 Problems 状态栏和标签徽标对未打开文件的统计。P05.344 已登记 Problems 资源 URI 和路径筛选。P05.345 已登记未打开文件列表、当前页边界及两端原生验证。P05.346 已登记 Problems 缓存行打开与当前版本范围。P05.347 已登记当前未打开诊断页的分组折叠。P05.348 已登记最后一个挂接编辑器关闭后更新工作区快照和重新打开。P05.349 已登记最后换行符前的诊断详情，P05.350 已登记中间空行后紧接缩进代码的诊断详情。P05.351 已登记利用非缩进行的内部空白显示诊断详情。P05.352 已登记空闲工作区迟到诊断自动刷新和双平台原生验证。P05.361 已登记真实空行后无可用空白和连续空行的诊断详情占位，包括两端原生和固定版对照。继续补 Quick Access registry 与默认命令原子映射、评分/参数/条件、Quick Open 复制和 provider 快照、位置修饰与符号分组/评分，以及Peek/各类语义导航/层级/Problems/links宿主；多根归P06、真实语言provider归P08、系统URI/可信域安全整合归P14。保持实际provider与mock验证区分，子项done不关闭父行。
   - CMD-12 的 P05.356 已登记光标下的本地文件 URI 命令、同窗打开及焦点恢复。P05.357 已登记默认修饰键点击、Alt 侧开与右组复用。P05.358 已登记本地链接的手形光标、下划线和退出状态。P05.359 已登记普通悬停提示、直接打开与退出状态。P05.360 已登记本地文件链接的行列、区间定位和侧开。P05.362 已登记两种相对文件 URI、源目录及父目录解析和双平台原生入口。其余链接识别和跨阶段提供程序仍待逐项验收。 [原生和托管证据](../diagnostics/2026-11-28-p05/p05.356-local-file-link.md)。
10. 阶段验收：全部产品门禁、原子贡献映射覆盖、固定版本同环境视觉/交互/文件结果和资源生命周期证据。原生设备能力不足明确未验证；不能据此标 P05 整体 done。

P05.94/feat-146 已收尾：Breadcrumb 文件/符号 picker 侧开实现及准确本地/CI/WinLinux 证据见 `docs/diagnostics/2026-11-19-p05/p05.94-breadcrumb-picker-aside-scope.md` 与 hosted JSON。P05.95/feat-147 已完成本地完整 DoD 与 exact-SHA hosted gates：产品 `8a995b08a8ec908575d53af1215b6b64536e012f` 的 PR CI `44481175224` 四 job 全绿，Platform Availability `44481166897` Linux/Windows 全绿；macOS job 未等待、设备验证不声称通过。证据见 `docs/diagnostics/2026-11-19-p05/p05.95-breadcrumb-picker-focus-navigation-scope.md` 和 `p05.95-hosted-verification.json`。P05.96/feat-148 Open Editors 行中键关闭已完成，本地完整 DoD、PR CI `44488427815` 四 job 与 Platform Availability `44488418388` Linux/Windows 通过；macOS hosted job 未等待、设备缺口保留。完整证据见 `docs/diagnostics/2026-11-19-p05/p05.96-open-editors-middle-click-close-scope.md` 与 `p05.96-hosted-verification.json`。P05 父阶段保持 in-progress。

P05.373 已登记 LAY-15 滚动锁定状态栏固定版对照。Windows 125% DPI 同宿主完成图像对照，Windows 和 Linux 的释放构建完成显隐与点击复验。[对照和托管证据](../diagnostics/2026-11-28-p05/p05.373-locked-scroll-visual.md)。

P05.374 已登记 LAY-13 模态文档编辑一致性和三个关闭入口。固定版行为与 Windows/Linux 发布构建通过，移回标签保留同一 Rust 文档。[原生和托管证据](../diagnostics/2026-11-28-p05/p05.374-dirty-modal-close.md)。

P05.375 已登记 LAY-13 主窗退出后继续编辑模态草稿。Windows/Linux 原生关闭、恢复以及在会话写入失败后重试。[原生和托管证据](../diagnostics/2026-11-28-p05/p05.375-modal-window-recovery.md)。

P05.376 已登记 LAY-14 Zen 原生全屏、外部退出与正常关停重启。固定版双 Escape 与布局独立恢复仍按矩阵核对。[原生和托管证据](../diagnostics/2026-11-28-p05/p05.376-native-zen.md)。

P05.377 已登记 LAY-14 Zen 双 Escape、重复按键、超时及覆层焦点。独立布局恢复继续按矩阵对照。[原生和托管证据](../diagnostics/2026-11-28-p05/p05.377-zen-escape.md)。

P05.378 已登记 LAY-14 四个布局区域独立恢复。默认编辑器行号、工具条及命令面板位置继续按矩阵对照。[原生和托管证据](../diagnostics/2026-11-28-p05/p05.378-zen-layout.md)。

P05.379 已登记 LAY-14 主窗普通文本编辑器默认行号。命令面板位置、工具条及其他编辑器类型继续按矩阵对照。[原生和托管证据](../diagnostics/2026-11-28-p05/p05.379-zen-line-numbers.md)。

P05.380 已登记 LAY-14 默认命令面板位置。工具条及其他仍需对照的编辑器状态继续按矩阵核对。[原生和托管证据](../diagnostics/2026-11-28-p05/p05.380-zen-command-palette.md)。

P05.381 已登记 LAY-14 Zen 默认标题栏和命令中心。[原生和托管证据](../diagnostics/2026-11-28-p05/p05.381-zen-titlebar.md)。

P05.382 已登记 LAY-14 默认编辑器组拆分工具条的显隐和方向。[原生与托管证据](../diagnostics/2026-11-28-p05/p05.382-group-split-toolbar.md)。

P05.383 已登记 LAY-14 默认编辑器组更多操作中的列表与关闭入口。[原生与托管证据](../diagnostics/2026-11-28-p05/p05.383-group-more-actions.md)。

P05.384 已登记 LAY-14 默认编辑器组更多操作中的锁定与最大化。[原生与托管证据](../diagnostics/2026-11-28-p05/p05.384-group-menu-state.md)。

P05.385 已登记 LAY-14 普通文本的默认 Zen 居中与编辑器列。[原生与托管证据](../diagnostics/2026-11-28-p05/p05.385-zen-centered-layout.md)。

P05.386 已登记 LAY-02/LAY-14 命令中心的响应宽度和文件搜索入口。[原生与托管证据](../diagnostics/2026-11-28-p05/p05.386-command-center.md)。

P05.387 已登记 LAY-14 工作区独立居中命令、工作区持久化及 Zen 恢复。[原生与托管证据](../diagnostics/2026-11-28-p05/p05.387-centered-layout.md)。

P05.388 已登记 LAY-14 居中分隔线、双侧手势、限位、配置档与两端复验。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.388-centered-margin-sashes.md)。

P05.389 已登记 LAY-02/LAY-17 命令中心支持的初始模式、空查询、提供程序返回及焦点。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.389-command-center-help.md)。

P05.390 已登记 LAY-02/LAY-14/LAY-17 快速访问顶部锚点、窗口改宽、提供程序和焦点。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.390-quick-access-placement.md)。

P05.391 已登记 CMD-08/09 已确认位置、同一行历史规则、前进分支及两端焦点。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.391-position-navigation-history.md)。

P05.392 已登记 LAY-02 标题栏历史按钮、窄窗、Zen、前进分支及空工作台历史重开。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.392-title-navigation-controls.md)。

P05.393 已登记 LAY-02 三区域独立按钮、侧栏镜像、窄窗和 Zen 临时可见性。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.393-title-layout-controls.md)。

P05.394 已登记 LAY-02/LAY-05 通用面板显隐时的焦点、选中项和 Zen 恢复。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.394-panel-toggle-focus.md)。

P05.395 已登记 LAY-02/LAY-05 通用面板的规范 ID、旧用户键位、命令历史和两端焦点。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.395-panel-command-alias.md)。

P05.396 已登记 LAY-02 自定义布局的规范命令、已有菜单、三区域状态与非模态焦点。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.396-customize-layout-visibility.md)。

P05.397 已登记 LAY-02 默认自定义布局直达、宽窄窗口、紧凑菜单和回焦。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.397-customize-layout-titlebar.md)。

P05.398 已登记 LAY-02 主侧栏左右选项、选中语义、镜像和原布局存储。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.398-customize-sidebar-position.md)。

P05.399 已登记 LAY-02 面板四种对齐、单选语义、短窗、键盘及原布局存储。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.399-customize-panel-alignment.md)。

P05.400 已登记 LAY-02 / LAY-14 全屏、禅模式和居中布局选项、全屏命令、键位和焦点。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.400-customize-modes.md)。

P05.401 已登记 LAY-02 / LAY-17 快速输入两个位置、实时调整、主窗提供程序、焦点和持久化。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.401-customize-quick-input-position.md)。

P05.402 已登记 LAY-02 / LAY-03 活动栏显隐、三种原位置、配置与禅模式临时状态。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.402-activity-bar-visibility.md)。

P05.403 已登记 LAY-02 / LAY-13 状态栏显隐、三种入口、禅模式和持久化。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.403-status-bar-visibility.md)。

P05.404 已登记 LAY-01 / LAY-02 菜单栏显隐、紧凑应用菜单及全屏访问。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.404-menu-bar-visibility.md)。

P05.405 已登记 LAY-02 / LAY-14 主窗布局密度、活动栏与状态栏尺寸和偏好读回。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.405-layout-density.md)。

P05.406 已登记 LAY-02 自定义布局恢复默认、偏好落盘、禅模式及顶部面板。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.406-restore-layout-defaults.md)。

P05.407 已登记 LAY-06 / LAY-14 紧凑分隔缝、拖曳方向、分隔条命中和重置。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.407-compact-shell-spacing.md)。

P05.408 已登记 LAY-14 主窗底部间距、密度和状态栏边界。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.408-bottom-gutter.md)。

P05.409 已登记 LAY-14 主窗两侧间距、活动栏占用和密度。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.409-side-gutter.md)。

P05.410 已登记 LAY-05 横向居中面板最大化范围、侧栏保持和编辑器恢复。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.410-horizontal-panel-max.md)。

P05.411 已登记 LAY-05 纵向面板停靠顺序、分隔条和布局保持。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.411-vertical-panel-docking.md)。

P05.412 已登记 LAY-05 纵向面板最大化范围、侧栏保持和编辑器恢复。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.412-vertical-panel-max.md)。

P05.413 已登记 LAY-20 / CMD-01 活动栏焦点、显隐与禅模式恢复。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.413-focus-activity-bar.md)。

P05.414 已登记 LAY-03 / LAY-04 水平活动栏随主侧栏折叠及列宽恢复。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.414-horizontal-activity-visibility.md)。

P05.415 已登记 LAY-20 / CMD-01 主侧栏焦点、默认键位和禅模式恢复。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.415-focus-primary-sidebar.md)。

P05.416 已登记 LAY-20 / CMD-01 当前面板焦点、真实诊断和禅模式恢复。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.416-focus-panel.md)。

P05.417 已登记 LAY-20 / CMD-01 次侧栏空态、搜索焦点和禅模式恢复。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.417-focus-secondary-sidebar.md)。

P05.418 已登记 LAY-20 / CMD-01 状态栏键盘焦点、条目操作与隐藏态。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.418-focus-status-bar.md)。

P05.419 已登记 LAY-20 / CMD-01 主窗双向区域焦点、空次侧栏和禅模式。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.419-main-workbench-focus-cycle.md)。

P05.420 已登记三种快速输入的 F6 与 Shift+F6 回焦及预览取消。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.420-quick-input-focus-cycle.md)。

P05.421 已登记辅助窗编辑器和状态栏之间的双向焦点与紧凑模式。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.421-auxiliary-focus-cycle.md)。

P05.422 已登记辅助窗命令面板焦点、紧凑态与选择器键位取消。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.422-auxiliary-palette-focus.md)。

P05.423 已登记三条主窗显式隐藏命令、编辑器回焦与 Zen 快照恢复。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.423-close-layout-regions.md)。

P05.424 已登记面板和次侧栏四条视图循环命令、空态、分组与原生焦点。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.424-cycle-composite-views.md)。

P05.425 已登记单个聚焦视图的位置复位、自定义键位、失焦限制及其他分组成员保留。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.425-reset-focused-view.md)。

P05.426 已登记可恢复布局中的编辑器显隐、布局和选区恢复。顶部非居中保留后续差异。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.426-editor-area-visibility.md)。

P05.427 已登记顶部非居中编辑器显隐、侧栏空间与安全恢复。[原生与托管证据](../diagnostics/2026-11-29-p05/p05.427-top-editor-area-visibility.md)。

P05.428 已登记固定标签独立行规范命令、原键位与模式守卫。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.428-separate-pinned-tabs.md)。

P05.429 已登记常规三种标签显示模式、命令列表与原键位。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.429-editor-tab-mode-commands.md)。

P05.430 已登记禅模式独立标签显示、专属命令与退出恢复。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.430-zen-editor-tab-modes.md)。

P05.431 已登记禅模式通知静默、中心与勿扰恢复。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.431-zen-notification-silence.md)。

P05.432 已登记状态栏显隐与通知中心、弹窗的实际外框锚点。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.432-notification-statusbar-anchors.md)。

P05.433 已登记主侧栏显隐规范 ID、平台键位、左右焦点与禅模式恢复。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.433-primary-sidebar-toggle.md)。

P05.434 已登记编辑器高度命令、活动分组尺寸、停靠、最大化与最小尺寸。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.434-editor-height-commands.md)。

P05.435 已登记编辑器宽度命令、活动横向分组、停靠优先级、最大化与最小尺寸。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.435-editor-width-commands.md)。

P05.436 已登记当前视图尺寸命令、原焦点、各停靠区域和编辑器双轴。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.436-current-view-size-commands.md)。

P05.437 已登记活动编辑器组焦点命令，以及主窗、辅助窗和隐藏编辑区路径。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.437-active-editor-group-focus.md)。

P05.438 已登记四向编辑器组焦点命令、共享边界和回绕。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.438-directional-editor-group-focus.md)。

P05.439 已登记首尾编辑器组焦点命令，以及窗口顺序和关闭后的回退。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.439-edge-editor-group-focus.md)。

P05.440 已登记前后编辑器组焦点命令、主窗视觉顺序及两个辅助窗的双向回绕。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.440-cycle-editor-group-focus.md)。

P05.441 已登记主窗四向新建空组、来源焦点和隐藏状态。固定版辅助窗内多组的单独对照已留作 LAY-12 后续证据。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.441-new-editor-group.md)。

P05.442 已登记编号快捷键、现存组跨窗与主窗顺序建组的实现和两端验证。辅助窗内多组以及正式配置集成按各自依赖继续。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.442-numbered-editor-group.md)。

P05.443 已登记矮编辑器组的正文视口、行号对齐、输入和保存以及两端验证。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.443-short-editor-viewport.md)。

P05.444 已登记默认单行多标签标题高 54、最小正文 16 及两端标题操作。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.444-default-tab-header.md)。

P05.445 已登记规范大纲焦点入口、首次展开、已显示的符号树、重开与无符号状态。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.445-outline-focus.md)。

P05.446 已登记大纲标题折叠和展开全部、当前根状态、焦点和冷暖空态。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.446-outline-tree-actions.md)。

P05.447 已登记大纲位置、名称和类别排序命令、菜单勾选和工作区独立恢复。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.447-outline-settings.md)。

P05.448 已登记大纲跟随光标、折叠祖先揭示、关闭后保持和工作区恢复。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.448-outline-follow-cursor.md)。

P05.449 已登记大纲树内查找键位、筛选和高亮、折叠与焦点恢复及工作区模式。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.449-outline-find.md)。

P05.450 已登记大纲方向键、Home/End、Space/Enter、行焦点与选中项，以及长树视口揭示。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.450-outline-keyboard.md)。

P05.451 已登记大纲查找输入到树的键盘交接、匹配导航和关闭后的行焦点恢复。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.451-outline-find-focus.md)。

P05.452 已登记大纲查找历史、草稿恢复、F3 重选及到结果树的键盘交接。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.452-outline-find-history.md)。

P05.453 已登记大纲树分页、视口边缘、首尾及筛选导航。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.453-outline-page-navigation.md)。

P05.454 已登记大纲树键入前缀、回绕、超时及查找结果。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.454-outline-type-navigation.md)。

P05.455 已登记大纲滚动固定祖先、分支推离、分页边界和点击揭示。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.455-outline-sticky-scroll.md)。

P05.456 已登记大纲普通行单击选择、源位置与筛选后的恢复。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.456-outline-pointer-reveal.md)。

P05.457 已登记大纲双击的完整符号选区、源编辑器焦点与实际 UTF-16 范围。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.457-outline-double-reveal.md)。

P05.458 已登记大纲默认行高、字体和四组视觉证据。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.458-outline-default-row-density.md)。

P05.459 已登记大纲层级缩进、行首折叠与六组视觉证据。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.459-outline-indent-and-toggle.md)。

P05.460 已登记大纲默认分支引导线、焦点与选中并存、悬停和筛选。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.460-outline-indent-guides.md)。

P05.461 已登记大纲默认符号类型图标、双平台字形及资产打包。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.461-outline-symbol-icons.md)。

P05.462 已登记大纲默认诊断计数、祖先标记及实际 Rust 快照。[原生与托管证据](../diagnostics/2026-11-30-p05/p05.462-outline-problems.md)。

P05.463 已登记大纲默认颜色、键盘焦点边框和切换后的选中状态。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.463-outline-row-focus.md)。

P05.464 已登记大纲常规行和固定行的两侧留白、圆角及列表底色。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.464-outline-row-surface.md)。

P05.465 已登记大纲普通行悬停、侧边留白和焦点选择优先级。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.465-outline-row-hover.md)。

P05.466 已登记大纲符号标签的名称和类型提示、点击关闭及两端实测。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.466-outline-symbol-tooltip.md)。

P05.467 已登记普通大纲标签提示的横向鼠标锚定和边缘约束。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.467-outline-tooltip-anchor.md)。

P05.468 已登记欢迎页的规范入口、独立引导选择器、重复调用和旧键位。普通编辑器标签生命周期仍待对照。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.468-welcome-route.md)。

P05.469 已登记 Welcome 与引导的同组普通标签生命周期、焦点和重启恢复。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.469-welcome-editor-tab.md)。

P05.470 已登记 Welcome 与引导的四向拆分、单资源复用及锁定组路由。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.470-welcome-group-routing.md)。

P05.471 已登记 Welcome 与引导在打开的编辑器列表中的组内行、排序与关闭。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.471-welcome-open-editors.md)。

P05.472 已登记打开的编辑器的聚焦命令、键盘焦点与跨组列表导航。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.472-open-editors-keyboard.md)。

P05.473 已登记打开的编辑器的视口翻页和源光标保全。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.473-open-editors-page-nav.md)。

P05.474 已登记打开的编辑器文件行复制相对路径。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.474-open-editors-relative-path.md)。

P05.475 已登记打开的编辑器文件行复制路径键位、菜单提示和用户重绑。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.475-open-editors-path-keys.md)。

P05.476 已登记活动编辑器路径命令、平台键位和命令面板入口。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.476-active-file-path.md)。

P05.477 已登记活动文件绝对路径组合键及列表焦点验证。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.477-active-path-chord.md)。

P05.478 已登记打开的编辑器多选、范围选择与批量路径复制。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.478-open-editors-multi-selection.md)。

P05.479 已登记打开的编辑器行菜单关闭、跨组共享文档与取消。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.479-open-editors-multi-close.md)。

P05.480 已登记打开的编辑器行菜单按组关闭及预览、固定标签和取消。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.480-open-editors-group-row-close.md)。

P05.481 已登记打开的编辑器行菜单保存已有文件、选区范围及冲突处理。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.481-open-editors-row-save.md)。

P05.482 已登记打开的编辑器未命名行保存、混合选区顺序和取消。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.482-open-editors-untitled-save.md)。

P05.483 已登记打开的编辑器列表保存快捷键和草稿顺序。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.483-open-editors-save-keys.md)。

P05.484 已登记保存命令规范标识、平台默认键位和旧配置兼容。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.484-canonical-save-command.md)。

P05.485 已登记主窗全部保存、共享文件去重及草稿最近活动顺序。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.485-save-all.md)。

P05.486 已登记组内全部保存、跨组选区和草稿取消。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.486-group-save-all.md)。

P05.487 已登记保存所有文件、共享去重和草稿保留。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.487-save-files.md)。

P05.488 已登记另存为规范标识、旧绑定及副本字节。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.488-canonical-save-as.md)。

P05.489 已登记打开的编辑器多选另存为、列表顺序与取消。[原生与托管证据](../diagnostics/2026-12-01-p05/p05.489-open-editors-save-as.md)。

## 验收账本

每项以 docs/03 status + feature_list evidence + diagnostic report 为准。每个矩阵行最终需列：实现、测试、正常/边界/失败/取消/恢复、各平台结果、截图/diff、剩余差异；普通进度不请求批准，遇到只能由用户决策的外部阻塞再说明。

最新逐行记录见 [P05 / #28 验收账本](../diagnostics/2026-12-07-p05/p05-stage-exit.md)。阶段状态以 docs/03 为准。
