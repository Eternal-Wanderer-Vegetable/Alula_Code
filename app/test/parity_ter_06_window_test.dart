import 'dart:async';
import 'dart:convert';

import 'package:alula_app/bridge/alula_terminal.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

TerminalJson _windowFrame() => {
      'revision': 1,
      'content': 1,
      'full': true,
      'height': 2,
      'cols': 6,
      'base': 50,
      'viewport': 42,
      'cursor': [4, 1],
      'title': '终端 🦊',
      'alternate': false,
      'modes': {'visible': true, 'paste': false, 'cursor': true},
      'palette': {
        'fg': 0xffffffff,
        'bg': 0xff000000,
        'cursor': 0xffeeeeee,
        'indexed': List.filled(256, 0xff000000)..[1] = 0xff1000ce,
      },
      'rows': [
        {
          'row': 0,
          'printed': 6,
          'text': 'A🦊e\u0301界',
          'wrapped': false,
          'spans': [
            [0, 1, 0, 1],
            [1, 3, 1, 3],
            [3, 4, 3, 5],
            [4, 6, 5, 6],
          ],
          'styles': [
            [3, 1, 1, -1],
            [6, 8, 0x01123456, 2],
          ],
        },
        {
          'row': 1,
          'printed': 6,
          'text': 'second',
          'wrapped': true,
          'spans': [
            for (var x = 0; x < 6; x++) [x, x + 1, x, x + 1]
          ],
          'styles': [
            [6, 0, -1, -1]
          ],
        },
      ],
    };

class _WindowSurface extends ChangeNotifier implements TerminalSurface {
  _WindowSurface() {
    addTearDown(dispose);
  }

  final input = <String>[];
  final sizes = <TerminalDimensions>[];
  @override
  final screen = TerminalScreen(_windowFrame());
  @override
  bool closed = false;

  @override
  bool send(String text) {
    // Record even an invalid attempt so tests detect stale dispatch.
    input.add(text);
    return !closed;
  }

  @override
  void resize(int cols, int rows) => sizes.add((cols: cols, rows: rows));
  @override
  void scroll(int lines) {}
}

class _WindowClipboard {
  _WindowClipboard() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        text = (call.arguments as Map)['text'] as String;
      }
      if (call.method == 'Clipboard.getData') {
        reads++;
        await pending?.future;
        return {'text': text};
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
  }

  String text = 'secret';
  int reads = 0;
  Completer<void>? pending;
}

FocusNode _focus() {
  final node = FocusNode();
  addTearDown(node.dispose);
  return node;
}

Widget _host(TerminalSurface surface, FocusNode node,
        {bool Function()? active}) =>
    Directionality(
        textDirection: TextDirection.ltr,
        child: TerminalViewport(
            controller: surface, focusNode: node, isWindowActive: active));

Future<void> _chord(WidgetTester tester, LogicalKeyboardKey key,
    {bool shift = false}) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

