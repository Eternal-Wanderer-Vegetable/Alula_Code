import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:alula_app/terminal/terminal_echo.dart';
import 'package:alula_app/terminal/terminal_grid_painter.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'parity_ter_09_viewport_test.dart' as fixture;

const _name = 'parity-ter-03-echo';

TerminalAppearance _appearance(
        {Object mode = 'on',
        int threshold = 0,
        String style = 'dim',
        List<String>? excluded}) =>
    TerminalAppearance.read(
        {},
        (k) => <String, Object?>{
              'terminal.integrated.gpuAcceleration': 'off',
              'terminal.integrated.localEchoEnabled': mode,
              'terminal.integrated.localEchoStyle': style,
              'terminal.integrated.localEchoLatencyThreshold': threshold,
              'terminal.integrated.localEchoExcludePrograms': excluded,
            }[k]);

class _Surface extends ChangeNotifier implements TerminalSurface {
  _Surface() {
    screen.modes['visible'] = true;
  }
  final sent = <String>[];
  @override
  final screen = TerminalScreen(fixture.page());
  @override
  bool closed = false;
  bool accepting = true;
  @override
  bool send(String text) {
    if (!accepting) return false;
    sent.add(text);
    return true;
  }

  @override
  void scroll(int lines) {}
  @override
  void resize(int cols, int rows) {}
  void frame(String prefix, {String title = '', int y = 4, int? cursor}) {
    screen.apply({
      ...screen.snapshot(),
      'revision': screen.revision + 1,
      'full': false,
      'cursor': [cursor ?? prefix.length, y],
      'title': title,
      'rows': [fixture.line(y, prefix)]
    });
    notifyListeners();
  }
}

