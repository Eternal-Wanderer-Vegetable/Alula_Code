import 'dart:async';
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

class PanelTerminal {
  PanelTerminal(this.id, this.name, TerminalBridge bridge)
      : pid = bridge.ready.data['pid'] as int,
        controller = TerminalViewController(bridge);
  final int id;
  final String name;
  final int pid;
  final TerminalViewController controller;
  String get label {
    final status = controller.exit?['code'] ?? controller.error;
    return '$id: $name${status == null ? '' : ' · 已退出 ($status)'}';
  }
}

/// Per-window ownership is independent of the panel's mount location.
/// Retain the last frame of an exited session until the user dismisses it.
class TerminalPanelModel extends ChangeNotifier {
  TerminalPanelModel() {
    focus.addListener(_changed);
  }
  static int _nextWindow = 0;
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

  Future<void> launch(
      String name,
      Future<TerminalLaunchPlan> Function() resolve,
      bool Function() isCurrent) async {
    if (_disposed || starting) return;
    final epoch = _epoch;
    bool valid() => !_disposed && epoch == _epoch && isCurrent();
    _problem = null;
    final completer = Completer<void>();
    _starting = completer.future;
    _changed();
    try {
      if (_items.length >= 16) throw const TerminalFailure('SessionLimit');
      final plan = await resolve();
      final id = _sequence + 1;
      final bridge = await plan.open(
          terminal: id, generation: epoch + 1, isCurrent: valid);
      if (!valid()) {
        await bridge.release();
        return;
      }
      final session = PanelTerminal(id, name, bridge);
      _sequence = id;
      _items.add(session);
      _active = session;
      unawaited(session.controller.done.then((_) {
        if (_items.contains(session)) _changed();
      }));
    } on TerminalLaunchException catch (e) {
      if (valid()) _problem = '终端启动失败（${e.issue.name}）';
    } on TerminalFailure catch (e) {
      if (valid()) _problem = '终端启动失败（${e.code}）';
    } catch (_) {
      if (valid()) _problem = '终端启动失败，请检查配置和工作目录';
    } finally {
      _starting = null;
      completer.complete();
      _changed();
    }
  }

  void select(int id) {
    final session = _items.where((item) => item.id == id).firstOrNull;
    if (session == null) return;
    _active = session;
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
    _problem = null;
    _changed();
    await _release(session);
  }

  Future<void> shutdown() async {
    _epoch++;
    final pending = _starting;
    final sessions = _items.toList();
    _items.clear();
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
      required this.kill});
  final TerminalPanelModel model;
  final bool supported;
  final VoidCallback create, choose, kill;
  final ValueChanged<int> select;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final active = model.active;
        final enabled = supported && !model.starting;
        final label = model.starting ? '正在启动终端…' : active?.label ?? '终端';
        return LayoutBuilder(builder: (context, box) {
          final compact = box.maxWidth < 200;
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
            action('kill', '终止活动终端', Icons.delete_outline,
                active == null ? null : kill),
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
                                        onPressed: create,
                                        child: Text(model.problem ?? '新建终端'))
                                    : Text(
                                        supported ? label : '当前平台尚不支持集成终端'))))
                    : TerminalViewport(
                        controller: active.controller, focusNode: model.focus)),
          ]);
        });
      });
}
