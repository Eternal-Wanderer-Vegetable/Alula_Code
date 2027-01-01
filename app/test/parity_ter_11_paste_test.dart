import 'package:alula_app/terminal/terminal_colors.dart';
import 'package:alula_app/terminal/terminal_paste.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'parity_ter_09_viewport_test.dart' as fixture;

const _id = 'parity-ter-11-paste';
const _warning = ValueKey('terminal-paste-warning');
const _primary = MethodChannel('alula/terminal_primary');

class _Surface extends ChangeNotifier implements TerminalSurface {
  @override
  final screen = TerminalScreen(fixture.page());
  final focus = FocusNode();
  final input = <String>[];
  bool reject = false;
  @override
  bool closed = false;
  int remember = 0;
  String clipboard = 'first\r\nsecond';
  bool deny = false;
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
  void close() {
    closed = true;
    notifyListeners();
  }
}

Future<(_Surface, _Surface)> _mount(WidgetTester t,
    {Object policy = 'auto', bool bracketed = false}) async {
  final a = _Surface(), b = _Surface();
  a.screen.modes['paste'] = bracketed;
  final messenger = t.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method != 'Clipboard.getData') return null;
    if (a.deny) throw PlatformException(code: 'busy');
    return {'text': a.clipboard};
  });
  messenger.setMockMethodCallHandler(
      _primary, (call) async => call.method == 'read' ? a.clipboard : null);
  addTearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    messenger.setMockMethodCallHandler(_primary, null);
    for (final s in [a, b]) {
      s.focus.dispose();
      s.dispose();
    }
  });
  final appearance = TerminalAppearance.read(
      {},
      (key) => switch (key) {
            'terminal.integrated.gpuAcceleration' => 'off',
            'terminal.integrated.enableMultiLinePasteWarning' => policy,
            'terminal.integrated.rightClickBehavior' => 'paste',
            'terminal.integrated.middleClickBehavior' => 'paste',
            _ => null
          });
  await t.pumpWidget(MaterialApp(
      home: Material(
          child: Row(children: [
    for (final s in [a, b])
      SizedBox(
          width: 216,
          height: 90,
          child: TerminalViewport(
              controller: s,
              focusNode: s.focus,
              appearance: TerminalAppearance.decode(appearance.wire,
                  neverWarn: () => s.remember++))),
  ]))));
  a.focus.requestFocus();
  await t.pumpAndSettle();
  return (a, b);
}

Future<void> _choose(WidgetTester t, int index) async {
  await t.tap(find.byKey(ValueKey('terminal-paste-$index')));
  await t.pumpAndSettle();
}

