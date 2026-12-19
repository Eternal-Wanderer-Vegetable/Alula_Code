// Native, multi-engine acceptance for parity-thm-01 editor colors.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/auxiliary_window.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/title_bar.dart';
import 'package:alula_app/workbench/window_chrome_configuration.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;
import 'package:alula_app/workbench/desktop_window.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final path = Platform.environment['ALULA_THM240_FIXTURE_DIR'];
  if (path == null) throw StateError('Set ALULA_THM240_FIXTURE_DIR');
  final directory = Directory(path);
  final controller = await WindowController.fromCurrentEngine();
  final payload = AuxiliaryWindowPayload.fromArguments(controller.arguments);
  final chrome = WindowChromeConfiguration.forPlatform(defaultTargetPlatform);
  await windowManager.ensureInitialized();
  if (!payload.isAuxiliary) await windowManager.setPreventClose(true);
  await windowManager.waitUntilReadyToShow(
    WindowOptions(
      title: payload.isAuxiliary ? payload.name : 'Alula theme fixture',
      size: payload.isAuxiliary ? const Size(730, 520) : const Size(1200, 760),
      titleBarStyle:
          chrome.usesCustomWindowControls ? TitleBarStyle.hidden : null,
    ),
    () async {
      await windowManager.show();
      await windowManager.focus();
    },
  );

  final boundary = GlobalKey();
  if (payload.isAuxiliary) {
    runApp(RepaintBoundary(
      key: boundary,
      child: AuxiliaryEditorApp(payload: payload, windowChrome: chrome),
    ));
    try {
      await _record(directory, boundary, controller.windowId, payload.themeId!);
      if (payload.themeId == 'Dark 2026') {
        await _record(directory, boundary, controller.windowId, 'Light 2026');
      }
    } catch (error, trace) {
      File(p.join(directory.path, 'failure.json')).writeAsStringSync(
        jsonEncode({'error': '$error', 'trace': '$trace'}),
        flush: true,
      );
    }
    return;
  }

  try {
    final commands = Completer<CommandService>();
    final fixture = Directory(p.join(directory.path, 'project'))..createSync();
    File document(String name) => File(p.join(fixture.path, name))
      ..writeAsStringSync('Theme fixture: $name\n');
    final first = document('first.txt');
    final second = document('second.txt');
    final settings = File(p.join(directory.path, 'settings.json'));
    void chooseTheme(String id) => settings.writeAsStringSync(
          jsonEncode({'workbench.colorTheme': id}),
          flush: true,
        );

    chooseTheme('Dark 2026');
    runApp(RepaintBoundary(
      key: boundary,
      child: _Main(
        directory: directory,
        first: first.path,
        second: second.path,
        commands: commands,
      ),
    ));
    final service = await commands.future.timeout(const Duration(seconds: 25));

    Future<WindowController> moveEditor(
        Set<String> excluded, String theme) async {
      await service.execute('workbench.action.moveEditorToNewWindow');
      final controller = await _wait('new auxiliary window', () async {
        final windows = await WindowController.getAll();
        return windows
            .where((window) => !excluded.contains(window.windowId))
            .firstOrNull;
      });
      final payload =
          AuxiliaryWindowPayload.fromArguments(controller.arguments);
      if (!payload.isAuxiliary ||
          !payload.sharedDocument ||
          payload.themeId != theme) {
        throw StateError(
            'Unexpected launch theme or shared document: ${payload.toMap()}');
      }
      return controller;
    }

    final initial = await _wait('fixture editor active', () {
      final title =
          _descendant<AlulaTitleBar>(boundary)?.widget as AlulaTitleBar?;
      if (title?.windowTitle.contains('second.txt') == true) {
        return 'second.txt';
      }
      if (title?.windowTitle.contains('first.txt') == true) return 'first.txt';
      return null;
    });
    final remaining = initial == 'first.txt' ? 'second.txt' : 'first.txt';
    await _record(directory, boundary, 'main', 'Dark 2026');
    final early = await moveEditor({controller.windowId}, 'Dark 2026');
    await _waitForReceipt(directory, early.windowId, 'Dark 2026');
    await _wait('remaining fixture document active', () {
      final title =
          _descendant<AlulaTitleBar>(boundary)?.widget as AlulaTitleBar?;
      return title?.windowTitle.contains(remaining) == true ? true : null;
    });
    chooseTheme('Light 2026');
    await _record(directory, boundary, 'main', 'Light 2026');
    await _waitForReceipt(directory, early.windowId, 'Light 2026');
    final lateWindow = await moveEditor(
      {controller.windowId, early.windowId},
      'Light 2026',
    );
    await _waitForReceipt(directory, lateWindow.windowId, 'Light 2026');
    File(p.join(directory.path, 'accepted.json')).writeAsStringSync(
      jsonEncode({
        'beforeChange': early.windowId,
        'afterChange': lateWindow.windowId,
        'main': 'main',
        'initial': 'Dark 2026',
        'selected': 'Light 2026',
      }),
      flush: true,
    );
    await windowManager.close();
  } catch (error, trace) {
    File(p.join(directory.path, 'main-failure.json')).writeAsStringSync(
      jsonEncode({'error': '$error', 'trace': '$trace'}),
      flush: true,
    );
    stderr.writeln('$error\n$trace');
    exit(1);
  }
}

