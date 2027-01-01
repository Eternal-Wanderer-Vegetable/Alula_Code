/// Alula Code — 应用入口。
///
/// 工作台实现已按 docs/09 拆分到 lib/workbench/：
/// - workbench_page.dart  页面与编辑闭环逻辑
/// - layout_model.dart    分割树布局模型（纯模型）
/// - layout_controller.dart 布局状态
/// - layout_grid.dart     分割树渲染
/// - title_bar / activity_bar / status_bar.dart 区域组件
library;

import 'dart:convert';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:alula_app/workbench/desktop_window.dart';

import 'bridge/alula_core.dart';
import 'workbench/auxiliary_window.dart';
import 'workbench/terminal_window_process.dart';
import 'workbench/bundled_grammars.dart';
import 'editor/find_replace_history.dart';
import 'editor/paste_as.dart';
import 'workbench/command_history_store.dart';
import 'workbench/find_history_store.dart';
import 'workbench/notifications.dart';
import 'workbench/layout_store.dart';
import 'workbench/keybindings.dart';
import 'workbench/offline_resource_probe.dart';
import 'workbench/recent_history_store.dart';
import 'workbench/session_store.dart';
import 'workbench/user_data_profile.dart';
import 'workbench/user_data_profile_store.dart';
import 'workbench/window_user_data_profiles.dart';
import 'workbench/window_chrome_configuration.dart';
import 'workbench/window_open_routing.dart';
import 'workbench/workbench_page.dart';
import 'workbench/workspace_trust.dart';
import 'workbench/workbench_colors.dart';
import 'workbench/workspace_file.dart';
import 'theme/workbench_typography.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (args.length == 1 && args.single == terminalWindowProcessFlag) {
    await runTerminalWindowProcess();
    return;
  }
  if (args case ['--bundled-grammar-probe', final scope, final reportPath]) {
    try {
      final catalog = await BundledGrammarCatalog.read();
      final report = await catalog.probe(scope);
      await File(reportPath).writeAsString(jsonEncode(report), flush: true);
      exit(0);
    } on Object catch (error) {
      stderr.writeln('Bundled grammar probe failed: $error');
      exit(1);
    }
  }
  if (args case ['--offline-resource-probe', final home, final evidence]) {
    try {
      await windowManager.ensureInitialized();
      await windowManager.waitUntilReadyToShow(
        const WindowOptions(size: Size(1160, 780), title: 'Alula Code'),
        () async {
          await windowManager.show();
          await windowManager.focus();
        },
      );
      await runOfflineResourceProbe(
        Directory(home),
        Directory(evidence),
        (sample, profiles) {
          final state = '${profiles.current.location}/${sample.uri.pathSegments.last}';
          return AlulaApp(
            autoFolder: sample.parent.path,
            startupFile: sample.path,
            sessionStore: SessionStore(path: '$state.session.json'),
            layoutStore: LayoutStore(path: '$state.layout.json'),
            keybindingsStore: KeybindingsStore(profile: profiles.current),
            windowProfiles: profiles,
            recentHistoryPath: '$state.recent.json',
          );
        },
      );
      exit(0);
    } on Object catch (error, stack) {
      stderr.writeln('Offline resource probe failed: $error\n$stack');
      exit(1);
    }
  }
  // desktop_multi_window 新引擎重跑 main：按载荷分流到辅助编辑器窗口
  // （LAY-12a）。主引擎定义不可用时按主窗继续。
  WindowController? controller;
  try {
    controller = await WindowController.fromCurrentEngine();
  } on Object {
    // 主窗/测试环境可能没有多窗口插件。
  }
  if (controller != null) {
    final payload = AuxiliaryWindowPayload.fromArguments(controller.arguments);
    if (payload.isAuxiliary) {
      // 辅助窗绑定失败时不能再启动一个主工作台。
      await runAlulaAuxiliaryEngine(payload.toArguments());
      return;
    }
  }
  // 真实入口读取 native/custom chrome，再初始化原生窗口样式。
  // widget 测试直接 pump AlulaApp，不触碰窗口插件通道。
  await windowManager.ensureInitialized();
  final launch = _WindowLaunch.fromEnvironment();
  final session = SessionStore(path: launch?.sessionPath);
  final autoLsp = args.contains('--lsp-auto');
  final autoFolder = launch?.folder ?? (autoLsp ? _demoFolder() : null);
  final workspace = switch (session.prepareStartup()) {
    {'workspaceFile': final String path} =>
      workspaceProfileKey(path, workspaceFile: true),
    {'workspaceFolders': List _} => null,
    {'workspace': final String path} =>
      workspaceProfileKey(path, workspaceFile: false),
    _ when autoFolder != null => workspaceProfileKey(
        autoFolder,
        workspaceFile: isWorkspaceFilePath(autoFolder) &&
            !Directory(autoFolder).existsSync(),
      ),
    _ => null,
  };
  final windowProfiles = await WindowUserDataProfiles.load(
    UserDataProfileStore(UserDataProfile.currentDefault()),
    session.resolvePath(),
    workspace: workspace,
  );
  final keybindingsStore = KeybindingsStore(profile: windowProfiles.current);
  final windowChrome = WindowChromeConfiguration.fromArguments(
    [...args, if (launch?.chromeArgument case final argument?) argument],
    targetPlatform: defaultTargetPlatform,
    userSettingsPath: keybindingsStore.userSettingsPath,
    defaultSettingsPath: windowProfiles.store.defaultProfile.settingsPath,
  );
  // 拦截系统关闭请求，让工作台先完成 LSP shutdown/exit，再销毁窗口。
  await windowManager.setPreventClose(true);
  final options = WindowOptions(
    title: 'Alula Code',
    minimumSize: const Size(640, 400),
    titleBarStyle:
        windowChrome.isCustom ? TitleBarStyle.hidden : TitleBarStyle.normal,
    windowButtonVisibility: true,
  );
  await windowManager.waitUntilReadyToShow(options, () async {
    await windowManager.show();
    await windowManager.focus();
  });
  runApp(AlulaApp(
    autoLsp: autoLsp,
    autoFolder: autoFolder,
    startupFile: launch?.file,
    additionalStartupFiles: launch?.additionalFiles ?? const [],
    useDesktopStartupEditor: !autoLsp,
    keybindingsStore: keybindingsStore,
    windowChromeConfiguration: windowChrome,
    windowControls: true,
    sessionStore: session,
    windowProfiles: windowProfiles,
    layoutStore: launch == null
        ? null
        : LayoutStore(path: '${launch.sessionPath}.layout'),
    recentHistoryPath: '${SessionStore().resolvePath()}.recent-history',
    workspaceWindowLauncher: (entry, {additionalFiles}) => _WindowLaunch.start(
      entry,
      windowChrome.argumentOverride,
      additionalFiles,
      profileId: windowProfiles.current.id,
    ),
    profileWindowLauncher: (profileId) => _WindowLaunch.start(
      null,
      windowChrome.argumentOverride,
      null,
      profileId: profileId,
    ),
    temporaryProfileWindowLauncher: () => _WindowLaunch.start(
      null,
      windowChrome.argumentOverride,
      null,
      temporaryProfile: true,
    ),
    restartWorkbenchWindow: () => _WindowLaunch.restart(args, launch),
  ));
}

