import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/bridge/alula_terminal.dart';
import 'package:alula_app/terminal/terminal_grid_painter.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

TerminalJson line(int y, String text, {List<List<int>>? styles}) => {
      'row': y,
      'wrapped': false,
      'text': text.padRight(24),
      'spans': [
        for (var x = 0; x < 24; x++) [x, x + 1, x, x + 1]
      ],
      'styles': styles ??
          [
            [24, 0, -1, -1]
          ],
    };

TerminalJson page() => {
      'revision': 1,
      'full': true,
      'height': 5,
      'cols': 24,
      'base': 0,
      'viewport': 0,
      'title': '',
      'alternate': false,
      'cursor': [2, 4],
      'modes': {'visible': false},
      'palette': {
        'fg': 0xffffffff,
        'bg': 0xff000000,
        'cursor': 0xffffffff,
        'indexed': List.filled(256, 0xff000000)
          ..[1] = 0xffcc0000
          ..[2] = 0xff4e9a06
          ..[4] = 0xff3465a4
      },
      'rows': [
        line(0, 'ALULA  0123456789'),
        line(1, '', styles: [
          [8, 0, -1, 4],
          [16, 0, -1, 2],
          [24, 0, -1, 1]
        ]),
        line(2, 'build   passed', styles: [
          [8, 0, -1, -1],
          [14, 0, 0x0151dc8c, -1],
          [24, 0, -1, -1]
        ]),
        line(3, 'status  ready', styles: [
          [6, 8, -1, -1],
          [24, 0, -1, -1]
        ]),
        line(4, '> '),
      ]
    };

Future<Uint8List> bytes(ui.Image image, ui.ImageByteFormat format) async =>
    (await image.toByteData(format: format))!.buffer.asUint8List();

