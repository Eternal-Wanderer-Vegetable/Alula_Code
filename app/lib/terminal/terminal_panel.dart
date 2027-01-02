import 'dart:async';
import 'package:flutter/gestures.dart'
    show HitTestResult, kMiddleMouseButton, kPrimaryButton;
import 'package:flutter/rendering.dart' show RenderMetaData;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../bridge/alula_terminal.dart';
import '../workbench/layout_model.dart';
import '../workbench/workbench_colors.dart';
import '../workbench/product_icon_theme.dart';
import 'terminal_grid_painter.dart';
import 'terminal_environment.dart';
import 'terminal_changes.dart';
import 'terminal_identity.dart';
import 'terminal_history.dart';
import 'terminal_links.dart';
import 'terminal_suggest.dart';
import 'terminal_view_controller.dart';
import 'terminal_viewport.dart';
import 'terminal_keys.dart';
import 'terminal_integration.dart';

part 'terminal_tabs.dart';
part 'terminal_splits.dart';
part 'terminal_dimensions.dart';
part 'terminal_drag.dart';

const focusTerminalTabsCommand = 'workbench.action.terminal.focusTabs';
const killTerminalTabsCommand = 'workbench.action.terminal.killActiveTab';

const quickOpenTerminalCommand = 'workbench.action.quickOpenTerm';
const toggleTerminalCommand = 'workbench.action.terminal.toggleTerminal';
const newTerminalCommand = 'workbench.action.terminal.new';
const focusTerminalCommand = 'workbench.action.terminal.focus';
const nextTerminalCommand = 'workbench.action.terminal.focusNext';
const previousTerminalCommand = 'workbench.action.terminal.focusPrevious';
const closeTerminalCommand = 'workbench.action.terminal.kill';
const switchTerminalCommand = 'workbench.action.terminal.switchTerminal';

const relaunchTerminalCommand = 'workbench.action.terminal.relaunch';
const killAllTerminalsCommand = 'workbench.action.terminal.killAll';

class PanelTerminal {
  PanelTerminal(this.id, this.name, this.waitMessage, this.identity,
      TerminalBridge bridge, VoidCallback changed,
      {this.isWindowActive,
      TerminalHistory? history,
      List<TerminalCompletionProvider> providers = const [],
      TerminalSuggestContext Function(PanelTerminal)? suggestContext,
      this.readFont,
      this.readColors,
      this.linkContext,
      this.openLink,
      this.keyHandler,
      this.onRecent,
      this.zoom,
      this.explorerCwd,
      this.splitDirectory,
      required this.focus,
      required this.initialCwd,
      required this.integration,
      required this.snapshot})
      : resourceUri = snapshot?.resourceUri,
        root = snapshot?.root,
        pid = bridge.ready.data['pid'] as int,
        controller = TerminalViewController(bridge,
            launch: integration,
            history: history?.session(_shellType(identity))) {
    suggestions = TerminalSuggestions(
        controller,
        () =>
            suggestContext?.call(this) ??
            (
              focused: false,
              trusted: false,
              version: 0,
              settings: const TerminalSuggestSettings()
            ),
        shellType,
        initialCwd,
        providers);
    if (suggestions.providers.isNotEmpty) {
      controller.onInputAccepted = suggestions.input;
      focus.addListener(suggestions.validate);
    }
    var capabilities = controller.screen.integration;
    var timedOut = controller.integrationTimedOut;
    var last = controller.screen.title;
    identity.updateSequence(last);
    controller.addListener(() {
      final next = controller.screen.title;
      final titleChanged = next != last && identity.updateSequence(next);
      last = next;
      if (titleChanged ||
          capabilities != controller.screen.integration ||
          timedOut != controller.integrationTimedOut) {
        capabilities = controller.screen.integration;
        timedOut = controller.integrationTimedOut;
        changed();
      }
    });
  }
  late final TerminalSuggestions suggestions;
  final IntegrationLaunch integration;
  final TerminalIdentity identity;
  String get shellType => _shellType(identity);
  static String _shellType(TerminalIdentity identity) =>
      switch (identity.process.toLowerCase()) {
        'powershell' || 'pwsh' => 'pwsh',
        final process => process,
      };
  TerminalEnvironmentSnapshot? snapshot;
  String? environmentChanges;
  String get environmentStatus => environmentChanges == null
      ? '环境贡献已生效'
      : '环境已变化，重新启动后生效。$environmentChanges';
  String get details => [
        label,
        if (identity.description.isNotEmpty) identity.description,
        '配置：${identity.profile}',
        '进程：${identity.process} (PID $pid)',
        if (identity.sequence.isNotEmpty && identity.sequence != identity.title)
          'OSC：${identity.sequence}',
        if (!controller.closed &&
            (environmentChanges != null || (snapshot?.count ?? 0) != 0))
          environmentStatus,
        if (!controller.closed)
          'Shell 集成：${controller.screen.integration.describe(integration.mode, controller.integrationTimedOut)}',
        if (!controller.closed) '运行中'
      ].join('\n');
  final int id;
  final String name;
  final int pid;
  final String? waitMessage;
  final String? explorerCwd;
  final String initialCwd;
  final String? resourceUri, root;
  final SplitDirectory? splitDirectory;
  final FocusNode focus;
  final bool Function(PanelTerminal)? isWindowActive;
  final TerminalFontSettings Function()? readFont;
  final TerminalAppearance Function(PanelTerminal)? readColors;
  final TerminalLinkContext Function(PanelTerminal)? linkContext;
  final void Function(PanelTerminal, TerminalPosition)? openLink;
  final TerminalKeyHandler? keyHandler;
  final void Function(PanelTerminal, bool)? onRecent;
  final ValueChanged<int>? zoom;
  // The two fixed-grid scroll positions belong to the session even when
  // moving it between different split trees destroys its old viewport.
  PageStorageBucket _gridScroll = PageStorageBucket();
  int? _cols, _rows;
  int? get fixedCols => _cols;
  int? get fixedRows => _rows;

