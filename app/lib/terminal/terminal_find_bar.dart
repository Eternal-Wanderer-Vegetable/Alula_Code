import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'terminal_find.dart';
import 'terminal_keys.dart';

class TerminalFindBar extends StatelessWidget {
  const TerminalFindBar(this.state, this.close, {super.key});
  final TerminalFind state;
  final VoidCallback close;

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    final mod = mac ? keyboard.isMetaPressed : keyboard.isControlPressed;
    final key = event.logicalKey;
    final shift = keyboard.isShiftPressed;
    String? id;
    if (key == LogicalKeyboardKey.escape) {
      id = terminalFindHide;
    } else if (key == LogicalKeyboardKey.f3 ||
        mac && mod && key == LogicalKeyboardKey.keyG) {
      id = shift ? terminalFindPrevious : terminalFindNext;
    } else if ((key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        state.focus.hasPrimaryFocus) {
      if (!state.input.value.composing.isCollapsed) {
        return KeyEventResult.ignored;
      }
      id = shift ? terminalFindNext : terminalFindPrevious;
    } else if (keyboard.isAltPressed && (!mac || mod)) {
      id = switch (key) {
        LogicalKeyboardKey.keyC => terminalFindCase,
        LogicalKeyboardKey.keyR => terminalFindRegex,
        LogicalKeyboardKey.keyW => terminalFindWord,
        _ => null
      };
    } else if (mod && key == LogicalKeyboardKey.keyF) {
      id = terminalFindFocus;
    }
    if (id == null) return KeyEventResult.ignored;
    if (event is KeyDownEvent) {
      if (id == terminalFindHide) {
        close();
      } else {
        state.command(id);
      }
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget action(String id, String title, Widget icon, {bool? on}) =>
        SizedBox.square(
            dimension: 28,
            child: IconButton(
                key: ValueKey(id),
                tooltip: title,
                padding: EdgeInsets.zero,
                iconSize: 17,
                style: IconButton.styleFrom(
                    backgroundColor:
                        on == true ? scheme.secondaryContainer : null),
                onPressed: on == null &&
                        state.matches.isEmpty &&
                        id != terminalFindHide
                    ? null
                    : () {
                        if (id == terminalFindHide) {
                          close();
                        } else {
                          state.command(id);
                        }
                      },
                icon: icon));
    final input = TextField(
        key: const ValueKey('terminal-find-input'),
        focusNode: state.focus,
        controller: state.input,
        style: theme.textTheme.bodySmall,
        inputFormatters: [LengthLimitingTextInputFormatter(4096)],
        decoration: const InputDecoration(
            isDense: true,
            hintText: '查找',
            contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 7)),
        onChanged: (_) => state.refresh());
    final controls = Row(mainAxisSize: MainAxisSize.min, children: [
      action(terminalFindCase, '区分大小写', const Text('Aa'), on: state.sensitive),
      action(
          terminalFindWord,
          '全字匹配',
          const Text('ab',
              style: TextStyle(decoration: TextDecoration.underline)),
          on: state.whole),
      action(terminalFindRegex, '使用正则表达式', const Text('.*'), on: state.regex),
      SizedBox(
          width: 75,
          child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(state.label,
                  key: const ValueKey('terminal-find-count'),
                  style: theme.textTheme.bodySmall?.copyWith(
                      color: state.error != null ? scheme.error : null)))),
      action(terminalFindPrevious, '上一个匹配项', const Icon(Icons.arrow_upward)),
      action(terminalFindNext, '下一个匹配项', const Icon(Icons.arrow_downward)),
      action(terminalFindHide, '关闭', const Icon(Icons.close)),
    ]);
    return TextFieldTapRegion(
        child: Focus(
            canRequestFocus: false,
            onKeyEvent: _key,
            child: Material(
                elevation: 5,
                borderRadius: BorderRadius.circular(3),
                child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: LayoutBuilder(builder: (context, box) {
                      if (box.maxWidth < 340) {
                        return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(height: 30, child: input),
                              FittedBox(fit: BoxFit.scaleDown, child: controls)
                            ]);
                      }
                      return Row(children: [Expanded(child: input), controls]);
                    })))));
  }
}
