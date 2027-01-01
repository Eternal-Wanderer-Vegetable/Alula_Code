import 'dart:async';
import 'dart:ui' as ui;

import 'package:alula_app/terminal/terminal_grid_painter.dart';
import 'package:alula_app/terminal/terminal_renderer.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'parity_ter_09_viewport_test.dart' as fixture show page, bytes;

const _name = 'parity-ter-09-gpu';
TerminalAppearance _appearance(String mode, {bool transparent = false}) =>
    TerminalAppearance.read(
        const {'terminal.background': 0x80234567},
        (key) => key.endsWith('gpuAcceleration')
            ? mode
            : key.endsWith('enableImages')
                ? transparent
                : null);

class _Surface extends ChangeNotifier implements TerminalSurface {
  @override
  final screen = TerminalScreen({
    ...fixture.page(),
    'modes': {'visible': true}
  });
  @override
  bool closed = false;
  @override
  bool send(String text) => true;
  @override
  void resize(int cols, int rows) {}
  @override
  void scroll(int lines) {}
}

Future<Uint8List> _render(TerminalRenderer renderer,
    TerminalAppearance appearance, TerminalGlyphs glyphs, TerminalScreen screen,
    {double dpr = 1}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(dpr);
  final metrics = TerminalMetrics(width: 12 / dpr, height: 21 / dpr, dpr: dpr);
  TerminalGridPainter(screen, metrics, glyphs,
          renderer: renderer,
          appearance: appearance,
          focused: true,
          selection: GridSelection((x: 0, y: 0), (x: 4, y: 0)))
      .paint(canvas, Size(288 / dpr, 105 / dpr));
  final picture = recorder.endRecording();
  final image = await picture.toImage(288, 105);
  picture.dispose();
  try {
    return await fixture.bytes(image, ui.ImageByteFormat.rawRgba);
  } finally {
    image.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('$_name defaults, invalid input and stale adapter responses', () async {
    expect(_appearance('invalid').gpu, 'auto');
    final pending = Completer<String?>();
    var probes = 0;
    final r = TerminalRenderer(probe: () {
      probes++;
      return pending.future;
    });
    addTearDown(r.dispose);
    final slow = r.configure('auto');
    await r.configure('off');
    pending.complete('card');
    expect(await slow, isFalse);
    expect(r.accelerated, isFalse);
    expect(probes, 1);
    expect(await r.configure('on'), isTrue);
    expect(r.diagnostics['adapter'], 'card');
    final disposed = r.configure('auto');
    r.dispose();
    expect(await disposed, isFalse);
    expect(r.accelerated, isFalse);
  });

  test('$_name missing hardware, timeout and explicit recovery', () async {
    var calls = 0;
    final r = TerminalRenderer(probe: () async {
      switch (++calls) {
        case 1:
          return null;
        case 2:
          throw TimeoutException('adapter');
        default:
          return 'card';
      }
    });
    addTearDown(r.dispose);
    expect(await r.configure('auto'), isFalse);
    expect(await r.configure('auto'), isFalse);
    expect(calls, 1);
    expect(await r.configure('on'), isFalse);
    expect(await r.configure('on'), isTrue);
    expect(r.accelerated, isTrue);
  });

  test(
      '$_name texture loss falls back for the same frame, retaining alpha, selection and cursor',
      () async {
    final r = TerminalRenderer(
        probe: () async => 'card',
        rasterize: (glyph, dpr, width, height, scale) =>
            throw StateError('device lost'));
    final glyphs = TerminalGlyphs();
    addTearDown(glyphs.clear);
    addTearDown(r.dispose);
    final screen = _Surface().screen;
    final transparent = _appearance('on', transparent: true);
    final direct = await _render(r, transparent, glyphs, screen);
    expect(direct.last, 128);
    expect(await r.configure('on'), isTrue);
    final lost = await _render(r, transparent, glyphs, screen);
    expect(lost, direct);
    expect(r.diagnostics['reason'], 'context-lost');
    expect(r.diagnostics['count'], 0);
    expect(await r.configure('auto'), isFalse);
    final opaque = await _render(r, _appearance('off'), glyphs, screen);
    expect(opaque.last, 255);
  });

  test(
      '$_name repeated modes, font scales, release counts and bounded eviction',
      () async {
    final r = TerminalRenderer(probe: () async => 'card');
    final glyphs = TerminalGlyphs();
    final screen = _Surface().screen;
    addTearDown(glyphs.clear);
    addTearDown(r.dispose);
    for (final dpr in [1.0, 1.25, 1.5, 2.0]) {
      await r.configure('auto');
      final theme = _appearance('auto', transparent: true);
      final first = await _render(r, theme, glyphs, screen, dpr: dpr);
      final repeated = await _render(r, theme, glyphs, screen, dpr: dpr);
      expect(first, repeated);
      expect(first.last, 128);
      expect(r.diagnostics['reused'], greaterThan(0));
      final off = await r.configure('off');
      expect(off, isFalse);
      expect(r.diagnostics['created'], r.diagnostics['released']);
      expect(r.diagnostics['rgbaBytes'], 0);
    }
    await r.configure('on');
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (var i = 0; i < 530; i++) {
      final glyph = glyphs.get('X', TextStyle(color: Color(0xff112200 + i)));
      expect(r.draw(canvas, glyph, 1, const Size(12, 20), 1), isTrue);
    }
    expect(r.diagnostics['count'], TerminalRenderer.maxImages);
    for (var i = 0; i < 8; i++) {
      final glyph = glyphs.get('test$i', const TextStyle());
      expect(r.draw(canvas, glyph, 1, const Size(512, 512), 1), isTrue);
      expect(r.diagnostics['rgbaBytes'],
          lessThanOrEqualTo(TerminalRenderer.maxBytes));
      expect(r.draw(canvas, glyph, 1, const Size(5000, 5000), 1), isFalse);
    }
    recorder.endRecording().dispose();
    r.dispose();
    expect(r.diagnostics['created'], r.diagnostics['released']);
  });

  testWidgets(
      '$_name hide, memory pressure and destruction release all textures',
      (tester) async {
    final surface = _Surface();
    addTearDown(surface.dispose);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        TerminalRenderer.channel, (call) async => 'card');
    addTearDown(() =>
        messenger.setMockMethodCallHandler(TerminalRenderer.channel, null));
    Future<void> mount(String mode, {bool visible = true}) async {
      await tester.pumpWidget(Directionality(
          textDirection: TextDirection.ltr,
          child: TerminalViewport(
              controller: surface,
              appearance: _appearance(mode),
              visible: visible)));
      await tester.pumpAndSettle();
    }

    await mount('auto');
    final painter = tester
        .widget<CustomPaint>(find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is TerminalGridPainter))
        .painter as TerminalGridPainter;
    final r = painter.renderer!;
    expect(r.diagnostics['count'], greaterThan(0));
    tester.binding.handleMemoryPressure();
    await tester.pump();
    expect(r.accelerated, isFalse);
    expect(r.diagnostics['count'], 0);
    await mount('on');
    expect(r.accelerated, isTrue);
    await mount('on', visible: false);
    expect(r.diagnostics['count'], 0);
    await mount('on');
    expect(r.diagnostics['count'], greaterThan(0));
    await tester.pumpWidget(const SizedBox());
    expect(r.diagnostics['disposed'], isTrue);
    expect(r.diagnostics['created'], r.diagnostics['released']);
  });
}