Future<void> compareCapture(
    String prefix, ui.Image actual, Uint8List pixels) async {
  const png = ui.ImageByteFormat.png;
  await File('$prefix-actual.png').writeAsBytes(await bytes(actual, png));
  final codec = await ui
      .instantiateImageCodec(await File('$prefix-reference.png').readAsBytes());
  final reference = (await codec.getNextFrame()).image;
  codec.dispose();
  expect(reference.width, actual.width);
  expect(reference.height, actual.height);
  final raw = await bytes(reference, ui.ImageByteFormat.rawRgba);
  reference.dispose();
  final diff = Uint8List(pixels.length);
  var changed = 0;
  for (var i = 0; i < diff.length; i += 4) {
    var different = false;
    for (var c = 0; c < 4; c++) {
      diff[i + c] = (raw[i + c] - pixels[i + c]).abs();
      different |= diff[i + c] != 0;
    }
    diff[i + 3] = 255;
    if (different) changed++;
  }
  final ready = Completer<ui.Image>();
  ui.decodeImageFromPixels(diff, actual.width, actual.height,
      ui.PixelFormat.rgba8888, ready.complete);
  final image = await ready.future;
  await File('$prefix-diff.png').writeAsBytes(await bytes(image, png));
  image.dispose();
  debugPrint('parity-ter-09-viewport $changed changed pixels, no mask');
  for (final color in [0x3465a4, 0x4e9a06, 0xcc0000]) {
    List<int> bounds(Uint8List data) {
      var left = 185, top = 85, right = -1, bottom = -1;
      for (var i = 0; i < data.length; i += 4) {
        if (data[i] << 16 | data[i + 1] << 8 | data[i + 2] != color) continue;
        final x = i ~/ 4 % 185, y = i ~/ 4 ~/ 185;
        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
      expect(right, greaterThanOrEqualTo(left));
      return [left, top, right, bottom];
    }

    final a = bounds(pixels), b = bounds(raw);
    debugPrint('${color.toRadixString(16)} reference=$b actual=$a');
    for (var j = 0; j < 4; j++) {
      expect(a[j], closeTo(b[j], 1));
    }
  }
}

const fixture = r'''
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
[Console]::InputEncoding=[Text.UTF8Encoding]::new($false)
$e=[char]27
[Console]::WriteLine("READY")
while (($value=[Console]::ReadLine()) -ne $null) {
  switch ($value) {
    'size' { [Console]::WriteLine("SIZE="+[Console]::WindowWidth+"x"+[Console]::WindowHeight) }
    'style' { [Console]::Write("$e[2J$e[H$e[1;31m中$e[0mZ") }
    'alt' { [Console]::Write("$e[?1049h$e[2J$e[HALT_READY") }
    'restore' { [Console]::Write("$e[?1049l"); [Console]::WriteLine("RESTORED") }
    'flood' { [Console]::WriteLine(("0123456789" * 24000)); [Console]::WriteLine('TAIL') }
    'end' {
      [Console]::Write('ECHO=end')
      Start-Sleep -Milliseconds 250
      [Console]::WriteLine()
    }
    'done' { exit 37 }
    default { [Console]::WriteLine("ECHO="+$value) }
  }
}
''';

Future<TerminalBridge> launch(int id) {
  final encoded =
      base64Encode(Uint16List.fromList(fixture.codeUnits).buffer.asUint8List());
  return TerminalBridge.open(
      window: 839,
      terminal: id,
      generation: 1,
      workspace: 'fixture',
      executable: Platform.environment['SystemRoot']! +
          r'\System32\WindowsPowerShell\v1.0\powershell.exe',
      arguments: '-NoLogo -NoProfile -NonInteractive -EncodedCommand $encoded',
      cwd: Directory.current.path,
      cols: 64,
      rows: 10);
}

Future<void> waitFor(TerminalViewController owner, String label,
    [bool Function(TerminalScreen)? check]) async {
  final watch = Stopwatch()..start();
  while (!owner.closed && watch.elapsed < const Duration(seconds: 15)) {
    if (check?.call(owner.screen) ?? owner.screen.visibleText.contains(label)) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  final s = owner.screen;
  fail(
      '$label failed ${owner.error} ${owner.exit} ${s.cols}x${s.height} ${s.cursor} alt=${s.alternate} ${s.viewport}/${s.base}\n${s.visibleText}');
}

// ConPTY can deliver the text and final line feed in separate frames.
// A trailing line feed after scrolling adds one more line to the offset.
Future<void> waitForCompletedLine(TerminalViewController owner, String line) =>
    waitFor(
        owner,
        line,
        (screen) =>
            screen.viewport == screen.base &&
            screen.rows.length >= 2 &&
            screen.rows[screen.rows.length - 2].text.trimRight() == line &&
            screen.rows.last.text.trimRight().isEmpty);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('bounded dimensions, delta frames, wide selection and stale revisions',
      () {
    const metrics = TerminalMetrics();
    expect(metrics.fit(Size.zero), (cols: 1, rows: 1));
    expect(metrics.fit(const Size(50000, 50000)), (cols: 512, rows: 64));
    final screen = TerminalScreen(page());
    final first = screen.rows.first;
    final delta = {
      ...page(),
      'revision': 2,
      'full': false,
      'palette': null,
      'rows': [
        {
          ...line(1, ''),
          'text': '中🦊é',
          'spans': [
            [0, 2, 0, 1],
            [2, 4, 1, 3],
            [4, 5, 3, 5]
          ]
        }
      ]
    };
    expect(screen.apply(delta), isTrue);
    expect(screen.rows.first, same(first));
    expect(screen.apply(page()), isFalse);
    expect(screen.palette['fg'], 0xffffffff);
    expect(GridSelection((x: 4, y: 1), (x: 1, y: 1)).text(screen), '中🦊é');
    expect(metrics.hit(const Offset(-10, 500), screen), (x: 0, y: 4));
    expect(() => screen.apply({...delta, 'revision': 4}),
        throwsA(isA<TerminalFailure>()));
    expect(() => TerminalScreen({...page(), 'rows': []}),
        throwsA(isA<TerminalFailure>()));
  });

  test('paint visible rows and bound the native paragraph cache', () async {
    final output = Platform.environment['ALULA_TER09_CAPTURE'];
    if (output != null) {
      final loader = FontLoader('Consolas')
        ..addFont(File('C:/Windows/Fonts/consola.ttf')
            .readAsBytes()
            .then(ByteData.sublistView));
      await loader.load();
    }
    final glyphs = TerminalGlyphs();
    addTearDown(glyphs.clear);
    final recorder = ui.PictureRecorder();
    final screen = TerminalScreen(page());
    TerminalGridPainter(
            screen, const TerminalMetrics(width: 185 / 24, height: 17), glyphs)
        .paint(ui.Canvas(recorder), const Size(185, 85));
    final picture = recorder.endRecording();
    final actual = await picture.toImage(185, 85);
    picture.dispose();
    addTearDown(actual.dispose);
    final pixels = await bytes(actual, ui.ImageByteFormat.rawRgba);
    final data = ByteData.sublistView(pixels);
    expect(data.getUint32(4 * (24 * 185 + 30)), 0x3465a4ff);
    expect(data.getUint32(4 * (24 * 185 + 90)), 0x4e9a06ff);
    expect(data.getUint32(4 * (24 * 185 + 150)), 0xcc0000ff);
    if (output != null) {
      await compareCapture('$output/parity-ter-09-viewport', actual, pixels);
    }
    for (var i = 0; i < 513; i++) {
      glyphs.get('$i', const TextStyle());
    }
    expect(glyphs.length, 512);
    glyphs.clear();
    expect(glyphs.length, 0);
  });

  if (!Platform.isWindows) return;
  test(
      'ConPTY reports final size, wide styled cells, cursor and alternate screen',
      () async {
    final owner = TerminalViewController(await launch(1));
    addTearDown(owner.dispose);
    addTearDown(owner.close);
    await waitFor(owner, 'READY');
    final s = owner.screen;
    owner.resize(0, 0);
    await waitFor(owner, 'minimum', (s) => s.cols == 1 && s.height == 1);
    for (var i = 0; i < 100; i++) {
      owner.resize(30 + i, 20);
    }
    owner.resize(80, 12);
    await waitFor(
        owner, 'restored size', (s) => s.cols == 80 && s.height == 12);
    expect(owner.resizeCount, 2);
    owner.send('size\r');
    await waitFor(owner, 'SIZE=80x12');
    owner.send('style\r');
    await waitFor(owner, '中Z');
    final row = s.rows.first;
    debugPrint('style ${row.styles} ${s.cursor}');
    expect(row.hit(1), [0, 2, 0, 1]);
    expect(row.styles.first[0], 2);
    expect(row.styles.first[1] & 1, 1);
    expect(row.styles.first[2], 1);
    expect(s.cursor, (x: 3, y: 0));
    expect(s.cursorVisible, isTrue);
    owner.send('alt\r');
    await waitFor(owner, 'ALT_READY');
    expect(s.alternate, isTrue);
    owner.send('restore\r');
    await waitFor(owner, 'RESTORED');
    expect(s.alternate, isFalse);
    expect(s.visibleText, contains('中Z'));
    owner.send('done\r');
    await owner.done.timeout(const Duration(seconds: 10));
    expect(owner.exit?['code'], 37);
    expect(owner.send('late'), isFalse);
  });

  test(
      'ConPTY flood, concurrent native save, scroll, idle and workspace teardown',
      () async {
    final bridge = await launch(2);
    final owner = TerminalViewController(bridge);
    addTearDown(owner.dispose);
    addTearDown(owner.close);
    final dir = await Directory.systemTemp.createTemp('ter09-');
    addTearDown(() => dir.delete(recursive: true));
    const text = '\ufeffa👩🏾‍💻é\r\n';
    final doc = AlulaCore.load().openDoc(9839, text);
    addTearDown(doc.close);
    await waitFor(owner, 'READY');
    expect(owner.send('🦊' * 30000), isFalse);
    expect(owner.send('flood\r'), isTrue);
    await waitFor(owner, '0123456789');
    expect(owner.send('later\r'), isTrue);
    doc.apply([const TextOp.insert(1, 'x')]);
    final file = File('${dir.path}/doc.txt');
    doc.saveVerbatimUtf8File(file.path);
    expect(await file.readAsBytes(), utf8.encode(text.replaceRange(1, 1, 'x')));
    await waitForCompletedLine(owner, 'ECHO=later');
    final screen = owner.screen;
    expect(screen.visibleText, contains('TAIL'));
    expect(screen.base, greaterThan(10));
    owner.scroll(-10);
    await waitFor(owner, 'history', (s) => s.base - s.viewport == 10);
    expect(screen.cursorVisible, isFalse);
    expect(screen.visibleText, isNot(contains('TAIL')));
    owner.send('bottom\r');
    await waitForCompletedLine(owner, 'ECHO=bottom');
    expect(screen.viewport, screen.base);
    expect(screen.fullFrames, 1);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final revision = screen.revision;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(screen.revision, revision);
    await bridge.workspaceChanged('next');
    await owner.done.timeout(const Duration(seconds: 5));
    expect(owner.pendingBytes, 0);
    expect(owner.closed, isTrue);
  });

  testWidgets('focus, drag, key input and reattach to the latest frame',
      (tester) async {
    final owner = (await tester.runAsync(() async {
      final controller = TerminalViewController(await launch(3));
      return controller;
    }))!;
    final focus = FocusNode();
    var selection = '';
    Widget host(bool visible) => Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
            child: SizedBox(
                width: 576,
                height: 180,
                child: TerminalViewport(
                    controller: owner,
                    visible: visible,
                    focusNode: focus,
                    onSelection: (s) => selection = s))));
    try {
      await tester.runAsync(() => waitFor(owner, 'READY'));
      await tester.pumpWidget(host(true));
      final point =
          tester.getTopLeft(find.byType(TerminalViewport)) + const Offset(3, 4);
      final drag = await tester.startGesture(point);
      await drag.moveTo(point + const Offset(36, 0));
      await drag.up();
      await tester.pump();
      expect(focus.hasFocus, isTrue);
      expect(selection, 'READY');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA, character: 'a');
      tester.testTextInput.enterText('a');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.runAsync(() => waitFor(owner, 'ECHO=a'));
      await tester.pump();
      expect(selection, isEmpty);
      await tester.pumpWidget(host(false));
      await tester.pump();
      expect(focus.hasFocus, isFalse);
      expect(find.byType(CustomPaint), findsNothing);
      owner.send('hidden\r');
      await tester.runAsync(() => waitFor(owner, 'ECHO=hidden'));
      await tester.pumpWidget(host(true));
      final painter = tester
          .widget<CustomPaint>(find.byType(CustomPaint))
          .painter! as TerminalGridPainter;
      expect(painter.revision, owner.screen.revision);
      expect(painter.screen.visibleText, contains('ECHO=hidden'));
      owner.send('wheel\r' * 10 + 'end\r');
      await tester.runAsync(() => waitForCompletedLine(owner, 'ECHO=end'));
      await tester.pump();
      await tester.sendEventToBinding(PointerScrollEvent(
          position: point, scrollDelta: const Offset(0, -54)));
      await tester.runAsync(() =>
          waitFor(owner, 'wheel history', (s) => s.base - s.viewport == 3));
      await tester.pump();
      expect(owner.screen.visibleText, isNot(contains('ECHO=end')));
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(owner.close);
      owner.dispose();
      focus.dispose();
    }
  });
}