  void _setDimensions(int? cols, int? rows) {
    if (_cols != cols || _rows != rows) _gridScroll = PageStorageBucket();
    _cols = cols;
    _rows = rows;
    identity.setDimensions(cols, rows);
  }

  bool get waiting => waitMessage != null && controller.closed;
  final TerminalViewController controller;
  late final links = TerminalLinkDetector(controller,
      () => linkContext?.call(this) ?? TerminalLinkContext(cwd: initialCwd));
  String get label {
    final status = controller.exit?['code'] ?? controller.error;
    return '$id: ${identity.title}${status == null ? '' : ' · 已退出 ($status)'}';
  }
}

/// Per-window ownership is independent of the panel's mount location.
/// Retain the last frame of an exited session until the user dismisses it.
class TerminalPanelModel extends ChangeNotifier {
  TerminalPanelModel(
      {required this.onExit,
      required this.onEnvironmentChanged,
      this.history,
      this.providers = const [],
      this.suggestContext,
      this.readFont,
      this.readColors,
      this.linkContext,
      this.openLink,
      this.keyHandler,
      this.onRecent,
      this.zoom,
      this.isWindowActive}) {
    _contributions = TerminalContributions(onEnvironmentChanged);
    _emptyFocus.addListener(_changed);
    tabFocus.addListener(_changed);
  }
  final void Function(PanelTerminal session) onExit;
  final VoidCallback onEnvironmentChanged;
  final TerminalHistory? history;
  final List<TerminalCompletionProvider> providers;
  final TerminalSuggestContext Function(PanelTerminal)? suggestContext;
  final bool Function(PanelTerminal)? isWindowActive;
  final TerminalFontSettings Function()? readFont;
  final TerminalAppearance Function(PanelTerminal)? readColors;
  final TerminalLinkContext Function(PanelTerminal)? linkContext;
  final void Function(PanelTerminal, TerminalPosition)? openLink;
  final TerminalKeyHandler? keyHandler;
  final void Function(PanelTerminal, bool)? onRecent;
  final ValueChanged<int>? zoom;
  late TerminalContributions _contributions;
  TerminalContributions get contributions => _contributions;
  Future<void>? get pendingLaunch => _starting;
  static int _nextWindow = 0;
  int _generation = 0;
  ({
    String name,
    String? waitMessage,
    String? explorerCwd,
    SplitDirectory? splitDirectory,
    PanelTerminal? parent,
    PanelTerminal? replace,
    bool editor
  })? failed;
  PanelTerminal? _restarting;
  void dismissFailure() {
    _problem = null;
    failed = null;
    _changed();
  }

  final window = ++_nextWindow;
  final _emptyFocus = FocusNode(debugLabel: 'empty terminal');
  FocusNode get focus => active?.focus ?? _emptyFocus;

  final _groups = <_TerminalGroup>[];
  final _editors = <PanelTerminal>[];

