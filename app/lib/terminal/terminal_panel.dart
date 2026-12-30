import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../bridge/alula_terminal.dart';
import 'terminal_environment.dart';
import 'terminal_view_controller.dart';
import 'terminal_viewport.dart';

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
  PanelTerminal(this.id, this.name, this.waitMessage, TerminalBridge bridge)
      : pid = bridge.ready.data['pid'] as int,
        controller = TerminalViewController(bridge);
  final int id;
  final String name;
  final int pid;
  final String? waitMessage;
  bool get waiting => waitMessage != null && controller.closed;
  final TerminalViewController controller;
  String get label {
    final status = controller.exit?['code'] ?? controller.error;
    return '$id: $name${status == null ? '' : ' · 已退出 ($status)'}';
  }
}

/// Per-window ownership is independent of the panel's mount location.
/// Retain the last frame of an exited session until the user dismisses it.
class TerminalPanelModel extends ChangeNotifier {
  TerminalPanelModel({required this.onExit}) {
    focus.addListener(_changed);
  }
  final void Function(PanelTerminal session) onExit;
  static int _nextWindow = 0;
  int _generation = 0;
  ({String name, String? waitMessage})? failed;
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

  Future<void> launch(String name,
      Future<TerminalLaunchPlan> Function() resolve, bool Function() isCurrent,
      {PanelTerminal? replace, String? waitMessage}) async {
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
      final session = PanelTerminal(id, name, waitMessage, bridge);
      if (replace == null) _sequence = id;
      _items.insert(index.clamp(0, _items.length), session);
      _active = session;
      unawaited(session.controller.done.then((_) {
        if (_disposed || !_items.contains(session)) return;
        if (session.waiting) {
          _changed();
        } else {
          onExit(session);
        }
      }));
    } on TerminalLaunchException catch (e) {
      if (valid()) _problem = '终端启动失败（${e.issue.name}）';
    } on TerminalFailure catch (e) {
      if (valid()) _problem = '终端启动失败（${e.code}）';
    } catch (_) {
      if (valid()) _problem = '终端启动失败，请检查配置和工作目录';
    } finally {
      if (_problem != null && valid()) {
        failed = (name: name, waitMessage: waitMessage);
      }
      _starting = null;
      completer.complete();
      _changed();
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
      required this.supported,
      required this.create,
      required this.choose,
      required this.select,
      required this.retry,
      required this.kill});
  final TerminalPanelModel model;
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
          final compact = box.maxWidth < 280;
          Widget action(String key, String title, IconData icon,
                  VoidCallback? onPressed) =>
              IconButton(
                  key: ValueKey('terminal-$key'),
                  tooltip: title,
                  onPressed: onPressed,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(icon, size: 16));
          final actions = <Widget>[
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
              tooltip: '切换终端',
              initialValue: active?.id,
              onSelected: select,
              itemBuilder: (_) => [
                    for (final entry in model.items)
                      PopupMenuItem(
                          value: entry.id,
                          child: Text(entry.label,
                              maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ],
              child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Text(label,
                      style: const TextStyle(fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1)));
          return Column(children: [
            if (box.maxHeight >= 56)
              SizedBox(
                  height: 32,
                  child: compact
                      ? SingleChildScrollView(
                          primary: false,
                          scrollDirection: Axis.horizontal,
                          child: Row(children: [
                            ...actions,
                            SizedBox(width: 130, child: selector)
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
