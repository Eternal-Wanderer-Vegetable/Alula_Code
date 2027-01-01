import 'package:alula_app/terminal/terminal_clipboard.dart';
import 'package:alula_app/terminal/terminal_colors.dart';
import 'package:alula_app/terminal/terminal_keys.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:alula_app/workbench/context_keys.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'parity_ter_09_viewport_test.dart' as fixture;

const _id = 'parity-ter-11-copy';
const _primary = MethodChannel('alula/terminal_primary');

class _Surface extends ChangeNotifier
    implements TerminalSurface, TerminalSelectionSource {
  final node = FocusNode();
  @override
  final screen = TerminalScreen(fixture.page());
  @override
  bool closed = false;
  final sent = <String>[], writes = <String>[], primary = <String>[];
  String highlight = '';
  bool deny = false;
  int reads = 0, words = 0;
  @override
  void resize(int cols, int rows) {}
  @override
  void scroll(int lines) {}
  @override
  bool send(String text) {
    sent.add(text);
    return true;
  }

  @override
  Future<Map<String, Object?>?> selection(Map<String, Object?> request) async {
    expect(request['unit'], 'word');
    words++;
    return {
      'start': [0, 0],
      'end': [4, 0]
    };
  }

  Future<Object?> system(MethodCall call) async {
    switch (call.method) {
      case 'Clipboard.setData':
        if (deny) throw PlatformException(code: 'busy');
        writes.add((call.arguments as Map)['text'] as String);
      case 'Clipboard.getData':
        reads++;
        if (deny) throw PlatformException(code: 'denied');
        return {'text': 'one\r\ntwo'};
    }
    return null;
  }
}

Future<_Surface> _mount(WidgetTester t,
    {String? right, bool auto = false, bool middle = false}) async {
  final owner = _Surface();
  final messenger = t.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, owner.system);
  messenger.setMockMethodCallHandler(_primary, (call) async {
    if (owner.deny) throw PlatformException(code: 'no primary');
    if (call.method == 'read') return 'primary';
    owner.primary.add(call.arguments as String);
    return null;
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    messenger.setMockMethodCallHandler(_primary, null);
    owner.node.dispose();
    owner.dispose();
  });
  final settings = {
    // This fixture isolates copy/menu routing. Confirmation is covered by TER-11 paste.
    'terminal.integrated.enableMultiLinePasteWarning': 'never',
    'terminal.integrated.rightClickBehavior': right,
    'terminal.integrated.middleClickBehavior': middle ? 'paste' : 'default',
    'terminal.integrated.copyOnSelection': auto,
    'terminal.integrated.gpuAcceleration': 'off'
  };
  final appearance = TerminalAppearance.read({}, (key) => settings[key]);
  await t.pumpWidget(MaterialApp(
      home: Material(
          child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                  width: 216,
                  height: 90,
                  child: TerminalViewport(
                      controller: owner,
                      focusNode: owner.node,
                      appearance: TerminalAppearance.decode(appearance.wire),
                      onSelection: (s) => owner.highlight = s))))));
  owner.node.requestFocus();
  await t.pumpAndSettle();
  return owner;
}

Future<void> _click(WidgetTester t, {int buttons = kSecondaryButton}) async {
  await t.tapAt(const Offset(11, 6), buttons: buttons);
  await t.pumpAndSettle();
}

Future<void> _drag(WidgetTester t, {bool column = false}) async {
  if (column) await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  final p =
      await t.startGesture(column ? const Offset(11, 40) : const Offset(2, 6));
  await p.moveTo(column ? const Offset(47, 58) : const Offset(38, 6));
  await p.up();
  if (column) await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await t.pumpAndSettle();
}