void main() {
  test(
      '$_id warning defaults, line endings, trailing whitespace and legacy values',
      () {
    for (final policy in [
      'auto',
      'always',
      'never',
      false,
      true,
      'invalid',
      null
    ]) {
      for (final bracketed in [true, false]) {
        final always = policy == 'always',
            never = policy == 'never' || policy == false;
        final auto = !always && !never;
        TerminalPaste? plan(String input) => TerminalPaste.prepare(input,
            bracketed: bracketed, policy: TerminalPaste.warning(policy));
        expect(plan('foo')!.preview, isNull);
        expect(plan(''), isNull);
        for (final suffix in ['\n', '\r\n', '\r', '\n ', '\n\t']) {
          final p = plan('foo$suffix')!;
          expect(p.preview != null, always);
          expect(
              p.normalized(),
              auto && !bracketed
                  ? 'foo'
                  : 'foo$suffix'
                      .replaceAll('\r\n', '\r')
                      .replaceAll('\n', '\r'));
        }
        for (final sep in ['\r', '\r\n', '\n']) {
          final p = plan('foo${sep}bar')!;
          expect(p.preview != null, always || auto && !bracketed);
          expect(p.normalized(), 'foo\rbar');
          expect(p.normalized(singleLine: true), 'foobar');
        }
      }
    }
    expect(
        TerminalPaste.prepare('a' * (TerminalPaste.maxUnits + 1),
            bracketed: false, policy: 'never'),
        isNull);
  });
  testWidgets(
      '$_id preview bounded, escaped controls, cancel and single line without duplication',
      (t) async {
    final (s, _) = await _mount(t);
    final prefix = 'x' * 29;
    s.clipboard = '$prefix🦊\r\n中文\x1b\t\nthird\nfourth';
    final pending = TerminalViewport.paste(s.focus);
    await t.pumpAndSettle();
    expect(find.byKey(_warning), findsOneWidget);
    expect(find.text('要将 4 行文本粘贴到终端吗？'), findsOneWidget);
    expect(find.text('$prefix…\n中文\\u001b\\u0009\nthird\n…'), findsOneWidget);
    expect(await TerminalViewport.paste(s.focus), isFalse);
    await t.tap(find.text('不再询问'));
    await _choose(t, 0);
    expect(await pending, isFalse);
    expect(s.remember, 0);
    expect(s.input, isEmpty);
    final next = TerminalViewport.paste(s.focus);
    await t.pumpAndSettle();
    await t.tap(find.text('不再询问'));
    await _choose(t, 1);
    expect(await next, isTrue);
    expect(s.remember, 1);
    expect(s.input, ['$prefix🦊中文\x1b\tthirdfourth']);
    expect(s.focus.hasPrimaryFocus, isTrue);
  });
  testWidgets(
      '$_id focus change during preview cancels even after focus returns',
      (t) async {
    final (a, b) = await _mount(t);
    final pending = TerminalViewport.paste(a.focus);
    await t.pumpAndSettle();
    expect(find.byKey(_warning), findsOneWidget);
    b.focus.requestFocus();
    await t.pumpAndSettle();
    a.focus.requestFocus();
    await t.pumpAndSettle();
    expect(find.byKey(_warning), findsNothing);
    expect(await pending, isFalse);
    expect(a.input, isEmpty);
    expect(b.input, isEmpty);
  });
  testWidgets(
      '$_id mode change, read error, admission failure and close never send or persist',
      (t) async {
    final (s, _) = await _mount(t, policy: 'always');
    s.deny = true;
    expect(await TerminalViewport.paste(s.focus), isFalse);
    s.deny = false;
    for (final action in ['mode', 'rejected', 'closed']) {
      final pending = TerminalViewport.paste(s.focus);
      await t.pumpAndSettle();
      await t.tap(find.text('不再询问'));
      if (action == 'mode') s.screen.modes['paste'] = true;
      if (action == 'rejected') s.reject = true;
      if (action == 'closed') {
        s.close();
        await t.pumpAndSettle();
      } else {
        await _choose(t, 2);
      }
      expect(await pending, isFalse);
    }
    expect(s.input, isEmpty);
    expect(s.remember, 0);
  });
  testWidgets(
      '$_id right, middle and PRIMARY share always warning and ESC escaping',
      (t) async {
    final (s, _) = await _mount(t, bracketed: true, policy: 'always');
    s.clipboard = '中\r\n\x1b[201~\n';
    for (final button in [kSecondaryButton, kMiddleMouseButton]) {
      await t.tapAt(t.getCenter(find.byType(TerminalViewport).first),
          buttons: button);
      await t.pumpAndSettle();
      expect(find.byKey(_warning), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byKey(_warning), findsNothing);
      expect(s.input, isEmpty);
    }
    final pending = TerminalViewport.pastePrimary(s.focus);
    await t.pumpAndSettle();
    await _choose(t, 2);
    expect(await pending, isTrue);
    expect(s.input, ['\x1b[200~中\r\u241b[201~\r\x1b[201~']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  testWidgets(
      '$_id Ctrl+V opens warning, keyboard cancel and tab confirm never leak keys',
      (t) async {
    final (s, _) = await _mount(t);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyV);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    expect(find.byKey(_warning), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(s.input, isEmpty);
    final p = TerminalViewport.paste(s.focus);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(await p, isTrue);
    expect(s.input, ['first\rsecond']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