/// A normal workbench process, with its own editor and layout journals.
class _WindowLaunch {
  const _WindowLaunch(this.sessionPath,
      {this.folder,
      this.file,
      this.additionalFiles = const [],
      this.chromeArgument});

  static const _environmentKey = 'ALULA_WORKBENCH_WINDOW_OPEN';
  final String? folder;
  final String? file;
  final List<String> additionalFiles;
  final String sessionPath;
  final String? chromeArgument;

  static _WindowLaunch? fromEnvironment() {
    final raw = Platform.environment[_environmentKey];
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded case {'session': final String session}) {
        final path = decoded['path'];
        final chrome = decoded['chrome'];
        final extra = decoded['additionalFiles'];
        return _WindowLaunch(
          session,
          folder: decoded['kind'] == RecentHistoryKind.workspace.name &&
                  path is String
              ? path
              : null,
          file: decoded['kind'] == RecentHistoryKind.file.name && path is String
              ? path
              : null,
          additionalFiles:
              extra is List ? extra.whereType<String>().toList() : const [],
          chromeArgument: chrome is String ? chrome : null,
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  static Future<void> start(
    RecentHistoryEntry? entry,
    String? chromeArgument,
    List<String>? additionalFiles, {
    String profileId = UserDataProfile.defaultId,
    bool temporaryProfile = false,
  }) async {
    final data = File(SessionStore().resolvePath()).parent;
    final windows = Directory('${data.path}/windows')
      ..createSync(recursive: true);
    final directory = windows.createTempSync('workbench-');
    final sessionPath = '${directory.path}/session.json';
    final selection = WindowUserDataProfiles.selectionFile(sessionPath);
    final profiles =
        UserDataProfileStore(UserDataProfile.defaultProfile(data.path));
    try {
      final initialProfileId = temporaryProfile
          ? (await profiles.createTemporary(sessionPath)).id
          : profileId;
      if (!temporaryProfile) {
        await profiles.reserveTemporaryWindow(initialProfileId, sessionPath);
      }
      if (initialProfileId != UserDataProfile.defaultId) {
        await selection.writeAsString(initialProfileId, flush: true);
      }
      await Process.start(
        Platform.resolvedExecutable,
        [if (chromeArgument != null) chromeArgument],
        environment: {
          _environmentKey: jsonEncode({
            if (entry != null) ...{
              'path': entry.path,
              'kind': entry.kind.name,
            },
            if (additionalFiles != null) 'additionalFiles': additionalFiles,
            'session': sessionPath,
          }),
        },
        mode: ProcessStartMode.detached,
      );
    } on Exception {
      try {
        await profiles.releaseTemporaryWindows(sessionPath);
        if (await selection.exists()) await selection.delete();
        await directory.delete();
      } on Exception catch (error) {
        stderr.writeln('无法清理未启动的窗口：$error');
      }
      rethrow;
    }
  }

  static Future<void> restart(List<String> args, _WindowLaunch? launch) async {
    await Process.start(
      Platform.resolvedExecutable,
      args,
      environment: launch == null
          ? null
          : {
              _environmentKey: jsonEncode({'session': launch.sessionPath})
            },
      mode: ProcessStartMode.detached,
    );
  }
}

/// 演示模式（--lsp-auto）自动打开的 fixture 工程（跨平台探测）。
String? _demoFolder() {
  final rel = Directory('${Directory.current.path}/test/fixtures/rust-mini');
  if (rel.existsSync()) return rel.path;
  return null;
}

class AlulaApp extends StatefulWidget {
  const AlulaApp({
    super.key,
    this.autoLsp = false,
    this.autoFolder,
    this.startupFile,
    this.additionalStartupFiles = const [],
    this.recentHistoryPath,
    this.workspaceWindowLauncher,
    this.profileWindowLauncher,
    this.temporaryProfileWindowLauncher,
    this.restartWorkbenchWindow,
    this.useDesktopStartupEditor = false,
    this.layoutStore,
    this.sessionStore,
    this.keybindingsStore,
    this.windowProfiles,
    this.windowChromeConfiguration,
    this.windowControls = false,
    this.definitionRequest,
    this.referencesRequest,
    this.savedCompareFileStat,
    this.pasteAsConfiguration,
    this.findReplaceHistoryConfiguration =
        const FindReplaceHistoryConfiguration(),
    this.findReplaceHistoryStore,
    this.commandHistoryStore,
    this.notificationCenter,
    this.workspaceTrustStore,
  });

  /// 当可信工作区打开 Rust 文档时按需启动语言服务。
  final bool autoLsp;
  final WorkspaceTrustStore? workspaceTrustStore;

  /// 随 autoLsp 一起自动打开的文件夹。
  final String? autoFolder;
  final String? startupFile;
  final List<String> additionalStartupFiles;
  final String? recentHistoryPath;
  final WorkbenchWindowLauncher? workspaceWindowLauncher;
  final Future<void> Function(String profileId)? profileWindowLauncher;
  final Future<void> Function()? temporaryProfileWindowLauncher;
  final Future<void> Function()? restartWorkbenchWindow;

  /// Apply the desktop startup preference when there are no restored editors.
  final bool useDesktopStartupEditor;

  /// 布局持久化注入点（测试用临时路径；默认真实用户目录）。
  final LayoutStore? layoutStore;

  /// 会话 journal 注入点（测试用临时路径；默认真实用户目录）。
  final SessionStore? sessionStore;

  /// 键位覆盖文件注入点（测试用临时路径；默认真实用户目录）。
  final KeybindingsStore? keybindingsStore;
  final WindowUserDataProfiles? windowProfiles;

  /// Launch-time native/custom title bar selection; injectable by tests.
  final WindowChromeConfiguration? windowChromeConfiguration;

  /// 启用窗口状态监听、拖动区域与适用平台的窗口控制。
  /// 默认关闭：widget 测试环境没有原生窗口通道；真实入口显式开启。
  final bool windowControls;

  /// Optional provider override used by deterministic navigation fixtures.
  final Future<DefinitionResult?> Function(
    int documentId,
    int offsetUtf16,
    int version,
  )? definitionRequest;
  final ReferencesRequest? referencesRequest;

  /// Optional file-stat provider for deterministic saved-compare fixtures.
  final Future<FileStat> Function(String path)? savedCompareFileStat;

  /// Editor Paste As settings forwarded to the workbench.
  final PasteAsConfiguration? pasteAsConfiguration;

  /// Find/replace history options are hydrated by the settings store in P07.
  final FindReplaceHistoryConfiguration findReplaceHistoryConfiguration;

  /// Optional per-workspace history store (tests can use a temporary folder).
  final FindReplaceHistoryStore? findReplaceHistoryStore;

  /// Optional command-palette MRU journal (tests can use a temporary path).
  final CommandHistoryStore? commandHistoryStore;

  /// Optional notification center injection (tests seed notifications).
  final NotificationCenter? notificationCenter;

  @override
  State<AlulaApp> createState() => _AlulaAppState();
}

class _AlulaAppState extends State<AlulaApp> {
  var _colors = WorkbenchColors.forTheme(null);

  void _updateWorkbenchColors(WorkbenchColors colors) {
    if (colors.samePalette(_colors)) return;
    setState(() => _colors = colors);
  }

  @override
  Widget build(BuildContext context) {
    final windowChrome = widget.windowChromeConfiguration ??
        WindowChromeConfiguration.forPlatform(defaultTargetPlatform);
    return MaterialApp(
      title: 'Alula Code',
      themeAnimationDuration: Duration.zero,
      theme: withWorkbenchTypography(ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF14161A),
        extensions: [_colors],
        menuTheme: MenuThemeData(style: _colors.popupStyle(const MenuStyle())),
        menuButtonTheme: MenuButtonThemeData(
          style: _colors.popupItemStyle(const ButtonStyle()),
        ),
        popupMenuTheme: PopupMenuThemeData(
          color: _colors['menu.background'],
          textStyle: TextStyle(color: _colors['menu.foreground']),
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.all(Radius.circular(4)),
            side: _colors.borderSide('menu.border'),
          ),
        ),
      )),
      home: WindowChromeConfigurationScope(
        configuration: windowChrome,
        child: WorkbenchPage(
          autoLsp: widget.autoLsp,
          workspaceTrustStore: widget.workspaceTrustStore,
          autoFolder: widget.autoFolder,
          startupFile: widget.startupFile,
          additionalStartupFiles: widget.additionalStartupFiles,
          recentHistoryPath: widget.recentHistoryPath,
          workspaceWindowLauncher: widget.workspaceWindowLauncher,
          profileWindowLauncher: widget.profileWindowLauncher,
          temporaryProfileWindowLauncher: widget.temporaryProfileWindowLauncher,
          restartWorkbenchWindow: widget.restartWorkbenchWindow,
          useDesktopStartupEditor: widget.useDesktopStartupEditor,
          layoutStore: widget.layoutStore,
          sessionStore: widget.sessionStore,
          keybindingsStore: widget.keybindingsStore,
          windowProfiles: widget.windowProfiles,
          windowControls: widget.windowControls,
          definitionRequest: widget.definitionRequest,
          referencesRequest: widget.referencesRequest,
          savedCompareFileStat: widget.savedCompareFileStat,
          pasteAsConfiguration: widget.pasteAsConfiguration,
          findReplaceHistoryConfiguration:
              widget.findReplaceHistoryConfiguration,
          findReplaceHistoryStore: widget.findReplaceHistoryStore,
          commandHistoryStore: widget.commandHistoryStore,
          notifications: widget.notificationCenter,
          onWorkbenchColorsChanged: _updateWorkbenchColors,
        ),
      ),
    );
  }
}
