import 'dart:convert';

import 'package:alula_app/terminal/terminal_colors.dart';
import 'package:alula_app/terminal/terminal_keys.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:alula_app/workbench/context_keys.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'parity_ter_09_viewport_test.dart' as fixture;

class _Surface extends ChangeNotifier implements TerminalSurface {
  @override
  final screen = TerminalScreen(fixture.page());
  final input = <String>[];
  bool reject = false;
  @override
  bool closed = false;
  @override
  bool send(String text) {
    if (reject) return false;
    input.add(text);
    return true;
  }

  @override
  void resize(int cols, int rows) {}
  @override
  void scroll(int lines) {}
}

const _name = 'parity-ter-12-keys';
void main() {
  test('$_name xterm 6.1.0-beta.304 VT matrix, 384 combinations', () {
    // Keyboard.ts evaluateKeyboardEvent, codes in this order, false/true
    // application cursor mode, modifier bits Shift=1 Alt=2 Ctrl=4.
    const keys = [
      LogicalKeyboardKey.backspace,
      LogicalKeyboardKey.tab,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.escape,
      LogicalKeyboardKey.end,
      LogicalKeyboardKey.home,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.insert,
      LogicalKeyboardKey.delete,
      LogicalKeyboardKey.f1,
      LogicalKeyboardKey.f2,
      LogicalKeyboardKey.f3,
      LogicalKeyboardKey.f4,
      LogicalKeyboardKey.f5,
      LogicalKeyboardKey.f6,
      LogicalKeyboardKey.f7,
      LogicalKeyboardKey.f8,
      LogicalKeyboardKey.f9,
      LogicalKeyboardKey.f10,
      LogicalKeyboardKey.f11,
      LogicalKeyboardKey.f12,
    ];
    final row = [
      for (final key in keys)
        for (final mode in [false, true])
          for (var i = 0; i < 8; i++)
            terminalKeySequence(key,
                cursor: mode,
                shift: i.isOdd,
                alt: i & 2 != 0,
                control: i & 4 != 0)
    ];
    expect(row, hasLength(384));
    expect(sha256.convert(utf8.encode(jsonEncode(row))).toString(),
        'f0daa98281acf38d5dcda460052f22c0bd73d5ecd38cc9b4cac73a67411ccbfc');
  });

  test('$_name shell type, platform defaults and selection context', () {
    final context = ContextKeyService();
    addTearDown(context.dispose);
    final win = KeybindingSet.load(platform: TargetPlatform.windows);
    final mac = KeybindingSet.load(platform: TargetPlatform.macOS);
    KeybindingBinding? resolve(KeybindingSet keys, String key) =>
        keys.bindingForChord(parseChord(key)!, matchesWhen: context.matches);
    context.setValues({'terminalFocus': true, 'terminalShellType': 'cmd'});
    expect(resolve(win, 'ctrl+backspace')?.arguments, {'text': '\b'});
    expect(resolve(win, 'ctrl+delete')?.arguments, {'text': '\x1bd'});
    expect(resolve(win, 'alt+arrowleft')?.arguments, {'text': '\x1b[1;5D'});
    expect(resolve(win, 'ctrl+c')?.commandId, isNot(copyClearCommand));
    context
        .setValues({'terminalShellType': 'pwsh', 'terminalTextSelected': true});
    expect(resolve(win, 'ctrl+c')?.commandId, copyClearCommand);
    expect(resolve(win, 'ctrl+shift+c')?.commandId, terminalCopyCommand);
    expect(resolve(win, 'ctrl+backspace')?.arguments, {'text': '\x17'});
    expect(resolve(mac, 'cmd+arrowleft')?.arguments, {'text': '\x01'});
    expect(resolve(mac, 'cmd+arrowright')?.arguments, {'text': '\x05'});
    expect(resolve(mac, 'cmd+backspace')?.arguments, {'text': '\x15'});
    expect(resolve(mac, 'alt+backspace')?.arguments, {'text': '\x17'});
    expect(resolve(mac, 'alt+arrowright')?.arguments, {'text': '\x1bf'});
    expect(
        terminalKeySequence(LogicalKeyboardKey.keyA,
            cursor: false, mac: true, alt: true),
        isNull);
    expect(
        terminalKeySequence(LogicalKeyboardKey.keyA,
            cursor: false, mac: true, alt: true, optionIsMeta: true),
        '\x1ba');
    context.setValues({'terminalFocus': false, 'editorTextFocus': true});
    expect(
        resolve(win, 'ctrl+backspace')?.commandId, isNot(sendSequenceCommand));
  });

  test('$_name ordered overrides, meta and bounded child options', () {
    final appearance = TerminalAppearance.read(
        {},
        (key) => switch (key) {
              'terminal.integrated.commandsToSkipShell' => [
                  'custom.command',
                  null,
                  42,
                  '-$terminalPasteCommand',
                  terminalPasteCommand,
                  '-$sendSequenceCommand'
                ],
              'terminal.integrated.allowChords' => false,
              _ => null
            });
    final settings = appearance.keys;
    expect(settings.intercept('custom.command'), isTrue);
    expect(settings.intercept('other'), isFalse);
    expect(settings.intercept('other', meta: true), isTrue);
    expect(appearance.wire, isNot(contains('custom.command')));
    final child = TerminalAppearance.decode(appearance.wire).keys;
    expect(child.intercept(terminalPasteCommand), isTrue);
    expect(child.intercept(sendSequenceCommand), isFalse);
    expect(child.allowChords, isFalse);
    final old = (jsonDecode(appearance.wire) as List).take(10).toList();
    expect(TerminalAppearance.decode(jsonEncode(old)).keys.allowChords, isTrue);
  });

  testWidgets(
      '$_name live cursor mode, repeat and rejected writes never bubble',
      (t) async {
    final owner = _Surface();
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final parent = <LogicalKeyboardKey>[];
    await t.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Focus(
            onKeyEvent: (_, e) {
              if (e is KeyDownEvent) parent.add(e.logicalKey);
              return KeyEventResult.ignored;
            },
            child: Center(
                child: SizedBox(
                    width: 216,
                    height: 90,
                    child: TerminalViewport(
                        controller: owner, focusNode: focus))))));
    focus.requestFocus();
    await t.pump();
    await t.pump();
    owner.screen.modes['cursor'] = false;
    await t.sendKeyDownEvent(LogicalKeyboardKey.arrowUp);
    owner.screen.modes['cursor'] = true;
    await t.sendKeyRepeatEvent(LogicalKeyboardKey.arrowUp);
    await t.sendKeyUpEvent(LogicalKeyboardKey.arrowUp);
    await t.sendKeyEvent(LogicalKeyboardKey.home);
    owner.screen.modes['cursor'] = false;
    await t.sendKeyEvent(LogicalKeyboardKey.end);
    owner.reject = true;
    await t.sendKeyEvent(LogicalKeyboardKey.f10);
    owner.reject = false;
    await t.sendKeyEvent(LogicalKeyboardKey.keyA, character: 'a');
    expect(parent, isEmpty);
    expect(owner.input, ['\x1b[A', '\x1bOA', '\x1bOH', '\x1b[F']);
    t.testTextInput.enterText('a');
    await t.pump();
    expect(owner.input.last, 'a');
    expect(owner.input, hasLength(5));
  });
}
