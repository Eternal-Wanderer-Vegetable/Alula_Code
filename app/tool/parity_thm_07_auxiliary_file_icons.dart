// Native multi-engine acceptance for the file icon picker.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:alula_app/workbench/auxiliary_window.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/editor_tab_file_icon.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/window_chrome_configuration.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path/path.dart' as p;
import 'package:alula_app/workbench/desktop_window.dart';

const _minimal = 'vs-minimal';
const _name = 'Readme.MD';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final path = Platform.environment['ALULA_THM249_FIXTURE_DIR'];
  if (path == null) throw StateError('Set ALULA_THM249_FIXTURE_DIR');
  final directory = Directory(path);
  final mode = Platform.environment['ALULA_THM249_MODE'] ?? 'change';
  if (!['change', 'restart'].contains(mode)) throw StateError('Unknown mode');
  final controller = await WindowController.fromCurrentEngine();
  final payload = AuxiliaryWindowPayload.fromArguments(controller.arguments);
  final chrome = WindowChromeConfiguration.forPlatform(defaultTargetPlatform);
  await windowManager.ensureInitialized();
  if (!payload.isAuxiliary) await windowManager.setPreventClose(true);
  await windowManager.waitUntilReadyToShow(
    WindowOptions(
      title: payload.isAuxiliary ? payload.name : 'Alula file icon fixture',
      size: payload.isAuxiliary ? const Size(730, 520) : const Size(1200, 760),
      titleBarStyle:
          chrome.usesCustomWindowControls ? TitleBarStyle.hidden : null,
    ),
    () async {
      await windowManager.show();
      await windowManager.focus();
    },
  );

  File output(String name) => File(p.join(directory.path, name));
  final boundary = GlobalKey();
  try {
    if (payload.isAuxiliary) {
      runApp(RepaintBoundary(
        key: boundary,
        child: AuxiliaryEditorApp(payload: payload, windowChrome: chrome),
      ));
      final id = controller.windowId;
      await _record(boundary, output, id, payload.fileIconThemeId);
      // A second Minimal window stays open during the selection of None.
      final close = output('close-$id');
      final observe = output('observe-none-$id');
      final signal = await _wait('auxiliary action', () {
        if (close.existsSync()) return false;
        if (observe.existsSync()) return true;
        return null;
      });
      if (signal) {
        await _record(boundary, output, id, null);
        await _wait(
            'native close request', () => close.existsSync() ? true : null);
      }
      await windowManager.close();
      return;
    }

    final project = Directory(p.join(directory.path, 'project'))..createSync();
    final document = File(p.join(project.path, _name));
    if (!document.existsSync()) {
      document.writeAsStringSync('file icon fixture\n');
    }
    final settings = output('settings.json');
    if (mode == 'change') {
      settings
          .writeAsStringSync(jsonEncode({fileIconThemeSettingKey: _minimal}));
    } else if (jsonDecode(
            settings.readAsStringSync())[fileIconThemeSettingKey] !=
        null) {
      throw StateError('Restart requires persisted None');
    }
    final commands = Completer<CommandService>();
    runApp(RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        home: WorkbenchPage(
          windowControls: true,
          autoFolder: project.path,
          startupFile: document.path,
          keybindingsStore:
              KeybindingsStore(path: output('keybindings.json').path),
          layoutStore: LayoutStore(path: output('layout.json').path),
          sessionStore: SessionStore(path: output('session-$mode.json').path),
          recentHistoryPath: output('recent.json').path,
          onCommandServiceReady: (service) {
            if (!commands.isCompleted) commands.complete(service);
          },
        ),
      ),
    ));
    final service = await commands.future.timeout(const Duration(seconds: 25));

    Future<WindowController> open(String? theme) async {
      await _wait(
          'main editor tab',
          () => _find(
              boundary,
              (widget) =>
                  widget is EditorTabFileIcon &&
                  widget.fileName == document.path &&
                  widget.key.toString().contains('editor-tab-file-icon')));
      await service.execute('workbench.action.moveEditorToNewWindow');
      final window = await _wait(
          'new auxiliary engine',
          () async => (await WindowController.getAll())
              .where((window) => window.windowId != controller.windowId)
              .singleOrNull);
      final launch = AuxiliaryWindowPayload.fromArguments(window.arguments);
      if (launch.fileIconThemeId != theme ||
          launch.path != document.path ||
          !launch.sharedDocument) {
        throw StateError(
            'Incorrect launch theme or resource for ${window.windowId}');
      }
      await receipt(window, theme, output);
      return window;
    }

    Future<void> close(WindowController window) async {
      output('close-${window.windowId}').writeAsStringSync('');
      await _wait(
          'closed native window',
          () async => (await WindowController.getAll())
                  .any((item) => item.windowId == window.windowId)
              ? null
              : true);
    }

    final ids = <String>[];
    if (mode == 'change') {
      final first = await open(_minimal);
      await close(first);
      final reopened = await open(_minimal);
      ids.addAll([first.windowId, reopened.windowId]);

      unawaited(service.execute(selectFileIconThemeCommandId));
      final none = await _wait(
          'None in the real file icon picker',
          () => _find(
              boundary, (widget) => widget.key == const ValueKey('qi-None')));
      GestureTapCallback? accept;
      none.visitAncestorElements((ancestor) {
        if (ancestor.widget case InkWell(:final onTap?)) {
          accept = onTap;
          return false;
        }
        return true;
      });
      if (accept == null) throw StateError('None cannot be selected');
      accept!();
      await _wait('explicit None persisted', () {
        final config = jsonDecode(settings.readAsStringSync()) as Map;
        return config.containsKey(fileIconThemeSettingKey) &&
                config[fileIconThemeSettingKey] == null
            ? true
            : null;
      });
      output('observe-none-${reopened.windowId}').writeAsStringSync('');
      await receipt(reopened, null, output);
      await close(reopened);
    }

    final disabled = await open(null);
    ids.add(disabled.windowId);
    await close(disabled);
    if (ids.toSet().length != ids.length ||
        document.readAsStringSync() != 'file icon fixture\n') {
      throw StateError('Window identity or file contents changed unexpectedly');
    }
    output('accepted-$mode.json')
        .writeAsStringSync(jsonEncode({'windows': ids}));
    await windowManager.close();
  } catch (error, trace) {
    output('failure-${controller.windowId}.log')
        .writeAsStringSync('$error\n$trace');
    stderr.writeln('$error\n$trace');
    exit(1);
  }
}

