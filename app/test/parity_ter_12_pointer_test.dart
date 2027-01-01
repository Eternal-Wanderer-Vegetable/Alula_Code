import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:alula_app/terminal/terminal_colors.dart';
import 'package:alula_app/terminal/terminal_pointer.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'parity_ter_09_viewport_test.dart' as fixture;

class _Surface extends ChangeNotifier
    implements TerminalSurface, TerminalMouseInput {
  @override
  final screen = TerminalScreen(fixture.page());
  final input = <String>[];
  final binary = <List<int>>[];
  final scrolls = <int>[];
  bool reject = false;
  @override
  bool closed = false;
  @override
  bool send(String value) {
    if (reject) return false;
    input.add(value);
    return true;
  }

  @override
  bool sendMouse(String report) {
    if (reject) return false;
    binary.add(report.codeUnits);
    return true;
  }

  @override
  void resize(int cols, int rows) {}
  @override
  void scroll(int lines) => scrolls.add(lines);
  void mode(String value, {String encoding = 'sgr', bool alternate = true}) {
    screen.modes = {...screen.modes, 'mouse': value, 'encoding': encoding};
    screen.alternate = alternate;
    notifyListeners();
  }
}

const _id = 'parity-ter-12-pointer';
void main() {
  test('$_id xterm 6.1.0-beta.304 mouse protocol matrix', () {
    // MouseStateService.ts restrict, then encode with one-based cells.
    const actions = TerminalMouseAction.values;
    final owner = _Surface();
    addTearDown(owner.dispose);
    final screen = owner.screen..cols = 512;
    final output = <String?>[];
    for (final protocol in ['none', 'x10', 'vt200', 'drag', 'any']) {
      for (final encoding in ['default', 'sgr', 'pixels']) {
        owner.mode(protocol, encoding: encoding);
        for (final x in [0, 95, 222, 223, 511]) {
          for (var m = 0; m < 8; m++) {
            for (final action in actions) {
              final buttons = switch (action) {
                TerminalMouseAction.press ||
                TerminalMouseAction.release =>
                  const [0, 1, 2],
                TerminalMouseAction.move => const [0, 1, 2, 3],
                _ => const [3]
              };
              for (final button in buttons) {
                output.add(terminalMouseReport(screen, action,
                    button: button,
                    cell: (x: x, y: 1),
                    pixel: (x: 9 * x + 2, y: 21),
                    shift: m.isOdd,
                    alt: m & 2 != 0,
                    control: m & 4 != 0));
              }
            }
          }
        }
      }
    }
    expect(output, hasLength(7200));
    expect(sha256.convert(utf8.encode(jsonEncode(output))).toString(),
        '7cd3e3aec5878475a32fa35bf7e69c40e8b04d51ef17c2e08216b1a8ea3a9928');
  });

  test('$_id protocol gates, VT200 limits and modifiers', () {
    final s = _Surface();
    addTearDown(s.dispose);
    String? report(TerminalMouseAction action, {int button = 2, int x = 3}) =>
        terminalMouseReport(s.screen, action,
            cell: (x: x, y: 1),
            pixel: (x: 34, y: 21),
            button: button,
            control: true,
            alt: true,
            shift: true);
    const press = TerminalMouseAction.press;
    const up = TerminalMouseAction.release;
    const move = TerminalMouseAction.move;
    expect(report(press), isNull);
    s.mode('x10', encoding: 'default');
    expect(report(press)!.codeUnits, [27, 91, 77, 34, 36, 34]);
    expect(report(up), isNull);
    expect(report(TerminalMouseAction.wheelUp), isNull);
    s.mode('vt200', encoding: 'default');
    expect(report(up)!.codeUnits, [27, 91, 77, 63, 36, 34]);
    expect(report(move), isNull);
    s.screen.cols = 512;
    expect(report(press, x: 222)!.codeUnits[4], 255);
    expect(report(press, x: 223), isNull);
    s.mode('drag');
    expect(report(move, button: 3), isNull);
    expect(report(move), '\x1b[<62;4;2M');
    expect(report(up), '\x1b[<30;4;2m');
    expect(report(press, x: 511), '\x1b[<30;512;2M');
    s.mode('any', encoding: 'pixels');
    expect(report(move, button: 3), '\x1b[<63;34;21M');
    expect(report(TerminalMouseAction.wheelDown), '\x1b[<93;34;21M');
    expect(report(press, x: -1), isNull);
  });

  test('$_id normal soft wrap, wide character and alternate logical rows', () {
    final screen = TerminalScreen(fixture.page());
    screen.cursor = (x: 22, y: 0);
    screen.rows[1] = TerminalRow({
      ...fixture.line(1, '中z'),
      'wrapped': true,
      'spans': [
        [0, 2, 0, 1],
        for (var i = 2; i < 24; i++) [i, i + 1, i - 1, i]
      ]
    });
    expect(terminalMoveTo(screen, (x: 2, y: 1)), '\x1b[C' * 4);
    screen.alternate = true;
    screen.modes['cursor'] = true;
    expect(terminalMoveTo(screen, (x: 2, y: 1)), '\x1bOC' * 3);
    expect(terminalMoveTo(screen, (x: 20, y: 2)), '\x1bOB\x1bOD\x1bOD');
    screen.base = 1;
    expect(terminalMoveTo(screen, (x: 4, y: 2)), isEmpty);
  });

  late _Surface s;
  late FocusNode node;
  setUp(() {
    s = _Surface();
    node = FocusNode();
    addTearDown(node.dispose);
    addTearDown(s.dispose);
  });
  Future<void> mount(WidgetTester t,
      {Map<String, Object> settings = const {}, bool active = true}) async {
    await t.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
                width: 216,
                height: 90,
                child: TerminalViewport(
                    controller: s,
                    focusNode: node,
                    isWindowActive: () => active,
                    appearance: TerminalAppearance.read(
                        {},
                        (k) => k == 'terminal.integrated.gpuAcceleration'
                            ? 'off'
                            : settings[k]))))));
    node.requestFocus();
    await t.pump();
    await t.pump();
  }

  Future<void> wheel(WidgetTester t, double dy) async {
    await t.sendEventToBinding(PointerScrollEvent(
        position: const Offset(17, 31), scrollDelta: Offset(0, dy)));
    await t.pump();
  }

  testWidgets(
      '$_id tracking drag, duplicate moves, Shift selection, release and mode loss',
      (t) async {
    await mount(t);
    s.mode('drag');
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    final drag = await t.startGesture(const Offset(10, 20),
        kind: PointerDeviceKind.mouse);
    await drag.moveTo(const Offset(29, 21));
    await drag.moveTo(const Offset(30, 22));
    await drag.up();
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(s.input, ['\x1b[<16;2;2M', '\x1b[<48;4;2M', '\x1b[<16;4;2m']);
    s.input.clear();
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final select = await t.startGesture(const Offset(10, 4));
    await select.moveTo(const Offset(30, 4));
    await select.up();
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(s.input, isEmpty);
    final lost = await t.startGesture(const Offset(9, 19));
    s.mode('none', alternate: false);
    await lost.up();
    expect(s.input, ['\x1b[<0;2;2M']);
    s.mode('vt200', encoding: 'default');
    await t.tapAt(const Offset(10, 20));
    expect(s.binary, [
      [27, 91, 77, 32, 34, 34],
      [27, 91, 77, 35, 34, 34]
    ]);
  });

  testWidgets('$_id hover precision and wheel owner across buffers', (t) async {
    await mount(t);
    await wheel(t, 36);
    expect(s.scrolls, [2]);
    s.mode('none');
    await wheel(t, -90);
    s.mode('any', encoding: 'pixels');
    await t.sendEventToBinding(
        const PointerHoverEvent(position: Offset(34.25, 21.75)));
    await t.sendEventToBinding(
        const PointerHoverEvent(position: Offset(34.8, 21.1)));
    await wheel(t, -90);
    await wheel(t, 90);
    expect(s.input,
        ['\x1b[A', '\x1b[<35;34;21M', '\x1b[<64;17;31M', '\x1b[<65;17;31M']);
    expect(s.scrolls, [2]);
  });

  testWidgets(
      '$_id Alt click moves only at prompt, honors config, never also reports',
      (t) async {
    await mount(t);
    await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    const point = Offset(38, 74);
    await t.tapAt(point);
    expect(s.input, ['\x1b[C\x1b[C']);
    s.screen.base = 2;
    await t.tapAt(point);
    s.screen.base = 0;
    await mount(t, settings: {'editor.multiCursorModifier': 'ctrlCmd'});
    await t.tapAt(point);
    await mount(t,
        settings: {'terminal.integrated.altClickMovesCursor': false});
    await t.tapAt(point);
    expect(s.input, hasLength(1));
    await mount(t);
    s.mode('vt200');
    await t.tapAt(point);
    await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(s.input.skip(1), ['\x1b[<8;5;5M', '\x1b[<8;5;5m']);
  });

  testWidgets('$_id IME, inactive and rejected press do not leak stale input',
      (t) async {
    await mount(t);
    s.mode('drag');
    t.testTextInput.updateEditingValue(const TextEditingValue(
        text: '中',
        selection: TextSelection.collapsed(offset: 1),
        composing: TextRange(start: 0, end: 1)));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.tapAt(const Offset(10, 20));
    await wheel(t, -90);
    expect(node.hasPrimaryFocus, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    s.reject = true;
    final failed = await t.startGesture(const Offset(10, 20));
    s.reject = false;
    await failed.up();
    await mount(t, active: false);
    await t.tapAt(const Offset(10, 20));
    await wheel(t, 90);
    expect(s.input, isEmpty);
    expect(s.scrolls, isEmpty);
  });

  testWidgets('$_id mouse press refocuses a live view and blur drops capture',
      (t) async {
    await mount(t);
    s.mode('drag');
    node.unfocus();
    await t.pump();
    expect(node.hasPrimaryFocus, isFalse);
    await wheel(t, 90);
    expect(s.input, isEmpty);
    final drag = await t.startGesture(const Offset(11, 21));
    await t.pump();
    expect(node.hasPrimaryFocus, isTrue);
    expect(s.input, ['\x1b[<0;2;2M']);
    node.unfocus();
    await t.pump();
    await drag.moveTo(const Offset(20, 5));
    await drag.up();
    expect(s.input, hasLength(1));
  });

  testWidgets('$_id slow Alt press and fractional wheels have bounded state',
      (t) async {
    await mount(t);
    await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    final pointer = TestPointer(53);
    await t.sendEventToBinding(pointer.down(const Offset(38, 74)));
    await t.sendEventToBinding(
        pointer.up(timeStamp: const Duration(milliseconds: 500)));
    await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(s.input, isEmpty);
    s.mode('any');
    await wheel(t, 30);
    expect(s.input, isEmpty);
    await wheel(t, 30);
    expect(s.input, ['\x1b[<65;2;2M']);
    s.mode('none');
    await wheel(t, 30);
    s.mode('drag');
    await wheel(t, 30);
    expect(s.input, hasLength(1));
  });

  test('$_id old renderer option payload preserves defaults', () {
    final theme = TerminalAppearance.read(
        {},
        (key) => switch (key) {
              'editor.tabFocusMode' => true,
              'terminal.integrated.altClickMovesCursor' => false,
              _ => null
            });
    expect(TerminalAppearance.decode(theme.wire).pointer.tabFocus, isTrue);
    final old = (jsonDecode(theme.wire) as List).take(11).toList();
    final pointer = TerminalAppearance.decode(jsonEncode(old)).pointer;
    expect(pointer.altClick, isTrue);
    expect(pointer.tabFocus, isFalse);
  });
}
