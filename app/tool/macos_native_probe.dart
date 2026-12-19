/// macOS 实机验收探针（Issue #27）。
///
/// 在真实 macOS 桌面引擎、窗口插件和 Rust 核心上执行窗口控件、辅助窗口
/// 移动/关闭与原生焦点切换，并把结果写到 `ALULA_MACOS_PROBE_DIR`。
///
/// 运行方式与 `tool/auxiliary_editor_native_smoke.dart` 相同：由
/// `flutter assemble` 生成 App.framework 后注入预览版宿主包，直接启动
/// 可执行文件并设置环境变量。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:material_ui/material_ui.dart';
import 'package:alula_app/workbench/desktop_window.dart';

import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/auxiliary_window.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';

const _probeDocumentId = 424242;
const _probeText = 'macOS 实机探针 😀\r\n';
const _auxResultFile = 'aux-window.json';
const _stepTimeout = Duration(seconds: 25);

Directory? _resultDirectory;
final _startedAt = DateTime.now().toUtc();

const _directoryPointer = '/tmp/alula-macos-probe-dir.txt';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // LaunchServices 启动（open -a）不会继承 shell 环境，因此目录也可以来自
  // --probe-dir= 参数或主窗写下的指针文件（辅助引擎走后者）。
  var directoryPath = Platform.environment['ALULA_MACOS_PROBE_DIR'];
  const argumentPrefix = '--probe-dir=';
  for (final argument in args) {
    if (argument.startsWith(argumentPrefix)) {
      directoryPath = argument.substring(argumentPrefix.length);
    }
  }
  final pointer = File(_directoryPointer);
  if ((directoryPath == null || directoryPath.isEmpty) &&
      pointer.existsSync()) {
    directoryPath = pointer.readAsStringSync().trim();
  }
  if (directoryPath == null || directoryPath.isEmpty) {
    throw StateError('Missing ALULA_MACOS_PROBE_DIR or --probe-dir=');
  }
  final directory = Directory(directoryPath);
  directory.createSync(recursive: true);
  pointer.writeAsStringSync(directory.path);

  WindowController? self;
  try {
    self = await WindowController.fromCurrentEngine();
  } on Object {
    self = null;
  }
  if (self != null &&
      AuxiliaryWindowPayload.fromArguments(self.arguments).isAuxiliary) {
    await _runAuxiliaryWindow(directory);
    return;
  }
  await _runMainWindow(directory, self);
}

Future<void> _runMainWindow(
  Directory directory,
  WindowController? self,
) async {
  _resultDirectory = directory;
  final steps = <Map<String, Object?>>[];
  var passed = false;
  try {
    await windowManager.ensureInitialized();
    await windowManager.setPreventClose(false);
    await windowManager.waitUntilReadyToShow(
      const WindowOptions(
        title: 'Alula macOS Probe',
        size: Size(1200, 760),
        minimumSize: Size(640, 400),
        titleBarStyle: TitleBarStyle.hidden,
        windowButtonVisibility: true,
      ),
      () async {
        await windowManager.show();
        await windowManager.focus();
      },
    );
    runApp(AlulaApp(
      layoutStore: LayoutStore(path: '${directory.path}/layout.json'),
      sessionStore: SessionStore(path: '${directory.path}/session.json'),
      keybindingsStore:
          KeybindingsStore(path: '${directory.path}/keybindings.json'),
      useDesktopStartupEditor: true,
      windowControls: true,
    ));
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 800));
    await windowManager.focus();
    final activated = await _waitForBool(
      windowManager.isFocused,
      true,
      timeout: const Duration(seconds: 6),
    );

    final initial = await windowManager.getBounds();
    _add(steps, 'window.initial', true, {
      'x': initial.left,
      'y': initial.top,
      'width': initial.width,
      'height': initial.height,
      'focused': await windowManager.isFocused(),
      'activated': activated,
    });

    await windowManager.setPosition(const Offset(160, 120), animate: false);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final moved = await windowManager.getBounds();
    _add(steps, 'window.move',
        (moved.left - 160).abs() <= 2 && (moved.top - 120).abs() <= 2, {
      'x': moved.left,
      'y': moved.top,
    });

    await windowManager.setSize(const Size(1000, 700), animate: false);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final resized = await windowManager.getBounds();
    _add(
        steps,
        'window.resize',
        (resized.width - 1000).abs() <= 2 && (resized.height - 700).abs() <= 2,
        {
          'width': resized.width,
          'height': resized.height,
        });

    await windowManager.minimize();
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final minimized = await windowManager.isMinimized();
    await windowManager.restore();
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final restored = !await windowManager.isMinimized();
    _add(steps, 'window.minimize', minimized && restored, {
      'minimized': minimized,
      'restored': restored,
    });

    await windowManager.maximize();
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final maximized = await windowManager.isMaximized();
    await windowManager.unmaximize();
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final unmaximized = !await windowManager.isMaximized();
    _add(steps, 'window.maximize', maximized && unmaximized, {
      'maximized': maximized,
      'restored': unmaximized,
    });

    await windowManager.setFullScreen(true);
    final fullScreen = await _waitForBool(windowManager.isFullScreen, true);
    await windowManager.setFullScreen(false);
    final windowed = await _waitForBool(windowManager.isFullScreen, false);
    _add(steps, 'window.fullscreen', fullScreen && windowed, {
      'fullScreen': fullScreen,
      'windowed': windowed,
    });

    if (self != null) {
      await _verifyAuxiliaryWindow(directory, self, steps);
    } else {
      _add(steps, 'window.self', false, {
        'error': 'WindowController.fromCurrentEngine() unavailable',
      });
    }
    passed = steps.every((step) => step['ok'] == true);
  } on Object catch (error, stack) {
    _add(steps, 'probe.error', false, {
      'error': '$error',
      'stack': '$stack',
    });
  } finally {
    _flushResult(steps, complete: true);
    exit(passed ? 0 : 1);
  }
}