Future<void> receipt(
  WindowController window,
  String? theme,
  File Function(String) output,
) async {
  final filename = '${window.windowId}-${theme ?? 'none'}.json';
  await _wait('$filename renderer receipt',
      () => output(filename).existsSync() ? true : null);
}

Future<void> _record(
  GlobalKey boundary,
  File Function(String) output,
  String window,
  String? theme,
) async {
  final strip = await _wait(
      'auxiliary tab strip',
      () => _find(
            boundary,
            (widget) =>
                widget.key == const ValueKey('auxiliary-editor-tab-strip'),
          ));
  final icon = await _wait('auxiliary icon for $theme', () {
    final element = _findBelow(
        strip,
        (widget) =>
            widget is EditorTabFileIcon &&
            p.basename(widget.fileName) == _name);
    if (element == null) return null;
    final scope = FileIconThemeScope.of(element);
    if (scope == null || scope.themeId != theme) return null;
    final svg = _findBelow(element, (widget) => widget is SvgPicture)?.widget
        as SvgPicture?;
    final asset = svg?.bytesLoader as SvgAssetLoader?;
    return switch (theme) {
      _minimal when asset?.assetName.endsWith('/document-dark.svg') == true =>
        element,
      null when asset == null => element,
      _ => null,
    };
  });

  final root =
      boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final box = icon.findRenderObject()! as RenderBox;
  final rect = box.localToGlobal(Offset.zero, ancestor: root) & box.size;
  var matching = 0;
  for (var attempt = 0; attempt < 20; attempt++) {
    await Future<void>.delayed(const Duration(milliseconds: 65));
    if (root.debugNeedsPaint) continue;
    final frame = await root.toImage();
    try {
      final rgba =
          (await frame.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      matching = 0;
      for (var y = rect.top.ceil(); y < rect.bottom.floor(); y++) {
        for (var x = rect.left.ceil(); x < rect.right.floor(); x++) {
          final pixel = (y * frame.width + x) * 4;
          if ([0, 1, 2]
              .every((offset) => rgba.getUint8(pixel + offset) == 197)) {
            matching++;
          }
        }
      }
      if (theme == null ? matching == 0 : matching > 0) {
        final basename = '$window-${theme ?? 'none'}';
        final png = (await frame.toByteData(format: ui.ImageByteFormat.png))!;
        output('$basename.png')
            .writeAsBytesSync(png.buffer.asUint8List(), flush: true);
        output('$basename.json').writeAsStringSync(
            jsonEncode({
              'window': window,
              'theme': theme,
              'rect': [rect.left, rect.top, rect.width, rect.height],
              'matchingPixels': matching,
            }),
            flush: true);
        return;
      }
    } finally {
      frame.dispose();
    }
  }
  throw StateError(
      'Unexpected native raster for $theme, $matching matching pixels.');
}

Element? _find(GlobalKey key, bool Function(Widget) matches) {
  final root = key.currentContext;
  return root is Element ? _findBelow(root, matches) : null;
}

Element? _findBelow(Element root, bool Function(Widget) matches) {
  Element? found;
  void visit(Element element) {
    if (found != null) return;
    if (matches(element.widget)) {
      found = element;
    } else {
      element.visitChildElements(visit);
    }
  }

  root.visitChildElements(visit);
  return found;
}

Future<T> _wait<T>(String label, FutureOr<T?> Function() probe) async {
  for (var i = 0; i < 200; i++) {
    final value = await probe();
    if (value != null) return value;
    await Future<void>.delayed(const Duration(milliseconds: 75));
  }
  throw StateError('Timed out waiting for $label');
}
