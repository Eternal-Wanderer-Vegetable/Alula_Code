// Standalone Windows verification entry point, never installed in the product.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:alula_app/bridge/alula_terminal.dart';
import 'package:alula_app/terminal/terminal_grid_painter.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:alula_app/workbench/desktop_window.dart';
import 'package:flutter/widgets.dart';

const _shell = r'''
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::WriteLine("Alula 01234 中文 é =>")
[Console]::WriteLine("READY-$PID")
while (($line=[Console]::ReadLine()) -ne $null) {
  [Console]::WriteLine("ACK-$PID-$line")
}
''';

Future<void> _wait(bool Function() ready, String label) async {
  final elapsed = Stopwatch()..start();
  while (!ready()) {
    if (elapsed.elapsed > const Duration(seconds: 12)) {
      throw TimeoutException(label);
    }
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
}

// Use the same immutable visible page in both paths. The reference here
// is the direct Flutter renderer. Its xterm comparisons live in #854/#855.
Future<void> _capture(String directory, TerminalGridPainter view) async {
  final screen = TerminalScreen(view.screen.snapshot());
  final metrics = view.metrics;
  final dpr = metrics.dpr;
  final size =
      Size(metrics.width * screen.cols, metrics.height * screen.height);
  final width = (size.width * dpr).round(),
      height = (size.height * dpr).round();
  Future<Uint8List> render(String label, bool textured) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(dpr);
    final glyphs = TerminalGlyphs();
    TerminalGridPainter(screen, metrics, glyphs,
            focused: true,
            appearance: view.appearance,
            renderer: textured ? view.renderer : null,
            selection: GridSelection((x: 0, y: 0), (x: 4, y: 0)))
        .paint(canvas, size);
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    picture.dispose();
    glyphs.clear();
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$directory/$label.png')
          .writeAsBytes(png!.buffer.asUint8List());
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  final direct = await render('reference', false);
  final cached = await render('actual', true);
  final diff = Uint8List(direct.length);
  var changed = 0;
  for (int i = 0; i < diff.length; i += 4) {
    var different = false;
    for (int c = 0; c < 4; c++) {
      diff[i + c] = (direct[i + c] - cached[i + c]).abs();
      different |= diff[i + c] != 0;
    }
    if (different) changed++;
    diff[i + 3] = 255;
  }
  final ready = Completer<ui.Image>();
  ui.decodeImageFromPixels(
      diff, width, height, ui.PixelFormat.rgba8888, ready.complete);
  final delta = await ready.future;
  final png = await delta.toByteData(format: ui.ImageByteFormat.png);
  delta.dispose();
  await File('$directory/diff.png').writeAsBytes(png!.buffer.asUint8List());
  final data = {
    'cols': screen.cols,
    'rows': screen.height,
    'cursor': [screen.cursor.x, screen.cursor.y],
    'width': width,
    'height': height,
    'dpr': dpr,
    'changed': changed,
    'alpha': [direct.last, cached.last],
    'renderer': view.renderer!.diagnostics
  };
  await File('$directory/metrics.json')
      .writeAsString(const JsonEncoder.withIndent('  ').convert(data));
  if (!view.renderer!.accelerated || direct.last != 128 || cached.last != 128) {
    throw StateError('expected hardware textures and transparent background');
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final directory = Platform.environment['ALULA_TERMINAL_GPU_SMOKE_DIR'];
  if (!Platform.isWindows || directory == null || directory.isEmpty) exit(2);
  final output = File('$directory/result.json');
  final samples = <Map<String, Object?>>[];
  final report = <String, Object?>{'samples': samples};
  FlutterError.onError = (details) {
    report['flutterError'] = details.exceptionAsString();
    FlutterError.presentError(details);
  };
  final key = GlobalKey();
  TerminalGridPainter? painter() {
    TerminalGridPainter? found;
    void visit(Element element) {
      final widget = element.widget;
      if (widget is CustomPaint && widget.painter is TerminalGridPainter) {
        found = widget.painter as TerminalGridPainter;
      } else {
        element.visitChildren(visit);
      }
    }

    key.currentContext?.visitChildElements(visit);
    return found;
  }

  TerminalViewController? owner;
  try {
    await windowManager.ensureInitialized();
    final encoded = base64Encode(
        Uint16List.fromList(_shell.codeUnits).buffer.asUint8List());
    final bridge = await TerminalBridge.open(
        window: 856,
        terminal: 1,
        generation: 1,
        workspace: 'gpu-test',
        executable: Platform.environment['SystemRoot']! +
            r'\System32\WindowsPowerShell\v1.0\powershell.exe',
        cwd: Directory.current.path,
        arguments:
            '-NoProfile -NoLogo -NonInteractive -EncodedCommand $encoded');
    final shell = bridge.ready.data['pid'] as int;
    report['pid'] = shell;
    final controller = TerminalViewController(bridge);
    owner = controller;
    final mode = ValueNotifier(('auto', false));
    final font = TerminalFontSettings.read((_) => null);
    runApp(Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
            child: ValueListenableBuilder(
                valueListenable: mode,
                builder: (context, value, child) {
                  final m = TerminalMetrics.measure(
                      font, MediaQuery.devicePixelRatioOf(context));
                  final appearance = TerminalAppearance.read(
                      const {'terminal.background': 0x80112233},
                      (k) => k.endsWith('gpuAcceleration')
                          ? value.$1
                          : k.endsWith('enableImages')
                              ? true
                              : null);
                  return SizedBox(
                      width: m.width * (value.$2 ? 32 : 40),
                      height: m.height * 10,
                      child: TerminalViewport(
                          key: key,
                          controller: controller,
                          metrics: m,
                          appearance: appearance));
                }))));
    await windowManager.show();
    await _wait(
        () =>
            controller.screen.visibleText.contains('READY-$shell') &&
            painter() != null,
        'initial renderer');
    final renderer = painter()!.renderer!;
    int sequence = 0;
    Future<void> check(
        String mode, int cols, bool accelerated, String stage) async {
      final marker = 'test$sequence';
      sequence++;
      await _wait(
          () =>
              controller.screen.cols == cols &&
              renderer.diagnostics['requested'] == mode &&
              renderer.diagnostics['reason'] != 'probing',
          'mode $mode and $cols cols');
      if (!controller.send('$marker\r')) throw StateError('write rejected');
      await _wait(
          () =>
              controller.screen.visibleText.contains('ACK-$shell-$marker') &&
              painter()?.revision == controller.screen.revision,
          'read $marker');
      await WidgetsBinding.instance.endOfFrame;
      final stats = renderer.diagnostics;
      samples.add({
        'stage': stage,
        'cols': cols,
        'rows': controller.screen.height,
        'ack': marker,
        ...stats
      });
      if (renderer.accelerated != accelerated ||
          accelerated != (stats['count'] != 0) ||
          (stats['rgbaBytes'] as int) > 4194304 ||
          (stats['created'] as int) - (stats['released'] as int) !=
              stats['count']) {
        throw StateError('unexpected renderer $stats');
      }
    }

    await check('auto', 40, true, 'initial');
    await _capture(directory, painter()!);
    for (var i = 0; i < 5; i++) {
      mode.value = ('off', true);
      await check('off', 32, false, 'disable');
      mode.value = ('on', false);
      await check('on', 40, true, 'enable');
      renderer.contextLost();
      await check('on', 40, false, 'simulated loss');
      mode.value = ('auto', false);
      await check('auto', 40, false, 'auto fallback');
    }
    mode.value = ('on', false);
    await check('on', 40, true, 'retry');
    runApp(const SizedBox.shrink());
    await _wait(
        () => renderer.diagnostics['disposed'] == true, 'view disposal');
    report['final'] = renderer.diagnostics;
    if (renderer.diagnostics['count'] != 0 ||
        renderer.diagnostics['rgbaBytes'] != 0) {
      throw StateError('leaked textures');
    }
    mode.dispose();
  } on Object catch (error, stack) {
    report['error'] = '$error\n$stack';
  } finally {
    await owner?.close();
    owner?.dispose();
  }
  report['passed'] =
      !report.containsKey('error') && !report.containsKey('flutterError');
  await output.writeAsString(const JsonEncoder.withIndent('  ').convert(report),
      flush: true);
  Timer(const Duration(seconds: 10), () => exit(1));
  await windowManager.destroy();
}
