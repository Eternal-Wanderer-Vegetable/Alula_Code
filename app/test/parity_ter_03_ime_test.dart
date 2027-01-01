import 'dart:convert';
import 'dart:io';

import 'package:alula_app/terminal/terminal_grid_painter.dart';
import 'package:alula_app/terminal/terminal_ime.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'parity_ter_09_viewport_test.dart' as fixture;

class _Surface extends ChangeNotifier implements TerminalSurface {
  @override
  final screen = TerminalScreen(fixture.page());
  final inputs = <String>[];
  @override
  bool closed = false;
  bool reject = false;
  @override
  bool send(String text) {
    if (reject || closed) return false;
    inputs.add(text);
    return true;
  }

  @override
  void resize(int cols, int rows) {}
  @override
  void scroll(int lines) {}
  void update() => notifyListeners();
}

const _name = 'parity-ter-03-ime';
void main() {
  late _Surface owner;
  late FocusNode focus;
  setUp(() {
    owner = _Surface();
    focus = FocusNode();
    addTearDown(focus.dispose);
  });

  Future<void> mount(WidgetTester t,
      {bool visible = true,
      bool active = true,
      TerminalMetrics metrics = const TerminalMetrics()}) async {
    await t.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
            child: SizedBox(
                width: 216,
                height: 90,
                child: TerminalViewport(
                    controller: owner,
                    focusNode: focus,
                    metrics: metrics,
                    visible: visible,
                    isWindowActive: () => active)))));
    if (visible) focus.requestFocus();
    await t.pump();
    await t.pump(); // Layout after FocusManager applies the request.
  }

  Future<void> compose(WidgetTester t, String text, {int start = 0}) async {
    t.testTextInput.updateEditingValue(TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
        composing: TextRange(start: start, end: text.length)));
    await t.pump();
  }

  int client(WidgetTester t) => (t.testTextInput.log
          .lastWhere((m) => m.method == 'TextInput.setClient')
          .arguments as List)
      .first as int;

  Future<void> channel(
      WidgetTester t, int id, String method, Object payload) async {
    final ch = SystemChannels.textInput;
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        ch.name,
        ch.codec.encodeMethodCall(
            MethodCall('TextInputClient.$method', [id, payload])),
        null);
    await t.pump();
  }

  testWidgets('$_name Windows guard follows the latest input connection',
      (t) async {
    const host = MethodChannel('alula/window_host');
    final messages = <bool>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(host, (call) async {
      expect(call.method, 'setTerminalIme');
      messages.add(call.arguments as bool);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(host, null));
    TerminalIme attach() =>
        TerminalIme(t.view.viewId, () => true, owner.send, () {});
    final old = attach();
    final current = attach();
    old.close();
    expect(messages, [true, true]);
    current.close();
    expect(messages, [true, true, false]);
  }, skip: !Platform.isWindows);

  testWidgets('$_name fixed-size scroll updates the native transform',
      (t) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await t.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
            child: SizedBox(
                width: 150,
                height: 90,
                child: SingleChildScrollView(
                    controller: scroll,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                        width: 216,
                        child: TerminalViewport(
                            controller: owner, focusNode: focus)))))));
    focus.requestFocus();
    await t.pump();
    await compose(t, 'a');
    double left() {
      final args = t.testTextInput.log
          .lastWhere((m) => m.method == 'TextInput.setEditableSizeAndTransform')
          .arguments as Map;
      return (args['transform'] as List)[12] as double;
    }

    final start = left();
    scroll.jumpTo(12);
    await t.pump();
    expect(left(), start - 12);
    expect(owner.inputs, isEmpty);
  });

  testWidgets('$_name preedit follows the grid and commits once', (t) async {
    await mount(t);
    final input = t.testTextInput;
    expect(input.hasAnyClients, isTrue);
    Map rect() => input.log
        .lastWhere((m) => m.method == 'TextInput.setMarkedTextRect')
        .arguments as Map;
    expect(rect(), containsPair('x', 18.0));
    expect(rect(), containsPair('y', 72.0));
    await compose(t, '');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await compose(t, 'ni');
    await compose(t, 'ni hao');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.space, character: ' ');
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(owner.inputs, isEmpty);
    final paint = t.widget<CustomPaint>(find.byType(CustomPaint));
    expect((paint.foregroundPainter as TerminalPreedit).value.text, 'ni hao');
    expect(owner.screen.visibleText, isNot(contains('ni hao')));
    owner.screen.cursor = (x: 12, y: 1);
    owner.update();
    await t.pump();
    expect(rect(), containsPair('x', 108.0));
    expect(rect(), containsPair('y', 18.0));
    await mount(t, metrics: const TerminalMetrics(width: 11, height: 20));
    expect(rect(), containsPair('x', 132.0));
    expect(rect(), containsPair('y', 20.0));
    owner.screen.cursor = (x: 23, y: 18);
    owner.update();
    await compose(t, '🚀' * 35);
    expect(rect(), containsPair('x', 205.0));
    expect(rect(), containsPair('y', 70.0));
    input.enterText('你好');
    await t.pump();
    await input.receiveAction(TextInputAction.done);
    expect(owner.inputs, ['你好']);
    expect(t.widget<CustomPaint>(find.byType(CustomPaint)).foregroundPainter,
        isNull);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(owner.inputs, ['你好', '\r']);
  });

  testWidgets(
      '$_name AltGr, dead key, combining accent and emoji preserve bytes',
      (t) async {
    await mount(t);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyDownEvent(LogicalKeyboardKey.altRight);
    await t.sendKeyEvent(LogicalKeyboardKey.keyV, character: '@');
    await t.sendKeyUpEvent(LogicalKeyboardKey.altRight);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(owner.inputs, isEmpty);
    t.testTextInput.enterText('@');
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.quote, character: '´');
    await t.sendKeyEvent(LogicalKeyboardKey.keyE, character: 'é');
    expect(owner.inputs, ['@']);
    for (final s in ['é', 'e\u0301', '👩‍💻', '😀', '😀']) {
      t.testTextInput.enterText(s);
      await t.pump();
    }
    expect(utf8.encode(owner.inputs.join()), utf8.encode('@ée\u0301👩‍💻😀😀'));
  });

  testWidgets('$_name Windows deltas may arrive before state reset', (t) async {
    await mount(t);
    final id = client(t);
    Future<void> send(String old, String text, int base, int extent, int start,
            int end) =>
        channel(t, id, 'updateEditingStateWithDeltas', {
          'deltas': [
            {
              'oldText': old,
              'deltaText': text,
              'deltaStart': base,
              'deltaEnd': extent,
              'selectionBase': end < 0 ? old.length + text.length : end,
              'selectionExtent': end < 0 ? old.length + text.length : end,
              'selectionAffinity': 'TextAffinity.downstream',
              'selectionIsDirectional': false,
              'composingBase': start,
              'composingExtent': end
            }
          ]
        });
    await send('', '😀', 0, 0, -1, -1);
    await send('😀', 'a', 2, 2, -1, -1);
    await send('', '', -1, -1, 0, 0);
    await send('', 'ni', 0, 0, 0, 2);
    await send('ni', '你', 0, 2, 0, 1);
    expect(owner.inputs, ['😀', 'a']);
    await send('你', '', -1, -1, -1, -1);
    expect(owner.inputs, ['😀', 'a', '你']);
    await compose(t, '한');
    await compose(t, '한글', start: 1);
    expect(owner.inputs.last, '한');
    t.testTextInput.enterText('한글');
    await t.pump();
    expect(owner.inputs, ['😀', 'a', '你', '한', '글']);
  });

  for (final reason in [
    'escape',
    'focus',
    'hidden',
    'inactive',
    'switch',
    'close',
    'dispose',
    'cancel'
  ]) {
    testWidgets('$_name discards preedit on $reason', (t) async {
      await mount(t);
      final before = owner;
      final old = client(t);
      await compose(t, 'pending');
      switch (reason) {
        case 'escape':
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
        case 'focus':
          focus.unfocus();
        case 'hidden':
          await mount(t, visible: false);
        case 'inactive':
          await mount(t, active: false);
        case 'switch':
          owner = _Surface();
          await mount(t);
        case 'close':
          owner.closed = true;
          owner.update();
        case 'dispose':
          await t.pumpWidget(const SizedBox());
        case 'cancel':
          t.testTextInput.enterText('');
      }
      await t.pump();
      if (reason != 'cancel') {
        await channel(t, old, 'updateEditingState',
            const TextEditingValue(text: 'late').toJSON());
      }
      expect(before.inputs, isEmpty);
      expect(owner.inputs, isEmpty);
      if (['escape', 'switch', 'cancel'].contains(reason)) {
        t.testTextInput.enterText('x');
        await t.pump();
        expect(owner.inputs, ['x']);
      }
    });
  }

  testWidgets('$_name rejected input and oversized preedit are never retried',
      (t) async {
    await mount(t);
    await compose(t, 'a' * 100001);
    owner.reject = true;
    t.testTextInput.enterText('discard');
    await t.pump();
    owner.reject = false;
    t.testTextInput.enterText('ok');
    await t.pump();
    expect(owner.inputs, ['ok']);
  });
}
