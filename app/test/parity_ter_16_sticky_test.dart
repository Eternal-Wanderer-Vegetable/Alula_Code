import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;

import 'package:alula_app/terminal/terminal_grid_painter.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'parity_ter_09_viewport_test.dart' as fixture;

const _prefix = 'parity-ter-16-sticky';
final _header = find.byKey(const ValueKey('terminal-sticky-header'));
typedef _Json = Map<String, Object?>;

_Json _page(int rev,
        {int top = 4,
        int start = 2,
        int? end = 10,
        int count = 3,
        String command = 'print',
        bool alt = false,
        bool integrated = true,
        bool clear = false}) =>
    fixture.page()
      ..['revision'] = rev
      ..['base'] = 20
      ..['viewport'] = top
      ..['alternate'] = alt
      ..['integration'] = {'protocol': '633', 'commands': integrated}
      ..['sticky'] = clear
          ? null
          : {
              'start': start,
              'end': end,
              'count': count,
              'key': sha256
                  .convert(utf8.encode(command.trim().toLowerCase()))
                  .bytes,
              'rows': [
                for (var i = 0; i < count; i++) fixture.line(i, 'prompt $i')
              ]
            };

class _Surface extends ChangeNotifier implements TerminalSurface {
  @override
  final screen = TerminalScreen(_page(1));
  @override
  bool closed = false;
  @override
  void resize(int cols, int rows) {}
  final scrolls = <int>[];
  final writes = <String>[];
  @override
  void scroll(int n) => scrolls.add(n);
  @override
  bool send(String text) {
    writes.add(text);
    return true;
  }

  void change(_Json frame) {
    expect(screen.apply(frame), isTrue);
    notifyListeners();
  }

  bool get observed => hasListeners;
}

class _Fixture {
  final surface = _Surface();
  final focus = FocusNode();
  int toggles = 0;
  _Fixture() {
    addTearDown(surface.dispose);
    addTearDown(focus.dispose);
  }
  Future<void> show(WidgetTester t,
      {bool enabled = true,
      int limit = 5,
      List<String>? ignored,
      double height = 18,
      double dpr = 1,
      int rows = 5,
      bool visible = true,
      double offset = 0}) async {
    final a = TerminalAppearance.read(
        {'terminalStickyScroll.background': 0xff123456},
        (key) => switch (key) {
              'terminal.integrated.stickyScroll.enabled' => enabled,
              'terminal.integrated.stickyScroll.maxLineCount' => limit,
              'terminal.integrated.stickyScroll.ignoredCommands' => ignored,
              'terminal.integrated.gpuAcceleration' => 'off',
              _ => null
            });
    await t.pumpWidget(MaterialApp(
        home: Material(
            child: Align(
                alignment: Alignment.topLeft,
                child: Padding(
                    padding: EdgeInsets.only(top: offset),
                    child: SizedBox(
                        height: height * rows,
                        width: 242,
                        child: RepaintBoundary(
                            key: const ValueKey('sticky-fixture'),
                            child: TerminalViewport(
                                controller: surface,
                                focusNode: focus,
                                workbenchGutter: true,
                                visible: visible,
                                metrics:
                                    TerminalMetrics(height: height, dpr: dpr),
                                appearance: TerminalAppearance.decode(a.wire,
                                    toggleSticky: () => toggles++)))))))));
  }

  Future<void> reveal(WidgetTester t) async {
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
  }

  TerminalGridPainter painter(WidgetTester t) => t
      .widget<CustomPaint>(find.descendant(
          of: _header,
          matching: find.byWidgetPredicate(
              (w) => w is CustomPaint && w.painter is TerminalGridPainter)))
      .painter! as TerminalGridPainter;
}

