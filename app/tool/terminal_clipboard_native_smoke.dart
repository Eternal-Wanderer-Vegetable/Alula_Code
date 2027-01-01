// Windows-only native smoke. The clipboard must already contain exactly the
// disposable fixture, at the explicitly supplied sequence number. Never save
// clipboard contents to the report. Only clear data owned by this process.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:alula_app/bridge/alula_terminal.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:alula_app/workbench/desktop_window.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:win32/win32.dart' as win;

String get _fixture =>
    [for (var i = 0; i < 30; i++) 'HISTORY-$i', 'A<&B', 'CDEF'].join('\r\n');

String? _format(int format, {bool unicode = false}) {
  final data = Pointer<Void>.fromAddress(win.GetClipboardData(format));
  if (data == nullptr) return null;
  final size = win.GlobalSize(data);
  if (size <= 0 || size > 1024 * 1024) return null;
  final memory = win.GlobalLock(data);
  if (memory == nullptr) return null;
  try {
    final bytes = memory.cast<Uint8>().asTypedList(size);
    if (unicode) {
      final units = memory.cast<Uint16>().asTypedList(size ~/ 2);
      final end = units.indexOf(0);
      return end < 0 ? null : String.fromCharCodes(units.take(end));
    }
    return utf8.decode(bytes.takeWhile((v) => v != 0).toList());
  } finally {
    win.GlobalUnlock(data);
  }
}

bool _fixtureReady(int sequence) {
  if (win.OpenClipboard(0) == 0) return false;
  try {
    return win.GetClipboardSequenceNumber() == sequence &&
        _format(win.CF_UNICODETEXT, unicode: true) == _fixture &&
        win.GetClipboardSequenceNumber() == sequence;
  } finally {
    win.CloseClipboard();
  }
}

(String, String) _read() {
  final name = 'HTML Format'.toNativeUtf16();
  try {
    final html = win.RegisterClipboardFormat(name);
    for (var i = 0; i < 40; i++) {
      sleep(const Duration(milliseconds: 25));
      if (win.OpenClipboard(0) == 0) continue;
      try {
        _require(_owned(), 'external clipboard owner');
        final text = _format(win.CF_UNICODETEXT, unicode: true);
        final rich = _format(html);
        if (text != null && rich != null) return (text, rich);
      } finally {
        win.CloseClipboard();
      }
    }
    throw StateError('missing native formats');
  } finally {
    calloc.free(name);
  }
}

