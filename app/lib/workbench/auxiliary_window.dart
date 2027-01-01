/// 浮动辅助窗口（LAY-12a）。
///
/// desktop_multi_window 为新窗口再跑一次 main()：入口按
/// `WindowController.fromCurrentEngine()` 的载荷分流到本文件的精简编辑器。
/// 原生窗口拥有各自的 Flutter 视图。Rust 文档以同一进程内的文档 ID
/// 保留，主工作台维护文件元数据和撤销历史。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show SemanticsRole;

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';
import 'package:alula_app/workbench/desktop_window.dart';

import '../bridge/alula_core.dart';
import '../editor/rust_text_input_field.dart';
import '../editor/rust_text_input_window.dart';
import '../workspace/workspace_watcher.dart';
import 'auxiliary_focus_context.dart';
import 'auxiliary_tab_drop_target.dart';
import 'auxiliary_window_transfer.dart';
import 'commands.dart';
import 'context_keys.dart';
import 'editor_drop_overlay.dart';
import 'editor_presentation.dart';
import 'editor_tab_close_action.dart';
import 'editor_tab_file_icon.dart';
import 'chord_sequence_progress.dart';
import 'composition_shortcut_guard.dart';
import 'desktop_keyboard_layout.dart';
import 'keybindings.dart';
import 'locked_scroll_hold_input.dart';
import 'locked_scroll_motion.dart';
import 'quick_input.dart';
import 'status_bar.dart';
import 'system_wide_keybindings.dart';
import 'window_caption_button.dart';
import 'window_chrome_configuration.dart';
import 'workbench_colors.dart';
import '../theme/workbench_typography.dart';

const auxiliaryWorkbenchThemeMethod = 'alula_auxiliary_workbench_theme_v1';
const auxiliaryLockedScrollingMethod = 'alula_locked_scrolling_v1';
const auxiliaryLockedScrollHoldMethod = 'alula_locked_scroll_hold_v1';
const auxiliaryKeybindingsResourceChangedMethod =
    'alula_auxiliary_keybindings_resource_changed_v1';

/// 辅助窗口启动载荷。businessId 标记区分辅助引擎与主引擎。
class AuxiliaryWindowPayload {
  const AuxiliaryWindowPayload({
    required this.isAuxiliary,
    this.terminalToken,
    this.terminalCompact = false,
    this.path,
    this.mainWindowId,
    this.themeId,
    this.themeOverrides = const {},
    this.fileIconThemeId = defaultFileIconThemeId,
    this.documentId,
    this.sharedDocument = false,
    this.selection,
    this.name = '未命名',
    this.text = '',
    this.dirty = false,
  });

  static const businessId = 'alula-auxiliary-editor';

  final bool isAuxiliary;
  final String? terminalToken;
  final bool terminalCompact;
  final String? path;
  final String? mainWindowId;
  final String? themeId;
  final Map<String, int?> themeOverrides;
  final String? fileIconThemeId;

  /// Process-wide Rust document ID.
  final int? documentId;
  final bool sharedDocument;
  final TextSelection? selection;
  final String name;
  final String text;
  final bool dirty;

  factory AuxiliaryWindowPayload.mainWindow() =>
      const AuxiliaryWindowPayload(isAuxiliary: false);

  factory AuxiliaryWindowPayload.forDocument({
    String? path,
    String? mainWindowId,
    String? themeId,
    Map<String, int?> themeOverrides = const {},
    String? fileIconThemeId = defaultFileIconThemeId,
    int? documentId,
    bool sharedDocument = false,
    TextSelection? selection,
    required String name,
    required String text,
    required bool dirty,
  }) {
    return AuxiliaryWindowPayload(
      isAuxiliary: true,
      path: path,
      mainWindowId: mainWindowId,
      themeId: themeId,
      themeOverrides: themeOverrides,
      fileIconThemeId: fileIconThemeId,
      documentId: documentId,
      sharedDocument: sharedDocument,
      selection: selection,
      name: name,
      text: text,
      dirty: dirty,
    );
  }

  factory AuxiliaryWindowPayload.fromArguments(String arguments) {
    if (arguments.isEmpty) {
      return AuxiliaryWindowPayload.mainWindow();
    }
    try {
      final map = jsonDecode(arguments) as Map<dynamic, dynamic>;
      if (map['businessId'] != businessId) {
        return AuxiliaryWindowPayload.mainWindow();
      }
      final pathValue = map['path'] as String?;
      final mainWindowIdValue = map['mainWindowId'] as String?;
      final documentId = map['documentId'];
      final base = map['selectionBase'];
      final extent = map['selectionExtent'];
      return AuxiliaryWindowPayload(
        isAuxiliary: true,
        terminalToken: map['terminalToken'] is String ? map['terminalToken'] as String : null,
        terminalCompact: map['terminalCompact'] == true,
        path: pathValue == null || pathValue.isEmpty ? null : pathValue,
        mainWindowId: mainWindowIdValue == null || mainWindowIdValue.isEmpty
            ? null
            : mainWindowIdValue,
        themeId: map['themeId'] is String ? map['themeId'] as String : null,
        themeOverrides: WorkbenchColors.decodeWindowOverrides(map['themeOverrides']),
        fileIconThemeId: _decodeFileIconThemeId(map, defaultFileIconThemeId),
        documentId: documentId is int && documentId > 0 ? documentId : null,
        sharedDocument: map['sharedDocument'] == true,
        selection: base is int && extent is int && base >= 0 && extent >= 0
            ? TextSelection(baseOffset: base, extentOffset: extent)
            : null,
        name: map['name'] as String? ?? '未命名',
        text: map['text'] as String? ?? '',
        dirty: map['dirty'] == true,
      );
    } on Object {
      return AuxiliaryWindowPayload.mainWindow();
    }
  }

  Map<String, Object?> toMap() => {
        'businessId': businessId,
        if (terminalToken != null) 'terminalToken': terminalToken,
        if (terminalCompact) 'terminalCompact': true,
        'path': path ?? '',
        'mainWindowId': mainWindowId ?? '',
        if (themeId != null) 'themeId': themeId,
        if (themeOverrides.isNotEmpty) 'themeOverrides': themeOverrides,
        'fileIconThemeId': fileIconThemeId,
        if (documentId != null) 'documentId': documentId,
        if (sharedDocument) 'sharedDocument': true,
        if (selection != null) 'selectionBase': selection!.baseOffset,
        if (selection != null) 'selectionExtent': selection!.extentOffset,
        'name': name,
        'text': text,
        'dirty': dirty,
      };

  String toArguments() => jsonEncode(toMap());
}

// An explicit null disables icons. Older windows may omit the field.
String? _decodeFileIconThemeId(Map<Object?, Object?> map, String? fallback) {
  return switch (map) {
    {'fileIconThemeId': final String id} => id,
    {'fileIconThemeId': null} => null,
    _ => fallback,
  };
}

