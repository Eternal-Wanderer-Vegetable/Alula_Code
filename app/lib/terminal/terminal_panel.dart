import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../bridge/alula_terminal.dart';
import '../workbench/product_icon_theme.dart';
import 'terminal_environment.dart';
import 'terminal_changes.dart';
import 'terminal_identity.dart';
import 'terminal_view_controller.dart';
import 'terminal_viewport.dart';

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
      {this.explorerCwd, required this.snapshot})
      : pid = bridge.ready.data['pid'] as int,
        controller = TerminalViewController(bridge) {
    var last = controller.screen.title;
    identity.updateSequence(last);
    controller.addListener(() {
      final next = controller.screen.title;
      if (next == last) return;
      last = next;
      if (identity.updateSequence(next)) changed();
    });
  }
  final TerminalIdentity identity;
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
        if (!controller.closed) '运行中'
      ].join('\n');
  final int id;
  final String name;
  final int pid;
  final String? waitMessage;
  final String? explorerCwd;
  bool get waiting => waitMessage != null && controller.closed;
  final TerminalViewController controller;
  String get label {
    final status = controller.exit?['code'] ?? controller.error;
    return '$id: ${identity.title}${status == null ? '' : ' · 已退出 ($status)'}';
  }
}

/// Per-window ownership is independent of the panel's mount location.
/// Retain the last frame of an exited session until the user dismisses it.
class TerminalPanelModel extends ChangeNotifier {
  TerminalPanelModel(
      {required this.onExit, required this.onEnvironmentChanged}) {
    _contributions = TerminalContributions(onEnvironmentChanged);
    focus.addListener(_changed);
  }
  final void Function(PanelTerminal session) onExit;
  final VoidCallback onEnvironmentChanged;
  late TerminalContributions _contributions;
  TerminalContributions get contributions => _contributions;
  Future<void>? get pendingLaunch => _starting;
  static int _nextWindow = 0;
  int _generation = 0;
  ({String name, String? waitMessage, String? explorerCwd})? failed;
  void dismissFailure() {
    _problem = null;
    failed = null;
    _changed();
  }

  final window = ++_nextWindow;
  final focus = FocusNode(debugLabel: 'terminal input');
  final _items = <PanelTerminal>[];
  final _closing = <Future<void>>{};
  Future<void>? _starting;
  int _sequence = 0;
  int _epoch = 0;
  bool _disposed = false;
  PanelTerminal? _active;
  String? _problem;

  PanelTerminal? get active => _active;
  List<PanelTerminal> get items => List.unmodifiable(_items);
  bool get starting => _starting != null;
  bool get created => _sequence > 0;
  String? get problem => _problem;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void updateIdentity(
      PanelTerminal session, void Function(TerminalIdentity) edit) {
    if (!_items.contains(session)) return;
    edit(session.identity);
    _changed();
  }

  Future<void> launch(String name,
      Future<TerminalLaunchPlan> Function() resolve, bool Function() isCurrent,
      {required TerminalIdentity Function(TerminalLaunchPlan) identify,
      PanelTerminal? replace,
      String? explorerCwd,
      bool activate = true,
      String? waitMessage}) async {
    if (_disposed || starting || replace != null && !_items.contains(replace)) {
      return;
    }
    final epoch = _epoch;
    bool valid() => !_disposed && epoch == _epoch && isCurrent();
    _problem = null;
    failed = null;
    final completer = Completer<void>();
    _starting = completer.future;
    _changed();
    try {
      if (replace == null && _items.length >= 16) {
        throw const TerminalFailure('SessionLimit');
      }
      final plan = await resolve();
      if (!valid()) return;
      final id = replace?.id ?? (_sequence + 1);
      final identity = identify(plan);
      if (replace != null) identity.copyOverrides(replace.identity);
      final size = replace?.controller.screen;
      final index = replace == null ? _items.length : _items.indexOf(replace);
      if (index < 0) return;
      if (replace != null) {
        // Unlink first so late EOF from the old generation cannot remove its successor.
        await remove(replace);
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
          explorerCwd: explorerCwd, snapshot: plan.snapshot);
      if (replace == null) _sequence = id;
      _items.insert(index.clamp(0, _items.length), session);
      if (activate || _active == null) _active = session;
      _watchExit(session);
    } on TerminalLaunchException catch (e) {
      if (valid()) _problem = '终端启动失败（${e.issue.name}）';
    } on TerminalFailure catch (e) {
      if (valid()) _problem = '终端启动失败（${e.code}）';
    } catch (_) {
      if (valid()) _problem = '终端启动失败，请检查配置和工作目录';
    } finally {
      if (_problem != null && valid()) {
        failed =
            (name: name, waitMessage: waitMessage, explorerCwd: explorerCwd);
      }
      _starting = null;
      completer.complete();
      _changed();
    }
  }