Future<void> _capture(String folder) async {
  final loader = FontLoader('Consolas')
    ..addFont(File('C:/Windows/Fonts/consola.ttf')
        .readAsBytes()
        .then(ByteData.sublistView));
  await loader.load();
  const metrics = TerminalMetrics(fontFamily: 'Consolas');
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final glyphs = TerminalGlyphs();
  const size = Size(216, 18);
  for (final style in [
    'bold',
    'dim',
    'italic',
    'underlined',
    'inverted',
    '#ff0000'
  ]) {
    final appearance = _appearance(style: style);
    final surface = _Surface();
    final screen = surface.screen;
    surface.frame('> ', y: 0);
    final model = TerminalEcho(appearance.echo, () {});
    model.input(screen, 'a');
    surface.frame('> a', y: 0);
    model.observe(screen);
    model.input(screen, 'bcd 123');
    expect(model.prediction!.cursor, (x: 10, y: 0));
    expect(screen.rows.first.text.trimRight(), '> a');
    TerminalGridPainter(screen, metrics, glyphs,
            appearance: appearance,
            showCursor: false,
            focused: true,
            prediction: model.prediction)
        .paint(canvas, size);
    model.reset();
    canvas.translate(0, 18);
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(216, 108);
  glyphs.clear();
  picture.dispose();
  try {
    await File('$folder/$_name-actual.png')
        .writeAsBytes(await fixture.bytes(image, ui.ImageByteFormat.png));
  } finally {
    image.dispose();
  }
}

void main() {
  final folder = Platform.environment['ALULA_ECHO_CAPTURE'];
  if (folder != null) {
    test('$_name Windows style capture', () => _capture(folder));
  }
  test('$_name defaults, local auto, title boundaries and bounded wire', () {
    final defaults = TerminalAppearance.read({}, (_) => null);
    expect(defaults.echo.wire, [
      'off',
      30,
      'dim',
      ['vim', 'vi', 'nano', 'tmux']
    ]);
    expect(defaults.echo.enabled(remote: true), isFalse);
    final auto = _appearance(mode: 'auto').echo;
    expect(auto.enabled(), isFalse);
    expect(auto.enabled(remote: true), isTrue);
    expect(_appearance(threshold: -1).echo.enabled(), isFalse);
    expect(_appearance(mode: true, threshold: -5, style: 'bad').echo.wire, [
      'off',
      30,
      'dim',
      ['vim', 'vi', 'nano', 'tmux']
    ]);
    expect(auto.excludes('C:/bin/ViM.exe'), isTrue);
    expect(auto.excludes('nvim'), isFalse);
    expect(auto.excludes('Terminal - tmux: test'), isTrue);
    expect(_appearance(excluded: ['x.y']).echo.excludes('xay'), isFalse);
    expect(_appearance(excluded: []).echo.excludes('vim'), isFalse);
    expect(
        _appearance(excluded: List.filled(129, 'x')).echo.enabled(), isFalse);
    final appearance = _appearance(excluded: ['vim', 'custom'], style: '#14b');
    expect(TerminalAppearance.decode(appearance.wire).echo.wire,
        appearance.echo.wire);
    final old = (jsonDecode(appearance.wire) as List).take(9).toList();
    expect(TerminalAppearance.decode(jsonEncode(old)).echo.mode, 'off');
  });

  test('$_name styles use existing grid flags and RGB values', () {
    for (final (style, flags, rgb) in [
      ('bold', 1, -1),
      ('dim', 2, -1),
      ('italic', 4, -1),
      ('underlined', 8, -1),
      ('inverted', 32, -1),
      ('#123', 0, 0x1112233),
      ('#ff0000', 0, 0x1ff0000)
    ]) {
      final preview = TerminalPrediction(
          (x: 4, y: 2), 2, 'cd', _appearance(style: style).echo);
      expect(preview.run, [4, flags, rgb, -1]);
      expect(preview.at(3, 2), 'd');
      expect(preview.at(4, 2), isNull);
      expect(preview.at(3, 3), isNull);
    }
  });

  late _Surface surface;
  late TerminalEcho echo;
  var now = 0;
  void begin({int ms = 0}) {
    surface = _Surface();
    echo = TerminalEcho(_appearance(threshold: ms).echo, () {}, now: () => now);
    addTearDown(echo.reset);
  }

  void enter(String text) => echo.input(surface.screen, text);
  void confirm(String line, {int elapsed = 50, String title = ''}) {
    now += elapsed;
    surface.frame('> $line', title: title);
    echo.observe(surface.screen);
  }

  test('$_name 24 samples, >5 observations and median threshold', () {
    begin(ms: 30);
    var text = '';
    for (var i = 0; i < 6; i++) {
      expect(echo.showing, isFalse);
      enter('a');
      text += 'a';
      confirm(text, elapsed: i < 3 ? 29 : 30);
    }
    expect(echo.showing, isTrue);
    enter('b');
    expect(echo.prediction?.cells, 'b');
    confirm('${text}b', elapsed: 10);
    expect(echo.showing, isFalse);
    for (var i = 0; i < 20; i++) {
      enter('\x7f');
      confirm(text, elapsed: 10);
      enter('b');
      confirm('${text}b', elapsed: 10);
    }
    expect(echo.sampleCount, 24);
    expect(echo.showing, isFalse);
  });
  test(
      '$_name first confirmation, batched and partial ACK, corrections and erase',
      () {
    begin();
    enter('abc');
    expect(echo.prediction, isNull);
    confirm('a');
    expect(echo.prediction?.cells, 'bc');
    expect(echo.prediction?.cursor, (x: 5, y: 4));
    expect(surface.screen.visibleText, isNot(contains('abc')));
    confirm('ab');
    expect(echo.prediction?.cells, 'c');
    enter('d');
    confirm('abcd');
    expect(echo.pendingCount, 0);
    enter('\x7f');
    expect(echo.prediction?.cells, ' ');
    expect(echo.prediction?.cursor, (x: 5, y: 4));
    surface.frame('> abcd', cursor: 5);
    echo.observe(surface.screen);
    expect(echo.pendingCount, 1);
    surface.frame('> abc ');
    echo.observe(surface.screen);
    expect(echo.pendingCount, 1);
    enter('x');
    expect(echo.prediction?.cells, 'x');
    confirm('abc');
    expect(echo.pendingCount, 1);
    confirm('abcX');
    expect(echo.prediction, isNull);
    expect(echo.pendingCount, 0);
    enter('z');
    expect(echo.prediction, isNull);
    confirm('abcXz');
    enter('\x7f\x7f');
    expect(echo.pendingCount, 0);
  });
  test(
      '$_name exclusion change, alternate, sensitive prompt, bounds and unsupported keys',
      () {
    begin();
    enter('a');
    confirm('a');
    enter('b');
    expect(echo.prediction, isNotNull);
    confirm('a', title: 'VIM.exe');
    expect(echo.prediction, isNull);
    enter('xx');
    expect(echo.pendingCount, 0);
    surface.frame('Password: ');
    enter('x');
    expect(echo.pendingCount, 0);
    surface.frame('> ');
    surface.screen.alternate = true;
    enter('x');
    expect(echo.pendingCount, 0);
    surface.screen.alternate = false;
    for (final value in [
      '\x7f',
      '\x1b[D',
      '😀',
      'a\u0301',
      '\r\n',
      'a' * 65,
      'x' * 22
    ]) {
      enter(value);
      expect(echo.pendingCount, 0);
    }
  });

  testWidgets('$_name timeout, cancellation and no-echo bursts', (t) async {
    begin();
    enter('not echoed');
    expect(echo.prediction, isNull);
    await t.pump(const Duration(milliseconds: 501));
    expect(echo.pendingCount, 0);
    enter('a');
    confirm('a');
    enter('b');
    expect(echo.prediction, isNotNull);
    await t.pump(const Duration(milliseconds: 501));
    expect(echo.prediction, isNull);
    expect(echo.pendingCount, 0);
    expect(surface.screen.visibleText, isNot(contains('ab')));
  });

  testWidgets(
      '$_name IME, rejected writes, hidden views and disabled modes discard previews',
      (t) async {
    final owner = _Surface();
    final node = FocusNode();
    addTearDown(node.dispose);
    Future<void> mount(String mode, {bool visible = true}) async {
      await t.pumpWidget(Directionality(
          textDirection: TextDirection.ltr,
          child: TerminalViewport(
              controller: owner,
              focusNode: node,
              appearance: _appearance(mode: mode),
              visible: visible)));
      if (visible) node.requestFocus();
      await t.pumpAndSettle();
    }

    Future<void> send(String text) async {
      t.testTextInput.enterText(text);
      await t.pump();
    }

    TerminalPrediction? current() =>
        (t.widget<CustomPaint>(find.byType(CustomPaint)).painter!
                as TerminalGridPainter)
            .prediction;
    await mount('on');
    await send('a');
    owner.frame('> a');
    await t.pump();
    final original = jsonEncode(owner.screen.snapshot());
    await send('b');
    expect(current()?.cells, 'b');
    expect(jsonEncode(owner.screen.snapshot()), original);
    t.testTextInput.updateEditingValue(const TextEditingValue(
        text: 'zhong',
        composing: TextRange(start: 0, end: 5),
        selection: TextSelection.collapsed(offset: 5)));
    await t.pump();
    expect(current(), isNull);
    await send('中');
    expect(current(), isNull);
    expect(owner.sent, ['a', 'b', '中']);
    owner.frame('> aB');
    await t.pump();
    await send('d');
    owner.frame('> aBd');
    await t.pump();
    await send('e');
    expect(current()?.cells, 'e');
    owner.accepting = false;
    await send('f');
    expect(current(), isNull);
    owner.accepting = true;
    await mount('on', visible: false);
    await mount('on');
    expect(current(), isNull);
    for (final mode in ['off', 'auto']) {
      await mount(mode);
      owner.frame('> ');
      await send('a');
      owner.frame('> a');
      await send('b');
      expect(current(), isNull);
    }
    expect(owner.sent, ['a', 'b', '中', 'd', 'e', 'a', 'b', 'a', 'b']);
  });
}
