import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:alula_app/terminal/terminal_grid_painter.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:alula_app/workbench/workbench_color_customizations.dart';
import 'package:alula_app/workbench/bundled_color_themes.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'parity_ter_09_viewport_test.dart' as fixture show bytes, line, page;

const _name = 'parity-ter-09-colors';
const _ids = [
  'Dark 2026',
  'Light 2026',
  'Default High Contrast',
  'Default High Contrast Light'
];

final _tokens = <String, Map<String, String>>{};

TerminalAppearance _theme(
        {String id = 'Dark 2026',
        Map<String, Object?> rules = const {},
        Map<String, Object?> settings = const {},
        bool editor = false}) =>
    TerminalAppearance.read(resolveTerminalGridColors(id, _tokens[id]!, rules),
        (key) => settings[key.replaceFirst('terminal.integrated.', '')],
        editor: editor);

TerminalScreen _screen() => TerminalScreen({
      ...fixture.page(),
      'cursor': [7, 4],
      'modes': {'visible': true},
      'rows': [
        fixture.line(0, 'Default Red Bold', styles: [
          [8, 0, -1, -1],
          [12, 0, 1, -1],
          [24, 1, 1, -1]
        ]),
        fixture.line(1, 'True Dim Inverse', styles: [
          [5, 0, 0x015aa0dc, -1],
          [9, 2, -1, -1],
          [16, 32, -1, -1],
          [24, 0, -1, -1]
        ]),
        fixture.line(2, 'Contrast', styles: [
          [8, 0, 0x013d3e3f, 0x013e3f40],
          [24, 0, -1, -1]
        ]),
        fixture.line(3, 'Selected text'),
        fixture.line(4, 'Cursor ')
      ]
    });

class _Surface extends ChangeNotifier implements TerminalSurface {
  @override
  final screen = _screen();
  @override
  bool closed = false;
  @override
  bool send(String text) => false;
  @override
  void resize(int cols, int rows) {}
  @override
  void scroll(int lines) {}
  void cursor({bool visible = true, bool exit = false}) {
    screen.modes['visible'] = visible;
    closed = exit;
    notifyListeners();
  }
}

Future<ui.Image> _render(
    List<TerminalAppearance> themes, TerminalMetrics metrics,
    {bool focused = false, bool visible = true}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final glyphs = TerminalGlyphs(), screen = _screen();
  final size =
      Size(metrics.width * screen.cols, metrics.height * screen.height);
  for (final theme in themes) {
    TerminalGridPainter(screen, metrics, glyphs,
            focused: focused,
            showCursor: visible,
            appearance: theme,
            selection: GridSelection((x: 0, y: 3), (x: 7, y: 3)))
        .paint(canvas, size);
    canvas.translate(0, size.height);
  }
  final picture = recorder.endRecording();
  glyphs.clear();
  try {
    return await picture.toImage(
        size.width.round(), size.height.round() * themes.length);
  } finally {
    picture.dispose();
  }
}