void main() {
  test('parity-ter-06-window visible page round-trips after a skipped frame',
      () {
    final frame = _windowFrame();
    final owner = TerminalScreen(frame);
    final wire = jsonDecode(jsonEncode(owner.snapshot())) as TerminalJson;
    expect(wire, frame);
    final remote = TerminalScreen(wire);
    expect(remote.cursor, (x: 4, y: 9));
    expect(remote.cursorVisible, isFalse);
    expect(remote.rows.first.hit(3), [3, 4, 3, 5]);

    final last = (wire['rows'] as List).last as TerminalJson;
    owner.apply({
      ...frame,
      'revision': 2,
      'content': 2,
      'full': false,
      'palette': null,
      'rows': [
        {...last, 'text': 'latest'}
      ],
    });
    owner.apply({
      ...frame,
      'revision': 3,
      'content': 2,
      'full': false,
      'palette': null,
      'rows': [],
      'viewport': 50,
      'modes': {'visible': true, 'paste': true},
    });
    expect(remote.apply(owner.snapshot()), isTrue);
    expect(remote.content, 2);
    expect(remote.rows.last.printed, 6);
    expect(remote.visibleText, 'A🦊e\u0301界\nlatest');
    expect(remote.cursor, (x: 4, y: 1));
    expect(remote.cursorVisible, isTrue);
    expect(remote.rows.last.wrapped, isTrue);
    expect(remote.modes['paste'], isTrue);
    expect(remote.palette, frame['palette']);
    expect(remote.apply(wire), isFalse);
    expect(remote.fullFrames, 2);
    expect(owner.fullFrames, 1);
  });

  testWidgets('parity-ter-06-window rehosts the same surface across DPRs',
      (tester) async {
    tester.view.physicalSize = const Size(720, 360);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final main = _focus(), auxiliary = _focus();
    final surface = _WindowSurface();
    for (final (node, dpr) in [(main, 1.0), (auxiliary, 2.0), (main, 1.25)]) {
      tester.view.devicePixelRatio = dpr;
      await tester.pumpWidget(_host(surface, node));
      node.requestFocus();
      await tester.pump();
      expect(node.hasPrimaryFocus, isTrue);
      expect(
          tester
              .widget<TerminalViewport>(find.byType(TerminalViewport))
              .controller,
          same(surface));
      await tester.pumpWidget(const SizedBox.shrink());
      expect(surface.closed, isFalse);
    }
    expect(surface.sizes, [
      (cols: 80, rows: 20),
      (cols: 40, rows: 10),
      (cols: 64, rows: 16),
    ]);
  });

  testWidgets('parity-ter-06-window inactive host rejects keys and clipboard',
      (tester) async {
    final clipboard = _WindowClipboard();
    final surface = _WindowSurface();
    final node = _focus();
    await tester.pumpWidget(_host(surface, node, active: () => false));
    node.requestFocus();
    await tester.pump();
    expect(node.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyX, character: 'x');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await _chord(tester, LogicalKeyboardKey.keyC);
    await _chord(tester, LogicalKeyboardKey.keyV);
    expect(clipboard.reads, 0);
    expect(surface.input, isEmpty);
  });

  testWidgets('parity-ter-06-window copy, interrupt and bracketed paste',
      (tester) async {
    final clipboard = _WindowClipboard();
    final surface = _WindowSurface();
    final node = _focus();
    await tester.pumpWidget(_host(surface, node, active: () => true));
    node.requestFocus();
    await tester.pump();
    await _chord(tester, LogicalKeyboardKey.keyC);
    expect(surface.input, ['\x03']);
    expect(await TerminalViewport.copySelection(node), isFalse);
    final drag = await tester.startGesture(const Offset(3, 4));
    await drag.moveTo(const Offset(29, 4));
    await drag.up();
    await tester.pump();
    for (final shift in [false, true]) {
      clipboard.text = '';
      await _chord(tester, LogicalKeyboardKey.keyC, shift: shift);
      expect(clipboard.text, 'A🦊e\u0301');
    }
    expect(surface.input, ['\x03']);
    await _chord(tester, LogicalKeyboardKey.keyV);
    surface.screen.modes['paste'] = true;
    clipboard.text = 'one\r\ntwo\n\x1b[201~';
    await _chord(tester, LogicalKeyboardKey.keyV, shift: true);
    expect(clipboard.reads, 2);
    expect(surface.input, [
      '\x03',
      'A🦊e\u0301',
      '\x1b[200~one\rtwo\r\u241b[201~\x1b[201~',
    ]);
  });

  testWidgets('parity-ter-06-window focus loss invalidates an in-flight paste',
      (tester) async {
    final clipboard = _WindowClipboard()..pending = Completer<void>();
    final a = _WindowSurface(), b = _WindowSurface();
    final first = _focus(), second = _focus();
    await tester.pumpWidget(Row(textDirection: TextDirection.ltr, children: [
      Expanded(child: _host(a, first, active: () => true)),
      Expanded(child: _host(b, second, active: () => true)),
    ]));
    first.requestFocus();
    await tester.pump();
    await _chord(tester, LogicalKeyboardKey.keyV);
    expect(clipboard.reads, 1);
    second.requestFocus();
    await tester.pump();
    expect(second.hasPrimaryFocus, isTrue);
    expect(await TerminalViewport.paste(first), isFalse);
    first.requestFocus();
    await tester.pump();
    expect(first.hasPrimaryFocus, isTrue);
    clipboard.pending!.complete();
    await tester.pump();
    expect(a.input, isEmpty);
    expect(b.input, isEmpty);
    expect(await TerminalViewport.paste(first), isTrue);
    expect(a.input, ['secret']);
    expect(b.input, isEmpty);
  });

  for (final change in ['inactive', 'replaced', 'closed', 'unmounted']) {
    testWidgets('parity-ter-06-window rejects stale paste when $change',
        (tester) async {
      final clipboard = _WindowClipboard()..pending = Completer<void>();
      final owner = _WindowSurface(), replacement = _WindowSurface();
      final node = _focus();
      var active = true;
      await tester.pumpWidget(_host(owner, node, active: () => active));
      node.requestFocus();
      await tester.pump();
      final paste = TerminalViewport.paste(node);
      await tester.pump();
      expect(clipboard.reads, 1);
      switch (change) {
        case 'inactive':
          active = false;
        case 'replaced':
          await tester
              .pumpWidget(_host(replacement, node, active: () => active));
        case 'closed':
          owner.closed = true;
        case 'unmounted':
          await tester.pumpWidget(const SizedBox.shrink());
      }
      clipboard.pending!.complete();
      await tester.pump();
      expect(await paste, isFalse);
      expect(owner.input, isEmpty);
      expect(replacement.input, isEmpty);
    });
  }
}
