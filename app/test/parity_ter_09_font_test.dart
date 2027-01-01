import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:alula_app/terminal/terminal_grid_painter.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'parity_ter_09_viewport_test.dart' as fixture show page, bytes;

const _name = 'parity-ter-09-font';
TerminalFontSettings _font(Map<String, Object?> values) =>
    TerminalFontSettings.read(
        (key) => values[key.replaceFirst('terminal.integrated.', '')],
        platform: TargetPlatform.windows);

class _Surface extends ChangeNotifier implements TerminalSurface {
  @override
  final screen = TerminalScreen(fixture.page());
  @override
  bool get closed => false;
  @override
  bool send(String text) => false;
  TerminalDimensions? dimensions;
  @override
  void resize(int cols, int rows) => dimensions = (cols: cols, rows: rows);
  int lines = 0;
  @override
  void scroll(int lines) => this.lines += lines;
}

// Take the actual cell boundaries and SGR attributes from the pinned xterm
// buffer. Text shaping never changes these UTF-16 offsets.
TerminalScreen _frame(Map<String, dynamic> data) {
  final cells = data['cells'] as List;
  final rows = <Map<String, dynamic>>[];
  for (final row in cells.cast<List>()) {
    final text = StringBuffer();
    final spans = <List<int>>[], styles = <List<int>>[];
    bool bold = false;
    for (final cell in row) {
      final x = cell[0] as int, width = cell[1] as int;
      if (bold != cell[3]) {
        if (x > 0) styles.add([x, bold ? 1 : 0, -1, -1]);
        bold = cell[3] as bool;
      }
      final offset = text.length;
      text.write(cell[2]);
      spans.add([x, x + width, offset, text.length]);
    }
    styles.add([spans.last[1], bold ? 1 : 0, -1, -1]);
    rows.add({
      'row': rows.length,
      'wrapped': false,
      'text': text.toString(),
      'spans': spans,
      'styles': styles
    });
  }
  return TerminalScreen({
    ...fixture.page(),
    'rows': rows,
    'cols': data['settings']['cols'],
    'height': rows.length
  });
}

Future<ui.Image> _paint(TerminalScreen screen, TerminalMetrics metrics,
    {GridSelection? selection}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(metrics.dpr);
  final size =
      Size(metrics.width * screen.cols, metrics.height * screen.height);
  final glyphs = TerminalGlyphs();
  TerminalGridPainter(screen, metrics, glyphs,
          focused: true, selection: selection)
      .paint(canvas, size);
  final picture = recorder.endRecording();
  glyphs.clear();
  try {
    return await picture.toImage((size.width * metrics.dpr).round(),
        (size.height * metrics.dpr).round());
  } finally {
    picture.dispose();
  }
}

Future<Uint8List> _pixels(ui.Image image) async {
  try {
    return await fixture.bytes(image, ui.ImageByteFormat.rawRgba);
  } finally {
    image.dispose();
  }
}

Future<void> _png(String path, ui.Image image) async {
  await File('$path.png')
      .writeAsBytes(await fixture.bytes(image, ui.ImageByteFormat.png));
}