void main() {
  const windows = TargetPlatform.windows,
      mac = TargetPlatform.macOS,
      linux = TargetPlatform.linux;
  test('$_id bindings follow selection and desktop modifiers', () {
    final ctx = ContextKeyService();
    addTearDown(ctx.dispose);
    ctx.setValues({'terminalFocus': true, 'terminalTextSelected': true});
    for (final platform in [windows, mac, linux]) {
      final keys = KeybindingSet.load(platform: platform);
      String? resolve(String key) => keys
          .bindingForChord(parseChord(key)!, matchesWhen: ctx.matches)
          ?.commandId;
      expect(resolve(platform == mac ? 'cmd+c' : 'ctrl+shift+c'),
          terminalCopyCommand);
      expect(resolve('ctrl+c') == copyClearCommand, platform == windows);
      expect(
          resolve('shift+insert') == terminalPrimaryCommand, platform == linux);
      expect(resolve(platform == mac ? 'cmd+v' : 'ctrl+shift+v'),
          terminalPasteCommand);
    }
  });
  test(
      '$_id HTML escapes markup, respects UTF-16, inverse, truecolor and trailing lines',
      () {
    final palette = TerminalPalette(_Surface().screen.palette, null, true);
    String? html(String s, List runs) =>
        TerminalClipboard.html(s, runs, palette);
    final data = html('🦊e\u0301<&>\r\n', [
      [4, 1 | 4 | 8 | 128, 1, -1],
      [7, 32, 0x01010203, 0x01040506]
    ])!;
    for (final fragment in [
      'white-space:pre',
      'color:#cc0000',
      'font-weight:bold',
      'font-style:italic',
      'underline line-through',
      '🦊e\u0301',
      'color:#040506',
      'background-color:#010203',
      '&lt;&amp;&gt;',
      '\r\n</div>'
    ]) {
      expect(data, contains(fragment));
    }
    expect(
        html('🦊', [
          [1, 0, -1, -1]
        ]),
        isNull);
    expect(
        html('cut', [
          [2, 0, -1, -1]
        ]),
        isNull);
    expect(html('X', List.filled(16385, [1, 0, -1, -1])), isNull);
  });
  testWidgets(
      '$_id Windows default copies, clears only on success, otherwise pastes',
      (t) async {
    final s = await _mount(t);
    expect(await TerminalViewport.copySelection(s.node), isFalse);
    await _drag(t);
    s.deny = true;
    await _click(t);
    expect(s.writes, isEmpty);
    expect(s.highlight, 'ALULA');
    expect(s.reads, 0);
    s.deny = false;
    await _click(t);
    expect(s.writes, ['ALULA']);
    expect(s.highlight, isEmpty);
    await _click(t);
    expect(s.sent, ['one\rtwo']);
    expect(s.node.hasPrimaryFocus, isTrue);
  }, variant: TargetPlatformVariant.only(windows));
  testWidgets(
      '$_id auto copies once on release, rectangular CRLF, paste errors retain selection',
      (t) async {
    final s = await _mount(t, right: 'paste', auto: true);
    await _drag(t, column: true);
    expect(s.writes, ['uild\r\ntatu']);
    s.deny = true;
    await _click(t);
    expect(s.sent, isEmpty);
    expect(s.highlight, 'uild\ntatu');
    s.deny = false;
    await _click(t);
    expect(s.sent, ['one\rtwo']);
    expect(s.node.hasPrimaryFocus, isTrue);
  }, variant: TargetPlatformVariant.only(windows));
  testWidgets('$_id nothing, Shift forces menu and menu copy keeps focus',
      (t) async {
    final s = await _mount(t, right: 'nothing');
    await _drag(t);
    await _click(t);
    expect(find.text('复制'), findsNothing);
    expect(s.reads, 0);
    expect(s.writes, isEmpty);
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await _click(t);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(find.text('复制为 HTML'), findsOneWidget);
    await t.tap(find.text('复制'));
    await t.pumpAndSettle();
    expect(s.writes, ['ALULA']);
    expect(s.highlight, 'ALULA');
    expect(s.node.hasPrimaryFocus, isTrue);
  }, variant: TargetPlatformVariant.only(windows));
  testWidgets(
      '$_id macOS selects a word and leaves an existing selection intact',
      (t) async {
    final s = await _mount(t);
    await _click(t);
    expect(s.highlight, 'ALULA');
    expect(s.words, 1);
    expect(find.text('复制'), findsOneWidget);
    await t.tapAt(const Offset(600, 500));
    await t.pumpAndSettle();
    await _click(t);
    expect(s.words, 1);
    await t.tap(find.text('复制'));
    await t.pumpAndSettle();
    expect(s.writes, ['ALULA']);
    expect(s.node.hasPrimaryFocus, isTrue);
  }, variant: TargetPlatformVariant.only(mac));
  testWidgets(
      '$_id Linux menu, PRIMARY on release, middle read never falls back',
      (t) async {
    final s = await _mount(t);
    await _drag(t);
    expect(s.primary, ['ALULA']);
    expect(s.writes, isEmpty);
    await _click(t);
    expect(s.words, 0);
    await t.tap(find.text('粘贴选择剪贴板'));
    await t.pumpAndSettle();
    await _click(t, buttons: kMiddleMouseButton);
    expect(s.sent, ['primary', 'primary']);
    s.deny = true;
    expect(await TerminalViewport.pastePrimary(s.node), isFalse);
    expect(s.reads, 0);
    expect(s.highlight, 'ALULA');
  }, variant: TargetPlatformVariant.only(linux));
  testWidgets(
      '$_id middle override reads ordinary clipboard and auto copy retains PRIMARY',
      (t) async {
    final s = await _mount(t, middle: true, auto: true);
    await _drag(t);
    await _click(t, buttons: kMiddleMouseButton);
    expect(s.writes, ['ALULA']);
    expect(s.primary, ['ALULA']);
    expect(s.sent, ['one\rtwo']);
  }, variant: TargetPlatformVariant.only(linux));
}