class _Main extends StatefulWidget {
  const _Main({
    required this.directory,
    required this.first,
    required this.second,
    required this.commands,
  });
  final Directory directory;
  final String first;
  final String second;
  final Completer<CommandService> commands;

  @override
  State<_Main> createState() => _MainState();
}

class _MainState extends State<_Main> {
  WorkbenchColors _palette = WorkbenchColors.forTheme(null);

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        themeAnimationDuration: Duration.zero,
        theme: ThemeData.dark().copyWith(extensions: [_palette]),
        home: WorkbenchPage(
          windowControls: true,
          autoFolder: p.dirname(widget.first),
          startupFile: widget.first,
          additionalStartupFiles: [widget.second],
          keybindingsStore: KeybindingsStore(
              path: p.join(widget.directory.path, 'keybindings.json')),
          layoutStore:
              LayoutStore(path: p.join(widget.directory.path, 'layout.json')),
          sessionStore:
              SessionStore(path: p.join(widget.directory.path, 'session.json')),
          onWorkbenchColorsChanged: (palette) =>
              setState(() => _palette = palette),
          onCommandServiceReady: (service) {
            if (!widget.commands.isCompleted) widget.commands.complete(service);
          },
          recentHistoryPath: p.join(widget.directory.path, 'recent.json'),
        ),
      );
}

Element? _descendant<T extends Widget>(GlobalKey boundary) {
  Element? result;
  void visit(Element element) {
    if (result != null) return;
    if (element.widget is T) {
      result = element;
    } else {
      element.visitChildElements(visit);
    }
  }

  (boundary.currentContext as Element?)?.visitChildElements(visit);
  return result;
}

Future<T> _wait<T>(String label, FutureOr<T?> Function() current) async {
  for (var attempt = 0; attempt < 120; attempt++) {
    final result = await current();
    if (result != null) return result;
    await Future<void>.delayed(const Duration(milliseconds: 125));
  }
  throw StateError('Timeout waiting for $label.');
}

String _receipt(Directory directory, String window, String theme) =>
    p.join(directory.path, '$window-${theme.replaceAll(' ', '-')}');

Future<void> _waitForReceipt(
    Directory directory, String window, String theme) async {
  await _wait('$window rendering $theme', () {
    if (File(p.join(directory.path, 'failure.json')).existsSync()) {
      throw StateError(
          File(p.join(directory.path, 'failure.json')).readAsStringSync());
    }
    return File('${_receipt(directory, window, theme)}.json').existsSync()
        ? true
        : null;
  });
}

Future<void> _record(Directory directory, GlobalKey boundary, String window,
    String theme) async {
  final element = await _wait('$window editor rendering $theme', () {
    final editor = _descendant<RustTextInputField>(boundary);
    return editor != null && WorkbenchColors.of(editor).id == theme
        ? editor
        : null;
  });
  final boundaryRender =
      boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final editor = element.widget as RustTextInputField;
  final renderBox = element.findRenderObject()! as RenderBox;
  final point = renderBox.localToGlobal(
      Offset(renderBox.size.width - 24, renderBox.size.height - 24));
  final expectedBackground = theme == 'Light 2026' ? 0xffffffff : 0xff121314;
  final expectedForeground = theme == 'Light 2026' ? 0xff202020 : 0xffbbbebf;
  final expectedSelection = theme == 'Light 2026' ? 0x400069cc : 0xdd276782;
  if (editor.style?.color?.toARGB32() != expectedForeground ||
      editor.colors?.selection.toARGB32() != expectedSelection) {
    throw StateError('$window editor colors do not match $theme');
  }
  final frame = await boundaryRender.toImage(pixelRatio: 1);
  try {
    final raw = (await frame.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final offset = 4 * (point.dy.floor() * frame.width + point.dx.floor());
    final pixel = raw.getUint32(offset);
    final rgb = pixel >> 8;
    if (rgb != (expectedBackground & 0xffffff)) {
      throw StateError(
          '$window $theme editor background sample is ${rgb.toRadixString(16)}');
    }
    final png = (await frame.toByteData(format: ui.ImageByteFormat.png))!;
    final base = _receipt(directory, window, theme);
    File('$base.png').writeAsBytesSync(
      png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
    );
    File('$base.json').writeAsStringSync(
      jsonEncode({
        'window': window,
        'theme': theme,
        'backgroundRgb': rgb.toRadixString(16).padLeft(6, '0'),
        'foregroundArgb': editor.style!.color!.toARGB32().toRadixString(16),
        'selectionArgb': editor.colors!.selection.toARGB32().toRadixString(16),
        'width': frame.width,
        'height': frame.height,
        'sample': [point.dx.floor(), point.dy.floor()],
      }),
      flush: true,
    );
  } finally {
    frame.dispose();
  }
}