  void _watchExit(PanelTerminal session) {
    unawaited(session.controller.done.then((_) {
      if (_disposed || !_items.contains(session)) return;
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
    if (!_items.contains(item) || item.environmentChanges == changes) return;
    item.environmentChanges = changes;
    _changed();
  }

  void retainRoots(List<String> roots) {
    _contributions.retainRoots(roots);
    for (final item in items) {
      final root = item.snapshot?.root;
      if (root != null && !roots.contains(root)) unawaited(remove(item));
    }
  }

  /// Keep the live session until its replacement is ready. An intervening
  /// keystroke, foreground job or newer revision cancels the swap.
  Future<void> refreshEnvironment(PanelTerminal old, TerminalLaunchPlan plan,
      bool Function() isCurrent) async {
    bool valid() =>
        !_disposed &&
        _items.contains(old) &&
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
          explorerCwd: old.explorerCwd, snapshot: plan.snapshot);
      replacement = null;
      _items[_items.indexOf(old)] = session;
      if (_active == old) _active = session;
      _watchExit(session);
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

  void select(int id) {
    final session = _items.where((item) => item.id == id).firstOrNull;
    if (session == null) return;
    _active = session;
    failed = null;
    _problem = null;
    _changed();
  }

  void cycle(int step) {
    if (_items.isEmpty) return;
    select(_items[(_items.indexOf(_active!) + step) % _items.length].id);
  }

  Future<void> _release(PanelTerminal session) {
    session.snapshot = null;
    session.environmentChanges = null;
    final done = session.controller.close();
    session.controller.dispose();
    _closing.add(done);
    return done.whenComplete(() => _closing.remove(done));
  }

  Future<void> remove(PanelTerminal session) async {
    final index = _items.indexOf(session);
    if (index < 0) return;
    _items.removeAt(index);
    if (session == _active) {
      _active =
          _items.isEmpty ? null : _items[index.clamp(0, _items.length - 1)];
    }
    _changed();
    await _release(session);
  }

  Future<void> shutdown() async {
    _epoch++;
    _contributions.close();
    if (!_disposed) {
      _contributions = TerminalContributions(onEnvironmentChanged);
    }
    final pending = _starting;
    final sessions = _items.toList();
    _items.clear();
    failed = null;
    _active = null;
    _problem = null;
    await Future.wait([
      if (pending != null) pending,
      ..._closing,
      for (final item in sessions) _release(item),
    ]);
    _changed();
  }

  @override
  void dispose() {
    _disposed = true;
    focus.dispose();
    unawaited(shutdown());
    super.dispose();
  }
}

class TerminalPanel extends StatelessWidget {
  const TerminalPanel(
      {super.key,
      required this.model,
      required this.colors,
      required this.edit,
      required this.supported,
      required this.create,
      required this.choose,
      required this.select,
      required this.retry,
      required this.kill});
  final TerminalPanelModel model;
  final Map<String, int?> colors;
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
                  itemBuilder: (_) => const [
                        PopupMenuItem(
                            value: renameTerminalCommand, child: Text('重命名')),
                        PopupMenuItem(
                            value: changeTerminalIcon, child: Text('更改图标')),
                        PopupMenuItem(
                            value: changeTerminalColor, child: Text('更改颜色')),
                        PopupMenuItem(
                            value: resetTerminalIdentity,
                            child: Text('恢复默认外观')),
                      ]),
            action('new', '新建终端', Icons.add, enabled ? create : null),
            action('profiles', '使用配置文件新建终端', Icons.expand_more,
                enabled ? choose : null),
            if (active != null || model.failed != null)
              action('relaunch', model.failed == null ? '重新启动活动终端' : '重试启动',
                  Icons.refresh, enabled ? retry : null),
            if (active != null && model.failed != null)
              action(
                  'dismiss-error', '关闭启动错误', Icons.close, model.dismissFailure),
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
                      : caption(active, selected: true)));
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
                child: active == null
                    ? Focus(
                        focusNode: model.focus,
                        child: Center(
                            child: SingleChildScrollView(
                                primary: false,
                                child: enabled
                                    ? TextButton(
                                        onPressed: model.failed == null
                                            ? create
                                            : retry,
                                        child: Text(model.problem == null
                                            ? '新建终端'
                                            : '${model.problem} · 重试'))
                                    : Text(
                                        supported ? label : '当前平台尚不支持集成终端'))))
                    : Focus(
                        canRequestFocus: false,
                        onKeyEvent: (_, event) {
                          if (!active.waiting ||
                              event is! KeyDownEvent ||
                              const [
                                LogicalKeyboardKey.shiftLeft,
                                LogicalKeyboardKey.shiftRight,
                                LogicalKeyboardKey.altLeft,
                                LogicalKeyboardKey.altRight,
                                LogicalKeyboardKey.controlLeft,
                                LogicalKeyboardKey.controlRight,
                                LogicalKeyboardKey.metaLeft,
                                LogicalKeyboardKey.metaRight
                              ].contains(event.logicalKey)) {
                            return KeyEventResult.ignored;
                          }
                          if (model.active == active) kill();
                          return KeyEventResult.handled;
                        },
                        child: Stack(fit: StackFit.expand, children: [
                          TerminalViewport(
                              controller: active.controller,
                              focusNode: model.focus),
                          if (active.waiting)
                            Align(
                                alignment: Alignment.bottomLeft,
                                child: ColoredBox(
                                    color: const Color(0xff252526),
                                    child: Padding(
                                        padding: const EdgeInsets.all(4),
                                        child: Text(
                                            '${active.label} · ${active.waitMessage}',
                                            key:
                                                const ValueKey('terminal-wait'),
                                            style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 12),
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis))))
                        ]))),
          ]);
        });
      });
}