Future<void> _capture(String prefix) async {
  final loader = FontLoader('Cascadia Code')
    ..addFont(File('C:/Windows/Fonts/CascadiaCode.ttf')
        .readAsBytes()
        .then(ByteData.sublistView));
  await loader.load();
  final data =
      jsonDecode(await File('$prefix-reference.json').readAsString()) as Map;
  final settings = data['settings'] as Map;
  final font = TerminalFontSettings.read(
      (k) => settings[k.replaceFirst('terminal.integrated.', '')],
      platform: TargetPlatform.windows);
  final themes = [for (final id in _ids) _theme(id: id)];
  final actual = await _render(themes, TerminalMetrics.measure(font, 1));
  final width = actual.width, height = actual.height;
  expect([width, height], [data['width'], data['height']]);
  final codec = await ui
      .instantiateImageCodec(await File('$prefix-reference.png').readAsBytes());
  final reference = (await codec.getNextFrame()).image;
  codec.dispose();
  expect([width, height], [reference.width, reference.height]);
  await File('$prefix-actual.png')
      .writeAsBytes(await fixture.bytes(actual, ui.ImageByteFormat.png));
  final first = await fixture.bytes(actual, ui.ImageByteFormat.rawRgba);
  final second = await fixture.bytes(reference, ui.ImageByteFormat.rawRgba);
  actual.dispose();
  reference.dispose();
  final diff = Uint8List(first.length);
  final changes = List.generate(themes.length, (_) => List.filled(5, 0));
  for (var i = 0; i < first.length; i += 4) {
    var different = false;
    for (var c = 0; c < 4; c++) {
      diff[i + c] = (first[i + c] - second[i + c]).abs();
      different |= diff[i + c] != 0;
    }
    diff[i + 3] = 255;
    final y = i ~/ 4 ~/ width ~/ 21;
    if (different) changes[y ~/ 5][y % 5]++;
  }
  final ready = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      diff, width, height, ui.PixelFormat.rgba8888, ready.complete);
  final delta = await ready.future;
  await File('$prefix-diff.png')
      .writeAsBytes(await fixture.bytes(delta, ui.ImageByteFormat.png));
  delta.dispose();
  String rgb(Color c) => c.toARGB32().toRadixString(16).substring(2);
  String pixel(Uint8List frame, int x, int y) {
    final i = (y * width + x) * 4;
    return frame
        .sublist(i, i + 3)
        .map((v) => v.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  final report = <String, Object?>{};
  final screen = _screen();
  for (final (index, theme) in themes.indexed) {
    final palette = TerminalPalette(screen.palette, theme, false);
    final samples = <String, Object?>{};
    for (final (label, x, y) in [
      ('background', 220, 10),
      ('inverse', 130, 21),
      ('contrast', 5, 42),
      ('selection', 5, 63)
    ]) {
      final a = pixel(first, x, y + index * 105),
          b = pixel(second, x, y + index * 105);
      samples[label] = [b, a];
      expect(a, b, reason: 'theme $index $label');
    }
    report[_ids[index]] = {
      'changedByRow': changes[index],
      'referenceAndActual': samples,
      'resolvedForegrounds': [
        for (final (row, style) in [
          (0, 0),
          (0, 1),
          (0, 2),
          (1, 0),
          (1, 1),
          (1, 2),
          (2, 0),
          (3, 0)
        ])
          rgb(palette.ink(screen.rows[row].styles[style], 65, row == 3).fg)
      ],
    };
  }
  await File('$prefix-metrics.json')
      .writeAsString('${const JsonEncoder.withIndent('  ').convert(report)}\n');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final catalog = await ColorThemeCatalog.read();
    for (final id in _ids) {
      _tokens[id] = (await catalog.loadTheme(id)).colors;
    }
  });
  test('$_name themes resolve ANSI, selection, aliases and OSC overrides', () {
    final screen = _screen();
    for (final (index, id) in _ids.indexed) {
      final theme = _theme(id: id);
      expect(TerminalAppearance.decode(theme.wire).wire, theme.wire);
      final p = TerminalPalette(screen.palette, theme, true);
      expect(p.background.toARGB32(),
          [0xff191a1b, 0xfffafafd, 0xff000000, 0xffffffff][index]);
      expect(p.foreground.toARGB32(),
          [0xffcccccc, 0xff3b3b3b, 0xffffffff, 0xff292929][index]);
      expect(p.ink([1, 32, -1, -1], 65, false),
          (bg: p.foreground, fg: p.background));
      final selected = p.ink([1, 0, -1, -1], 65, true);
      expect(selected.bg, isNot(p.background));
      expect(
          selected.bg,
          isNot(TerminalPalette(screen.palette, theme, false)
              .ink([1, 0, -1, -1], 65, true).bg));
      if (index >= 2) {
        expect(selected.fg,
            index == 2 ? const Color(0xff000000) : const Color(0xffffffff));
      }
    }
    expect(_theme(id: 'Light 2026', editor: true).colors['terminal.background'],
        0xffffffff);
    final theme = _theme(rules: {
      '[Dark 2026]': {
        'terminal.ansiRed': '#FF1234',
        'terminal.ansiBrightRed': '#EEFFFF',
        'terminal.selectionForeground': '#ABCDEF',
        'terminal.selectionBackground': '#333333'
      }
    }, settings: {
      'minimumContrastRatio': 1
    });
    final p = TerminalPalette(screen.palette, theme, true);
    expect(p.ink([1, 0, 1, -1], 65, false).fg, const Color(0xffff1234));
    expect(p.ink([1, 1, 1, -1], 65, false).fg, const Color(0xffeeffff));
    expect(p.ink([1, 0, 1, -1], 65, true).fg, const Color(0xffabcdef));
    expect(p.ink([1, 0, 0x01123456, 0x01fedcba], 65, false),
        (fg: const Color(0xff123456), bg: const Color(0xfffedcba)));
    final osc = TerminalPalette(
        {...screen.palette, 'overrides': (7 << 16) | 2}, theme, true);
    expect(osc.ink([1, 0, 1, -1], 65, false).fg, const Color(0xffcc0000));
    expect(osc.foreground, const Color(0xffffffff));
    expect(osc.background, const Color(0xff000000));
    expect(osc.cursor, const Color(0xffffffff));
  });

  test('$_name minimum contrast, decorative glyphs and invalid settings', () {
    final invalid = _theme(settings: {
      'cursorStyle': 'outline',
      'cursorStyleInactive': 'oops',
      'cursorWidth': -4,
      'cursorBlinking': 'true',
      'minimumContrastRatio': double.nan
    });
    expect(invalid.wire, _theme().wire);
    expect(_theme(settings: {'minimumContrastRatio': 22}).minimum, 21);
    expect(_theme(settings: {'minimumContrastRatio': 1.27}).minimum, 1.3);
    final p = TerminalPalette(_screen().palette, invalid, true);
    final ink = p.ink([1, 0, 0x013d3e3f, 0x013e3f40], 65, false);
    expect(
        (ink.fg.computeLuminance() + 0.05) / (ink.bg.computeLuminance() + 0.05),
        greaterThanOrEqualTo(4.5));
    for (final code in [0x2500, 0x2588, 0xe0b0]) {
      expect(p.ink([1, 0, 0x013d3e3f, 0x013e3f40], code, false).fg,
          const Color(0xff3d3e3f));
    }
    final plain = TerminalPalette(
        _screen().palette,
        _theme(settings: {
          'minimumContrastRatio': 0,
          'drawBoldTextInBrightColors': false
        }),
        true);
    expect(plain.ink([1, 1, 1, -1], 65, false).fg, const Color(0xffcd3131));
    expect(plain.ink([1, 2, -1, -1], 65, false).fg,
        Color.lerp(plain.background, plain.foreground, 0.5));
  });

  test(
      '$_name block, line, underline, outline and none cover the expected pixels',
      () async {
    for (final (shape, focus, visible, count) in [
      ('block', true, true, 200),
      ('line', true, true, 60),
      ('underline', true, true, 10),
      ('outline', false, true, 56),
      ('none', false, true, 0),
      ('block', true, false, 0)
    ]) {
      final theme = _theme(rules: {
        'terminalCursor.foreground': '#FF0088'
      }, settings: {
        focus ? 'cursorStyle' : 'cursorStyleInactive': shape,
        'cursorWidth': 3
      });
      final image = await _render(
          [theme], const TerminalMetrics(width: 10, height: 20),
          focused: focus, visible: visible);
      final pixels = await fixture.bytes(image, ui.ImageByteFormat.rawRgba);
      image.dispose();
      int painted = 0;
      for (int i = 0; i < pixels.length; i += 4) {
        if (pixels[i] == 255 && pixels[i + 1] == 0 && pixels[i + 2] == 136) {
          painted++;
        }
      }
      expect(painted, count, reason: shape);
    }
  });

  testWidgets(
      '$_name blink stops on blur, hide, mode, disabled, exit and dispose',
      (tester) async {
    final surface = _Surface();
    addTearDown(surface.dispose);
    final focus = FocusNode();
    addTearDown(focus.dispose);
    var active = true;
    Future<void> mount(
        {bool blink = true, bool visible = true, bool ticking = true}) async {
      await tester.pumpWidget(Directionality(
          textDirection: TextDirection.ltr,
          child: TickerMode(
              enabled: ticking,
              child: TerminalViewport(
                  controller: surface,
                  visible: visible,
                  focusNode: focus,
                  isWindowActive: () => active,
                  appearance: _theme(settings: {'cursorBlinking': blink})))));
      if (visible) focus.requestFocus();
      await tester.pump();
      await tester.pump();
    }

    TerminalGridPainter paint() => tester
        .widget<CustomPaint>(find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is TerminalGridPainter))
        .painter! as TerminalGridPainter;
    Future<void> tick() => tester.pump(const Duration(milliseconds: 600));
    await mount();
    expect(paint().focused, isTrue);
    expect(paint().showCursor, isTrue);
    await tester.pump(const Duration(milliseconds: 599));
    expect(paint().showCursor, isTrue);
    await tester.pump(const Duration(milliseconds: 1));
    expect(paint().showCursor, isFalse);
    active = false;
    await mount();
    await tick();
    expect(paint().focused, isFalse);
    expect(paint().showCursor, isTrue);
    active = true;
    await mount(blink: false);
    await tick();
    expect(paint().showCursor, isTrue);
    await mount(ticking: false);
    await tick();
    expect(paint().showCursor, isTrue);
    await mount(visible: false);
    await tick();
    expect(find.byType(CustomPaint), findsNothing);
    await mount();
    await tick();
    expect(paint().showCursor, isFalse);
    surface.cursor(visible: false);
    await tester.pump();
    await tick();
    expect(paint().showCursor, isTrue);
    surface.cursor(exit: true);
    await tester.pump();
    await tick();
    expect(paint().showCursor, isTrue);
    surface.cursor();
    await tester.pump();
    await tick();
    expect(paint().showCursor, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tick();
    expect(tester.takeException(), isNull);
  });
  final folder = Platform.environment['ALULA_TER09_COLORS'];
  if (folder != null) {
    test('$_name Windows xterm WebGL comparison',
        () => _capture('$folder/$_name'));
  }
}