  // A single window owns each process. Only panel sessions participate in
  // group selection, tab navigation and panel drag operations.
  List<PanelTerminal> get allSessions =>
      List.unmodifiable([..._items, ..._editors]);
  List<PanelTerminal> get editorSessions => List.unmodifiable(_editors);
  bool inEditor(PanelTerminal item) => _editors.contains(item);
  bool _owns(PanelTerminal item) => inEditor(item) || _groupOf(item) != null;

  _TerminalGroup? _current;
  int get groupCount => _groups.length;

  String viewLabel(PanelTerminal item) {
    if (inEditor(item)) return item.label;
    final group = _groupOf(item)!;
    return '${_groups.indexOf(group) + 1}.${group.panes.indexOf(item) + 1}: ${item.identity.title}';
  }

  // A picker can switch or remove the original pane while it stays open.
  FocusNode? Function()? pickerReturn(FocusNode? original) =>
      original == focus ? () => _disposed ? null : focus : null;

  List<PanelTerminal> get activePanes =>
      List.unmodifiable(_current?.panes ?? const []);
  List<PanelTerminal> get _items =>
      [for (final group in _groups) ...group.panes];
  _TerminalGroup? _groupOf(PanelTerminal item) =>
      _groups.where((group) => group.panes.contains(item)).firstOrNull;
  PanelTerminal? get _active => _current?.active;
  set _active(PanelTerminal? item) {
    if (item == null) {
      _current = null;
      return;
    }
    _current = _groupOf(item)!;
    _current!.active = item;
  }

  void _watchFocus(FocusNode node) {
    node.addListener(() {
      final item = allSessions.where((s) => s.focus == node).firstOrNull;
      if (_disposed || item == null) return;
      if (node.hasFocus &&
          _active != item &&
          _current?.panes.contains(item) == true) {
        select(item.id);
      } else {
        _changed();
      }
    });
  }

  final tabFocus = FocusNode(debugLabel: 'terminal tabs');
  final _selectedIds = <int>{};
  int? _anchorId;
  int? _cursorId;
  double _horizontalWidth = 120, _verticalWidth = 46;
  bool tabsNarrow = false;
  bool tabsMouse = false;
  bool closingTabs = false;
  List<PanelTerminal> get selectedTabs =>
      _items.where((item) => _selectedIds.contains(item.id)).toList();
  PanelTerminal? get tabCursor =>
      _items.where((item) => item.id == _cursorId).firstOrNull ?? _active;

  void _singleTab(PanelTerminal item) {
    _active = item;
    _cursorId = _anchorId = item.id;
    _selectedIds
      ..clear()
      ..add(item.id);
  }

  void pickTab(PanelTerminal item,
      {bool extend = false, bool toggle = false, bool cursorOnly = false}) {
    final end = _items.indexOf(item);
    if (end < 0) return;
    _cursorId = item.id;
    if (!cursorOnly) {
      failed = null;
      _problem = null;
      final start = _items.indexWhere((value) => value.id == _anchorId);
      if (extend && start >= 0) {
        final range = start < end
            ? _items.getRange(start, end + 1)
            : _items.getRange(end, start + 1);
        _selectedIds
          ..clear()
          ..addAll(range.map((s) => s.id));
        _active = item;
      } else if (toggle) {
        if (_selectedIds.contains(item.id) && _selectedIds.length > 1) {
          _selectedIds.remove(item.id);
          if (_active == item) _active = selectedTabs.last;
          _cursorId = _anchorId = _active!.id;
        } else {
          _selectedIds.add(item.id);
          _anchorId = item.id;
          _active = item;
        }
      } else {
        _singleTab(item);
      }
    }
    _changed();
  }

  void selectAllTabs() {
    if (_items.isEmpty) return;
    _selectedIds.addAll(_items.map((item) => item.id));
    _changed();
  }

  List<PanelTerminal> tabTargets([PanelTerminal? row]) {
    final target = row ?? tabCursor;
    if (target == null || !_items.contains(target)) return [];
    return _selectedIds.contains(target.id) ? selectedTabs : [target];
  }

  void resizeTabs(bool vertical, double width) {
    final next = width < 63 ? 46.0 : width.clamp(80.0, 500.0).toDouble();
    if (vertical) {
      _verticalWidth = next;
    } else {
      _horizontalWidth = next;
    }
    _changed();
  }

  final _closing = <Future<void>>{};
  Future<void>? _starting;
  int _sequence = 0;
  int _epoch = 0;
  bool _disposed = false;
  String? _problem;