/// Wait for the new engine to retain the document before releasing its source.
Future<WindowController?> openSharedAuxiliaryEditorWindow(
    AuxiliaryWindowPayload payload) async {
  final windows = await WindowController.getAll();
  if (windows.length >= maxAuxiliaryFocusWindows + 1) return null;
  final controller = await WindowController.create(
    WindowConfiguration(arguments: payload.toArguments()),
  );
  await controller.show();
  for (var attempt = 0; attempt < 30; attempt++) {
    try {
      final ready = await controller
          .invokeMethod<bool>(auxiliaryViewReadyMethod, payload.documentId)
          .timeout(const Duration(milliseconds: 150));
      if (ready == true) return controller;
    } on Object {
      // The engine can be running before it installs its document handler.
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return null;
}

/// 辅助窗口引擎入口：按载荷渲染精简编辑器页。
Future<void> runAlulaAuxiliaryEngine(String arguments) async {
  final payload = AuxiliaryWindowPayload.fromArguments(arguments);
  final chrome = WindowChromeConfiguration.forPlatform(defaultTargetPlatform);
  await windowManager.ensureInitialized();
  final options = WindowOptions(
    title: payload.name,
    minimumSize: const Size(420, 320),
    titleBarStyle:
        chrome.usesCustomWindowControls ? TitleBarStyle.hidden : null,
  );
  await windowManager.waitUntilReadyToShow(options, () async {
    await windowManager.show();
    await windowManager.focus();
  });
  runApp(AuxiliaryEditorApp(payload: payload, windowChrome: chrome));
}

/// 辅助编辑器页，每个标签持有共享 Rust 文档的独立视图。
class AuxiliaryEditorApp extends StatefulWidget {
  const AuxiliaryEditorApp(
      {super.key, required this.payload, this.windowChrome});

  final AuxiliaryWindowPayload payload;
  final WindowChromeConfiguration? windowChrome;

  @override
  State<AuxiliaryEditorApp> createState() => _AuxiliaryEditorAppState();
}

class _AuxiliaryEditorTab {
  _AuxiliaryEditorTab({
    required this.payload,
    required this.document,
    required this.input,
    required this.focus,
  }) : dirty = payload.dirty || document.isDirty;

  final AuxiliaryWindowPayload payload;
  String? get path => _path ?? payload.path;
  String get name => _name ?? payload.name;
  String? _path;
  String? _name;
  final AlulaDoc document;
  RustTextInputWindow input;

  bool refreshMetadata(Map value) {
    final path = value['path'];
    final name = value['name'];
    if (path is! String ||
        path.isEmpty ||
        name is! String ||
        (path == this.path && name == this.name)) {
      return false;
    }
    _path = path;
    _name = name;
    return true;
  }

  final FocusNode focus;
  final scroll = ScrollController();
  final inputKey = GlobalKey<RustTextInputFieldState>();
  bool dirty;

  bool get idle => !input.hasComposition && input.pendingCount == 0;
  bool get ready => idle && input.version == document.version;

  void dispose() {
    focus.dispose();
    scroll.dispose();
    document.close();
  }
}

class _AuxiliaryEditorGroup {
  _AuxiliaryEditorGroup(this.id);

  final int id;
  final tabs = <_AuxiliaryEditorTab>[];
  _AuxiliaryEditorTab? active;

  void add(_AuxiliaryEditorTab tab, {int? index}) {
    tabs.insert(index ?? tabs.length, tab);
    active = tab;
  }

  void remove(_AuxiliaryEditorTab tab) {
    final index = tabs.indexOf(tab);
    if (index < 0) return;
    tabs.removeAt(index);
    if (identical(active, tab)) {
      active = tabs.isEmpty ? null : tabs[index.clamp(0, tabs.length - 1)];
    }
  }
}

class _PreparedAuxiliaryDocumentTransfer {
  const _PreparedAuxiliaryDocumentTransfer({
    required this.requestId,
    required this.payload,
    required this.document,
    required this.inputWindow,
    required this.previousDocument,
  });

  final String requestId;
  final AuxiliaryWindowPayload payload;
  final AlulaDoc document;
  final RustTextInputWindow inputWindow;
  final Map<String, Object?> previousDocument;
}

typedef _AuxiliaryScrollView = ({
  AlulaDoc document,
  ScrollPosition vertical,
  ScrollPosition? horizontal,
});

class _AuxiliaryEditorAppState extends State<AuxiliaryEditorApp>
    with WindowListener {
  static const _focusStatusBarCommand = 'workbench.action.focusStatusBar';
  static const _toggleCompactCommand =
      'workbench.action.toggleCompactAuxiliaryWindow';
  static const _enableCompactCommand =
      'workbench.action.enableCompactAuxiliaryWindow';
  static const _disableCompactCommand =
      'workbench.action.disableCompactAuxiliaryWindow';
  static const _toggleLockedScrollingCommand =
      'workbench.action.toggleLockedScrolling';
  static const _holdLockedScrollingCommand =
      'workbench.action.holdLockedScrolling';

  static const _maxGroups = 8;
  static const _maxTabs = 64;

  final _groups = <_AuxiliaryEditorGroup>[_AuxiliaryEditorGroup(0)];
  int _nextGroupId = 1;
  late _AuxiliaryEditorGroup _activeGroup = _groups.first;
  _AuxiliaryEditorTab? get _activeTab => _activeGroup.active;
  AlulaDoc? get _doc => _activeTab?.document;
  RustTextInputWindow? get _inputWindow => _activeTab?.input;

  Iterable<_AuxiliaryEditorTab> get _tabs =>
      _groups.expand((group) => group.tabs);
  bool _closing = false;
  bool _closingNativeWindow = false;
  int _closeReturnSequence = 0;
  List<({int id, int version})>? _closeReturnVersions;
  bool? _alwaysOnTop;
  bool _changingAlwaysOnTop = false;
  bool _compactMode = false;
  bool _maximized = false;
  late final CommandService _compactCommands;
  String? _windowStateError;
  ScrollController? get _scrollController => _activeTab?.scroll;
  GlobalKey<RustTextInputFieldState>? get _editorInputKey =>
      _activeTab?.inputKey;
  final _statusBarFocus = FocusNode(debugLabel: 'auxiliary status bar');
  final _caretPosition = ValueNotifier<({int line, int column})>(
    (line: 1, column: 1),
  );
  final _emptyEditorFocus = FocusNode(debugLabel: 'empty auxiliary editor');
  FocusNode get _editorFocus => _activeTab?.focus ?? _emptyEditorFocus;
  KeybindingSet? _holdKeybindings;
  Map<int, ({String label, KeybindingBinding binding})> _systemWideBindings =
      {};
  final _warnedSystemWideConditions = <int>{};
  WorkspaceWatcher? _keybindingsWatcher;
  Timer? _keybindingsReloadTimer;
  int _keybindingsReloadGeneration = 0;
  String? _holdKeybindingsPath;
  String? _appliedKeybindingsText;
  DesktopKeyboardLayout? _desktopKeyboardLayout;
  late final _defaultGroupFocusBindings = KeybindingSet.load();
  final _auxiliaryChord = ChordSequenceProgress();
  late final _auxiliaryHoldInput = LockedScrollHoldInput(
    (held) => unawaited(_sendAuxiliaryHoldState(held)),
  );
  int _auxiliaryHoldSequence = 0;
  WindowController? _windowController;
  WindowController? _mainWindowController;
  late WorkbenchColors _colors = WorkbenchColors.fromWindow(
    widget.payload.themeId,
    widget.payload.themeOverrides,
  );
  late String? _fileIconThemeId = widget.payload.fileIconThemeId;
  int _latestWorkbenchThemeRevision = -1;
  Future<void> _focusEventQueue = Future<void>.value();
  int _focusEventSequence = 0;
  int _nativeFocusGeneration = 0;
  int _latestGlobalFocusRevision = -1;
  int _boundsReportSequence = 0;
  bool? _nativeWindowFocused;
  bool _focusContextConnected = false;
  int _latestLockedScrollingRevision = -1;
  bool _lockedScrolling = false;
  _AuxiliaryScrollView? _lockedScrollView;
  LockedScrollDelta? _lockedScrollOrigin;
  int? _minimumLockedScrollAnchor;
  int? _capturedLockedScrollAnchor;
  LockedScrollMotion? _latestOwnerScrollMotion;
  int _appliedScrollMotionSequence = -1;
  int _localScrollMotionSequence = 0;
  bool _lockedScrollViewScheduled = false;
  bool _applyingLockedScrollMotion = false;
  late final _scrollMotionRelay =
      LockedScrollMotionRelay(_sendAuxiliaryScrollMotion);
  bool _boundsReportRunning = false;
  bool _boundsReportRequested = false;
  String? _lastCommittedTransferId;
  _PreparedAuxiliaryDocumentTransfer? _pendingTransfer;
  int _tabDragSequence = 0;
  _AuxiliaryTabDrag? _tabDrag;

  Future<void> _documentEventQueue = Future<void>.value();
  bool _sendingView = false;
  bool get _returningTab => _sendingView || _tabDrag?.snapshot != null;
  bool get _acceptingView =>
      mounted && !_closing && !_returningTab && _pendingTransfer == null;

  @override
  void initState() {
    super.initState();
    _compactCommands = CommandService()
      ..register(Command(
        id: _toggleCompactCommand,
        title: '切换窗口紧凑模式',
        category: '查看',
        run: () async => _setCompactMode(!_compactMode),
      ))
      ..register(Command(
        id: _enableCompactCommand,
        title: '启用紧凑模式',
        category: '查看',
        run: () async => _setCompactMode(true),
      ))
      ..register(Command(
        id: _disableCompactCommand,
        title: '退出紧凑模式',
        category: '查看',
        run: () async => _setCompactMode(false),
      ))
      ..register(Command(
        id: _toggleLockedScrollingCommand,
        title: '切换锁定滚动',
        category: '查看',
        run: () => _requestLockedScrolling(toggle: true),
      ))
      ..register(Command(
        id: _focusStatusBarCommand,
        title: '将焦点移到状态栏',
        category: '查看',
        run: () async {
          if (!_closing &&
              _pendingTransfer == null &&
              !_returningTab &&
              _hasVisibleStatusBar) {
            _statusBarFocus.requestFocus();
          }
        },
      ))
      ..register(Command(
        id: focusActiveEditorGroupCommandId,
        title: '将焦点移到活动编辑器组',
        category: '查看',
        run: () async => _focusAuxiliaryEditor(),
      ))
      ..register(Command(
        id: focusNextPartCommandId,
        title: '将焦点移到下一区域',
        category: '查看',
        shortcut: 'F6',
        run: () async => _cycleAuxiliaryFocus(),
        runWithArguments: (origin) async =>
            _cycleAuxiliaryFocus(fromEditor: origin is bool ? origin : null),
      ))
      ..register(Command(
        id: focusPreviousPartCommandId,
        title: '将焦点移到上一区域',
        category: '查看',
        shortcut: 'Shift+F6',
        run: () async => _cycleAuxiliaryFocus(),
        runWithArguments: (origin) async =>
            _cycleAuxiliaryFocus(fromEditor: origin is bool ? origin : null),
      ));
    for (final MapEntry(:key, :value) in editorGroupEndTitles.entries) {
      _compactCommands.register(Command(
        id: key,
        title: value,
        category: '查看',
        run: () =>
            _focusEditorGroupEnd(last: key == focusLastEditorGroupCommandId),
      ));
    }
    for (final MapEntry(:key, :value) in editorGroupCycleTitles.entries) {
      _compactCommands.register(Command(
        id: key,
        title: value,
        category: '查看',
        run: () => _requestEditorGroupFocus(
          auxiliaryEditorGroupCycleMethod,
          {'forward': key == focusNextEditorGroupCommandId},
        ),
      ));
    }
    for (final MapEntry(:key, :value) in numberedEditorGroupCommands.entries) {
      _compactCommands.register(Command(
        id: key,
        title: value.title,
        category: '查看',
        run: () => _focusNumberedEditorGroup(value.ordinal),
      ));
    }
    for (final MapEntry(:key, :value)
        in directionalEditorGroupFocusTitles.entries) {
      _compactCommands.register(Command(
        id: key,
        title: value,
        category: '查看',
        run: () async => _focusAuxiliaryEditor(),
      ));
    }
    windowManager.addListener(this);
    FocusManager.instance.addListener(_onAuxiliaryShortcutFocusChanged);
    unawaited(_preventNativeClose());
    unawaited(_connectFocusContext());
    _loadAlwaysOnTop();
    _openDocument();
  }

  @override
  void dispose() {
    _keybindingsReloadGeneration++;
    _keybindingsReloadTimer?.cancel();
    unawaited(_keybindingsWatcher?.stop());
    _keybindingsWatcher = null;
    _desktopKeyboardLayout?.dispose();
    windowManager.removeListener(this);
    _tabDrag?.deadline?.cancel();
    _tabDrag = null;
    FocusManager.instance.removeListener(_onAuxiliaryShortcutFocusChanged);
    _releaseAuxiliaryLockedScrollHold();
    _auxiliaryChord.dispose();
    _detachLockedScrollView();
    _releaseDocuments();
    final windowController = _windowController;
    if (windowController != null) {
      unawaited(windowController
          .setWindowMethodHandler(null)
          .catchError((Object _) {}));
    }
    _emptyEditorFocus.dispose();
    _statusBarFocus.dispose();
    _caretPosition.dispose();
    _compactCommands.dispose();
    super.dispose();
  }

  Future<void> _preventNativeClose() async {
    try {
      await windowManager.setPreventClose(true);
    } on Object {
      // The widget can be mounted without a native desktop window.
    }
  }

  String _focusGroupIdentity(String windowId) => _activeGroup.id == 0
      ? '$windowId:editor'
      : '$windowId:editor:${_activeGroup.id}';

  void _acceptGlobalFocusSnapshot(Object? value) {
    final snapshot = AuxiliaryFocusContextSnapshot.tryParse(value);
    if (snapshot == null || snapshot.revision <= _latestGlobalFocusRevision) {
      return;
    }
    _latestGlobalFocusRevision = snapshot.revision;
  }

  Future<void> _connectFocusContext() async {
    try {
      final controller = await WindowController.fromCurrentEngine();
      if (!mounted) return;
      _windowController = controller;
      await controller.setWindowMethodHandler((call) async {
        if (call.method == auxiliaryWorkbenchThemeMethod) {
          _acceptWorkbenchTheme(call.arguments);
          return null;
        }
        if (call.method == auxiliaryFocusContextMethod) {
          _acceptGlobalFocusSnapshot(call.arguments);
          return null;
        }
        if (call.method == auxiliaryEditorGroupEndMethod) {
          final ownerId =
              widget.payload.mainWindowId ?? _mainWindowController?.windowId;
          if (ownerId == null || call.arguments != ownerId) return false;
          return _activateAuxiliaryEditorGroup();
        }
        if (call.method == auxiliaryWindowCloseWithOwnerMethod) {
          final ownerId =
              widget.payload.mainWindowId ?? _mainWindowController?.windowId;
          if (ownerId == null || call.arguments != ownerId) return false;
          return _sendClosedAndDestroy(closingWithOwner: true);
        }
        if (call.method == auxiliaryLockedScrollingMethod) {
          _acceptLockedScrollingSnapshot(call.arguments);
          return null;
        }
        if (call.method == lockedScrollMotionMethod) {
          _acceptOwnerScrollMotion(call.arguments);
          return null;
        }
        if (call.method == auxiliaryKeybindingsResourceChangedMethod) {
          if (call.arguments case final String path) {
            _useAuxiliaryKeybindingsFile(path);
          }
          return null;
        }
        if (call.method == auxiliarySystemWideTriggerMethod) {
          final binding = _systemWideBindings[call.arguments]?.binding;
          if (mounted && !_closing && binding != null) {
            _syncAuxiliaryShortcutContext();
            await _compactCommands.execute(
              binding.commandId,
              arguments: binding.arguments,
            );
          }
          return null;
        }
        if (call.method == auxiliarySystemWideWarningMethod) {
          final warning = call.arguments;
          if (mounted && !_closing && warning is String) {
            setState(() => _statusMessage = warning);
          }
          return null;
        }
        return _handleDocumentTransferMethod(call.method, call.arguments);
      });

      WindowController? mainController;
      final mainWindowId = widget.payload.mainWindowId;
      if (mainWindowId != null && mainWindowId != controller.windowId) {
        mainController = WindowController.fromWindowId(mainWindowId);
      } else {
        final controllers = await WindowController.getAll();
        for (final candidate in controllers) {
          if (candidate.windowId == controller.windowId) continue;
          if (!AuxiliaryWindowPayload.fromArguments(candidate.arguments)
              .isAuxiliary) {
            mainController = candidate;
            break;
          }
        }
      }
      if (!mounted || mainController == null) return;
      _mainWindowController = mainController;
      final registration = AuxiliaryFocusContextEvent(
        kind: AuxiliaryFocusEventKind.register,
        windowId: controller.windowId,
        sequence: ++_focusEventSequence,
        groupId: _focusGroupIdentity(controller.windowId),
        focused: false,
      );
      final initialSnapshot = await mainController.invokeMethod<Object?>(
        auxiliaryFocusContextMethod,
        registration.toMap(),
      );
      _acceptGlobalFocusSnapshot(initialSnapshot);
      if (!mounted) return;
      _focusContextConnected = true;
      unawaited(_requestWorkbenchTheme(mainController, controller.windowId));
      unawaited(_loadAuxiliaryHoldKeybindings());
      _scheduleLockedScrollView();
      unawaited(_requestLockedScrolling(toggle: false));
      _requestBoundsReport();
      final observedFocus = _nativeWindowFocused;
      if (observedFocus != null) {
        _publishAuxiliaryFocusContext(focused: observedFocus);
      }

      final focusGeneration = _nativeFocusGeneration;
      try {
        final focused = await windowManager.isFocused();
        if (mounted && focusGeneration == _nativeFocusGeneration) {
          _nativeWindowFocused = focused;
          _publishAuxiliaryFocusContext(focused: focused);
        }
      } on Object {
        // A failed platform focus query does not block metadata registration.
      }
    } on Object {
      // Main-window focus context is optional on platforms without the channel.
    }
  }

  Future<void> _requestWorkbenchTheme(WindowController owner, String windowId) async {
    try {
      final value = await owner.invokeMethod<Object?>(auxiliaryWorkbenchThemeMethod, windowId)
          .timeout(const Duration(seconds: 1));
      _acceptWorkbenchTheme(value);
    } on Object {
      // The owner may close during registration. Keep the launch theme.
    }
  }

  void _acceptWorkbenchTheme(Object? value) {
    if (!mounted || _closing || value is! Map) return;
    final expectedOwner = _mainWindowController?.windowId ?? widget.payload.mainWindowId;
    final revision = value['revision'];
    final id = value['themeId'];
    if (expectedOwner == null || value['ownerId'] != expectedOwner ||
        revision is! int || revision <= _latestWorkbenchThemeRevision ||
        id is! String) {
      return;
    }
    final next = WorkbenchColors.fromWindow(
      id,
      WorkbenchColors.decodeWindowOverrides(value['themeOverrides']),
    );
    if (next.id != id) return;
    _latestWorkbenchThemeRevision = revision;
    final nextFileIcons = _decodeFileIconThemeId(value, _fileIconThemeId);
    if (!next.samePalette(_colors) || nextFileIcons != _fileIconThemeId) {
      setState(() {
        _colors = next;
        _fileIconThemeId = nextFileIcons;
      });
    }
  }

  void _acceptLockedScrollingSnapshot(Object? value) {
    if (!mounted || _closing || value is! Map) return;
    final revision = value['revision'];
    final active = value['active'];
    if (revision is! int ||
        revision <= _latestLockedScrollingRevision ||
        active is! bool) {
      return;
    }
    _latestLockedScrollingRevision = revision;
    if (_lockedScrolling != active) setState(() => _lockedScrolling = active);
    if (active) {
      _scheduleLockedScrollView();
      _applyOwnerScrollMotion();
    } else {
      _detachLockedScrollView();
    }
  }

  Future<void> _requestLockedScrolling({required bool toggle}) async {
    final windowId = _windowController?.windowId;
    final owner = _mainWindowController;
    if (!mounted ||
        _closing ||
        !_focusContextConnected ||
        windowId == null ||
        owner == null) {
      return;
    }
    try {
      final snapshot = await owner.invokeMethod<Object?>(
        auxiliaryLockedScrollingMethod,
        {'windowId': windowId, 'toggle': toggle},
      );
      _acceptLockedScrollingSnapshot(snapshot);
    } on Object {
      // The main engine may already have shut down with a request in flight.
    }
  }

  Future<void> _loadAuxiliaryHoldKeybindings() async {
    final owner = _mainWindowController;
    final windowId = _windowController?.windowId;
    if (owner == null || windowId == null) return;
    final generation = _keybindingsReloadGeneration;
    try {
      final path = await owner.invokeMethod<String>(
        auxiliaryLockedScrollHoldMethod,
        {'windowId': windowId, 'keybindings': true},
      );
      if (generation == _keybindingsReloadGeneration && path != null) {
        _useAuxiliaryKeybindingsFile(path);
      }
    } on Object {
      // Editing stays available if the main engine is already closing.
    }
  }

  void _useAuxiliaryKeybindingsFile(String path) {
    if (!mounted || _closing || path == _holdKeybindingsPath) return;
    _holdKeybindingsPath = path;
    _keybindingsReloadGeneration++;
    _keybindingsReloadTimer?.cancel();
    _keybindingsReloadTimer = null;
    _clearAuxiliaryHoldChord();
    final store = KeybindingsStore(path: path);
    final text = store.tryLoadText();
    setState(() {
      _appliedKeybindingsText = text;
      _holdKeybindings = KeybindingSet.load(userJson: text)
        ..keyboardLayout = _desktopKeyboardLayout?.currentLayout;
    });
    _desktopKeyboardLayout ??= DesktopKeyboardLayout((layout) {
      _clearAuxiliaryHoldChord();
      setState(() => _holdKeybindings?.keyboardLayout = layout);
      unawaited(_publishSystemWideBindings());
    });
    unawaited(_publishSystemWideBindings());
    _watchAuxiliaryKeybindings(store);
  }

  void _watchAuxiliaryKeybindings(KeybindingsStore store) {
    final path = store.resolvePath();
    unawaited(_keybindingsWatcher?.stop());
    late final WorkspaceWatcher watcher;
    bool current() =>
        mounted && !_closing && identical(_keybindingsWatcher, watcher);
    void schedule() {
      final generation = ++_keybindingsReloadGeneration;
      _keybindingsReloadTimer?.cancel();
      _keybindingsReloadTimer =
          Timer(const Duration(milliseconds: 50), () async {
        _keybindingsReloadTimer = null;
        final text = await store.readText();
        if (!current() ||
            generation != _keybindingsReloadGeneration ||
            text == _appliedKeybindingsText) {
          return;
        }
        final next = KeybindingSet.load(userJson: text)
          ..keyboardLayout = _desktopKeyboardLayout?.currentLayout;
        _clearAuxiliaryHoldChord();
        setState(() {
          _appliedKeybindingsText = text;
          _holdKeybindings = next;
        });
        unawaited(_publishSystemWideBindings());
      });
    }

    watcher = WorkspaceWatcher(
      root: File(path).absolute.parent.path,
      recursive: false,
      debounce: Duration.zero,
      onChanged: (changes) {
        if (current() && changes.affects(path)) schedule();
      },
    );
    _keybindingsWatcher = watcher;
    unawaited(watcher.start().then((_) {
      if (current() && watcher.isWatching) schedule();
    }));
  }

  Future<void> _publishSystemWideBindings() async {
    final id = _windowController?.windowId;
    final owner = _mainWindowController;
    final keybindings = _holdKeybindings;
    final acceleratorFor = systemWideAcceleratorFor(defaultTargetPlatform);
    if (!mounted ||
        _closing ||
        id == null ||
        owner == null ||
        keybindings == null ||
        acceleratorFor == null) {
      return;
    }
    final selected = selectSystemWideKeybindings(
      keybindings,
      (chord) => acceleratorFor(chord, keybindings),
      accepts: (binding) => _compactCommands.byId(binding.commandId) != null,
    );
    _systemWideBindings = selected;
    _warnedSystemWideConditions.retainAll(selected.keys);
    final ignored = [
      for (final entry in selected.entries)
        if (entry.value.binding.when != null &&
            _warnedSystemWideConditions.add(entry.key))
          entry.value.label,
    ];
    if (ignored.isNotEmpty) {
      setState(() => _statusMessage = '系统级快捷键忽略 When 条件（${ignored.join('、')}）');
    }
    try {
      await owner.invokeMethod<void>(auxiliarySystemWideSyncMethod, {
        'windowId': id,
        'registrations': {
          for (final entry in selected.entries) entry.key: entry.value.label,
        },
      });
    } on Exception {
      // The window owner may already be closing.
    }
  }

  KeyEventResult _handleAuxiliaryEditorKey(FocusNode node, KeyEvent event) {
    if (isPlatformTextInputKey(event)) {
      _clearAuxiliaryHoldChord();
      return KeyEventResult.skipRemainingHandlers;
    }
    if (event is KeyDownEvent && _advanceAuxiliaryChord(node, event)) {
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent && _acceptingView && node.hasPrimaryFocus) {
      final shortcut = _handleEditorGroupOrderKey(node, event, userOnly: true);
      if (shortcut != KeyEventResult.ignored) return shortcut;
      final keyboard = HardwareKeyboard.instance;
      final isMac = defaultTargetPlatform == TargetPlatform.macOS;
      final command = isMac
          ? keyboard.isMetaPressed && !keyboard.isControlPressed
          : keyboard.isControlPressed && !keyboard.isMetaPressed;
      if (command && !keyboard.isAltPressed) {
        final action = switch (event.logicalKey) {
          LogicalKeyboardKey.keyS =>
            keyboard.isShiftPressed ? 'saveAs' : 'save',
          LogicalKeyboardKey.keyZ => keyboard.isShiftPressed ? 'redo' : 'undo',
          LogicalKeyboardKey.keyY when !isMac && !keyboard.isShiftPressed =>
            'redo',
          _ => null,
        };
        final tab = _activeTab;
        if (action != null && tab != null) {
          unawaited(_requestDocumentAction(tab, action));
          return KeyEventResult.handled;
        }
      }
    }
    final holdKey = _auxiliaryHoldInput.triggerKey;
    if (event is KeyRepeatEvent && event.physicalKey == holdKey) {
      return KeyEventResult.handled;
    }
    final bindings = _holdKeybindings;
    if (event is! KeyDownEvent ||
        bindings == null ||
        !_focusContextConnected ||
        _nativeWindowFocused == false ||
        !node.hasPrimaryFocus ||
        _closing ||
        _pendingTransfer != null ||
        _returningTab ||
        holdKey != null) {
      return KeyEventResult.ignored;
    }
    final chord = _auxiliaryChordForEvent(event);
    final context = _syncAuxiliaryShortcutContext();
    final binding =
        bindings.bindingForChord(chord, matchesWhen: context.matches);
    if (_acceptsAuxiliaryHoldBinding(binding)) {
      return _beginAuxiliaryLockedScrollHold(event);
    }
    if (binding != null &&
        directionalEditorGroupFocusTitles.containsKey(binding.commandId)) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyChord _auxiliaryChordForEvent(KeyEvent event) {
    final logical = event.logicalKey;
    final key = HardwareKeyboard.instance.isShiftPressed &&
            logical == LogicalKeyboardKey.bar &&
            event.physicalKey == PhysicalKeyboardKey.backslash
        ? LogicalKeyboardKey.backslash
        : logical;
    return KeyChord.fromEvent(event, logicalKey: key);
  }

  ContextKeyService _syncAuxiliaryShortcutContext() {
    final context = _compactCommands.context;
    context.setValues({
      'editorFocus': _editorFocus.hasFocus,
      'editorTextFocus': _editorFocus.hasPrimaryFocus,
      'textInputFocus': _editorFocus.hasPrimaryFocus,
      'inputFocus': _editorFocus.hasPrimaryFocus,
      'editorReadonly': false,
      'isAuxiliaryWindow': true,
      'isAuxiliaryWindowFocused': _nativeWindowFocused != false,
      'quickInputVisible': false,
    });
    return context;
  }

  bool _advanceAuxiliaryChord(FocusNode node, KeyDownEvent event) {
    final bindings = _holdKeybindings;
    if (bindings == null ||
        !_focusContextConnected ||
        _nativeWindowFocused == false ||
        !node.hasPrimaryFocus ||
        _closing ||
        _pendingTransfer != null ||
        _returningTab ||
        _auxiliaryHoldInput.triggerKey != null) {
      return false;
    }
    final context = _syncAuxiliaryShortcutContext();
    final result = _auxiliaryChord.dispatch(
      _auxiliaryChordForEvent(event),
      bindings,
      matchesWhen: context.matches,
      allows: (binding) =>
          binding.commandId == _holdLockedScrollingCommand ||
          directionalEditorGroupFocusTitles.containsKey(binding.commandId) ||
          _compactCommands.isEnabled(binding.commandId),
      primaryFocus: node,
    );
    if (result.binding case final binding?) {
      if (_acceptsAuxiliaryHoldBinding(binding)) {
        _beginAuxiliaryLockedScrollHold(event);
      } else {
        unawaited(_compactCommands.execute(
          binding.commandId,
          arguments: binding.arguments,
        ));
      }
    }
    return result.handled;
  }

  void _onAuxiliaryShortcutFocusChanged() =>
      _auxiliaryChord.focusChanged(FocusManager.instance.primaryFocus);

  bool _acceptsAuxiliaryHoldBinding(KeybindingBinding? binding) =>
      binding != null &&
      binding.commandId == _holdLockedScrollingCommand &&
      binding.arguments == null &&
      _compactCommands.context.matches(binding.when);

  KeyEventResult _beginAuxiliaryLockedScrollHold(KeyDownEvent event) {
    _auxiliaryHoldInput.begin(event);
    return KeyEventResult.handled;
  }

  void _clearAuxiliaryHoldChord() => _auxiliaryChord.clear();

  void _releaseAuxiliaryLockedScrollHold() {
    _clearAuxiliaryHoldChord();
    _auxiliaryHoldInput.cancel();
  }

  Future<void> _sendAuxiliaryHoldState(bool held) async {
    final owner = _mainWindowController;
    final windowId = _windowController?.windowId;
    if (owner == null || windowId == null) return;
    try {
      await owner.invokeMethod<bool>(
        auxiliaryLockedScrollHoldMethod,
        {
          'windowId': windowId,
          'sequence': ++_auxiliaryHoldSequence,
          'held': held
        },
      );
    } on Object {
      // A closing main engine cannot retain the auxiliary lease.
    }
  }

  void _scheduleLockedScrollView() {
    if (!_lockedScrolling ||
        !_focusContextConnected ||
        _closing ||
        _lockedScrollViewScheduled) {
      return;
    }
    _lockedScrollViewScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _lockedScrollViewScheduled = false;
      if (mounted && _lockedScrolling && !_closing) _attachLockedScrollView();
    });
  }

  void _attachLockedScrollView() {
    final doc = _doc;
    final vertical = _scrollController?.positions.singleOrNull;
    if (doc == null ||
        vertical == null ||
        !vertical.hasPixels ||
        !vertical.hasContentDimensions) {
      _detachLockedScrollView();
      return;
    }
    final view = (
      document: doc,
      vertical: vertical,
      horizontal: _editorInputKey?.currentState?.horizontalScrollPosition,
    );
    if (_lockedScrollView == view) return;
    _detachLockedScrollView();
    _lockedScrollView = view;
    view.vertical.addListener(_publishAuxiliaryScrollMotion);
    view.horizontal?.addListener(_publishAuxiliaryScrollMotion);
    unawaited(_requestLockedScrollAnchor(view));
  }

  void _detachLockedScrollView() {
    final view = _lockedScrollView;
    view?.vertical.removeListener(_publishAuxiliaryScrollMotion);
    view?.horizontal?.removeListener(_publishAuxiliaryScrollMotion);
    _lockedScrollView = null;
    _lockedScrollOrigin = null;
    _minimumLockedScrollAnchor = null;
    _capturedLockedScrollAnchor = null;
    _scrollMotionRelay.clear();
  }

  Future<void> _requestLockedScrollAnchor(_AuxiliaryScrollView view) async {
    final owner = _mainWindowController;
    final windowId = _windowController?.windowId;
    if (owner == null || windowId == null) return;
    final lockRevision = _latestLockedScrollingRevision;
    try {
      final anchor = await owner.invokeMethod<int>(
        lockedScrollMotionMethod,
        {'windowId': windowId, 'ready': true, 'lockRevision': lockRevision},
      );
      if (!mounted ||
          _closing ||
          !_lockedScrolling ||
          lockRevision != _latestLockedScrollingRevision ||
          _lockedScrollView != view) {
        return;
      }
      _minimumLockedScrollAnchor = anchor;
      _applyOwnerScrollMotion();
    } on Object {
      // The main engine can close while the editor is attaching.
    }
  }

  void _acceptOwnerScrollMotion(Object? value) {
    if (!mounted || _closing) return;
    final motion = LockedScrollMotion.tryParse(value);
    if (motion == null ||
        motion.lockRevision < _latestLockedScrollingRevision ||
        motion.sequence <= (_latestOwnerScrollMotion?.sequence ?? -1)) {
      return;
    }
    _latestOwnerScrollMotion = motion;
    _applyOwnerScrollMotion();
  }

  void _applyOwnerScrollMotion() {
    final view = _lockedScrollView;
    final motion = _latestOwnerScrollMotion;
    final minimum = _minimumLockedScrollAnchor;
    if (!_lockedScrolling ||
        view == null ||
        view.document != _doc ||
        motion == null ||
        minimum == null ||
        motion.lockRevision != _latestLockedScrollingRevision ||
        motion.anchorRevision < minimum ||
        motion.sequence <= _appliedScrollMotionSequence) {
      return;
    }
    if (_capturedLockedScrollAnchor != motion.anchorRevision) {
      _capturedLockedScrollAnchor = motion.anchorRevision;
      _lockedScrollOrigin = (
        top: view.vertical.pixels,
        left: view.horizontal?.pixels,
      );
    }
    _appliedScrollMotionSequence = motion.sequence;
    final delta = motion.delta;
    final origin = _lockedScrollOrigin;
    if (delta == null || origin == null) return;
    final source = motion.source;
    if (source != null &&
        source.windowId == _windowController?.windowId &&
        source.sequence < _localScrollMotionSequence) {
      return;
    }
    _applyingLockedScrollMotion = true;
    try {
      _jumpAuxiliaryScrollPosition(view.vertical, origin.top + delta.top);
      final target = view.horizontal;
      final left = delta.left;
      final start = origin.left;
      if (target != null && start != null && left != null) {
        _jumpAuxiliaryScrollPosition(target, start + left);
      }
    } finally {
      _applyingLockedScrollMotion = false;
    }
  }

  void _jumpAuxiliaryScrollPosition(ScrollPosition position, double pixels) {
    if (!position.hasPixels || !position.hasContentDimensions) return;
    final target = pixels
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if (position.pixels != target) position.jumpTo(target);
  }

  void _publishAuxiliaryScrollMotion() {
    final view = _lockedScrollView;
    final origin = _lockedScrollOrigin;
    final anchor = _capturedLockedScrollAnchor;
    if (!_lockedScrolling ||
        _closing ||
        _applyingLockedScrollMotion ||
        view == null ||
        view.document != _doc ||
        origin == null ||
        anchor == null) {
      return;
    }
    final horizontal = view.horizontal?.pixels;
    final start = origin.left;
    _scrollMotionRelay.offer(LockedScrollMotion(
      lockRevision: _latestLockedScrollingRevision,
      anchorRevision: anchor,
      sequence: ++_localScrollMotionSequence,
      delta: (
        top: view.vertical.pixels - origin.top,
        left: horizontal != null && start != null ? horizontal - start : null,
      ),
    ));
  }

  Future<void> _sendAuxiliaryScrollMotion(LockedScrollMotion motion) async {
    final owner = _mainWindowController;
    final windowId = _windowController?.windowId;
    if (!mounted ||
        _closing ||
        !_lockedScrolling ||
        owner == null ||
        windowId == null ||
        motion.lockRevision != _latestLockedScrollingRevision ||
        motion.anchorRevision != _capturedLockedScrollAnchor) {
      return;
    }
    try {
      await owner.invokeMethod<void>(
        lockedScrollMotionMethod,
        {'windowId': windowId, ...motion.toMap()},
      );
    } on Object {
      // Closed engines no longer participate in locked scrolling.
    }
  }

  void _requestBoundsReport() {
    if (!_focusContextConnected || _mainWindowController == null || !mounted) {
      return;
    }
    _boundsReportRequested = true;
    if (_boundsReportRunning) return;
    _boundsReportRunning = true;
    unawaited(_drainBoundsReports());
  }

  Future<void> _drainBoundsReports() async {
    try {
      while (_boundsReportRequested && mounted) {
        _boundsReportRequested = false;
        final mainController = _mainWindowController;
        final windowController = _windowController;
        if (!_focusContextConnected ||
            mainController == null ||
            windowController == null) {
          return;
        }
        try {
          final snapshot = await _readWindowBounds();
          if (snapshot == null) return;
          await mainController.invokeMethod<void>(
            auxiliaryWindowBoundsMethod,
            snapshot.toMap(),
          );
        } on Object {
          // Bounds are optional when the native window API is unavailable.
        }
      }
    } finally {
      _boundsReportRunning = false;
      if (_boundsReportRequested && mounted) _requestBoundsReport();
    }
  }

  Future<AuxiliaryWindowBounds?> _readWindowBounds() async {
    final controller = _windowController;
    if (controller == null || _closing) return null;
    final bounds = await windowManager.getBounds();
    if (!mounted || _closing) return null;
    return AuxiliaryWindowBounds(
      windowId: controller.windowId,
      sequence: ++_boundsReportSequence,
      bounds: bounds,
    );
  }

  Map<String, Object?> _transferResponse(String requestId, String status) =>
      {'requestId': requestId, 'status': status};

  Future<Map<String, Object?>> _prepareDocumentTransfer(
    Object? arguments,
  ) async {
    if (arguments is! Map) return _transferResponse('', 'rejected');
    final requestId = arguments['requestId'];
    if (requestId is! String || requestId.isEmpty) {
      return _transferResponse('', 'rejected');
    }
    if (_lastCommittedTransferId == requestId) {
      return _transferResponse(requestId, 'committed');
    }
    final pending = _pendingTransfer;
    if (pending != null) {
      if (pending.requestId == requestId) {
        return {
          ..._transferResponse(requestId, 'prepared'),
          'previousDocument': pending.previousDocument,
        };
      }
      return _transferResponse(requestId, 'busy');
    }
    final currentDocument = _doc;
    final currentInputWindow = _inputWindow;
    if (_closing ||
        _returningTab ||
        currentDocument == null ||
        currentInputWindow == null ||
        currentInputWindow.hasComposition ||
        currentInputWindow.pendingCount != 0 ||
        currentInputWindow.version != currentDocument.version) {
      return _transferResponse(requestId, 'rejected');
    }
    final sourceMap = arguments['document'];
    final incomingPayload = sourceMap is Map
        ? AuxiliaryWindowPayload.fromArguments(jsonEncode(sourceMap))
        : AuxiliaryWindowPayload.mainWindow();
    final documentId = incomingPayload.documentId;
    if (!incomingPayload.isAuxiliary ||
        documentId == null ||
        documentId == currentDocument.id) {
      return _transferResponse(requestId, 'rejected');
    }

    AlulaDoc? preparedDocument;
    try {
      final previousPayload = _tabSnapshot(_activeTab!);
      final core = currentDocument.core;
      preparedDocument = incomingPayload.sharedDocument
          ? core.retainDocumentView(documentId)
          : core.openDoc(documentId, incomingPayload.text);
      if (incomingPayload.sharedDocument) {
        if (sourceMap is! Map ||
            sourceMap['version'] != preparedDocument.version) {
          preparedDocument.close();
          return _transferResponse(requestId, 'rejected');
        }
      } else {
        final path = incomingPayload.path;
        final decoded =
            path == null ? null : core.workspace.readFileDocument(path);
        preparedDocument.setSavepoint(
          decoded?.content ??
              (incomingPayload.dirty ? '' : incomingPayload.text),
        );
      }
      final selection = incomingPayload.selection;
      final preparedInputWindow = RustTextInputWindow.openAround(
        preparedDocument,
        selectionUtf16: selection?.extentOffset ?? 0,
        selection: selection,
        maxWindowUtf16: 16384,
        compositionReserveUtf16: 256,
      );
      final nextTransfer = _PreparedAuxiliaryDocumentTransfer(
        requestId: requestId,
        payload: incomingPayload,
        document: preparedDocument,
        inputWindow: preparedInputWindow,
        previousDocument: previousPayload,
      );
      if (!mounted || _closing) {
        preparedDocument.close();
        return _transferResponse(requestId, 'rejected');
      }
      setState(() {
        _pendingTransfer = nextTransfer;
        _statusMessage = '正在交换文档…';
      });
      FocusManager.instance.primaryFocus?.unfocus();
      return {
        ..._transferResponse(requestId, 'prepared'),
        'previousDocument': previousPayload,
      };
    } on Object {
      preparedDocument?.close();
      return _transferResponse(requestId, 'rejected');
    }
  }

  Future<Map<String, Object?>> _commitDocumentTransfer(
    Object? arguments,
  ) async {
    final requestId = arguments is Map ? arguments['requestId'] : null;
    if (requestId is! String || requestId.isEmpty) {
      return _transferResponse('', 'rejected');
    }
    if (_lastCommittedTransferId == requestId) {
      return _transferResponse(requestId, 'committed');
    }
    final pending = _pendingTransfer;
    if (pending == null || pending.requestId != requestId || _closing) {
      return _transferResponse(requestId, 'rejected');
    }
    final previous = _activeTab;
    final group = _activeGroup;
    final tab = _newTab(pending.payload, pending.document, pending.inputWindow);
    setState(() {
      if (previous != null) group.remove(previous);
      group.add(tab);
      _pendingTransfer = null;
      _lastCommittedTransferId = requestId;
      _statusMessage = '';
    });
    if (previous != null) _disposeRemovedTab(previous);
    _activateTab(group, tab);
    return _transferResponse(requestId, 'committed');
  }

  Future<void> _updateNativeWindowTitle(String title) async {
    try {
      await windowManager.setTitle(title);
    } on Object {
      // The in-window document title remains available without native chrome.
    }
  }

  Future<Map<String, Object?>> _abortDocumentTransfer(
    Object? arguments,
  ) async {
    final requestId = arguments is Map ? arguments['requestId'] : null;
    if (requestId is! String || requestId.isEmpty) {
      return _transferResponse('', 'rejected');
    }
    if (_lastCommittedTransferId == requestId) {
      return _transferResponse(requestId, 'committed');
    }
    final pending = _pendingTransfer;
    if (pending == null || pending.requestId != requestId) {
      return _transferResponse(requestId, 'unknown');
    }
    pending.document.close();
    if (mounted) {
      setState(() {
        _pendingTransfer = null;
        _statusMessage = '';
      });
    } else {
      _pendingTransfer = null;
    }
    return _transferResponse(requestId, 'aborted');
  }

  Future<Map<String, Object?>> _documentTransferStatus(
    Object? arguments,
  ) async {
    final requestId = arguments is Map ? arguments['requestId'] : null;
    if (requestId is! String || requestId.isEmpty) {
      return _transferResponse('', 'unknown');
    }
    if (_lastCommittedTransferId == requestId) {
      return _transferResponse(requestId, 'committed');
    }
    if (_pendingTransfer?.requestId == requestId) {
      return _transferResponse(requestId, 'prepared');
    }
    return _transferResponse(requestId, 'unknown');
  }

  Future<Object?> _handleDocumentTransferMethod(
    String method,
    Object? arguments,
  ) async {
    switch (method) {
      case auxiliaryWindowBoundsQueryMethod:
        return (await _readWindowBounds())?.toMap();
      case auxiliaryEditorGroupsMethod:
        return [
          for (final group in _groups)
            {
              'id': '${group.id}',
              'label': '编辑器组 ${_groups.indexOf(group) + 1}'
            },
        ];
      case auxiliaryViewReadyMethod:
        return _tabs.any((tab) => tab.document.id == arguments);
      case auxiliaryReceiveViewMethod:
        return _receiveSharedView(arguments);
      case auxiliaryDocumentChangedMethod:
        if (arguments is Map && arguments['documentId'] is int) {
          _refreshSharedViews(arguments['documentId'] as int,
              metadata: arguments);
        }
        return null;
      case auxiliaryDocumentTransferPrepareMethod:
        return _prepareDocumentTransfer(arguments);
      case auxiliaryDocumentTransferCommitMethod:
        return _commitDocumentTransfer(arguments);
      case auxiliaryDocumentTransferAbortMethod:
        return _abortDocumentTransfer(arguments);
      case auxiliaryDocumentTransferStatusMethod:
        return _documentTransferStatus(arguments);
      case auxiliaryTabReturnPrepareMethod:
        return _prepareTabReturn(arguments);
      case auxiliaryTabReturnFinishMethod:
        return _finishTabReturn(arguments);
      default:
        return null;
    }
  }

  void _publishAuxiliaryFocusContext({bool? focused}) {
    final controller = _windowController;
    final mainController = _mainWindowController;
    if (!_focusContextConnected ||
        controller == null ||
        mainController == null ||
        _closing) {
      return;
    }
    final event = AuxiliaryFocusContextEvent(
      kind: AuxiliaryFocusEventKind.update,
      windowId: controller.windowId,
      sequence: ++_focusEventSequence,
      groupId: _focusGroupIdentity(controller.windowId),
      focused: focused ?? _nativeWindowFocused == true,
    );
    _focusEventQueue = _focusEventQueue.then((_) async {
      try {
        final snapshot = await mainController.invokeMethod<Object?>(
          auxiliaryFocusContextMethod,
          event.toMap(),
        );
        _acceptGlobalFocusSnapshot(snapshot);
      } on Object {
        // A closed main window no longer owns auxiliary focus context.
      }
    });
  }

  @override
  void onWindowFocus() {
    _nativeFocusGeneration++;
    _nativeWindowFocused = true;
    _publishAuxiliaryFocusContext(focused: true);
  }

  @override
  void onWindowBlur() {
    _nativeFocusGeneration++;
    _nativeWindowFocused = false;
    _releaseAuxiliaryLockedScrollHold();
    _publishAuxiliaryFocusContext(focused: false);
  }

  @override
  void onWindowMove() => _requestBoundsReport();

  @override
  void onWindowMoved() => _requestBoundsReport();

  @override
  void onWindowResize() => _requestBoundsReport();

  @override
  void onWindowResized() => _requestBoundsReport();

  @override
  void onWindowMaximize() => _reportMaximized(true);

  @override
  void onWindowUnmaximize() => _reportMaximized(false);

  @override
  void onWindowRestore() => _requestBoundsReport();

  @override
  void onWindowClose() {
    // macOS 关闭原生窗口时会同步触发一次 close 事件；此时文档已移交完毕，
    // 不能再走一次移交或销毁流程。
    if (_closingNativeWindow) return;
    unawaited(_sendClosedAndDestroy(restoreMainFocus: true));
  }

  void _reportMaximized(bool maximized) {
    if (mounted && _maximized != maximized) {
      setState(() => _maximized = maximized);
    }
    _requestBoundsReport();
  }

  Future<void> _toggleMaximized() async {
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
    }
  }

  Future<void> _loadAlwaysOnTop() async {
    try {
      final alwaysOnTop = await windowManager.isAlwaysOnTop();
      if (!mounted) return;
      setState(() {
        _alwaysOnTop = alwaysOnTop;
        _windowStateError = null;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _alwaysOnTop = null;
        _windowStateError = '读取置顶状态失败：$error';
      });
    }
  }

  Future<void> _toggleAlwaysOnTop() async {
    final current = _alwaysOnTop;
    if (current == null || _changingAlwaysOnTop) return;

    final requested = !current;
    setState(() => _changingAlwaysOnTop = true);
    try {
      await windowManager.setAlwaysOnTop(requested);
      if (!mounted) return;
      setState(() {
        _alwaysOnTop = requested;
        _changingAlwaysOnTop = false;
        _windowStateError = null;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _changingAlwaysOnTop = false;
        _windowStateError = '置顶切换失败：$error';
      });
    }
  }

  void _setCompactMode(bool compact) {
    if (!mounted || _compactMode == compact) return;
    final restoreEditor = compact && _statusBarFocus.hasFocus;
    setState(() => _compactMode = compact);
    if (restoreEditor) _editorFocus.requestFocus();
  }

  bool get _hasVisibleStatusBar =>
      !_compactMode && _statusBarFocus.context != null;

  void _cycleAuxiliaryFocus({bool? fromEditor}) {
    if (_closing || _pendingTransfer != null || _returningTab) return;
    if ((fromEditor ?? _editorFocus.hasFocus) && _hasVisibleStatusBar) {
      _statusBarFocus.requestFocus();
    } else if (_editorFocus.context != null) {
      _editorFocus.requestFocus();
    }
  }

  VoidCallback? _paletteFocusTransfer(KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (event.logicalKey != LogicalKeyboardKey.f6 ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return null;
    }
    return () => _cycleAuxiliaryFocus(fromEditor: false);
  }

  void _runCompactLayoutAction() {
    unawaited(_compactCommands.execute(
      _compactMode ? _disableCompactCommand : _enableCompactCommand,
    ));
  }

  bool get _canFocusEditorGroup =>
      mounted &&
      !_closing &&
      !_returningTab &&
      _pendingTransfer == null &&
      _editorFocus.context != null;

  void _focusAuxiliaryEditor() {
    if (_canFocusEditorGroup) _editorFocus.requestFocus();
  }

  Future<bool> _activateAuxiliaryEditorGroup() async {
    if (!_canFocusEditorGroup) return false;
    try {
      await windowManager.focus();
    } on Object {
      return false;
    }
    if (!_canFocusEditorGroup) return false;
    _focusAuxiliaryEditor();
    return true;
  }

  Future<void> _focusEditorGroupEnd({required bool last}) =>
      _requestEditorGroupFocus(auxiliaryEditorGroupEndMethod, {'last': last});

  Future<void> _requestEditorGroupFocus(
    String method,
    Map<String, bool> direction,
  ) async {
    if (!_canFocusEditorGroup) return;
    final owner = _mainWindowController;
    final windowId = _windowController?.windowId;
    if (owner != null && windowId != null) {
      try {
        final focused = await owner.invokeMethod<bool>(
          method,
          {'windowId': windowId, ...direction},
        );
        if (focused == true) return;
      } on Object {
        // The auxiliary can outlive its main window.
      }
    }
    _focusAuxiliaryEditor();
  }

  Future<void> _focusNumberedEditorGroup(int ordinal) async {
    final owner = _mainWindowController;
    final windowId = _windowController?.windowId;
    if (!_canFocusEditorGroup || owner == null || windowId == null) return;
    try {
      final result = await owner.invokeMethod<String>(
        auxiliaryEditorGroupOrdinalMethod,
        {'windowId': windowId, 'ordinal': ordinal},
      );
      if (result == AuxiliaryEditorGroupOrdinalResult.local.name &&
          _canFocusEditorGroup) {
        _focusAuxiliaryEditor();
      }
    } on Object {
      // The auxiliary can outlive its main window.
    }
  }

  KeyEventResult _handleEditorGroupOrderKey(
    FocusNode node,
    KeyEvent event, {
    bool userOnly = false,
  }) {
    if (event is! KeyDownEvent || !_canFocusEditorGroup) {
      return KeyEventResult.ignored;
    }
    final chord = KeyChord.fromEvent(event);
    final bindings = _holdKeybindings ?? _defaultGroupFocusBindings;
    final context = _syncAuxiliaryShortcutContext();
    final binding = bindings.bindingForChord(chord, matchesWhen: context.matches);
    if (binding?.isUnbound == true) return KeyEventResult.skipRemainingHandlers;
    if (userOnly && binding?.isUserDefined != true) {
      return KeyEventResult.ignored;
    }
    final id = binding?.commandId;
    if (id == null ||
        (!editorGroupEndTitles.containsKey(id) &&
            !editorGroupCycleTitles.containsKey(id) &&
            !numberedEditorGroupCommands.containsKey(id))) {
      return KeyEventResult.ignored;
    }
    unawaited(_compactCommands.execute(id));
    return KeyEventResult.handled;
  }

  String? _editorGroupOrderShortcut(String id) {
    final bindings = _holdKeybindings;
    if (bindings != null) return bindings.shortcutFor(id);
    if (id != focusFirstEditorGroupCommandId) return null;
    return defaultTargetPlatform == TargetPlatform.macOS ? 'Cmd+1' : 'Ctrl+1';
  }

  Future<void> _showCompactCommandPalette() async {
    if (_closing || _returningTab || _pendingTransfer != null) return;
    final previousFocus = QuickInput.externalFocus();
    final context = previousFocus?.context;
    if (context == null || Navigator.maybeOf(context)?.canPop() != false) {
      return;
    }
    final fromEditor = _editorFocus.hasFocus;
    final ids = [
      _toggleCompactCommand,
      if (_latestLockedScrollingRevision >= 0) _toggleLockedScrollingCommand,
      _focusStatusBarCommand,
      focusActiveEditorGroupCommandId,
      ...editorGroupEndTitles.keys,
      ...editorGroupCycleTitles.keys,
      ...directionalEditorGroupFocusTitles.keys,
      focusNextPartCommandId,
      focusPreviousPartCommandId,
    ];
    String? accepted;
    await QuickInput.show(
      context,
      hint: '输入命令名（> 前缀可省）',
      queryPrefix: '>',
      dismissForKeyEvent: _paletteFocusTransfer,
      items: [
        for (final id in ids)
          QuickItem(
            label: _compactCommands.byId(id)!.label,
            description: editorGroupEndTitles.containsKey(id) ||
                    editorGroupCycleTitles.containsKey(id)
                ? _editorGroupOrderShortcut(id)
                : directionalEditorGroupFocusTitles.containsKey(id)
                    ? _holdKeybindings?.shortcutFor(id)
                    : _compactCommands.byId(id)!.shortcut,
            commandId: id,
            arguments:
                id == focusNextPartCommandId || id == focusPreviousPartCommandId
                    ? fromEditor
                    : null,
          ),
      ],
      commands: _compactCommands,
      onCommandExecuted: (id) => accepted = id,
    );
    final preserve = accepted == _toggleCompactCommand ||
        accepted == _toggleLockedScrollingCommand ||
        (accepted == _focusStatusBarCommand && !_hasVisibleStatusBar);
    if (mounted && preserve && previousFocus?.context != null) {
      previousFocus!.requestFocus();
    }
  }

  Future<void> _openDocument() async {
    final payload = widget.payload;
    AlulaDoc? openedDocument;
    try {
      final documentId = payload.documentId;
      if (documentId == null || documentId <= 0) {
        throw StateError('缺少为辅助窗口分配的文档 ID');
      }
      final core = AlulaCore.load();
      final decoded = !payload.sharedDocument && payload.path != null
          ? core.workspace.readFileDocument(payload.path!)
          : null;
      final content = payload.path != null && !payload.dirty
          ? decoded?.content ?? payload.text
          : payload.text;
      final doc = openedDocument = payload.sharedDocument
          ? core.retainDocumentView(documentId)
          : core.openDoc(documentId, content);
      final inputWindow = RustTextInputWindow.openAround(
        doc,
        selectionUtf16: payload.selection?.extentOffset ?? 0,
        selection: payload.selection,
        maxWindowUtf16: 16384,
        compositionReserveUtf16: 256,
      );
      // 干净磁盘文件以磁盘内容为 savepoint；未命名/脏文本以空 savepoint 呈现脏标。
      if (!payload.sharedDocument) {
        doc.setSavepoint(decoded?.content ?? (payload.dirty ? '' : content));
      }
      if (!mounted) {
        doc.close();
        return;
      }
      final tab = _newTab(payload, doc, inputWindow);
      setState(() => _activeGroup.add(tab));
    } on Object catch (error) {
      openedDocument?.close();
      if (!mounted) return;
      setState(() {
        _statusMessage = '辅助窗口打开失败：$error';
      });
    }
  }

  _AuxiliaryEditorTab _newTab(
    AuxiliaryWindowPayload payload,
    AlulaDoc document,
    RustTextInputWindow input,
  ) =>
      _AuxiliaryEditorTab(
        payload: payload,
        document: document,
        input: input,
        focus: FocusNode(
          debugLabel: 'auxiliary editor',
          onKeyEvent: _handleAuxiliaryEditorKey,
        ),
      );

  void _disposeRemovedTab(_AuxiliaryEditorTab tab) {
    WidgetsBinding.instance.addPostFrameCallback((_) => tab.dispose());
  }

  void _activateTab(_AuxiliaryEditorGroup group, _AuxiliaryEditorTab tab) {
    if (!_groups.contains(group) || !group.tabs.contains(tab)) return;
    final changed =
        !identical(_activeGroup, group) || !identical(group.active, tab);
    if (changed) {
      setState(() {
        _activeGroup = group;
        group.active = tab;
      });
      _publishAuxiliaryFocusContext();
    }
    final selection = tab.input.initialValue.selection;
    final position = tab.document.positionAt(
      tab.input.startUtf16 + selection.extentOffset,
    );
    _caretPosition.value =
        (line: position.line + 1, column: position.character + 1);
    unawaited(_updateNativeWindowTitle(tab.name));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_acceptingView && identical(_activeTab, tab)) {
        tab.focus.requestFocus();
      }
    });
  }

  void _removeTab(_AuxiliaryEditorGroup group, _AuxiliaryEditorTab tab) {
    setState(() {
      group.remove(tab);
      if (group.tabs.isEmpty && _groups.length > 1) {
        _groups.remove(group);
        if (identical(_activeGroup, group)) _activeGroup = _groups.first;
      }
    });
    _disposeRemovedTab(tab);
    if (!_tabs.any((remaining) => remaining.document.id == tab.document.id)) {
      final owner = _mainWindowController;
      final self = _windowController?.windowId;
      if (owner != null && self != null) {
        unawaited(_reportReleasedView(owner, self, tab.document.id));
      }
    }
    if (_activeTab case final next?) _activateTab(_activeGroup, next);
    _publishAuxiliaryFocusContext();
  }

  TextSelection _tabSelection(_AuxiliaryEditorTab tab) {
    final selection = tab.input.initialValue.selection;
    final start = tab.input.startUtf16;
    return selection.isValid
        ? TextSelection(
            baseOffset: start + selection.baseOffset,
            extentOffset: start + selection.extentOffset)
        : const TextSelection.collapsed(offset: 0);
  }

  Map<String, Object?> _tabSnapshot(_AuxiliaryEditorTab tab) {
    final doc = tab.document;
    return AuxiliaryWindowPayload.forDocument(
      path: tab.path,
      name: tab.name,
      documentId: doc.id,
      sharedDocument: true,
      selection: _tabSelection(tab),
      text: tab.payload.sharedDocument ? '' : doc.resync().content,
      dirty: tab.dirty || doc.isDirty,
    ).toMap()
      ..['version'] = doc.lineOffset(0).version;
  }

  bool _receiveSharedView(Object? value) {
    if (!_acceptingView || value is! Map || value['document'] is! Map) {
      return false;
    }
    final groupId = value['group'];
    if (groupId == 'new') {
      if (_groups.length >= _maxGroups) return false;
      return _adoptSharedView(
        _AuxiliaryEditorGroup(_nextGroupId++),
        value['document'] as Map,
      );
    }
    final group = groupId == null
        ? _activeGroup
        : _groups.where((group) => '${group.id}' == groupId).firstOrNull;
    if (group == null) return false;
    return _adoptSharedView(group, value['document'] as Map);
  }

  bool _adoptSharedView(
    _AuxiliaryEditorGroup group,
    Map snapshot, {
    int? index,
  }) {
    if (!_acceptingView ||
        snapshot['businessId'] != AuxiliaryWindowPayload.businessId ||
        snapshot['sharedDocument'] != true ||
        snapshot['documentId'] is! int ||
        snapshot['version'] is! int ||
        snapshot['selectionBase'] is! int ||
        snapshot['selectionExtent'] is! int ||
        snapshot['name'] is! String ||
        snapshot['path'] is! String ||
        snapshot['dirty'] is! bool) {
      return false;
    }
    final core = _doc?.core;
    if (core == null) return false;
    final id = snapshot['documentId'] as int;
    final existing =
        group.tabs.where((tab) => tab.document.id == id).firstOrNull;
    if (existing != null) {
      _activateTab(group, existing);
      return true;
    }
    if (_tabs.length >= _maxTabs) return false;

    AlulaDoc? doc;
    try {
      doc = core.retainDocumentView(id);
      if (doc.version != snapshot['version']) {
        doc.close();
        return false;
      }
      final base = snapshot['selectionBase'] as int;
      final extent = snapshot['selectionExtent'] as int;
      final length = doc.lineOffset(0).totalUtf16Length;
      if (base < 0 || extent < 0 || base > length || extent > length) {
        doc.close();
        return false;
      }
      final input = RustTextInputWindow.openAround(
        doc,
        selectionUtf16: extent,
        maxWindowUtf16: 16384,
        compositionReserveUtf16: 256,
        selection: TextSelection(baseOffset: base, extentOffset: extent),
      );
      final path = snapshot['path'] as String;
      final tab = _newTab(
        AuxiliaryWindowPayload.forDocument(
          path: path.isEmpty ? null : path,
          name: snapshot['name'] as String,
          sharedDocument: true,
          text: '',
          dirty: snapshot['dirty'] as bool,
        ),
        doc,
        input,
      );
      setState(() {
        if (!_groups.contains(group)) _groups.add(group);
        group.add(tab, index: index);
        _activeGroup = group;
      });
      _activateTab(group, tab);
      _publishAuxiliaryFocusContext();
      return true;
    } on Object {
      doc?.close();
      return false;
    }
  }

  void _refreshSharedViews(
    int id, {
    _AuxiliaryEditorTab? except,
    Map? metadata,
  }) {
    var changed = false;
    for (final tab in _tabs) {
      if (identical(tab, except) || tab.document.id != id || !tab.idle) {
        continue;
      }
      if (metadata != null && tab.refreshMetadata(metadata)) {
        changed = true;
        if (identical(_activeTab, tab)) {
          unawaited(_updateNativeWindowTitle(tab.name));
        }
      }
      final selection = tab.input.initialValue.selection;
      final oldInput = tab.input;
      final oldStart = oldInput.startUtf16;
      final dirty = tab.document.isDirty;
      final current = tab.document.lineOffset(0);
      if (current.version != oldInput.version) {
        final base = (oldStart + selection.baseOffset)
            .clamp(0, current.totalUtf16Length);
        final extent = (oldStart + selection.extentOffset)
            .clamp(0, current.totalUtf16Length);
        tab.input = RustTextInputWindow.openAround(
          tab.document,
          selectionUtf16: extent,
          maxWindowUtf16: 16384,
          compositionReserveUtf16: 256,
          selection: TextSelection(baseOffset: base, extentOffset: extent),
        );
        changed = true;
      }
      if (dirty != tab.dirty) {
        tab.dirty = dirty;
        changed = true;
      }
    }
    if (changed && mounted) setState(() {});
  }

  Future<void> _reportReleasedView(
    WindowController owner,
    String source,
    int id,
  ) async {
    try {
      await owner.invokeMethod<void>(auxiliaryViewReleasedMethod, {
        'windowId': source,
        'documentId': id,
      }).timeout(const Duration(seconds: 2));
    } on Object {
      // Native-window disappearance also triggers owner-side cleanup.
    }
  }

  void _notifyDocumentChanged(
      _AuxiliaryEditorTab tab, RustTextInputDelta delta) {
    final owner = _mainWindowController;
    final self = _windowController?.windowId;
    if (owner == null || self == null) return;
    final document = {
      'windowId': self,
      'documentId': tab.document.id,
      'name': tab.name,
      'path': tab.path ?? '',
      'version': delta.version,
      'before': delta.previousSelection?.extentOffset ?? 0,
      'after': delta.selection?.extentOffset ?? 0,
      'operations': delta.operations.map((op) => op.toJson()).toList(),
      'inverse': delta.inverseOperations.map((op) => op.toJson()).toList(),
    };
    _documentEventQueue = _documentEventQueue.then((_) async {
      try {
        await owner
            .invokeMethod<void>(auxiliaryDocumentChangedMethod, document)
            .timeout(const Duration(seconds: 2));
      } on Object {
        // Missing history entries are detected by the document's Rust version.
      }
    });
  }

  Future<void> _requestDocumentAction(
      _AuxiliaryEditorTab tab, String action) async {
    final owner = _mainWindowController;
    final source = _windowController?.windowId;
    if (owner == null || source == null) return;
    tab.inputKey.currentState?.commitComposition();
    if (!tab.ready) return;
    setState(() => _sendingView = true);
    var accepted = false;
    try {
      await _documentEventQueue;
      accepted = await owner.invokeMethod<bool>(auxiliaryDocumentActionMethod, {
            'windowId': source,
            'documentId': tab.document.id,
            'version': tab.document.version,
            'action': action,
            'name': tab.name,
            'path': tab.path ?? '',
          }).timeout(Duration(seconds: action.startsWith('save') ? 120 : 2)) ==
          true;
    } on Object {
      // The window stays open and retains its Rust view if the action fails.
    }
    if (!mounted) return;
    setState(() {
      _sendingView = false;
      _statusMessage = accepted ? '' : '文档操作未完成';
    });
    if (accepted) _refreshSharedViews(tab.document.id);
    if (identical(_activeTab, tab)) _activateTab(_activeGroup, tab);
  }

  void _splitTab(
    _AuxiliaryEditorGroup group,
    _AuxiliaryEditorTab tab, {
    required bool copy,
  }) {
    if (!_acceptingView || _groups.length >= _maxGroups || !tab.ready) return;
    final target = _AuxiliaryEditorGroup(_nextGroupId++);
    if (_adoptSharedView(target, _tabSnapshot(tab)) && !copy) {
      _removeTab(group, tab);
    }
  }

  Future<void> _sendView(
    _AuxiliaryEditorGroup group,
    _AuxiliaryEditorTab tab,
    WindowController target,
    String? groupId, {
    required bool copy,
  }) async {
    if (!_acceptingView || !group.tabs.contains(tab) || !tab.ready) return;
    if (target.windowId == _windowController?.windowId) {
      if (groupId == 'new') {
        _splitTab(group, tab, copy: copy);
        return;
      }
      final destination =
          _groups.where((group) => '${group.id}' == groupId).firstOrNull;
      if (destination == null || identical(destination, group)) return;
      if (_adoptSharedView(destination, _tabSnapshot(tab)) && !copy) {
        _removeTab(group, tab);
      }
      return;
    }
    setState(() => _sendingView = true);
    var accepted = false;
    try {
      accepted = await target.invokeMethod<bool>(auxiliaryReceiveViewMethod, {
            'windowId': _windowController?.windowId,
            'group': groupId,
            'document': _tabSnapshot(tab),
          }).timeout(const Duration(seconds: 2)) ==
          true;
    } on Object {
      // On failure the source view remains open.
    }
    if (!mounted) return;
    setState(() {
      _sendingView = false;
      _statusMessage = accepted ? '' : '目标组未接收文档，源标签已保留';
    });
    if (accepted && !copy) await _releaseTransferredTab(group, tab);
  }

  Future<void> _releaseTransferredTab(
    _AuxiliaryEditorGroup group,
    _AuxiliaryEditorTab tab,
  ) async {
    if (_tabs.length > 1) {
      _removeTab(group, tab);
      return;
    }
    setState(() => _closing = true);
    try {
      await _closeNativeWindow();
    } on Object catch (error) {
      _keepOpenAfterCloseFailure('辅助窗口关闭失败：$error');
    }
  }

  bool _canDropInGroup(
      _AuxiliaryEditorGroup group, AuxiliaryTabDragTicket ticket) {
    return _acceptingView &&
        _groups.contains(group) &&
        (ticket.windowId != _windowController?.windowId ||
            _tabDrag?.ticket.sequence == ticket.sequence);
  }

  Future<void> _dropTab(
    _AuxiliaryEditorGroup group,
    AuxiliaryTabDragTicket ticket, {
    required bool copy,
    _AuxiliaryEditorTab? anchor,
    bool after = false,
  }) async {
    if (!_canDropInGroup(group, ticket)) return;
    final index =
        anchor == null ? group.tabs.length : group.tabs.indexOf(anchor);
    if (index < 0) return;
    var insertion = index + (anchor != null && after ? 1 : 0);
    if (ticket.windowId == _windowController?.windowId) {
      final drag = _tabDrag;
      if (drag == null ||
          !drag.tab.ready ||
          !drag.group.tabs.contains(drag.tab)) {
        return;
      }
      if (identical(drag.group, group)) {
        if (copy) return;
        final sourceIndex = group.tabs.indexOf(drag.tab);
        if (sourceIndex < insertion) insertion--;
        setState(() {
          group.tabs.removeAt(sourceIndex);
          group.tabs.insert(insertion, drag.tab);
        });
        _activateTab(group, drag.tab);
      } else if (_adoptSharedView(group, _tabSnapshot(drag.tab),
              index: insertion) &&
          !copy) {
        _removeTab(drag.group, drag.tab);
      }
      return;
    }

    final source = WindowController.fromWindowId(ticket.windowId);
    var accepted = false;
    try {
      final snapshot = await source
          .invokeMethod<Object?>(
            auxiliaryTabReturnPrepareMethod,
            ticket.sequence,
          )
          .timeout(const Duration(seconds: 2));
      if (snapshot is Map && _canDropInGroup(group, ticket)) {
        final currentIndex =
            anchor == null ? group.tabs.length : group.tabs.indexOf(anchor);
        if (currentIndex >= 0) {
          accepted = _adoptSharedView(
            group,
            snapshot,
            index: currentIndex + (anchor != null && after ? 1 : 0),
          );
        }
      }
    } on Object {
      // No source tab is released without an explicit acceptance.
    } finally {
      try {
        await source.invokeMethod<bool>(auxiliaryTabReturnFinishMethod, {
          'sequence': ticket.sequence,
          'accepted': accepted,
          'copy': copy,
        }).timeout(const Duration(seconds: 2));
      } on Object {
        // Both windows still have independent references to the same document.
      }
    }
  }

  Future<void> _openViewInNewWindow(
    _AuxiliaryEditorGroup group,
    _AuxiliaryEditorTab tab, {
    required bool copy,
  }) async {
    if (!_acceptingView || !group.tabs.contains(tab) || !tab.ready) return;
    setState(() => _sendingView = true);
    var accepted = false;
    try {
      final controller = await openSharedAuxiliaryEditorWindow(
        AuxiliaryWindowPayload.forDocument(
          mainWindowId:
              _mainWindowController?.windowId ?? widget.payload.mainWindowId,
          themeId: _colors.id,
          themeOverrides: _colors.overrides,
          fileIconThemeId: _fileIconThemeId,
          path: tab.path,
          name: tab.name,
          documentId: tab.document.id,
          sharedDocument: true,
          selection: _tabSelection(tab),
          text: '',
          dirty: tab.dirty,
        ),
      );
      accepted = controller != null;
    } on Object {
      // The source remains open if the target engine cannot be started.
    }
    if (!mounted) return;
    setState(() {
      _sendingView = false;
      _statusMessage = accepted ? '' : '新窗口未接收文档，源标签已保留';
    });
    if (accepted && !copy) await _releaseTransferredTab(group, tab);
  }

  Future<void> _chooseTarget(
    BuildContext context,
    _AuxiliaryEditorGroup group,
    _AuxiliaryEditorTab tab, {
    required bool copy,
  }) async {
    final target = await chooseAuxiliaryEditorGroup(context, excludedGroup: (
      windowId: _windowController?.windowId,
      groupId: '${group.id}',
    ));
    if (target == null || !mounted) return;
    await _sendView(group, tab, target.window, target.groupId, copy: copy);
  }

  Future<void> _closeTab(
      _AuxiliaryEditorGroup group, _AuxiliaryEditorTab tab) async {
    if (_tabs.length == 1) {
      await _sendClosedAndDestroy();
      return;
    }
    final owner = _mainWindowController;
    if (owner == null) {
      setState(() => _statusMessage = '主窗口不可用，源标签已保留');
      return;
    }
    await _sendView(group, tab, owner, null, copy: false);
  }

  String _statusMessage = '';

  Future<bool> _sendClosedAndDestroy({
    bool restoreMainFocus = false,
    bool closingWithOwner = false,
  }) async {
    if (_closing || _returningTab || _pendingTransfer != null) return false;
    final tabs = _tabs.toList(growable: false);
    for (final id in tabs.map((tab) => tab.document.id).toSet()) {
      _refreshSharedViews(id);
    }
    if (tabs.any((tab) => !tab.ready)) {
      _keepOpenAfterCloseFailure('请完成当前编辑后再关闭，内容已保留');
      return false;
    }

    final versions = [
      for (final tab in tabs)
        (id: tab.document.id, version: tab.document.lineOffset(0).version),
    ];
    if (!listEquals(_closeReturnVersions, versions)) {
      _closeReturnVersions = versions;
      _closeReturnSequence++;
    }
    final active = _activeTab;
    final dirty = tabs.isEmpty
        ? widget.payload.dirty
        : tabs.any((tab) => tab.dirty || tab.document.isDirty);
    setState(() => _closing = true);
    var confirmed = false;
    const timeout = Duration(seconds: 2);
    try {
      final snapshot = active == null
          ? (widget.payload.toMap()
            ..['selectionBase'] = 0
            ..['selectionExtent'] = 0)
          : _tabSnapshot(active);
      snapshot['sequence'] = _closeReturnSequence;
      if (tabs.length > 1) {
        snapshot['documents'] = [
          for (final tab in tabs)
            if (!identical(tab, active)) _tabSnapshot(tab),
          if (active != null) Map<String, Object?>.of(snapshot),
        ];
      }
      await Future.wait([_focusEventQueue, _documentEventQueue])
          .timeout(timeout);
      final mainController = await _findMainWindowController().timeout(timeout);
      final windowId = _windowController?.windowId;
      if (mainController != null && windowId != null && mounted) {
        snapshot['windowId'] = windowId;
        for (var attempt = 0; attempt < 2; attempt++) {
          try {
            confirmed = await mainController
                    .invokeMethod<bool>(
                        auxiliaryWindowCloseReturnMethod, snapshot)
                    .timeout(timeout) ==
                true;
            break;
          } on TimeoutException {
            // Retry the same snapshot and sequence if the reply was lost.
          }
        }
      }
    } on Object {
      // An unavailable channel cannot authorize releasing unsaved content.
    }

    if (!mounted) return false;
    final requiresReceipt = dirty ||
        closingWithOwner ||
        tabs.length > 1 ||
        tabs.any((tab) => tab.payload.sharedDocument);
    if (requiresReceipt && !confirmed) {
      _keepOpenAfterCloseFailure('主窗口未确认接收当前文档，未保存内容已保留');
      return false;
    }

    Future<bool> finishClose() async {
      if (!mounted) return false;
      if (!listEquals(tabs, _tabs.toList()) ||
          !listEquals(versions, [
            for (final tab in tabs)
              (
                id: tab.document.id,
                version: tab.document.lineOffset(0).version
              ),
          ])) {
        _keepOpenAfterCloseFailure('主窗口未确认接收当前文档，未保存内容已保留');
        return false;
      }
      try {
        await _closeNativeWindow(
            restoreMainFocus: restoreMainFocus && confirmed);
        return true;
      } on Object catch (error) {
        _keepOpenAfterCloseFailure('辅助窗口关闭失败：$error');
        return false;
      }
    }

    if (closingWithOwner) {
      // Reply on the inter-window channel before destroying its engine.
      Timer.run(() => unawaited(finishClose()));
      return true;
    }
    return finishClose();
  }

  void _keepOpenAfterCloseFailure(String message) {
    if (!mounted) return;
    setState(() {
      _closing = false;
      _statusMessage = message;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_closing && !_returningTab && _doc != null) {
        _editorFocus.requestFocus();
      }
    });
  }

  Future<void> _closeNativeWindow({bool restoreMainFocus = false}) async {
    _releaseAuxiliaryLockedScrollHold();
    _detachLockedScrollView();
    final linux = defaultTargetPlatform == TargetPlatform.linux;
    if (linux && mounted) {
      // Remove the native drag regions while the GTK surface is still mapped.
      setState(_releaseDocuments);
      await WidgetsBinding.instance.endOfFrame.timeout(
        const Duration(milliseconds: 500),
        onTimeout: () {},
      );
      try {
        await windowManager.hide();
      } on Exception {
        // The native close still finishes if hiding is unavailable.
      }
    }
    await windowManager.setPreventClose(false);
    if (!linux && mounted) setState(_releaseDocuments);
    if (defaultTargetPlatform == TargetPlatform.windows) {
      if (restoreMainFocus) {
        try {
          await const MethodChannel('alula/auxiliary_close_focus')
              .invokeMethod<void>('restoreMainIfSourceForeground');
        } on Exception {
          // A native activation failure cannot undo the confirmed handoff.
        }
      }
      await windowManager.close();
    } else if (defaultTargetPlatform == TargetPlatform.macOS) {
      // 只关闭本引擎绑定的 NSWindow，忽略发回的关闭通知。
      _closingNativeWindow = true;
      await windowManager.close();
    } else {
      await windowManager.destroy();
    }
  }

  void _releaseDocuments() {
    final tabs = _tabs.toList(growable: false);
    final prepared = _pendingTransfer?.document;
    for (final group in _groups) {
      group.tabs.clear();
      group.active = null;
    }
    _pendingTransfer = null;
    for (final tab in tabs) {
      tab.dispose();
    }
    prepared?.close();
  }

  Future<WindowController?> _findMainWindowController() async {
    final knownMainController = _mainWindowController;
    if (knownMainController != null) return knownMainController;
    final mainWindowId = widget.payload.mainWindowId;
    if (mainWindowId != null) {
      return WindowController.fromWindowId(mainWindowId);
    }
    final controllers = await WindowController.getAll();
    for (final controller in controllers) {
      final payload =
          AuxiliaryWindowPayload.fromArguments(controller.arguments);
      if (!payload.isAuxiliary) return controller;
    }
    return null;
  }

  DragItem? _provideTabDrag(
    DragItemRequest request,
    _AuxiliaryEditorGroup group,
    _AuxiliaryEditorTab tab,
  ) {
    final controller = _windowController;
    if (_closing ||
        _returningTab ||
        _pendingTransfer != null ||
        !_focusContextConnected ||
        controller == null ||
        !group.tabs.contains(tab) ||
        _tabDrag?.completed == false) {
      return null;
    }
    final drag = _AuxiliaryTabDrag(
      AuxiliaryTabDragTicket(controller.windowId, ++_tabDragSequence),
      group,
      tab,
    );
    _tabDrag = drag;
    final completion = request.session.dragCompleted;
    void onComplete() {
      final operation = completion.value;
      if (operation == null) return;
      completion.removeListener(onComplete);
      if (!mounted || !identical(_tabDrag, drag)) return;
      drag.completed = true;
      if (drag.accepted) {
        _closeReturnedTab(drag);
      } else if (drag.snapshot == null &&
          operation != DropOperation.move &&
          operation != DropOperation.copy) {
        _tabDrag = null;
      }
    }

    completion.addListener(onComplete);
    final item = DragItem(localData: drag.ticket.toLocalData());
    final path = tab.path;
    if (path != null) item.add(Formats.fileUri(Uri.file(path)));
    return item;
  }

  Map<String, Object?>? _prepareTabReturn(Object? sequence) {
    final drag = _tabDrag;
    if (!mounted ||
        _closing ||
        _pendingTransfer != null ||
        drag == null ||
        drag.ticket.sequence != sequence ||
        !drag.group.tabs.contains(drag.tab) ||
        !drag.tab.ready) {
      return null;
    }
    if (drag.snapshot case final prepared?) return prepared;

    final snapshot = _tabSnapshot(drag.tab);
    drag.documentVersion = drag.document.version;
    drag.restoreEditorFocus = drag.tab.focus.hasFocus;
    if (drag.restoreEditorFocus) drag.tab.focus.unfocus();
    setState(() => drag.snapshot = snapshot);
    drag.deadline = Timer(const Duration(seconds: 10), () {
      if (mounted && identical(_tabDrag, drag)) {
        _abortTabReturn(drag);
      }
    });
    return snapshot;
  }

  bool _finishTabReturn(Object? arguments) {
    final drag = _tabDrag;
    if (!mounted ||
        arguments is! Map ||
        arguments['accepted'] is! bool ||
        drag == null ||
        drag.snapshot == null ||
        arguments['sequence'] != drag.ticket.sequence) {
      return false;
    }
    if (drag.accepted) return arguments['accepted'] == true;
    if (arguments['accepted'] == true) {
      if (drag.document.lineOffset(0).version != drag.documentVersion) {
        _abortTabReturn(drag);
        return false;
      }
      if (arguments['copy'] == true) {
        _abortTabReturn(drag);
        return true;
      }
      drag.accepted = true;
      if (drag.completed) _closeReturnedTab(drag);
    } else {
      _abortTabReturn(drag);
    }
    return true;
  }

  void _abortTabReturn(_AuxiliaryTabDrag drag) {
    drag.deadline?.cancel();
    setState(() {
      _tabDrag = null;
      if (drag.accepted) {
        _statusMessage = '主窗口已接收文档，源窗口因拖放结束超时仍保留';
      }
    });
    if (drag.restoreEditorFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            !_closing &&
            !_returningTab &&
            _pendingTransfer == null) {
          _editorFocus.requestFocus();
        }
      });
    }
  }

  void _closeReturnedTab(_AuxiliaryTabDrag drag) {
    if (_closing || !identical(_tabDrag, drag)) return;
    drag.deadline?.cancel();
    if (_tabs.length > 1) {
      _tabDrag = null;
      _removeTab(drag.group, drag.tab);
      return;
    }
    _closing = true;
    // GTK emits drag completion while tearing down the drag icon surface.
    // Let the source engine finish a frame before unmapping its native view.
    Future<void> afterDrag() async {
      if (defaultTargetPlatform == TargetPlatform.linux) {
        await WidgetsBinding.instance.endOfFrame.timeout(
          const Duration(seconds: 1),
          onTimeout: () {},
        );
      }
      if (mounted) await _closeNativeWindow();
    }

    unawaited(afterDrag().catchError((Object error) {
      if (!mounted) return;
      setState(() {
        _tabDrag = null;
        _closing = false;
        _statusMessage = '文档已移回主窗口，辅助窗口关闭失败：$error';
      });
    }));
  }

  Widget _buildActiveEditorTab(_AuxiliaryEditorGroup group) {
    return Container(
      key: ValueKey(identical(group, _activeGroup)
          ? 'auxiliary-editor-tab-strip'
          : 'auxiliary-editor-tab-strip-${group.id}'),
      height: 32,
      padding: const EdgeInsets.only(bottom: 1),
      color: _colors['editorGroupHeader.tabsBackground'],
      foregroundDecoration: BoxDecoration(
        border: Border(bottom: _colors.borderSide('editorGroupHeader.tabsBorder')),
      ),
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Semantics(
          container: true,
          role: SemanticsRole.tabBar,
          child: Row(
            children: [
              for (final tab in group.tabs) _buildTab(group, tab),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTab(_AuxiliaryEditorGroup group, _AuxiliaryEditorTab tab) {
    final name = tab.name;
    final selected = identical(group.active, tab);
    final active = selected && identical(group, _activeGroup);
    final tabColors = workbenchTabColors(
      _colors,
      active: selected,
      selected: false,
      focusedGroup: identical(group, _activeGroup),
    );
    final activate = _acceptingView ? () => _activateTab(group, tab) : null;
    final suffix = '${group.id}-${tab.document.id}';
    return AuxiliaryTabDropTarget(
      key: ObjectKey(tab),
      keyPrefix: 'auxiliary-tab-$suffix',
      mode: EditorDropOverlayMode.tab,
      canAccept: (ticket) => _canDropInGroup(group, ticket),
      onDrop: (ticket, after, position, disableSplit, copy) =>
          _dropTab(group, ticket, copy: copy, anchor: tab, after: after),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 31, maxWidth: 320),
        child: Semantics(
          key: ValueKey(
              active ? 'auxiliary-editor-active-tab' : 'auxiliary-tab-$suffix'),
          container: true,
          explicitChildNodes: true,
          role: SemanticsRole.tab,
          enabled: _acceptingView,
          selected: selected,
          label: tab.dirty ? '$name，未保存' : name,
          onTap: activate,
          child: Material(
            color: tabColors.background,
            child: InkWell(
              onTap: activate,
              excludeFromSemantics: true,
              child: Container(
                foregroundDecoration: BoxDecoration(
                  border: Border(
                    top: tabColors.top == null
                        ? BorderSide.none
                        : BorderSide(color: tabColors.top!, width: 2),
                    right: _colors.borderSide('tab.border'),
                    bottom: tabColors.bottom == null
                        ? BorderSide.none
                        : BorderSide(color: tabColors.bottom!),
                  ),
                ),
                padding: const EdgeInsetsDirectional.only(start: 6, end: 6.5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: DragItemWidget(
                        dragItemProvider: (request) =>
                            _provideTabDrag(request, group, tab),
                        allowedOperations: () =>
                            const [DropOperation.move, DropOperation.copy],
                        child: DraggableWidget(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              EditorTabFileIcon(fileName: tab.path ?? name),
                              Flexible(
                                child: ExcludeSemantics(
                                  child: Text(
                                    name,
                                    key: ValueKey(active
                                        ? 'auxiliary-editor-tab-label'
                                        : 'auxiliary-editor-tab-label-$suffix'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: workbenchEditorTabLabelStyle(
                                      defaultTargetPlatform,
                                      auxiliary: true,
                                    ).copyWith(color: tabColors.foreground),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    EditorTabCloseAction(
                      actionKey: ValueKey(active
                          ? 'auxiliary-editor-tab-close'
                          : 'auxiliary-editor-tab-close-$suffix'),
                      enabled: _acceptingView,
                      emphasized: selected,
                      dirty: tab.dirty,
                      width: 20,
                      onPressed: () => unawaited(_closeTab(group, tab)),
                    ),
                    SizedBox(
                      width: 24,
                      child: Builder(
                          builder: (context) => PopupMenuButton<String>(
                                key: ValueKey(
                                    'auxiliary-editor-tab-actions-$suffix'),
                                tooltip: '标签操作',
                                padding: EdgeInsets.zero,
                                iconSize: 15,
                                enabled: _acceptingView,
                                onSelected: (action) {
                                  switch (action) {
                                    case 'split':
                                      _splitTab(group, tab, copy: true);
                                    case 'move':
                                    case 'copy':
                                      unawaited(_chooseTarget(
                                          context, group, tab,
                                          copy: action == 'copy'));
                                    case 'new':
                                      unawaited(_openViewInNewWindow(group, tab,
                                          copy: false));
                                    case 'copyNew':
                                      unawaited(_openViewInNewWindow(group, tab,
                                          copy: true));
                                  }
                                },
                                itemBuilder: (_) => [
                                  PopupMenuItem(
                                    value: 'split',
                                    enabled: _groups.length < _maxGroups &&
                                        _tabs.length < _maxTabs,
                                    child: const Text('拆分到新编辑器组'),
                                  ),
                                  const PopupMenuItem(
                                      value: 'move', child: Text('移动到编辑器组…')),
                                  const PopupMenuItem(
                                      value: 'copy', child: Text('复制到编辑器组…')),
                                  const PopupMenuItem(
                                      value: 'new', child: Text('移到新窗口')),
                                  const PopupMenuItem(
                                      value: 'copyNew',
                                      child: Text('在新窗口打开副本')),
                                ],
                              )),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEditorGroup(_AuxiliaryEditorGroup group, bool inputLocked) {
    final tab = group.active;
    if (tab == null) return const SizedBox.expand();
    final doc = tab.document;
    final path = tab.path;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_compactMode) _buildActiveEditorTab(group),
        if (!_compactMode && path != null)
          _AuxiliaryResourceBar(
            path: path,
            name: tab.name,
            onTap: inputLocked ? null : tab.focus.requestFocus,
          ),
        Expanded(
          child: AuxiliaryTabDropTarget(
            keyPrefix: 'auxiliary-group-${group.id}',
            mode: EditorDropOverlayMode.group,
            canAccept: (ticket) => _canDropInGroup(group, ticket),
            onDrop: (ticket, after, position, disableSplit, copy) =>
                _dropTab(group, ticket, copy: copy),
            child: Padding(
              padding: _compactMode
                  ? EdgeInsets.zero
                  : const EdgeInsets.symmetric(horizontal: 8),
              child: Focus(
                canRequestFocus: !inputLocked,
                descendantsAreFocusable: !inputLocked,
                onFocusChange: (focused) {
                  if (focused &&
                      _acceptingView &&
                      !identical(_activeGroup, group)) {
                    _activateTab(group, tab);
                  }
                },
                child: AbsorbPointer(
                  absorbing: inputLocked,
                  child: RustTextInputField(
                    key: tab.inputKey,
                    inputWindow: tab.input,
                    focusNode: tab.focus,
                    scrollController: tab.scroll,
                    tabSize: 4,
                    semanticsLabel: '${tab.name} 辅助窗口编辑器',
                    style: workbenchEditorTextStyle(defaultTargetPlatform, _colors),
                    colors: workbenchEditorInputColors(_colors),
                    minimumGutterWidth:
                        workbenchEditorGutterWidth(defaultTargetPlatform),
                    decoration: workbenchEditorDecoration,
                    fitTextViewport: true,
                    onDelta: (delta) {
                      if (!mounted || !group.tabs.contains(tab)) return;
                      final selection = delta.selection;
                      if (identical(_activeTab, tab) &&
                          selection != null &&
                          (delta.operations.isNotEmpty ||
                              delta.previousSelection?.extentOffset !=
                                  selection.extentOffset)) {
                        final position = doc.positionAt(selection.extentOffset);
                        _caretPosition.value = (
                          line: position.line + 1,
                          column: position.character + 1,
                        );
                      }
                      if (delta.operations.isEmpty) return;
                      final dirty = doc.isDirty;
                      if (tab.dirty != dirty) setState(() => tab.dirty = dirty);
                      _refreshSharedViews(doc.id, except: tab);
                      _notifyDocumentChanged(tab, delta);
                    },
                    onError: (error) {
                      if (mounted) {
                        setState(() => _statusMessage = '编辑错误：$error');
                      }
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final doc = _doc;
    final inputLocked = _closing || _pendingTransfer != null || _returningTab;
    _scheduleLockedScrollView();
    final titleHeight = _compactMode ? 30.0 : 35.0;
    final chrome = widget.windowChrome;
    final showCaptionButtons = chrome?.usesCustomWindowControls ?? false;
    final useClientResize = showCaptionButtons &&
        chrome?.targetPlatform == TargetPlatform.linux &&
        !_maximized;
    final captionButtonWidth =
        showCaptionButtons ? chrome!.captionButtonWidth : 30.0;
    final titleActionConstraints = BoxConstraints.tightFor(
      width: 30,
      height: titleHeight,
    );
    final isMac = defaultTargetPlatform == TargetPlatform.macOS;
    final titleForeground = _colors['titleBar.activeForeground'] ?? _colors.foreground;
    final hasFolder = _activeTab?.path != null;
    final statusForeground = _colors[hasFolder
        ? 'statusBar.foreground'
        : 'statusBar.noFolderForeground'] ?? _colors.foreground;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      themeAnimationDuration: Duration.zero,
      theme: withWorkbenchTypography(
        ThemeData.dark(useMaterial3: false).copyWith(extensions: [_colors]),
      ),
      builder: (context, child) => FileIconThemeScope(
        themeId: _fileIconThemeId,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.f6, includeRepeats: false):
                _cycleAuxiliaryFocus,
            const SingleActivator(
              LogicalKeyboardKey.f6,
              shift: true,
              includeRepeats: false,
            ): _cycleAuxiliaryFocus,
            const SingleActivator(LogicalKeyboardKey.f1, includeRepeats: false):
                () => unawaited(_showCompactCommandPalette()),
            SingleActivator(
              LogicalKeyboardKey.keyP,
              control: !isMac,
              meta: isMac,
              shift: true,
              includeRepeats: false,
            ): () => unawaited(_showCompactCommandPalette()),
          },
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _handleEditorGroupOrderKey,
            child: useClientResize
                ? DragToResizeArea(resizeEdgeSize: 5, child: child!)
                : child!,
          ),
        ),
      ),
      home: Scaffold(
        backgroundColor: _colors['editor.background'],
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              key: const ValueKey('auxiliary-title-row'),
              color: _colors['titleBar.activeBackground'],
              foregroundDecoration: BoxDecoration(
                border: Border(bottom: _colors.borderSide('titleBar.border')),
              ),
              height: titleHeight,
              padding: showCaptionButtons
                  ? EdgeInsets.zero
                  : const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  if (showCaptionButtons)
                    Expanded(
                      child: GestureDetector(
                        key: const ValueKey('auxiliary-title-drag-region'),
                        behavior: HitTestBehavior.opaque,
                        onPanStart: (_) =>
                            unawaited(windowManager.startDragging()),
                        onDoubleTap: _toggleMaximized,
                        child: const SizedBox.expand(),
                      ),
                    )
                  else
                    const Spacer(),
                  Semantics(
                    key: const ValueKey('auxiliary-compact-mode-semantics'),
                    container: true,
                    excludeSemantics: true,
                    label: '紧凑模式',
                    button: true,
                    toggled: _compactMode,
                    onTap: _runCompactLayoutAction,
                    child: IconButton(
                      key: const ValueKey('auxiliary-compact-mode-button'),
                      tooltip: _compactMode ? '退出紧凑模式' : '启用紧凑模式',
                      onPressed: _runCompactLayoutAction,
                      icon: Icon(
                        _compactMode ? Icons.fullscreen_exit : Icons.fullscreen,
                        size: 14,
                      ),
                      color: titleForeground,
                      constraints: titleActionConstraints,
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.standard,
                    ),
                  ),
                  Semantics(
                    key: const ValueKey('auxiliary-always-on-top-semantics'),
                    container: true,
                    excludeSemantics: true,
                    label: '始终置顶',
                    button: true,
                    toggled: _alwaysOnTop,
                    enabled: _alwaysOnTop != null && !_changingAlwaysOnTop,
                    onTap: _alwaysOnTop != null && !_changingAlwaysOnTop
                        ? _toggleAlwaysOnTop
                        : null,
                    child: IconButton(
                      key: const ValueKey('auxiliary-always-on-top-button'),
                      tooltip: _changingAlwaysOnTop
                          ? '正在切换置顶状态'
                          : _alwaysOnTop == null
                              ? '置顶状态不可用'
                              : _alwaysOnTop!
                                  ? '取消始终置顶'
                                  : '始终置顶',
                      onPressed: _alwaysOnTop != null && !_changingAlwaysOnTop
                          ? _toggleAlwaysOnTop
                          : null,
                      icon: const Icon(Icons.push_pin_outlined, size: 14),
                      selectedIcon: const Icon(Icons.push_pin, size: 14),
                      isSelected: _alwaysOnTop ?? false,
                      color: titleForeground,
                      constraints: titleActionConstraints,
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.standard,
                    ),
                  ),
                  if (showCaptionButtons) ...[
                    WindowCaptionButton(
                      width: captionButtonWidth,
                      tooltip: '最小化',
                      icon: Icons.horizontal_rule,
                      onPressed: windowManager.minimize,
                    ),
                    WindowCaptionButton(
                      width: captionButtonWidth,
                      tooltip: _maximized ? '向下还原' : '最大化',
                      icon: _maximized
                          ? Icons.filter_none
                          : Icons.crop_square_outlined,
                      onPressed: _toggleMaximized,
                    ),
                  ],
                  IconButton(
                    key: const ValueKey('auxiliary-close-button'),
                    tooltip: '移回主窗口并关闭',
                    onPressed: inputLocked || (doc == null && !showCaptionButtons)
                        ? null
                        : () {
                            unawaited(_sendClosedAndDestroy(
                              restoreMainFocus: showCaptionButtons,
                            ));
                          },
                    icon: Icon(Icons.close, size: 14,
                        color: inputLocked ? _colors['disabledForeground'] : titleForeground),
                    constraints: BoxConstraints.tightFor(
                      width: captionButtonWidth,
                      height: titleHeight,
                    ),
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.standard,
                  ),
                ],
              ),
            ),
            if (_statusMessage.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(_statusMessage,
                    style:
                        TextStyle(fontSize: 11, color: Colors.orange.shade300)),
              ),
            if (_windowStateError != null)
              Semantics(
                key: const ValueKey('auxiliary-window-state-error'),
                container: true,
                liveRegion: true,
                label: _windowStateError!,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: ExcludeSemantics(
                    child: Text(
                      _windowStateError!,
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.orange.shade300,
                      ),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: Row(
                children: [
                  for (final group in _groups)
                    Expanded(
                      key: ValueKey(group.id),
                      child: _buildEditorGroup(group, inputLocked),
                    ),
                ],
              ),
            ),
            if (!_compactMode && doc != null)
              Focus(
                key: const ValueKey('auxiliary-status-bar-focus'),
                focusNode: _statusBarFocus,
                skipTraversal: true,
                child: ListenableBuilder(
                  listenable: Listenable.merge([_statusBarFocus, _auxiliaryChord]),
                  builder: (context, _) => Container(
                    height: 22,
                    color: _colors[hasFolder ? 'statusBar.background' : 'statusBar.noFolderBackground']
                        ?? _colors.background,
                    foregroundDecoration: _statusBarFocus.hasPrimaryFocus
                        ? BoxDecoration(
                            border: Border.fromBorderSide(
                              _colors.borderSide('statusBar.focusBorder'),
                            ),
                          )
                        : null,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (_auxiliaryChord.value case final hint?)
                          Expanded(
                            child: Text(hint,
                                style: TextStyle(color: statusForeground),
                                overflow: TextOverflow.ellipsis),
                          ),
                        ValueListenableBuilder(
                          valueListenable: _caretPosition,
                          builder: (context, position, _) => Text(
                            '行 ${position.line}，列 ${position.column}',
                            key: const ValueKey('auxiliary-status-position'),
                            style: TextStyle(fontSize: 11, color: statusForeground),
                          ),
                        ),
                        if (_lockedScrolling) ...[
                          const SizedBox(width: 8),
                          LockedScrollingStatusItem(
                            onToggle: () => unawaited(
                                _requestLockedScrolling(toggle: true)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AuxiliaryResourceBar extends StatelessWidget {
  const _AuxiliaryResourceBar({
    required this.path,
    required this.name,
    required this.onTap,
  });

  final String path;
  final String name;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = WorkbenchColors.of(context);
    return Material(
        color: colors['breadcrumb.background'],
        child: SizedBox(
          height: 22,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Tooltip(
              message: path,
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      EditorTabFileIcon(fileName: path),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          name,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: colors['breadcrumb.foreground'] ?? colors.foreground,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
  }
}

class _AuxiliaryTabDrag {
  _AuxiliaryTabDrag(this.ticket, this.group, this.tab);

  final AuxiliaryTabDragTicket ticket;
  final _AuxiliaryEditorGroup group;
  final _AuxiliaryEditorTab tab;
  AlulaDoc get document => tab.document;
  Map<String, Object?>? snapshot;
  Timer? deadline;
  int? documentVersion;
  bool completed = false;
  bool accepted = false;
  bool restoreEditorFocus = false;
}
