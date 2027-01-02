import 'dart:ui' as ui;

import 'package:alula_app/terminal/terminal_colors.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:alula_app/workbench/product_icon_theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'parity_ter_09_viewport_test.dart' as fixture;

const prefix = 'parity-ter-15-decorations';
typedef _Json = Map<String, Object?>;
const items = <_Json>[
  {'row': 0, 'status': 'success', 'exit': 0, 'duration': 1750, 'index': 0},
  {'row': 2, 'status': 'error', 'exit': 17, 'duration': 9, 'index': 1},
  {'row': 3, 'status': 'unknown'},
  {'row': 4, 'status': 'running', 'start': 1000},
  {'row': 2, 'status': 'mark'},
  {'row': 5, 'status': 'mark'},
];
const _setting = 'terminal.integrated.shellIntegration.decorationsEnabled';
const _colors = {
  'terminalCommandDecoration.errorBackground': 0xffcc1122,
  'terminalCommandDecoration.successBackground': 0xff009988
};
_Json _page(int rev, {bool alternate = false, List<_Json> data = items}) =>
    fixture.page()
      ..['revision'] = rev
      ..['base'] = 5
      ..['alternate'] = alternate
      ..['decorations'] = data
      ..['integration'] = {'protocol': '633', 'commands': true, 'marks': true};

class _Surface extends ChangeNotifier
    implements TerminalSurface, TerminalSelectionSource {
  @override
  final screen = TerminalScreen(_page(1));
  @override
  bool closed = false;
  @override
  void resize(int cols, int rows) {}
  @override
  void scroll(int lines) {
    screen.viewport = (screen.viewport + lines).clamp(0, screen.base);
    notifyListeners();
  }

  void update({bool alternate = false, List<_Json> data = items}) {
    screen.apply(_page(screen.revision + 1, alternate: alternate, data: data));
    notifyListeners();
  }

  final sent = <String>[];
  @override
  bool send(String text) {
    sent.add(text);
    return true;
  }

  bool stale = false;
  final queries = <_Json>[];
  @override
  Future<_Json?> selection(_Json q) async {
    queries.add(q);
    return {
      'content': screen.content + (stale ? 1 : 0),
      if (q['commands'] == true)
        'commands': <_Json>[
          {
            'input': [2, 0],
            'executed': [0, 1],
            'end': [0, 2],
            'exit': 0,
            'command': 'echo 🦊',
            'trusted': true
          },
          {
            'input': [1, 2],
            'executed': [0, 3],
            'end': [0, 3],
            'exit': 17,
            'command': 'false',
            'trusted': false
          },
        ]
      else
        'text': '🦊'
    };
  }
}

Finder _icon(int row) => find.byKey(ValueKey('terminal-decoration-$row'));
final _ruler = find.byKey(const ValueKey('terminal-command-overview'));

class _Fixture {
  final s = _Surface();
  final focus = FocusNode();
  final writes = <String>[];
  final choices = <String>[];
  Future<void> mount(WidgetTester t) async {
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        writes.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    addTearDown(s.dispose);
    addTearDown(focus.dispose);
    await mode(t, 'both');
    focus.requestFocus();
    await t.pump();
    // Let the optional renderer probe timeout expire on channel-less hosts.
    await t.pump(const Duration(seconds: 2));
  }

  Future<void> mode(WidgetTester t, String mode) async {
    final appearance = TerminalAppearance.read(
        _colors, (key) => key == _setting ? mode : null);
    await t.pumpWidget(MaterialApp(
        home: Material(
            child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                    width: 240,
                    height: 90,
                    child: TerminalViewport(
                        workbenchGutter: true,
                        controller: s,
                        focusNode: focus,
                        appearance: TerminalAppearance.decode(appearance.wire,
                            changeDecorations: choices.add)))))));
    await t.pump();
  }

  Future<void> open(WidgetTester t, int row, {bool secondary = false}) async {
    await t.tap(_icon(row),
        buttons: secondary ? kSecondaryButton : kPrimaryButton);
    await t.pump();
    await t.pumpAndSettle();
  }
}

