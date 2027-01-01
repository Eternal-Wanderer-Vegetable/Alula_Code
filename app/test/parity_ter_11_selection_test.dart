import 'dart:async';

import 'package:alula_app/terminal/terminal_grid_painter.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'parity_ter_09_viewport_test.dart' as fixture;

const _name = 'parity-ter-11-selection';
typedef _Json = Map<String, Object?>;

class _Surface extends ChangeNotifier
    implements TerminalSurface, TerminalSelectionSource {
  @override
  final screen = TerminalScreen(fixture.page());
  final calls = <_Json>[];
  final results = <Completer<_Json?>>[];
  final scrolls = <int>[];
  @override
  bool closed = false;
  @override
  bool send(String value) => throw StateError('unexpected shell input $value');
  @override
  void resize(int cols, int rows) {}
  @override
  void scroll(int lines) {
    scrolls.add(lines);
    screen.viewport = (screen.viewport + lines).clamp(0, screen.base);
    notifyListeners();
  }

  @override
  Future<_Json?> selection(_Json request) {
    calls.add(request);
    final result = Completer<_Json?>();
    results.add(result);
    return result.future;
  }

  void invalidate() {
    screen.content++;
    notifyListeners();
  }
}

Future<(_Surface, FocusNode)> _mount(WidgetTester t) async {
  final node = FocusNode(), surface = _Surface();
  addTearDown(node.dispose);
  addTearDown(surface.dispose);
  await t.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
              width: 216,
              height: 90,
              child: TerminalViewport(focusNode: node, controller: surface)))));
  node.requestFocus();
  await t.pump();
  return (surface, node);
}

Offset _at(int x, int y) => Offset(x * 9 + 2, y * 18 + 4);
GridSelection? _range(WidgetTester t) => (t
        .widget<CustomPaint>(find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is TerminalGridPainter))
        .painter as TerminalGridPainter)
    .selection;

void main() {
  test(
      '$_name explicit blanks, soft wraps and whole UTF-16 graphemes survive projections',
      () {
    final page = fixture.page();
    final rows = page['rows'] as List;
    rows[0] = {
      ...fixture.line(0, ''),
      'text': 'A中🦊e\u0301  '.padRight(24),
      'printed': 8,
      'spans': [
        [0, 1, 0, 1],
        [1, 3, 1, 2],
        [3, 5, 2, 4],
        [5, 6, 4, 6],
        for (var x = 6; x < 24; x++) [x, x + 1, x, x + 1],
      ]
    };
    rows[1] = {...fixture.line(1, 'B\u00a0C'), 'printed': 3, 'wrapped': true};
    final screen = TerminalScreen(page..['content'] = 15);
    final copy = TerminalScreen(screen.snapshot());
    expect(copy.content, 15);
    final range = GridSelection((x: 23, y: 1), (x: 2, y: 0));
    expect(range.text(copy), '中🦊e\u0301  B C');
    expect(range.includes(0, 1, 3), isTrue);
    expect(range.includes(0, 0, 1), isFalse);
    final rect = GridSelection((x: 2, y: 0), (x: 3, y: 1), column: true);
    expect(rect.text(copy, newline: '\r\n'), '中🦊\r\nC');
    expect(rect.includes(0, 3, 5), isTrue);
    expect(rect.includes(1, 4, 5), isFalse);
    expect(rect.projected(2).text(copy), '');
  });
  test(
      '$_name separators round trip through renderer options, reject oversized UTF-8',
      () {
    String read(String value) =>
        TerminalAppearance.decode(TerminalAppearance.read(
                {},
                (key) => key == 'terminal.integrated.wordSeparators'
                    ? value
                    : null).wire)
            .wordSeparators;
    expect(read(' .中'), ' .中');
    expect(read(''), '');
    expect(read('中' * 1500), TerminalAppearance.defaultWordSeparators);
  });
  testWidgets('$_name reverse Alt rectangle and Escape cancel', (t) async {
    final (s, _) = await _mount(t);
    await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    final p = await t.startGesture(_at(5, 3));
    await p.moveTo(_at(1, 2));
    await p.up();
    await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await t.pump();
    final r = _range(t)!;
    expect(r.column, isTrue);
    expect(r.start, (x: 1, y: 2));
    expect(r.end, (x: 4, y: 3));
    expect(r.text(s.screen), 'uild\ntatu');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(_range(t), isNull);
  });
  testWidgets(
      '$_name outside drag scrolls by distance and stops on release or invalidation',
      (t) async {
    final (s, _) = await _mount(t);
    s.screen
      ..viewport = 60
      ..base = 60;
    final p = await t.startGesture(_at(2, 2));
    await p.moveTo(_at(3, -4));
    await t.pump(const Duration(milliseconds: 100));
    expect(s.scrolls, [-15, -15]);
    expect(_range(t)!.start, (x: 0, y: 0));
    expect(_range(t)!.end, (x: 2, y: 32));
    await p.up();
    await t.pump(const Duration(milliseconds: 100));
    expect(s.scrolls, hasLength(2));
    s.scroll(10);
    await t.pump();
    expect(_range(t)!.start.y, -10);
    expect(_range(t)!.end.y, 22);
    final down = await t.startGesture(_at(0, 2));
    await down.moveTo(_at(2, 5));
    await t.pump(const Duration(milliseconds: 50));
    expect(s.scrolls.last, 2);
    s.invalidate();
    await t.pump(const Duration(milliseconds: 150));
    expect(s.scrolls, hasLength(4));
    expect(_range(t), isNull);
    await down.up();
  });
  testWidgets(
      '$_name one pending word query and one latest drag, stale results dropped',
      (t) async {
    final (s, node) = await _mount(t);
    await t.tapAt(_at(2, 0));
    final p = await t.startGesture(_at(2, 0));
    await p.moveTo(_at(4, 0));
    await p.moveTo(_at(5, 2));
    await p.moveTo(_at(6, 3));
    expect(s.calls.single['unit'], 'word');
    s.results.single.complete({
      'start': [0, 0],
      'end': [4, 0]
    });
    await t.pump();
    expect(_range(t), isNull);
    expect(s.calls.last['to'], [6, 3]);
    expect(s.calls, hasLength(2));
    expect(TerminalViewport.changeSelection(node, all: false), isTrue);
    s.results.last.complete({
      'start': [0, 0],
      'end': [8, 3]
    });
    await p.up();
    await t.pump();
    expect(_range(t), isNull);
  });
  testWidgets(
      '$_name focus lost while copying from history cannot replace clipboard',
      (t) async {
    final (s, node) = await _mount(t);
    s.screen
      ..viewport = 10
      ..base = 10;
    expect(TerminalViewport.changeSelection(node, all: true), isTrue);
    final data = <Object?>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') data.add(call.arguments);
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final copied = TerminalViewport.copySelection(node);
    expect(s.calls.single['extract'], isTrue);
    node.unfocus();
    await t.pump();
    node.requestFocus();
    await t.pump();
    s.results.single.complete({'text': 'old'});
    expect(await copied, isFalse);
    expect(data, isEmpty);
  });
}