  PanelTerminal? get active => _active;
  List<PanelTerminal> get items => List.unmodifiable(_items);
  bool get starting => _starting != null;
  bool get created => _sequence > 0;
  String? get problem => _problem;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void setDimensions(PanelTerminal item, int? cols, int? rows) {
    if (!_owns(item) ||
        item.controller.closed ||
        !validTerminalDimensions(cols, rows)) {
      return;
    }
    item._setDimensions(cols, rows);
    _changed();
  }

  Future<bool> toggleContentWidth(PanelTerminal item,
      {required double cellWidth}) async {
    if (!_owns(item) || item.controller.closed) return false;
    if (item.fixedCols != null) {
      setDimensions(item, null, null);
      return true;
    }
    final rows = item.fixedRows;
    final int width;
    try {
      width = await item.controller.contentWidth();
    } on TerminalFailure {
      return false;
    }
    if (!_owns(item) ||
        item.controller.closed ||
        item.fixedCols != null ||
        item.fixedRows != rows) {
      return false;
    }
    final max = (4096 / cellWidth).floor().clamp(1, 32768 ~/ (rows ?? 1));
    final proposed = width.clamp(1, max);
    if (proposed > item.controller.screen.cols) {
      setDimensions(item, proposed, rows);
    }
    return true;
  }

  void updateIdentity(
      PanelTerminal session, void Function(TerminalIdentity) edit) {
    if (!_owns(session)) return;
    edit(session.identity);
    _changed();
  }

  Future<void> launch(String name,
      Future<TerminalLaunchPlan> Function() resolve, bool Function() isCurrent,
      {required TerminalIdentity Function(TerminalLaunchPlan) identify,
      PanelTerminal? replace,
      PanelTerminal? parent,
      SplitDirectory? splitDirectory,
      ValueChanged<PanelTerminal>? onCreated,
      String? explorerCwd,
      bool activate = true,
      bool editor = false,
      String? waitMessage}) async {
    if (_disposed || starting || replace != null && !_owns(replace)) {
      return;
    }
    final epoch = _epoch;
    bool valid() =>
        !_disposed &&
        epoch == _epoch &&
        isCurrent() &&
        (parent == null || _items.contains(parent)) &&
        (replace == null || _owns(replace));
    _problem = null;
    failed = null;
    final completer = Completer<void>();
    _starting = completer.future;
    _changed();
    try {
      if (replace == null && _items.length + _editors.length >= 16) {
        throw const TerminalFailure('SessionLimit');
      }
      final plan = await resolve();
      if (!valid()) return;
      final id = replace?.id ?? (_sequence + 1);
      final identity = identify(plan);
      if (replace != null) identity.copyOverrides(replace.identity);
      final size = replace?.controller.screen;
      if (replace != null) {
        // Leave the pane in the group until the process has released its
        // native id. Neighbors can exit without invalidating a saved index.
        _restarting = replace;
        await replace.controller.close();
        if (!valid()) return;
      }
      final bridge = await plan.open(
          terminal: id,
          generation: ++_generation,
          isCurrent: valid,
          cols: size?.cols ?? 80,
          rows: size?.height ?? 24);
      if (!valid()) {
        await bridge.release();
        return;
      }
      final session = PanelTerminal(
          id, name, waitMessage, identity, bridge, _changed,
          history: history,
          isWindowActive: isWindowActive,
          readFont: readFont,
          readColors: readColors,
          providers: providers,
          suggestContext: suggestContext,
          linkContext: linkContext,
          openLink: openLink,
          keyHandler: keyHandler,
          onRecent: onRecent,
          zoom: zoom,
          focus: replace?.focus ?? FocusNode(debugLabel: 'terminal input'),
          explorerCwd: explorerCwd,
          initialCwd: plan.cwd,
          splitDirectory: splitDirectory,
          integration: plan.integration,
          snapshot: plan.snapshot);
      if (replace != null) {
        _swapPane(replace, session);
        await _release(replace);
        return;
      }
      _sequence = id;
      if (editor) {
        _editors.add(session);
      } else if (parent == null) {
        _groups.add(_TerminalGroup(session));
      } else {
        final group = _groupOf(parent)!;
        group.panes.insert(group.panes.indexOf(parent) + 1, session);
        group.distribute();
      }
      _watchFocus(session.focus);
      onCreated?.call(session);
      if (!editor && (activate || _active == null)) _singleTab(session);
      _watchExit(session);
    } on TerminalLaunchException catch (e) {
      if (valid()) _problem = '终端启动失败（${e.issue.name}）';
    } on TerminalFailure catch (e) {
      if (valid()) _problem = '终端启动失败（${e.code}）';
    } catch (_) {
      if (valid()) _problem = '终端启动失败，请检查配置和工作目录';
    } finally {
      if (_problem != null && valid()) {
        failed = (
          name: name,
          waitMessage: waitMessage,
          explorerCwd: explorerCwd,
          splitDirectory: splitDirectory,
          parent: parent,
          replace: replace,
          editor: replace == null ? editor : inEditor(replace)
        );
      }
      final closed = _restarting;
      _restarting = null;
      if (closed != null && !valid() && _owns(closed)) {
        await remove(closed);
      }
      _starting = null;
      completer.complete();
      _changed();
    }
  }