Future<void> _capture(
    String prefix, Map<String, dynamic> data, TerminalScreen screen) async {
  for (final (family, file) in [
    ('Cascadia Code', 'CascadiaCode.ttf'),
    ('NSimSun', 'simsun.ttc')
  ]) {
    final loader = FontLoader(family)
      ..addFont(File('C:/Windows/Fonts/$file')
          .readAsBytes()
          .then(ByteData.sublistView));
    await loader.load();
  }
  final settings = <String, Object?>{
    ...data['settings'] as Map<String, dynamic>,
    'fontLigatures.enabled': true,
    'fontLigatures.featureSettings': '"calt" on',
    'fontLigatures.fallbackLigatures': ['=>', '->', '===', '!=']
  };
  final font = _font(settings);
  final metrics = TerminalMetrics.measure(font, 1);
  final w = TextPainter(
      text: TextSpan(text: 'W', style: font.style),
      textDirection: TextDirection.ltr)
    ..layout();
  final image = await _paint(screen, metrics);
  final width = image.width, height = image.height;
  final report = <String, Object?>{
    'charWidth': w.width,
    'charHeight': w.height,
    'baseline': w.computeDistanceToActualBaseline(TextBaseline.alphabetic),
    'cell': [metrics.width, metrics.height],
    'cols': screen.cols,
    'rows': screen.height,
    'width': width,
    'height': height,
    'dpr': metrics.dpr,
  };
  w.dispose();
  debugPrint('$_name $report');
  await _png('$prefix-actual', image);
  final a = await _pixels(image);
  final codec = await ui
      .instantiateImageCodec(await File('$prefix-reference.png').readAsBytes());
  final ref = (await codec.getNextFrame()).image;
  codec.dispose();
  expect([width, height], [ref.width, ref.height]);
  final b = await _pixels(ref);
  final off = await _pixels(await _paint(
      screen,
      TerminalMetrics.measure(
          _font({...settings, 'fontLigatures.enabled': false}), 1)));
  final diff = Uint8List(a.length);
  final changes = List.filled(screen.height, 0),
      shaped = List.filled(screen.height, 0);
  for (var i = 0; i < a.length; i += 4) {
    final y = (i ~/ 4 ~/ width) ~/ metrics.height;
    var different = false;
    for (var c = 0; c < 4; c++) {
      diff[i + c] = (a[i + c] - b[i + c]).abs();
      different |= diff[i + c] != 0;
    }
    diff[i + 3] = 255;
    if (different) changes[y]++;
    if (a[i] != off[i]) shaped[y]++;
  }
  final ready = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      diff, width, height, ui.PixelFormat.rgba8888, ready.complete);
  final delta = await ready.future;
  await _png('$prefix-diff', delta);
  delta.dispose();
  report.addAll({
    'changedByRow': changes,
    'totalChanged': changes.reduce((a, b) => a + b),
    'ligaturesOnVsOffByRow': shaped
  });
  await File('$prefix-metrics.json')
      .writeAsString('${const JsonEncoder.withIndent('  ').convert(report)}\n');
  expect(shaped, [0, 0, greaterThan(0), 0, 0]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const relative = '../docs/diagnostics/2027-01-01-p10/$_name';
  final reference =
      jsonDecode(File('$relative-reference.json').readAsStringSync())
          as Map<String, dynamic>;
  final screen = _frame(reference);
  test(
      '$_name settings, family precedence, weights, features and window roundtrip',
      () {
    final font = _font({
      'editor.fontFamily': 'Other',
      'fontFamily': '"Test Mono", Second, monospace',
      'fontSize': 17.9,
      'letterSpacing': 2.8,
      'lineHeight': 1.4,
      'fontWeight': '455',
      'fontWeightBold': 860,
      'fontLigatures.enabled': true,
      'fontLigatures.featureSettings': '"calt" on, "liga" off, "ss01" 2',
      'fontLigatures.fallbackLigatures': ['--', '-->', null, '--'],
      'mouseWheelZoom': true
    });
    expect(font.families.take(2), ['Test Mono', 'Second']);
    expect(font.families, isNot(contains('Other')));
    expect(font.size, 17);
    expect(font.spacing, 2);
    expect(font.lineHeight, 1.4);
    expect(font.style.fontWeight!.value, 455);
    expect(font.bold.value, 860);
    expect(font.features.map((e) => e.value), [1, 0, 2]);
    expect(font.fallbacks, ['-->', '--']);
    expect(TerminalFontSettings.decode(font.wire).wire, font.wire);
    expect(_font({'editor.fontFamily': 'Other'}).families.first, 'Other');
  });
  test('$_name invalid settings fall back and oversized inputs are bounded',
      () {
    final font = _font({
      'fontFamily': '\u0000',
      'fontSize': double.nan,
      'letterSpacing': 'x',
      'lineHeight': double.infinity,
      'fontWeight': 0,
      'fontWeightBold': 'heavy',
      'fontLigatures.enabled': 1,
      'mouseWheelZoom': 'yes'
    });
    expect(font.wire, _font({}).wire);
    expect(font.families.first, 'Consolas');
    expect(font.size, 14);
    final bad = _font({
      'fontSize': 500,
      'letterSpacing': -7,
      'lineHeight': 0.5,
      'fontLigatures.enabled': true,
      'fontLigatures.featureSettings': 'not a feature',
      'fontLigatures.fallbackLigatures': List.generate(500, (i) => 'x$i')
    });
    expect([bad.size, bad.spacing, bad.lineHeight], [100, -5, 1]);
    expect(bad.features.single.feature, 'calt');
    expect(bad.fallbacks.length, 256);
    expect(_font({'fontSize': -4}).size, 6);
    expect(TerminalMetrics.measure(bad, double.nan).dpr, 1);
  });
  test(
      '$_name fixture preserves combining, tab, wide and operator cell boundaries',
      () {
    String select(int row, int from, int to) =>
        GridSelection((x: from, y: row), (x: to, y: row)).text(screen);
    expect(select(0, 13, 16), '中英文');
    expect(select(1, 0, 10), 'A\u0301 e\u0301     TAB');
    expect(select(2, 1, 1), '>');
    expect(select(3, 0, 8), '┌───┬───┐');
    expect(screen.rows[4].styles.first, [4, 1, -1, -1]);
  });
  test('$_name physical edges and far hits survive font and DPR changes',
      () async {
    final large = TerminalScreen({...fixture.page(), 'cols': 512});
    for (final font in [
      _font({}),
      _font({
        'fontFamily': 'Example',
        'fontSize': 19,
        'letterSpacing': 1,
        'lineHeight': 1.3
      }),
      _font({'fontSize': 'bad'})
    ]) {
      for (final dpr in [1.0, 1.25, 1.5, 2.0, 3.0, 1.0]) {
        final m = TerminalMetrics.measure(font, dpr);
        expect(TerminalMetrics.measure(font, dpr), same(m));
        expect(
            m.fit(Size(m.width * 500, m.height * 33)), (cols: 500, rows: 33));
        for (final x in [0, 1, 50, 499, 511]) {
          expect(m.hit(Offset(m.width * x, m.height * 4), large), (x: x, y: 4));
          if (x > 0) {
            expect(m.hit(Offset(m.width * x - 0.01, m.height * 4), large).x,
                x - 1);
          }
        }
        final cursor = TerminalScreen({
          ...fixture.page(),
          'modes': {'visible': true}
        });
        final image = await _paint(cursor, m,
            selection: GridSelection((x: 5, y: 4), (x: 6, y: 4)));
        final width = image.width;
        final pixels = await _pixels(image);
        List<int> color(int x) {
          final pos = 4 *
              ((m.height * dpr * 4.5).floor() * width +
                  (m.width * dpr * (x + 0.5)).floor());
          return pixels.sublist(pos, pos + 3);
        }

        expect(color(2), [255, 255, 255]);
        expect(color(3), [0, 0, 0]);
        expect(color(5), [38, 79, 120]);
        expect(color(7), [0, 0, 0]);
      }
    }
  });
  testWidgets(
      '$_name drag, resize and opt-in Ctrl wheel follow the current cell',
      (tester) async {
    final surface = _Surface();
    addTearDown(surface.dispose);
    var zoom = 0, selection = '';
    for (final enabled in [false, true]) {
      final metrics = TerminalMetrics.measure(
          _font({'mouseWheelZoom': enabled, 'fontSize': enabled ? 18 : 13}),
          enabled ? 1.25 : 1.5);
      await tester.pumpWidget(Directionality(
          textDirection: TextDirection.ltr,
          child: TerminalViewport(
              controller: surface,
              metrics: metrics,
              onSelection: (text) => selection = text,
              onZoom: (delta) => zoom += delta)));
      expect(surface.dimensions,
          metrics.fit(tester.getSize(find.byType(TerminalViewport))));
      Offset cell(int x) =>
          Offset((x + 0.5) * metrics.width, metrics.height * 0.5);
      final gesture =
          await tester.startGesture(cell(7), kind: PointerDeviceKind.mouse);
      await gesture.moveTo(cell(10));
      await gesture.up();
      expect(selection, '0123');
      surface.lines = 0;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendEventToBinding(PointerScrollEvent(
          position: cell(8), scrollDelta: const Offset(0, -120)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(zoom, enabled ? 1 : 0);
      expect(surface.lines, enabled ? equals(0) : lessThan(0));
    }
    await tester.pumpWidget(const SizedBox());
  });
  final folder = Platform.environment['ALULA_TER09_FONT'];
  if (folder != null) {
    test('$_name Windows pinned renderer comparison',
        () => _capture('$folder/$_name', reference, screen));
  }
}
