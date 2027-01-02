import 'dart:convert';
import 'dart:ui' as ui;
import 'package:alula_app/terminal/terminal_grid_painter.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'parity_ter_09_viewport_test.dart' as fixture;

const prefix = 'parity-ter-25-guide';
const setting = 'terminal.integrated.shellIntegration.showCommandGuide';
const token = 'terminalCommandGuide.foreground';
final guide = find.byKey(const ValueKey('terminal-command-guide'));
const boundary = ValueKey('fixture');
typedef _Json = Map<String, Object?>;
const _items = <_Json>[
  {
    'index': 0,
    'row': 0,
    'guide': [0, 1]
  },
  {
    'index': 1,
    'row': 1,
    'guide': [1, 9]
  },
  {
    'index': 2,
    'row': 9,
    'guide': [9, 10]
  },
  {'row': 10, 'status': 'running'},
  {'row': 11, 'status': 'mark'},
];

_Json _frame(int revision,
        {List<_Json> rows = _items,
        int viewport = 0,
        bool alternate = false}) =>
    fixture.page()
      ..['revision'] = revision
      ..['base'] = 7
      ..['viewport'] = viewport
      ..['alternate'] = alternate
      ..['integration'] = {'protocol': '633', 'commands': true}
      ..['decorations'] = rows;

class _Surface extends ChangeNotifier implements TerminalSurface {
  @override
  final screen = TerminalScreen(_frame(1));
  @override
  bool closed = false;
  @override
  void resize(int cols, int rows) {}
  @override
  void scroll(int n) {
    screen.viewport = (screen.viewport + n).clamp(0, screen.base);
    notifyListeners();
  }

  void change({List<_Json> rows = _items, bool alternate = false}) {
    screen.apply(_frame(screen.revision + 1, rows: rows, alternate: alternate));
    notifyListeners();
  }

  @override
  bool send(String text) => true;
  bool get observed => hasListeners;
}

TerminalAppearance _appearance(bool? value) {
  final a = TerminalAppearance.read(
      {token: 0xff6295ce},
      (k) => switch (k) {
            setting => value,
            'terminal.integrated.gpuAcceleration' => 'off',
            'terminal.integrated.shellIntegration.decorationsEnabled' =>
              'never',
            _ => null
          });
  return TerminalAppearance.decode(a.wire);
}

class _Fixture {
  final s = _Surface();
  final node = FocusNode();
  late TestGesture mouse;
  Future<void> mount(WidgetTester t) async {
    addTearDown(s.dispose);
    addTearDown(node.dispose);
    await show(t);
    node.requestFocus();
    await t.pump();
    mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(300, 120));
    addTearDown(mouse.removePointer);
  }

  Future<void> show(WidgetTester t,
      {bool? enabled, bool visible = true, double height = 18}) async {
    await t.pumpWidget(MaterialApp(
        home: Material(
            child: Align(
                alignment: Alignment.topLeft,
                child: RepaintBoundary(
                    key: boundary,
                    child: SizedBox(
                        width: 242,
                        height: height * 5,
                        child: TerminalViewport(
                            workbenchGutter: true,
                            controller: s,
                            focusNode: node,
                            visible: visible,
                            metrics: TerminalMetrics(height: height),
                            appearance: _appearance(enabled))))))));
    await t.pump();
  }
}