  void _watchExit(PanelTerminal session) {
    unawaited(session.controller.done.then((_) {
      if (_disposed || _restarting == session || !_owns(session)) {
        return;
      }
      if (session.waiting) {
        session.snapshot = null;
        session.environmentChanges = null;
        _changed();
      } else {
        onExit(session);
      }
    }));
  }

  void reportEnvironment(PanelTerminal item, String? changes) {
    if (!_owns(item) || item.environmentChanges == changes) return;
    item.environmentChanges = changes;
    _changed();
  }

  void retainRoots(List<String> roots) {
    _contributions.retainRoots(roots);
    for (final item in allSessions) {
      final root = item.root;
      if (root != null && !roots.contains(root)) unawaited(remove(item));
    }
  }

  /// Keep the live session until its replacement is ready. An intervening
  /// keystroke, foreground job or newer revision cancels the swap.
  Future<void> refreshEnvironment(PanelTerminal old, TerminalLaunchPlan plan,
      bool Function() isCurrent) async {
    bool valid() =>
        !_disposed &&
        _owns(old) &&
        isCurrent() &&
        !old.controller.closed &&
        !old.controller.hasWrittenData;
    if (starting || !valid()) return;
    final pending = Completer<void>();
    _starting = pending.future;
    _changed();
    TerminalBridge? replacement;
    try {
      if (await old.controller.hasChildProcesses() || !valid()) return;
      final generation = ++_generation;
      final screen = old.controller.screen;
      // The native host reserves (window,terminal) until release. Use a
      // disjoint internal id for the overlapping lifetime, keeping the UI id.
      replacement = await plan.open(
          terminal: (1 << 32) + generation,
          generation: generation,
          isCurrent: valid,
          cols: screen.cols,
          rows: screen.height);
      if (!valid() || await old.controller.hasChildProcesses() || !valid()) {
        return;
      }
      final session = PanelTerminal(old.id, old.name, old.waitMessage,
          old.identity, replacement, _changed,
          history: history,
          isWindowActive: isWindowActive,
          readFont: readFont,
          readColors: readColors,
          providers: providers,
          suggestContext: suggestContext,
          linkContext: linkContext,
          openLink: openLink,
          keyHandler: keyHandler,
          onRecent: onRecent,
          zoom: zoom,
          focus: old.focus,
          explorerCwd: old.explorerCwd,
          initialCwd: plan.cwd,
          splitDirectory: old.splitDirectory,
          integration: plan.integration,
          snapshot: plan.snapshot);
      replacement = null;
      _swapPane(old, session);
      _changed();
      await _release(old);
    } on TerminalFailure {
      // Quota or launch failure leaves the change warning and manual action.
    } on TerminalLaunchException {
      // A newer revision owns the next update.
    } finally {
      try {
        await replacement?.release();
      } finally {
        _starting = null;
        pending.complete();
        _changed();
      }
    }
  }

  void _swapPane(PanelTerminal old, PanelTerminal session) {
    final index = _editors.indexOf(old);
    if (index >= 0) {
      _editors[index] = session;
    } else {
      final group = _groupOf(old)!;
      group.panes[group.panes.indexOf(old)] = session;
      if (group.active == old) group.active = session;
    }
    session._setDimensions(old.fixedCols, old.fixedRows);
    // The replacement inherits the pane's mounted node and its listener.
    _watchExit(session);
  }

  void select(int id) {
    final session = _items.where((item) => item.id == id).firstOrNull;
    if (session == null) return;
    _singleTab(session);
    failed = null;
    _problem = null;
    _changed();
  }

  void cycle(int step) {
    final group = _current;
    if (group == null) return;
    select(_groups[(_groups.indexOf(group) + step) % _groups.length].active.id);
  }

  void cyclePane(int step) {
    final group = _current;
    if (group == null) return;
    final panes = group.panes;
    select(panes[(panes.indexOf(group.active) + step) % panes.length].id);
  }