Future<void> _verifyAuxiliaryWindow(
  Directory directory,
  WindowController self,
  List<Map<String, Object?>> steps,
) async {
  final payload = AuxiliaryWindowPayload.forDocument(
    mainWindowId: self.windowId,
    documentId: _probeDocumentId,
    name: 'macos-probe.txt',
    text: _probeText,
    dirty: true,
  );
  final auxiliary = await WindowController.create(
    WindowConfiguration(arguments: payload.toArguments()),
  );
  await auxiliary.show();
  final windows = await WindowController.getAll();
  _add(steps, 'auxiliary.create',
      windows.any((window) => window.windowId == auxiliary.windowId), {
    'windowId': auxiliary.windowId,
    'windows': windows.map((window) => window.windowId).toList(),
  });

  final auxiliaryResult = File('${directory.path}/$_auxResultFile');
  final deadline = DateTime.now().add(_stepTimeout);
  while (!auxiliaryResult.existsSync() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  final record = auxiliaryResult.existsSync()
      ? jsonDecode(auxiliaryResult.readAsStringSync()) as Map<String, Object?>
      : <String, Object?>{'error': 'auxiliary window did not report'};
  final before = record['before'] as Map<String, Object?>?;
  final after = record['after'] as Map<String, Object?>?;
  final movedAway = before != null &&
      after != null &&
      ((before['x'] as num) - (after['x'] as num)).abs() >= 20;
  _add(steps, 'auxiliary.move', movedAway, {
    'before': before,
    'after': after,
    'focused': record['focused'],
  });

  final mainFocused = await windowManager.isFocused();
  final refocused = await _waitForBool(
    () async {
      await windowManager.focus();
      return windowManager.isFocused();
    },
    true,
    timeout: const Duration(seconds: 6),
  );
  _add(
    steps,
    'auxiliary.focus',
    refocused && record['focusedAfter'] == true,
    {
      'auxiliaryFocused': record['focused'],
      'auxiliaryFocusedAfter': record['focusedAfter'],
      'mainFocusedWhileAuxiliary': mainFocused,
      'mainFocusedAfterFocus': refocused,
    },
  );

  var remaining = await WindowController.getAll();
  final closeDeadline = DateTime.now().add(const Duration(seconds: 8));
  while (remaining.any((window) => window.windowId == auxiliary.windowId) &&
      DateTime.now().isBefore(closeDeadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    remaining = await WindowController.getAll();
  }
  _add(steps, 'auxiliary.close',
      !remaining.any((window) => window.windowId == auxiliary.windowId), {
    'windows': remaining.map((window) => window.windowId).toList(),
    'mainAlive': await windowManager.isVisible(),
  });
}

Future<void> _runAuxiliaryWindow(Directory directory) async {
  final result = <String, Object?>{};
  Timer(const Duration(seconds: 3), () async {
    try {
      await windowManager.ensureInitialized();
      final before = await windowManager.getBounds();
      final focused = await windowManager.isFocused();
      await windowManager.setPosition(const Offset(420, 300), animate: false);
      await windowManager.setSize(const Size(760, 520), animate: false);
      var focusedAfter = false;
      for (var attempt = 0; attempt < 3 && !focusedAfter; attempt++) {
        await windowManager.focus();
        await Future<void>.delayed(const Duration(milliseconds: 400));
        focusedAfter = await windowManager.isFocused();
      }
      final after = await windowManager.getBounds();
      result
        ..['before'] = _bounds(before)
        ..['after'] = _bounds(after)
        ..['focused'] = focused
        ..['focusedAfter'] = focusedAfter;
    } on Object catch (error, stack) {
      result
        ..['error'] = '$error'
        ..['stack'] = '$stack';
    } finally {
      File('${directory.path}/$_auxResultFile')
          .writeAsStringSync(jsonEncode(result));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await windowManager.close();
    }
  });
  final payload = AuxiliaryWindowPayload.fromArguments(
    (await WindowController.fromCurrentEngine()).arguments,
  );
  await runAlulaAuxiliaryEngine(payload.toArguments());
}

void _flushResult(
  List<Map<String, Object?>> steps, {
  required bool complete,
}) {
  final directory = _resultDirectory;
  if (directory == null) return;
  File('${directory.path}/result.json').writeAsStringSync(jsonEncode({
    'platform': Platform.operatingSystem,
    'complete': complete,
    'passed': complete && steps.every((step) => step['ok'] == true),
    'startedAt': _startedAt.toIso8601String(),
    'updatedAt': DateTime.now().toUtc().toIso8601String(),
    'steps': steps,
  }));
}

Future<bool> _waitForBool(
  Future<bool> Function() read,
  bool expected, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  var value = await read();
  while (value != expected && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    value = await read();
  }
  return value == expected;
}

Map<String, Object?> _bounds(Rect rect) => {
      'x': rect.left,
      'y': rect.top,
      'width': rect.width,
      'height': rect.height,
    };

void _add(
  List<Map<String, Object?>> steps,
  String name,
  bool ok, [
  Map<String, Object?> data = const {},
]) {
  steps.add({'name': name, 'ok': ok, 'data': data});
  _flushResult(steps, complete: false);
  stderr.writeln('ALULA_MACOS_PROBE $name ok=$ok $data');
}