void main() {
  test('$prefix default, independent of decoration mode and old wire', () {
    final a = _appearance(null);
    expect(a.showCommandGuide, isTrue);
    expect(a.decorations, 'never');
    expect(a.colors[token], 0xff6295ce);
    expect(_appearance(false).showCommandGuide, isFalse);
    expect(
        TerminalAppearance.decode(
                jsonEncode((jsonDecode(a.wire) as List)..removeLast()))
            .showCommandGuide,
        isTrue);
    final frame = TerminalScreen(_frame(1));
    expect(TerminalScreen(frame.snapshot()).decorations, _items);
  });

  testWidgets('$prefix single row, adjacent ranges, scroll and clipped caps',
      (t) async {
    final f = _Fixture();
    await f.mount(t);
    expect(guide, findsNothing);
    void check(Rect expected, bool start, bool end) {
      expect(guide, findsOneWidget);
      expect(t.getRect(guide), expected);
      final box = t.widget<DecoratedBox>(guide).decoration as BoxDecoration;
      expect(box.color, const Color(0xff6295ce));
      final radius = box.borderRadius! as BorderRadius;
      expect(radius.topLeft.x, start ? 1 : 0);
      expect(radius.bottomLeft.x, end ? 1 : 0);
    }

    await f.mouse.moveTo(const Offset(45, 17.99));
    await t.pump();
    check(const Rect.fromLTWH(3, 0, 3, 18), true, true);
    await f.mouse.moveTo(const Offset(45, 18));
    await f.mouse.moveTo(const Offset(45, 17));
    await f.mouse.moveTo(const Offset(45, 19));
    await t.pump();
    check(const Rect.fromLTWH(3, 18, 3, 72), true, false);
    f.s.scroll(2);
    await t.pump();
    check(const Rect.fromLTWH(3, 0, 3, 90), false, false);
    final paint = t.renderObject<RenderRepaintBoundary>(find.byKey(boundary));
    final image = await t.runAsync(() => paint.toImage(pixelRatio: 1));
    final bytes = (await t.runAsync(
        () => image!.toByteData(format: ui.ImageByteFormat.rawStraightRgba)))!;
    image!.dispose();
    for (var y = 0; y < 90; y++) {
      for (var x = 0; x < 20; x++) {
        expect(bytes.getUint32(4 * (y * 242 + x)),
            x >= 3 && x < 6 ? 0x6295ceff : 0,
            reason: '$x,$y');
      }
    }
    f.s.scroll(5);
    await t.pump();
    check(const Rect.fromLTWH(3, 0, 3, 36), false, true);
    await f.show(t, height: 12);
    check(const Rect.fromLTWH(3, 0, 3, 24), false, true);
    await f.mouse.moveTo(const Offset(45, 25));
    await t.pump();
    check(const Rect.fromLTWH(3, 24, 3, 12), true, true);
    await f.mouse.moveTo(const Offset(45, 39));
    await t.pump();
    expect(guide, findsNothing);
    await f.mouse.moveTo(const Offset(45, 53));
    await t.pump();
    expect(guide, findsNothing);
  });

  testWidgets('$prefix leave, input, setting, hidden, replacement and disposal',
      (t) async {
    final f = _Fixture();
    await f.mount(t);
    Future<void> enter() async {
      await f.mouse.moveTo(const Offset(300, 120));
      await f.mouse.moveTo(const Offset(100, 30));
      await t.pump();
      expect(guide, findsOneWidget);
    }

    await enter();
    await f.mouse.moveTo(const Offset(250, 30));
    await t.pump();
    expect(guide, findsNothing);
    await enter();
    TerminalViewport.sendSequence(f.node, 'a');
    await t.pump();
    expect(guide, findsNothing);
    await enter();
    await f.show(t, enabled: false);
    await f.mouse.moveTo(const Offset(40, 43));
    await t.pump();
    expect(guide, findsNothing);
    await f.show(t, enabled: true);
    expect(guide, findsNothing);
    await enter();
    await f.show(t, visible: false);
    await f.show(t);
    expect(guide, findsNothing);
    await enter();
    f.s.change(alternate: true);
    await t.pump();
    expect(guide, findsNothing);
    f.s.change();
    await t.pump();
    await enter();
    f.s.change(rows: const []);
    await t.pump();
    expect(guide, findsNothing);
    f.s.change(rows: const [
      {
        'index': 0,
        'row': 0,
        'guide': [0, 201]
      }
    ]);
    await t.pump();
    await f.mouse.moveTo(const Offset(80, 64));
    await t.pump();
    expect(guide, findsNothing);
    f.s.change();
    await t.pump();
    await enter();
    f.s.closed = true;
    f.s.change();
    await t.pump();
    expect(guide, findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
    expect(f.s.observed, isFalse);
    await f.mouse.moveTo(const Offset(40, 12));
    await t.pump();
    expect(t.takeException(), isNull);
  });
}