  void unsplit() {
    final group = _current;
    if (group == null || group.panes.length < 2 || starting) return;
    final moved = group.active;
    group.detach(moved);
    _groups.add(_TerminalGroup(moved));
    select(group.active.id);
  }

  void equalizePanes() {
    _current?.distribute();
    _changed();
  }

  static double resizeStep(bool horizontal, TerminalMetrics metrics) {
    return 4 * (horizontal ? metrics.width : metrics.height);
  }

  void resizePane(double delta) {
    final group = _current;
    if (group == null || group.panes.length < 2) return;
    final boundary =
        group.panes.indexOf(group.active).clamp(0, group.panes.length - 2);
    _dragPane(group, boundary, delta);
  }

  void _dragPane(_TerminalGroup group, int index, double delta) {
    if (_current != group || index < 0 || index >= group.panes.length - 1) {
      return;
    }
    group.layout.applyDrag(index, delta, group.inside);
    _changed();
  }

  Future<void> _release(PanelTerminal session) {
    session.controller.onInputAccepted = null;
    session.focus.removeListener(session.suggestions.validate);
    session.suggestions.dispose();
    if (!allSessions.any((item) => item.focus == session.focus)) {
      session.focus.dispose();
    }
    session.snapshot = null;
    session.environmentChanges = null;
    final done = session.controller.close();
    session.controller.dispose();
    _closing.add(done);
    return done.whenComplete(() => _closing.remove(done));
  }

  // Transfers never release the controller, focus node or scroll state.
  // Notify listeners only after the destination owns the session.
  void moveToEditor(PanelTerminal item) {
    if (_disposed || starting) return;
    final group = _groupOf(item);
    if (group == null) return;
    _detachPanel(group, item);
    _editors.add(item);
    _changed();
  }

  void moveToPanel(PanelTerminal item,
      {PanelTerminal? target, bool after = true}) {
    if (_disposed || starting || !inEditor(item)) return;
    final group = target == null ? null : _groupOf(target);
    if (target != null && (group == null || target.controller.closed)) return;
    _editors.remove(item);
    if (group == null) {
      _groups.add(_TerminalGroup(item));
    } else {
      final index = group.panes.indexOf(target!) + (after ? 1 : 0);
      group.panes.insert(index, item);
      group.distribute();
    }
    _singleTab(item);
    _changed();
  }

  void _detachPanel(_TerminalGroup group, PanelTerminal session) {
    final wasActive = _active == session;
    if (failed?.parent == session) {
      failed = null;
      _problem = null;
    }
    _selectedIds.remove(session.id);
    if (group.panes.length == 1) {
      final index = _groups.indexOf(group);
      _groups.removeAt(index);
      if (wasActive) {
        _current = _groups.isEmpty
            ? null
            : _groups[index.clamp(0, _groups.length - 1)];
      }
    } else {
      group.detach(session);
    }
    if (wasActive &&
        _selectedIds.isNotEmpty &&
        !_selectedIds.contains(_active?.id)) {
      _active = selectedTabs.last;
    }
    if (_selectedIds.isEmpty && _active != null) _singleTab(_active!);
    if (_anchorId == session.id) _anchorId = _active?.id;
    if (_cursorId == session.id) _cursorId = _active?.id;
  }

  Future<void> remove(PanelTerminal session) async {
    final restoreFocus = _active == session && session.focus.hasFocus;
    if (!_editors.remove(session)) {
      final group = _groupOf(session);
      if (group == null) return;
      _detachPanel(group, session);
    }
    if (failed?.replace == session) {
      failed = null;
      _problem = null;
    }
    _changed();
    final done = _release(session);
    // Detaching the old node asks Flutter to focus the most recently used
    // sibling. Override that choice with the group's adjacent pane.
    if (restoreFocus) _active?.focus.requestFocus();
    await done;
  }

  Future<void> shutdown() async {
    _epoch++;
    _contributions.close();
    if (!_disposed) {
      _contributions = TerminalContributions(onEnvironmentChanged);
    }
    final pending = _starting;
    final sessions = allSessions;
    _editors.clear();
    _groups.clear();
    _selectedIds.clear();
    _anchorId = _cursorId = null;
    _horizontalWidth = 120;
    _verticalWidth = 46;
    failed = null;
    _active = null;
    _problem = null;
    await Future.wait([
      if (pending != null) pending,
      ..._closing,
      for (final item in sessions) _release(item),
    ]);
    await history?.flush();
    _changed();
  }

  @override
  void dispose() {
    _disposed = true;
    tabFocus.dispose();
    _emptyFocus.dispose();
    unawaited(shutdown());
    super.dispose();
  }
}