Future<bool> _clearOwned() async {
  for (var i = 0; i < 80; i++) {
    if (win.OpenClipboard(0) != 0) {
      try {
        return _owned() &&
            win.EmptyClipboard() != 0 &&
            win.CountClipboardFormats() == 0;
      } finally {
        win.CloseClipboard();
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  return false;
}

class _GuardedController extends TerminalViewController {
  _GuardedController(super.bridge, this.original);
  final int original;
  bool first = true;
  @override
  Future<TerminalJson?> selection(TerminalJson request) async {
    final result = await super.selection(request);
    if (request['extract'] == true) {
      _require(
          first ? _fixtureReady(original) : _owned(), 'changed during copy');
      first = false;
    }
    return result;
  }
}

bool _owned() {
  final process = calloc<Uint32>();
  try {
    win.GetWindowThreadProcessId(win.GetClipboardOwner(), process);
    return process.value == pid;
  } finally {
    calloc.free(process);
  }
}

void _require(bool valid, String description) {
  if (!valid) throw StateError(description);
}

Future<void> _wait(bool Function() ready, String label) async {
  final elapsed = Stopwatch()..start();
  while (!ready()) {
    if (elapsed.elapsed > const Duration(seconds: 15)) {
      throw TimeoutException(label);
    }
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
}

void _hold(SendPort notify) {
  if (win.OpenClipboard(0) == 0) {
    notify.send(false);
    return;
  }
  try {
    notify.send(true);
    sleep(const Duration(milliseconds: 900));
  } finally {
    win.CloseClipboard();
  }
}

const _script = r'''
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$e=[char]27
for($i=0;$i -lt 30;$i++){ [Console]::WriteLine("HISTORY-$i") }
[Console]::WriteLine("$e[1;4;38;2;12;34;56mA<&B$e[0m")
[Console]::Write("CDEF")
[Console]::ReadLine() | Out-Null
''';

Future<void> main() async {
  final original =
      int.tryParse(Platform.environment['ALULA_COPY_SEQUENCE'] ?? '');
  if (!Platform.isWindows || original == null) exit(2);
  final file = File(Platform.environment['ALULA_COPY_RESULT']!);
  final binding = WidgetsFlutterBinding.ensureInitialized();
  final logs = <String, Object?>{};
  FlutterError.onError = (details) {
    logs['flutterError'] = details.exceptionAsString();
  };
  TerminalViewController? owner;
  try {
    await windowManager.ensureInitialized();
    final encoded = base64Encode(
        Uint16List.fromList(_script.codeUnits).buffer.asUint8List());
    final bridge = await TerminalBridge.open(
        window: 862,
        terminal: 1,
        generation: 1,
        workspace: 'copy-test',
        executable: Platform.environment['SystemRoot']! +
            r'\System32\WindowsPowerShell\v1.0\powershell.exe',
        arguments: '-NoLogo -NoProfile -EncodedCommand $encoded',
        cwd: Directory.current.path,
        cols: 64,
        rows: 10);
    final controller = _GuardedController(bridge, original);
    owner = controller;
    final node = FocusNode(), key = GlobalKey();
    String selected = '';
    runApp(Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
            child: SizedBox(
                width: 576,
                height: 180,
                child: TerminalViewport(
                    key: key,
                    controller: controller,
                    focusNode: node,
                    isWindowActive: () => true,
                    onSelection: (s) => selected = s)))));
    await windowManager.show();
    await _wait(
        () =>
            controller.screen.visibleText.contains('CDEF') &&
            key.currentContext != null,
        'shell');
    node.requestFocus();
    await _wait(() => node.hasPrimaryFocus, 'focus');
    final screen = controller.screen;
    final y = screen.rows.indexWhere((r) => r.text.contains('A<&B'));
    _require(y >= 0 && screen.base > 0, 'rows');
    _require(!await TerminalViewport.copySelection(node), 'empty selection');
    _require(TerminalViewport.changeSelection(node, all: true), 'select all');
    final sample = await controller.selection({
      'content': screen.content,
      'from': [0, 0],
      'to': [screen.cols - 1, screen.base + screen.height - 1],
      'unit': 'character',
      'styled': true,
      'separators': ' ',
      'extract': false
    });
    _require(sample?['text'] == _fixture, 'unexpected fixture');
    logs['renditions'] = sample?['styles'];
    _require(_fixtureReady(original), 'clipboard changed');
    _require(await TerminalViewport.copyAsHtml(node), 'copy rich');
    _require(_owned(), 'clipboard owner');

    final (plain, html) = await Isolate.run(_read);
    _require(_owned(), 'external copy');
    _require(
        plain == _fixture &&
            plain.contains('HISTORY-0\r\nHISTORY-1') &&
            plain.contains('A<&B\r\nCDEF'),
        'plain CRLF');
    logs['htmlStyles'] = html.contains('A&lt;&amp;B') &&
        html.contains('font-weight:bold') &&
        html.contains('underline') &&
        html.contains('#0c2238');
    logs['plainCRLF'] = true;

    final port = ReceivePort();
    await Isolate.spawn(_hold, port.sendPort);
    _require(await port.first == true, 'lock');
    port.close();
    _require(_owned(), 'changed before lock test');
    _require(!await TerminalViewport.copyAndClear(node) && selected.isNotEmpty,
        'lock retained');
    logs['busyPreserved'] = true;
    await Future<void>.delayed(const Duration(seconds: 1));
    _require(_owned(), 'changed before retry');
    _require(
        await TerminalViewport.copyAndClear(node) && selected.isEmpty, 'retry');
    final box = key.currentContext!.findRenderObject()! as RenderBox;
    final a = box.localToGlobal(Offset(11, 18.0 * y + 4));
    final b = a + const Offset(18, 18);
    final keyboard = HardwareKeyboard.instance;
    KeyEvent keyEvent(bool down) => down
        ? const KeyDownEvent(
            physicalKey: PhysicalKeyboardKey.altLeft,
            logicalKey: LogicalKeyboardKey.altLeft,
            timeStamp: Duration.zero)
        : const KeyUpEvent(
            physicalKey: PhysicalKeyboardKey.altLeft,
            logicalKey: LogicalKeyboardKey.altLeft,
            timeStamp: Duration.zero);
    keyboard.handleKeyEvent(keyEvent(true));
    binding.handlePointerEvent(PointerDownEvent(
        pointer: 862, position: a, kind: PointerDeviceKind.mouse));
    binding.handlePointerEvent(PointerMoveEvent(
        pointer: 862,
        position: b,
        delta: b - a,
        kind: PointerDeviceKind.mouse));
    binding.handlePointerEvent(PointerUpEvent(
        pointer: 862, position: b, kind: PointerDeviceKind.mouse));
    keyboard.handleKeyEvent(keyEvent(false));
    logs['selected'] = selected;
    _require(_owned(), 'changed before column');
    _require(await TerminalViewport.copyAsHtml(node), 'column');
    _require(_owned(), 'changed after column');
    final (value, rich) = await Isolate.run(_read);
    _require(_owned() && value == '<&\r\nDE' && rich.contains('&lt;&amp;'),
        'column formats');
    logs['columnFormats'] = true;
    logs['focus'] = node.hasPrimaryFocus;
    _require(node.hasPrimaryFocus, 'lost focus');
    _require(logs['htmlStyles'] == true, 'style mismatch');
    runApp(const SizedBox.shrink());
    await binding.endOfFrame;
    node.dispose();
  } on Object catch (e, st) {
    logs['error'] = '$e\n$st';
  } finally {
    if (_owned()) logs['cleared'] = await _clearOwned();
    await owner?.close();
    owner?.dispose();
  }
  final ok = !logs.containsKey('error') && !logs.containsKey('flutterError');
  logs['passed'] = ok && logs['cleared'] == true;
  await file.writeAsString(const JsonEncoder.withIndent('  ').convert(logs),
      flush: true);
  exit(logs['passed'] == true ? 0 : 1);
}