void main() {
  testWidgets('$_prefix pinned reference geometry and rendered boundary',
      (t) async {
    final f = _Fixture();
    // top, visible lines, rows, configured limit, ignored command.
    const cases = [
      (1, 0, 5, 5, ''),
      (2, 2, 5, 5, ''),
      (3, 2, 5, 5, ''),
      (8, 2, 5, 5, ''),
      (9, 1, 5, 5, ''),
      (10, 0, 5, 5, ''),
      (11, 1, 5, 5, ''),
      (12, 0, 5, 5, 'PRINT'),
      (12, 1, 5, 5, 'print --help'),
      (4, 1, 5, 1, ''),
      (4, 3, 10, 5, ''),
      (9, 1, 10, 5, '')
    ];
    for (final (index, record) in cases.indexed) {
      final (top, visible, rows, limit, ignored) = record;
      final h = rows == 10 ? 17.6 : 18.0;
      final page = _page(index + 2,
          top: top,
          start: top < 10 ? 1 : 10,
          end: top < 10 ? 10 : 18,
          count: top < 10 ? 3 : 1,
          command: ' print ');
      page['height'] = rows;
      page['rows'] = [for (var i = 0; i < rows; i++) fixture.line(i, '')];
      f.surface.change(page);
      await f.show(t, height: h, rows: rows, limit: limit, ignored: [ignored]);
      await f.reveal(t);
      if (visible == 0) {
        expect(_header, findsNothing);
        continue;
      }
      expect(t.getSize(_header).height, closeTo(h * visible, 0.001));
      if (top == 9) {
        expect(f.painter(t).header!.single.text.trim(),
            rows == 10 ? 'prompt 2' : 'prompt 1');
      }
      if (rows == 5 && (top == 8 || top == 9)) {
        final boundary = t.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('sticky-fixture')));
        final image = await t.runAsync(() => boundary.toImage(pixelRatio: 1));
        final bytes = (await t.runAsync(() =>
            image!.toByteData(format: ui.ImageByteFormat.rawStraightRgba)))!;
        image!.dispose();
        // Clear of text and ellipsis. The last physical row is the border.
        for (var y = 0; y < 90; y++) {
          for (var x = 160; x < 180; x++) {
            expect(bytes.getUint32((242 * y + x) * 4) == 0x123456ff,
                y < visible * 18 - 1,
                reason: '$top $x $y');
          }
        }
      }
    }
  });
  test('$_prefix settings roundtrip and bounds', () {
    for (final (value, limit) in [(null, 5), (0, 1), (2.4, 2), (30, 10)]) {
      final a = TerminalAppearance.read(
          {}, (key) => key.endsWith('maxLineCount') ? value : null);
      final b = TerminalAppearance.decode(a.wire);
      expect(b.sticky.enabled, isTrue);
      expect(b.sticky.limit, limit);
      expect(b.sticky.ignored, hasLength(9));
      expect(b.sticky.ignored, a.sticky.ignored);
      expect(b.wire, isNot(contains('"codex"')));
    }
  });
  testWidgets('$_prefix delay, clipped lines, end boundary, adjacent command',
      (t) async {
    final f = _Fixture();
    await f.show(t);
    await t.pump(const Duration(milliseconds: 99));
    expect(_header, findsNothing);
    await t.pump(const Duration(milliseconds: 1));
    expect(t.getSize(_header).height, 36);
    expect(find.text(' …'), findsOneWidget);
    expect(f.painter(t).header!.first.text.trim(), 'prompt 0');
    f.surface.change(_page(2, top: 9));
    await t.pump();
    expect(t.getSize(_header).height, 18);
    expect(f.painter(t).header!.single.text.trim(), 'prompt 1');
    f.surface.change(_page(3, top: 10, start: 10, end: 20));
    await t.pump();
    expect(_header, findsNothing);
    f.surface.change(_page(4, top: 11, start: 10, end: 20, count: 1));
    await f.reveal(t);
    expect(t.getSize(_header).height, 18);
    expect(find.text(' …'), findsNothing);
    await t.tap(_header);
    await t.pump();
    expect(f.focus.hasPrimaryFocus, isTrue);
    expect(f.surface.scrolls, [-1]);
    expect(f.surface.writes, isEmpty);
  });
  testWidgets(
      '$_prefix cancel pending show, alternate, integration, clear, teardown',
      (t) async {
    final f = _Fixture();
    await f.show(t);
    f.surface.change(_page(2, top: 2));
    await f.reveal(t);
    expect(_header, findsNothing);
    f.surface.change(_page(3));
    await t.pump();
    f.surface.change(_page(4, alt: true));
    await f.reveal(t);
    expect(f.surface.screen.sticky, isNull);
    expect(_header, findsNothing);
    for (final rev in [5, 7]) {
      f.surface.change(_page(rev, end: null));
      await f.reveal(t);
      expect(_header, findsOneWidget);
      f.surface.change(_page(rev + 1, integrated: rev == 7, clear: rev == 7));
      await t.pump();
      expect(_header, findsNothing);
    }
    f.surface.change(_page(9));
    await f.reveal(t);
    await f.show(t, enabled: false);
    expect(_header, findsNothing);
    await f.show(t);
    await f.reveal(t);
    await f.show(t, visible: false);
    expect(_header, findsNothing);
    await t.pumpWidget(const SizedBox());
    expect(f.surface.observed, isFalse);
  });
  testWidgets('$_prefix exact ignored command, wheel and secondary click',
      (t) async {
    final f = _Fixture();
    f.surface.change(_page(2, command: ' CoDeX '));
    await f.show(t);
    await f.reveal(t);
    expect(_header, findsNothing);
    f.surface.change(_page(3, command: 'codex run'));
    await f.reveal(t);
    expect(_header, findsOneWidget);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: t.getCenter(_header));
    await t.sendEventToBinding(PointerScrollEvent(
        position: t.getCenter(_header), scrollDelta: const Offset(0, -36)));
    await t.pump();
    expect(f.surface.scrolls, [-2]);
    await mouse.removePointer();
    await t.tap(_header,
        buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    await t.tap(find.text('关闭粘性滚动'));
    await t.pumpAndSettle();
    expect(f.toggles, 1);
    expect(f.surface.writes, isEmpty);
    await f.show(t, ignored: ['CODEX run']);
    expect(_header, findsNothing);
  });
  testWidgets('$_prefix device pixel ratio, relayout, limits and tiny view',
      (t) async {
    final f = _Fixture();
    addTearDown(t.view.resetDevicePixelRatio);
    for (final d in [1.0, 1.25, 1.5, 2.0]) {
      t.view.devicePixelRatio = d;
      final h = (17.5 * d).ceil() / d;
      await f.show(t, height: h, dpr: d, offset: 23 / d);
      await f.reveal(t);
      expect(t.getTopLeft(_header).dy * d, closeTo(23, 0.001));
      expect(t.getSize(_header).height * d, closeTo(2 * h * d, 0.001));
      expect(f.painter(t).headerBackground, const Color(0xff123456));
      await f.show(t, height: h, dpr: d, offset: 7 / d, limit: 1);
      expect(t.getTopLeft(_header).dy * d, closeTo(7, 0.001));
      expect(t.getSize(_header).height * d, closeTo(h * d, 0.001));
      await f.show(t, height: h, dpr: d, rows: 2);
      expect(_header, findsNothing);
    }
  });
}