class TerminalPanel extends StatelessWidget {
  const TerminalPanel(
      {super.key,
      required this.model,
      required this.colors,
      required this.vertical,
      required this.showDimensions,
      required this.option,
      required this.closeTabs,
      required this.edit,
      required this.supported,
      required this.create,
      required this.choose,
      required this.select,
      required this.retry,
      required this.kill});
  final TerminalPanelModel model;
  final Map<String, int?> colors;
  final bool vertical;
  final bool showDimensions;
  final Object? Function(String) option;
  final ValueChanged<List<PanelTerminal>> closeTabs;
  final ValueChanged<String> edit;
  final bool supported;
  final VoidCallback create, choose, retry, kill;
  final ValueChanged<int> select;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final active = model.active;
        final enabled = supported && !model.starting;
        final label = model.starting ? '正在启动终端…' : active?.label ?? '终端';
        return LayoutBuilder(builder: (context, box) {
          final compact = box.maxWidth < 360;
          final count = model.items.length;
          final tabsEnabled = option('enabled') != false;
          final hide = option('hideCondition');
          final showTabs = tabsEnabled &&
              count > 0 &&
              (hide == 'never' ||
                  (hide == 'singleGroup' ? model.groupCount : count) > 1) &&
              box.maxWidth >= 166 &&
              box.maxHeight >= 22;
          final left = option('location') == 'left';
          final available = (box.maxWidth - 120).clamp(46.0, 500.0).toDouble();
          final preferred =
              vertical ? model._verticalWidth : model._horizontalWidth;
          final width = available < 80
              ? 46.0
              : preferred.clamp(46.0, available).toDouble();
          final narrow = width < 63;
          bool show(String setting) => switch (option(setting)) {
                'always' => true,
                'never' => false,
                'singleTerminal' => count == 1,
                _ => count == 1 || narrow,
              };
          final showLabel = !showTabs || show('showActiveTerminal');
          final showKill = !showTabs ||
              model.failed != null ||
              hide != 'never' && show('showActions');
          final tabs = showTabs
              ? _TerminalTabs(
                  model: model,
                  width: width,
                  vertical: vertical,
                  left: left,
                  colors: colors,
                  singleClick: option('focusMode') == 'singleClick',
                  create: create,
                  close: closeTabs,
                  edit: edit)
              : const SizedBox.shrink();
          Widget action(String key, String title, IconData icon,
                  VoidCallback? onPressed) =>
              IconButton(
                  key: ValueKey('terminal-$key'),
                  tooltip: title,
                  onPressed: onPressed,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(icon, size: 16));
          Widget caption(PanelTerminal item, {bool selected = false}) {
            final color = colors[item.identity.color];
            return Semantics(
                label: item.details,
                selected: selected,
                excludeSemantics: true,
                child: Row(children: [
                  ProductIcon(item.identity.icon,
                      key: ValueKey('terminal-icon-${item.id}'),
                      color: color == null ? null : Color(color),
                      size: 16),
                  const SizedBox(width: 6),
                  Flexible(
                      child: Text(item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12))),
                  if (item.identity.description.isNotEmpty)
                    Flexible(
                        child: Text('  ${item.identity.description}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 11,
                                color: Theme.of(context).hintColor))),
                ]));
          }

