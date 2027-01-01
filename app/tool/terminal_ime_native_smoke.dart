// Standalone Windows smoke. All messages target our own Flutter child HWND.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:alula_app/bridge/alula_terminal.dart';
import 'package:alula_app/terminal/terminal_ime.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:alula_app/workbench/desktop_window.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:win32/win32.dart' as win;

const _shell = r'''
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
[Console]::WriteLine("READY-$PID")
while (($line=[Console]::ReadLine()) -ne $null) {
  [Console]::WriteLine("ACK-$PID-" + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($line)) + ".")
  [Console]::WriteLine("ECHO-$line.")
}
''';

class _Observer with TextInputControl {
  TerminalIme? ime;
  Rect? cell;
  Matrix4? transform;
  @override
  void attach(TextInputClient client, TextInputConfiguration configuration) {
    if (client is TerminalIme) ime = client;
  }

  @override
  void detach(TextInputClient client) {
    ime = null;
  }

  @override
  void setComposingRect(Rect rect) {
    cell = rect;
  }

  @override
  void setEditableSizeAndTransform(Size editableBoxSize, Matrix4 transform) {
    this.transform = transform;
  }
}

Future<void> _wait(bool Function() ready, String label) async {
  final elapsed = Stopwatch()..start();
  while (!ready()) {
    if (elapsed.elapsed > const Duration(seconds: 10)) {
      throw TimeoutException(label);
    }
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
}

// Read back the actual IMM exclusion rectangle. Modern TSF input methods
// can decline direct composition injection, even with a valid context.
Map<String, Object?> _readImm(int hwnd, int thread, String value) {
  if (thread != win.GetCurrentThreadId()) return {'sameThread': false};
  final imm = DynamicLibrary.open('imm32.dll');
  final get = imm.lookupFunction<IntPtr Function(IntPtr), int Function(int)>(
      'ImmGetContext');
  final release = imm.lookupFunction<Int32 Function(IntPtr, IntPtr),
      int Function(int, int)>('ImmReleaseContext');
  final set = imm.lookupFunction<
      Int32 Function(
          IntPtr, Uint32, Pointer<Utf16>, Uint32, Pointer<Utf16>, Uint32),
      int Function(int, int, Pointer<Utf16>, int, Pointer<Utf16>,
          int)>('ImmSetCompositionStringW');
  final ctx = get(hwnd);
  if (ctx == 0) return {'context': false};
  final text = value.toNativeUtf16();
  try {
    final applied = set(ctx, 9, text, value.length * 2, nullptr, 0) != 0;
    return {'setComposition': applied};
  } finally {
    calloc.free(text);
    release(hwnd, ctx);
  }
}

List<int> _candidateForm(int hwnd) {
  final imm = DynamicLibrary.open('imm32.dll');
  final get = imm.lookupFunction<IntPtr Function(IntPtr), int Function(int)>(
      'ImmGetContext');
  final release = imm.lookupFunction<Int32 Function(IntPtr, IntPtr),
      int Function(int, int)>('ImmReleaseContext');
  final candidate = imm.lookupFunction<
      Int32 Function(IntPtr, Uint32, Pointer<Int32>),
      int Function(int, int, Pointer<Int32>)>('ImmGetCandidateWindow');
  final ctx = get(hwnd);
  if (ctx == 0) throw StateError('missing IME context');
  final form = calloc<Int32>(8);
  try {
    if (candidate(ctx, 0, form) == 0) throw StateError('candidateForm');
    return form.asTypedList(8).toList();
  } finally {
    calloc.free(form);
    release(hwnd, ctx);
  }
}

void _finishIme(int hwnd, {required bool cancel}) {
  final imm = DynamicLibrary.open('imm32.dll');
  final get = imm.lookupFunction<IntPtr Function(IntPtr), int Function(int)>(
      'ImmGetContext');
  final release = imm.lookupFunction<Int32 Function(IntPtr, IntPtr),
      int Function(int, int)>('ImmReleaseContext');
  final notify = imm.lookupFunction<
      Int32 Function(IntPtr, Uint32, Uint32, Uint32),
      int Function(int, int, int, int)>('ImmNotifyIME');
  final ctx = get(hwnd);
  if (ctx == 0) throw StateError('missing IME context');
  try {
    // NI_COMPOSITIONSTR with CPS_CANCEL or CPS_COMPLETE.
    if (notify(ctx, 0x15, cancel ? 4 : 1, 0) == 0) {
      throw StateError('ImmNotifyIME');
    }
  } finally {
    release(hwnd, ctx);
  }
}

Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final directory = Platform.environment['ALULA_TERMINAL_IME_SMOKE_DIR'];
  if (!Platform.isWindows || directory == null || directory.isEmpty) exit(2);
  final output = File('$directory/result.json');
  final samples = <Map<String, Object?>>[];
  final report = <String, Object?>{'samples': samples};
  FlutterError.onError = (details) {
    report['flutterError'] = details.exceptionAsString();
    FlutterError.presentError(details);
  };
  final key = GlobalKey();
  final node = FocusNode();
  final observer = _Observer();
  TerminalViewController? owner;
  final process = calloc<Uint32>();
  final info = calloc<win.GUITHREADINFO>();
  try {
    await windowManager.ensureInitialized();
    final encoded = base64Encode(
        Uint16List.fromList(_shell.codeUnits).buffer.asUint8List());
    final bridge = await TerminalBridge.open(
        window: 857,
        terminal: 1,
        generation: 1,
        workspace: 'ime-test',
        executable: Platform.environment['SystemRoot']! +
            r'\System32\WindowsPowerShell\v1.0\powershell.exe',
        cwd: Directory.current.path,
        arguments:
            '-NoProfile -NoLogo -NonInteractive -EncodedCommand $encoded');
    final shell = bridge.ready.data['pid'] as int;
    report['pid'] = shell;
    final controller = TerminalViewController(bridge);
    owner = controller;
    TextInput.setInputControl(observer);
    runApp(Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
            child: SizedBox(
                width: 576,
                height: 180,
                child: RepaintBoundary(
                    key: key,
                    child: TerminalViewport(
                        controller: controller, focusNode: node))))));
    await windowManager.show();
    await _wait(() => controller.screen.visibleText.contains('READY-$shell'),
        'initial');
    final root = (await const MethodChannel('alula/window_host')
        .invokeMethod<int>('getHandle'))!;
    final hwnd = win.GetWindow(root, win.GW_CHILD);
    final thread = win.GetWindowThreadProcessId(hwnd, process);
    if (hwnd == 0 || thread == 0 || process.value != pid) {
      throw StateError('foreign window');
    }
    void post(int msg, [int w = 0, int l = 0]) {
      if (win.PostMessage(hwnd, msg, w, l) == 0) {
        throw StateError('post failed');
      }
    }

    report['layout'] = win.GetKeyboardLayout(thread).toRadixString(16);
    report['lifecycle'] = binding.lifecycleState?.name;
    // A noninteractive desktop can start inactive. Only this test target
    // simulates the lifecycle when necessary. Record it for the reader.
    if (binding.lifecycleState != null &&
        binding.lifecycleState != AppLifecycleState.resumed) {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    node.requestFocus();
    await _wait(() => observer.ime != null && observer.cell != null, 'focus');
    Future<void> capture(String name) async {
      await binding.endOfFrame;
      final box =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await box.toImage();
      try {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$directory/$name.png')
            .writeAsBytes(png!.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    }

    Future<void> start() async {
      await _wait(
          () => observer.ime?.composing == true, 'native composition start');
      // The PTY may already have delivered a newer cursor than the last
      // completed Flutter frame. Compare the system caret after layout.
      await binding.endOfFrame;
      final cell = observer.cell!;
      final cursor = controller.screen.cursor;
      final box = MatrixUtils.transformRect(observer.transform!, cell);
      info.ref.cbSize = sizeOf<win.GUITHREADINFO>();
      final queried = win.GetGUIThreadInfo(thread, info) != 0;
      final ratio = View.of(key.currentContext!).devicePixelRatio;
      final form = _candidateForm(hwnd);
      samples.add({
        'candidateForm': form,
        'cursor': [cursor.x, cursor.y],
        'cell': [cell.left, cell.top, cell.width, cell.height],
        'expected': [box.left * ratio, box.bottom * ratio],
        'nativeFocus': queried && info.ref.hwndFocus == hwnd,
        'nativeCaret': queried && info.ref.hwndCaret == hwnd
            ? [info.ref.rcCaret.left, info.ref.rcCaret.top]
            : null
      });
      if (!queried ||
          info.ref.hwndFocus != hwnd ||
          info.ref.hwndCaret != hwnd ||
          form[1] != 0x80 ||
          form[2] != info.ref.rcCaret.left ||
          form[3] != info.ref.rcCaret.top ||
          (info.ref.rcCaret.left - box.left * ratio).abs() > 1 ||
          (info.ref.rcCaret.top - box.bottom * ratio).abs() > 1 ||
          cell.left != cursor.x * 9 ||
          cell.top != cursor.y * 18) {
        throw StateError('misplaced');
      }
    }

    Future<void> preedit(String text) async {
      await binding.endOfFrame;
      final imm = _readImm(hwnd, thread, text);
      samples.add(imm);
      if (imm['setComposition'] != true) {
        throw StateError('IMM unavailable');
      }
      await _wait(() => observer.ime?.currentTextEditingValue.text == text,
          'IMM $text');
      imm['preedit'] = observer.ime?.currentTextEditingValue.text;
    }

    await preedit('ni hao');
    await start();
    await capture('preedit');
    _finishIme(hwnd, cancel: true);
    await _wait(() => observer.ime?.composing == false, 'native cancel');
    if (controller.hasWrittenData) {
      throw StateError('preedit escaped');
    }
    Future<void> check(String value) async {
      final bytes = base64Encode(utf8.encode(value));
      if (!controller.send('\r')) {
        throw StateError('enter');
      }
      await _wait(
          () => controller.screen.visibleText.contains('ACK-$shell-$bytes.'),
          'bytes $bytes');
      await _wait(() => controller.screen.visibleText.contains('ECHO-$value.'),
          'echo $value');
      samples.add({'text': value, 'utf8': bytes});
    }

    const payload = '你好@ée\u0301😀';
    for (final code in payload.codeUnits) {
      post(win.WM_CHAR, code, 1);
    }
    await _wait(() => controller.screen.visibleText.contains('😀'), 'WM_CHAR');
    await check(payload);
    await preedit('zhong');
    await start();
    await preedit('中');
    _finishIme(hwnd, cancel: false);
    await _wait(() => observer.ime?.composing == false, 'native end');
    await check('中');
    await capture('echo');
    runApp(const SizedBox.shrink());
    await _wait(() => observer.ime == null, 'disposal');
    TextInput.restorePlatformInputControl();
    node.dispose();
  } on Object catch (error, stack) {
    report['error'] = '$error\n$stack';
  } finally {
    report['final'] = owner?.screen.visibleText;
    await owner?.close();
    owner?.dispose();
    calloc.free(process);
    calloc.free(info);
  }
  report['passed'] =
      !report.containsKey('error') && !report.containsKey('flutterError');
  await output.writeAsString(const JsonEncoder.withIndent('  ').convert(report),
      flush: true);
  Timer(const Duration(seconds: 10), () => exit(1));
  await windowManager.destroy();
}
