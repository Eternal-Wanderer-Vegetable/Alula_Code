import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'terminal_paste.dart';

typedef TerminalPasteChoice = ({bool singleLine, bool remember});

/// Keep focus ownership with the terminal, including in a detached engine.
/// Suspend its text client and route keys here until this exact route closes.
class TerminalPastePrompt {
  DialogRoute<TerminalPasteChoice>? _route;
  StateSetter? _refresh;
  int _index = 0;
  bool _remember = false;
  bool _canRemember = false;

  void cancel() {
    final route = _route;
    if (route == null) return;
    _route = null;
    scheduleMicrotask(() {
      if (route.isActive) route.navigator?.removeRoute(route);
    });
  }

  void _choose(int index) {
    final route = _route;
    if (route == null || !route.isCurrent) return;
    if (index == 3) {
      _refresh?.call(() => _remember = !_remember);
      return;
    }
    route.navigator?.pop<TerminalPasteChoice>(
        index == 0 ? null : (singleLine: index == 1, remember: _remember));
  }

  void key(KeyEvent event) {
    if (event is! KeyDownEvent || _route?.isCurrent != true) return;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      _choose(0);
    } else if (key == LogicalKeyboardKey.tab) {
      _refresh?.call(() => _index =
          (_index + (HardwareKeyboard.instance.isShiftPressed ? -1 : 1)) %
              (_canRemember ? 4 : 3));
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space) {
      _choose(_index);
    }
  }

  Future<TerminalPasteChoice?> show(BuildContext context, TerminalPaste plan,
      {required bool canRemember}) async {
    final nav = Navigator.maybeOf(context, rootNavigator: true);
    if (nav == null) return null;
    _canRemember = canRemember;
    final route = DialogRoute<TerminalPasteChoice>(
        context: context,
        requestFocus: false,
        builder: (context) => StatefulBuilder(builder: (context, refresh) {
              _refresh = refresh;
              final outline = BorderSide(
                  color: Theme.of(context).colorScheme.primary, width: 2);
              Widget button(int i, String label) => TextButton(
                  key: ValueKey('terminal-paste-$i'),
                  style: TextButton.styleFrom(
                      side: i == _index ? outline : BorderSide.none),
                  onPressed: () => _choose(i),
                  child: Text(label));
              return ExcludeFocus(
                  child: AlertDialog(
                key: const ValueKey('terminal-paste-warning'),
                scrollable: true,
                title: Text('要将 ${plan.lines} 行文本粘贴到终端吗？'),
                content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('粘贴的命令可能立即执行。请先检查以下预览。'),
                      const SizedBox(height: 8),
                      Text(plan.preview!, textDirection: TextDirection.ltr),
                      if (canRemember)
                        InkWell(
                            onTap: () => _choose(3),
                            child: Container(
                                decoration: _index == 3
                                    ? BoxDecoration(
                                        border: Border.fromBorderSide(outline))
                                    : null,
                                child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Checkbox(
                                          value: _remember,
                                          onChanged: (_) => _choose(3)),
                                      const Text('不再询问'),
                                    ]))),
                    ]),
                actions: [button(0, '取消'), button(1, '粘贴为一行'), button(2, '粘贴')],
              ));
            }));
    _route = route;
    try {
      final choice = await nav.push(route);
      return identical(_route, route) ? choice : null;
    } finally {
      _route = null;
      _refresh = null;
    }
  }
}