          final actions = <Widget>[
            if (active != null &&
                !active.controller.closed &&
                (active.environmentChanges != null ||
                    (active.snapshot?.count ?? 0) > 0))
              action(
                  'environment',
                  '${active.environmentStatus}，显示环境贡献',
                  active.environmentChanges == null
                      ? Icons.info_outline
                      : Icons.warning_amber,
                  enabled ? () => edit(showTerminalEnvironment) : null),
            if (active != null)
              PopupMenuButton<String>(
                  key: const ValueKey('terminal-appearance'),
                  tooltip: '终端外观',
                  enabled: enabled,
                  onSelected: (id) {
                    if (model.active == active) edit(id);
                  },
                  icon: const Icon(Icons.more_horiz, size: 16),
                  padding: EdgeInsets.zero,
                  itemBuilder: (_) => [
                        const PopupMenuItem(
                            value: splitTerminalCommand, child: Text('拆分终端')),
                        const PopupMenuItem(
                            value: 'workbench.action.terminal.moveToEditor',
                            child: Text('移入编辑器区域')),
                        const PopupMenuItem(
                            value:
                                'workbench.action.terminal.moveIntoNewWindow',
                            child: Text('移动到新窗口')),
                        if (model.activePanes.length > 1) ...const [
                          PopupMenuItem(
                              value: unsplitTerminalCommand,
                              child: Text('取消拆分')),
                          PopupMenuItem(
                              value: equalizeTerminalCommand,
                              child: Text('均分终端')),
                          PopupMenuItem(
                              value: killTerminalGroupCommand,
                              child: Text('终止终端组')),
                        ],
                        if (!active.controller.closed) ...[
                          const PopupMenuItem(
                              value: fixedTerminalDimensionsCommand,
                              child: Text('设置固定尺寸')),
                          PopupMenuItem(
                              value: terminalContentWidthCommand,
                              child: Text(active.fixedCols == null
                                  ? '按内容调整宽度'
                                  : '恢复自动尺寸')),
                        ],
                        ...const [
                          PopupMenuItem(
                              value: renameTerminalCommand, child: Text('重命名')),
                          PopupMenuItem(
                              value: changeTerminalIcon, child: Text('更改图标')),
                          PopupMenuItem(
                              value: changeTerminalColor, child: Text('更改颜色')),
                          PopupMenuItem(
                              value: resetTerminalIdentity,
                              child: Text('恢复默认外观'))
                        ],
                      ]),
            action('new', '新建终端', Icons.add, enabled ? create : null),
            action('profiles', '使用配置文件新建终端', Icons.expand_more,
                enabled ? choose : null),
            if (active != null && showKill)
              action(
                  'split',
                  '拆分终端',
                  vertical ? Icons.horizontal_split : Icons.vertical_split,
                  enabled ? () => edit(splitTerminalCommand) : null),
            if (active != null || model.failed != null)
              action('relaunch', model.failed == null ? '重新启动活动终端' : '重试启动',
                  Icons.refresh, enabled ? retry : null),
            if (active != null && model.failed != null)
              action(
                  'dismiss-error', '关闭启动错误', Icons.close, model.dismissFailure),
            if (showKill)
              action(
                  'kill',
                  '终止活动终端',
                  Icons.delete_outline,
                  (active == null && model.failed == null) || model.starting
                      ? null
                      : kill),
          ];
          final selector = PopupMenuButton<int>(
              key: const ValueKey('terminal-switch'),
              enabled: active != null,
              tooltip: active == null ? '切换终端' : '切换终端\n${active.details}',
              initialValue: active?.id,
              onSelected: select,
              itemBuilder: (_) => [
                    for (final entry in model.items)
                      PopupMenuItem(
                          value: entry.id,
                          child: caption(entry, selected: active == entry)),
                  ],
              child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: active == null || model.starting
                      ? Text(label,
                          style: const TextStyle(fontSize: 12),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1)
                      : showLabel
                          ? caption(active, selected: true)
                          : Align(
                              alignment: Alignment.centerLeft,
                              child: ProductIcon(active.identity.icon,
                                  key: ValueKey('terminal-icon-${active.id}'),
                                  color: colors[active.identity.color] == null
                                      ? null
                                      : Color(colors[active.identity.color]!),
                                  size: 16))));
          return Column(children: [
            if (box.maxHeight >= 56)
              SizedBox(
                  height: 32,
                  child: compact
                      ? SingleChildScrollView(
                          primary: false,
                          scrollDirection: Axis.horizontal,
                          child: Row(children: [
                            SizedBox(width: 130, child: selector),
                            ...actions
                          ]))
                      : Row(children: [Expanded(child: selector), ...actions])),
            Expanded(
                child: _TerminalDragSurface(
                    model: model,
                    vertical: vertical,
                    enabled: showTabs,
                    builder: (preview) => Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (left) tabs else const SizedBox.shrink(),
                              Expanded(
                                  child: active == null
                                      ? Focus(
                                          focusNode: model.focus,
                                          child: Center(
                                              child: SingleChildScrollView(
                                                  primary: false,
                                                  child: enabled
                                                      ? TextButton(
                                                          onPressed:
                                                              model.failed ==
                                                                      null
                                                                  ? create
                                                                  : retry,
                                                          child: Text(model
                                                                      .problem ==
                                                                  null
                                                              ? '新建终端'
                                                              : '${model.problem} · 重试'))
                                                      : Text(supported
                                                          ? label
                                                          : '当前平台尚不支持集成终端'))))
                                      : _TerminalPanes(
                                          model: model,
                                          group: preview ?? model._current!,
                                          showDimensions: showDimensions,
                                          colors: colors,
                                          vertical: vertical,
                                          kill: kill)),
                              if (!left) tabs,
                            ]))),
          ]);
        });
      });
}
