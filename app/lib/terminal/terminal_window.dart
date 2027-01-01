import 'dart:async';
import 'dart:convert';

import 'terminal_panel.dart';

const terminalWindowRequestMethod = 'alula_terminal_window_request_v1';
const terminalWindowUpdateMethod = 'alula_terminal_window_update_v1';

/// A window borrows the visible page. Only the original controller reads
/// from ConPTY, acknowledges output or releases the process.
class TerminalWindowLink {
  TerminalWindowLink(this.windowId, this.token, this.item, this._invoke,
      this._lost, this._retire);

  final String windowId, token;
  final PanelTerminal item;
  final Future<bool> Function(Map<String, Object?>) _invoke;
  final void Function(TerminalWindowLink) _lost;
  final void Function() _retire;
  int focusSequence = 0;
  bool focused = false;
  bool deciding = false;
  bool lost = false;
  bool _detached = false;
  bool _sending = false;
  bool _dirty = false;
  Object? _last;

  Future<bool> update(String op, {String? data}) async {
    try {
      return await _invoke({
        'op': op,
        'token': token,
        if (data != null) 'data': data,
      }).timeout(Duration(milliseconds: op == 'ready' ? 200 : 2500));
    } on Object {
      return false;
    }
  }

  void start() {
    item.controller.addListener(changed);
    changed();
  }

  void detach() {
    if (_detached) return;
    _detached = true;
    item.controller.removeListener(changed);
    _retire();
  }

  // Coalesce a slow engine's updates to one in-flight frame and a dirty
  // bit. Send nothing when the terminal is idle or another tab repaints.
  void changed() {
    if (_detached || lost) return;
    if (_sending) {
      _dirty = true;
      return;
    }
    final controller = item.controller;
    final stamp = (
      controller.screen.revision,
      item.identity.title,
      controller.closed,
      item.fixedCols,
      item.fixedRows,
      item.readFont?.call().wire,
      item.readColors?.call(item).wire
    );
    if (_last == stamp) return;
    _last = stamp;
    _sending = true;
    unawaited(_flush());
  }

  Future<void> _flush() async {
    final controller = item.controller;
    final ok = await update('frame',
        data: jsonEncode({
          'frame': controller.screen.snapshot(),
          'id': item.id,
          'pid': item.pid,
          'title': item.identity.title,
          'shellType': item.shellType,
          'closed': controller.closed,
          'waitMessage': item.waitMessage,
          'fixedCols': item.fixedCols,
          'fixedRows': item.fixedRows,
          'font': item.readFont?.call().wire,
          'appearance': item.readColors?.call(item).wire,
        }));
    _sending = false;
    if (_detached) return;
    if (!ok) {
      _lost(this);
    } else if (_dirty) {
      _dirty = false;
      changed();
    }
  }
}