void main() {
  test('$prefix status labels, duration units and wire defaults', () {
    expect(
        [0, 999, 1000, 1750, 59999, 60000, 91000, 3600000, 86400000]
            .map(terminalDuration),
        [
          '0ms',
          '999ms',
          '1s',
          '1.75s',
          '59.999s',
          '1 分钟',
          '2 分钟',
          '1 小时',
          '1 天'
        ]);
    expect(terminalDecorationLabel(items[0]), '显示命令操作\n成功（退出码 0）\n耗时 1.75s');
    expect(terminalDecorationLabel(items[1]), contains('失败（退出码 17）'));
    expect(terminalDecorationLabel({...items[1], 'exit': -1}),
        isNot(contains('-1')));
    expect(terminalDecorationLabel(items[2]), '退出状态未知');
    expect(terminalDecorationLabel(items[3], now: 2500), contains('耗时 1.5s'));
    expect(TerminalAppearance.read({}, (_) => 'bogus').decorations, 'both');
    final screen = TerminalScreen(_page(1));
    expect(TerminalScreen(screen.snapshot()).decorations, items);
  });

  testWidgets(
      '$prefix overview pixels, gutter, visibility, scroll and eviction',
      (t) async {
    final f = _Fixture();
    await f.mount(t);
    ProductIcon icon(int row) => t.widget<ProductIcon>(
        find.descendant(of: _icon(row), matching: find.byType(ProductIcon)));
    expect(icon(0).id, 'terminal-decoration-success');
    expect(icon(2).id, 'terminal-decoration-error');
    expect(icon(2).color, const Color(0xffcc1122));
    expect(icon(3).id, 'terminal-decoration-incomplete');
    expect(icon(4).id, 'terminal-decoration-incomplete');
    expect(find.byTooltip(terminalDecorationLabel(items[0])), findsOneWidget);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(600, 500));
    await mouse.moveTo(t.getCenter(_icon(0)));
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(find.text(terminalDecorationLabel(items[0]), findRichText: true),
        findsOneWidget);
    await mouse.removePointer();
    await t.pumpAndSettle();
    expect(t.getTopLeft(_icon(2)), const Offset(3, 36));
    expect(t.getRect(_ruler), const Rect.fromLTWH(234, 0, 6, 90));
    final painter = t.widget<CustomPaint>(_ruler).painter!;
    final recorder = ui.PictureRecorder();
    painter.paint(Canvas(recorder), const Size(6, 90));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(6, 90);
    final pixels = (await t.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawStraightRgba)))!;
    image.dispose();
    picture.dispose();
    for (var y = 0; y < 90; y++) {
      for (var x = 0; x < 6; x++) {
        final expected = y % 9 >= 6
            ? 0
            : x < 3
                ? switch (y ~/ 9) {
                    0 => 0x009988ff,
                    2 || 3 || 4 || 5 => 0xffffff40,
                    _ => 0
                  }
                : y ~/ 9 == 2
                    ? 0xcc1122ff
                    : 0;
        expect(pixels.getUint32(4 * (6 * y + x)), expected, reason: '$x,$y');
      }
    }
    await f.mode(t, 'never');
    expect(_icon(0), findsNothing);
    expect(_ruler, findsNothing);
    await f.mode(t, 'overviewRuler');
    expect(_icon(0), findsNothing);
    expect(_ruler, findsOneWidget);
    await f.mode(t, 'gutter');
    expect(_icon(0), findsOneWidget);
    expect(_ruler, findsNothing);
    f.s.scroll(2);
    await t.pump();
    expect(_icon(0), findsNothing);
    expect(t.getTopLeft(_icon(2)), const Offset(3, 0));
    expect(icon(5).id, 'terminal-decoration-mark');
    f.s.update(alternate: true);
    await t.pump();
    expect(_icon(2), findsNothing);
    f.s.update();
    await t.pump();
    expect(_icon(2), findsOneWidget);
    f.s.update(data: []);
    await t.pump();
    expect(_icon(2), findsNothing);
  });

  testWidgets('$prefix mouse actions use clicked command and exact range',
      (t) async {
    final f = _Fixture();
    await f.mount(t);
    await f.open(t, 0);
    expect(find.text('复制输出为 HTML'), findsOneWidget);
    await t.tap(find.text('复制命令和输出'));
    await t.pumpAndSettle();
    expect(f.writes, ['echo 🦊\n🦊\n']);
    expect(f.s.queries.last['from'], [0, 1]);
    expect(f.s.queries.last['to'], [23, 1]);
    await f.open(t, 2);
    expect(find.text('复制输出'), findsNothing);
    await t.tap(find.text('复制命令'));
    await t.pumpAndSettle();
    expect(f.writes.last, 'false');
    await f.open(t, 0);
    await t.tap(find.text('重新运行命令'));
    await t.pumpAndSettle();
    expect(f.s.sent, ['echo 🦊\r']);
    expect(f.focus.hasPrimaryFocus, isTrue);
  });

  testWidgets('$prefix keyboard cancel, untrusted rerun and context settings',
      (t) async {
    final f = _Fixture();
    await f.mount(t);
    Focus.of(t.element(_icon(2))).requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    await t.pumpAndSettle();
    expect(find.text('重新运行命令'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(f.focus.hasPrimaryFocus, isTrue);
    await f.open(t, 2);
    await t.tap(find.text('重新运行命令'));
    await t.pumpAndSettle();
    expect(find.text('false'), findsOneWidget);
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect(f.focus.hasPrimaryFocus, isTrue);
    expect(f.s.sent, isEmpty);
    Focus.of(t.element(_icon(0))).requestFocus();
    await t.pump();
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.f10);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    await t.pumpAndSettle();
    expect(find.text('切换装饰位置'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(f.focus.hasPrimaryFocus, isTrue);
    await f.open(t, 0, secondary: true);
    await t.tap(find.text('切换装饰位置'));
    await t.pumpAndSettle();
    await t.tap(find.text('仅概览标尺'));
    await t.pumpAndSettle();
    expect(f.choices, ['overviewRuler']);
    expect(f.focus.hasPrimaryFocus, isTrue);
  });

  testWidgets('$prefix stale query or frame drops the menu action', (t) async {
    final f = _Fixture();
    await f.mount(t);
    f.s.stale = true;
    await f.open(t, 0);
    expect(find.text('复制命令'), findsNothing);
    f.s.stale = false;
    await f.open(t, 0);
    f.s.update(data: []);
    await t.pump();
    await t.tap(find.text('复制命令'));
    await t.pumpAndSettle();
    expect(f.writes, isEmpty);
    expect(f.s.sent, isEmpty);
    expect(f.focus.hasPrimaryFocus, isTrue);
  });
}
