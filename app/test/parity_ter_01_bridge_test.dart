import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/bridge/alula_ffi.dart';
import 'package:alula_app/bridge/alula_terminal.dart';
import 'package:flutter_test/flutter_test.dart';

const fixture = r'''
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
[Console]::InputEncoding=[Text.UTF8Encoding]::new($false)
[Console]::WriteLine("ALULA_READY")
while (($value=[Console]::ReadLine()) -ne $null) {
  switch ($value) {
    'measure' { [Console]::WriteLine(('W' * 150) + 'END123') }
    'finish' { [Console]::WriteLine('FINAL_LINE');exit 37 }
    'size' { [Console]::WriteLine("SIZE="+[Console]::WindowWidth+"x"+[Console]::WindowHeight) }
    'flood' { [Console]::Write(('1234567890' * 22000)); [Console]::WriteLine('TAIL_SENTINEL') }
    'unicode' { [Console]::WriteLine("A👩🏾‍💻éZ") }
    default { [Console]::WriteLine("ECHO="+$value) }
  }
}
''';

Future<TerminalBridge> launch(int generation, {int terminal = 3}) {
  final encoded =
      base64Encode(Uint16List.fromList(fixture.codeUnits).buffer.asUint8List());
  return TerminalBridge.open(
      window: 835,
      terminal: terminal,
      generation: generation,
      workspace: 'one',
      executable: Platform.environment['SystemRoot']! +
          r'\System32\WindowsPowerShell\v1.0\powershell.exe',
      arguments: '-NoLogo -NoProfile -NonInteractive -EncodedCommand $encoded',
      cwd: Directory.current.path,
      cols: 80,
      rows: 12);
}

Matcher failure(String code) =>
    isA<TerminalFailure>().having((e) => e.code, 'code', code);

Future<void> send(TerminalBridge term, String input) =>
    term.write(Uint8List.fromList(utf8.encode('$input\r')));

Future<TerminalEvent> until(TerminalBridge term, String marker,
    {bool ack = true}) async {
  final watch = Stopwatch()..start();
  var last = '';
  while (watch.elapsed < const Duration(seconds: 15)) {
    final event = await term.read();
    if (event == null) continue;
    expect(event.kind, 'data', reason: 'waiting for $marker, last rows $last');
    last = event.changedRows.map((row) => row['text']).join('\n');
    final found = last.contains(marker);
    if (ack || !found) await term.acknowledge(event);
    if (found) return event;
  }
  fail('Timeout waiting for $marker, last rows $last');
}

void main() {
  test('version handshake and unsupported backend use the real library',
      () async {
    expect(await terminalSupported(), Platform.isWindows);
    final ffi = AlulaFfi(loadAlulaCore());
    final bad = jsonDecode(ffi.terminalJson(
        jsonEncode({'action': 'hello', 'abi': expectedAbiVersion - 1})));
    expect(bad['error']['code'], 'AbiMismatch');
    expect(() => AlulaCore.validateAbiVersion(expectedAbiVersion - 1),
        throwsStateError);
    if (!Platform.isWindows) {
      await expectLater(
          TerminalBridge.open(
              window: 1,
              terminal: 1,
              generation: 1,
              workspace: 'one',
              executable: '/bin/false',
              cwd: '/'),
          throwsA(failure('UnsupportedPlatform')));
    }
  });

  if (!Platform.isWindows) return;
  test('interactive rows, resize, UTF-16 and acknowledged exit order',
      () async {
    final t = await launch(1);
    addTearDown(t.release);
    expect(t.ready.kind, 'ready');
    expect(t.ready.changedRows.length, 12);
    await until(t, 'ALULA_READY');
    await send(t, 'abc');
    final echo = await until(t, 'ECHO=abc');
    expect(echo.changedRows.length, lessThan(12));
    expect(echo.frame!['full'], false);
    final resized = await t.resize(90, 14);
    expect(resized.changedRows.length, 14);
    await send(t, 'size');
    await until(t, 'SIZE=90x14');
    await send(t, 'unicode');
    final data = await until(t, 'A👩🏾‍💻éZ');
    final row = data.changedRows
        .singleWhere((r) => (r['text'] as String).contains('👩'));
    expect((row['spans'] as List)[1], [1, 7, 1, 8]);
    expect((row['spans'] as List)[2], [7, 8, 8, 10]);
    await expectLater(t.resize(0, 14), throwsA(failure('InvalidSize')));
    await send(t, 'finish');
    final tail = await until(t, 'FINAL_LINE', ack: false);
    await expectLater(t.read(), throwsA(failure('AckRequired')));
    await t.acknowledge(tail);
    while (true) {
      final event = await t.read();
      if (event == null) continue;
      if (event.kind == 'exit') {
        expect((event.data['exit'] as TerminalJson)['code'], 37);
        expect((event.data['flow'] as TerminalJson)['backlog'], 0);
        break;
      }
      await t.acknowledge(event);
    }
    await t.release();
    await t.release();
  });

  test(
      'parity-ter-05-dimensions width query keeps the outstanding frame and ACK',
      () async {
    final t = await launch(850);
    addTearDown(t.release);
    await until(t, 'ALULA_READY');
    await send(t, 'measure');
    final tail = await until(t, 'END123', ack: false);
    expect(await t.contentWidth(), 156);
    expect(await t.contentWidth(), 156);
    await expectLater(t.read(), throwsA(failure('AckRequired')));
    await t.acknowledge(tail);
    await send(t, 'size');
    await until(t, 'SIZE=80x12');
  });

  test('slow consumer holds real high water until ACK', () async {
    final t = await launch(2);
    addTearDown(t.release);
    await until(t, 'ALULA_READY');
    await send(t, 'flood');
    final held = await until(t, '1234567890', ack: false);
    final watch = Stopwatch()..start();
    var stats = await t.status();
    while (stats['paused'] != true &&
        watch.elapsed < const Duration(seconds: 12)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      stats = await t.status();
    }
    expect(stats['backlog'], 100000);
    expect(stats['paused'], true);
    await t.acknowledge(held);
    await until(t, 'TAIL_SENTINEL');
    final resumed = await t.status();
    expect(resumed['resumes'] as int, greaterThan(0));
    expect(resumed['acknowledged'] as int, greaterThan(200000));
  });

  test('release invalidates late reads without blocking UI or other sessions',
      () async {
    final t = await launch(3);
    addTearDown(t.release);
    final old = await until(t, 'ALULA_READY');
    await t.workspaceChanged('one');
    var ticks = 0;
    final timer =
        Timer.periodic(const Duration(milliseconds: 5), (_) => ticks++);
    try {
      while (true) {
        final idle = await t.read(timeoutMs: 150);
        if (idle == null) break;
        await t.acknowledge(idle);
      }
      expect(ticks, greaterThan(1));
      final pending = t.read(timeoutMs: 200);
      final closing = t.workspaceChanged('two');
      expect(await pending, isNull);
      await closing;
    } finally {
      timer.cancel();
    }
    await t.release();
    final next = await launch(4);
    addTearDown(next.release);
    final data = await until(next, 'ALULA_READY', ack: false);
    await expectLater(next.acknowledge(old), throwsA(failure('InvalidAck')));
    await next.acknowledge(data);
    await expectLater(t.write(Uint8List(1)), throwsA(failure('Closed')));
    await send(next, 'active');
    await until(next, 'ECHO=active');
  });
}
