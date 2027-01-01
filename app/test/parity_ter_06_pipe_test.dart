import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:alula_app/terminal/terminal_window_pipe.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const prefix = 'ALULA_TERMINAL_PIPE_V1 ';

  test(
      'parity-ter-06-window simultaneous calls survive logs, split UTF-8 and nested RPC',
      () async {
    final left = StreamController<List<int>>();
    final right = StreamController<List<int>>();
    final parent = TerminalWindowPipe(
      left.stream.expand((chunk) => chunk.map((byte) => [byte])),
      IOSink(right.sink),
      (method, args) async => [method, args],
    );
    late final TerminalWindowPipe child;
    child = TerminalWindowPipe(right.stream, IOSink(left.sink),
        (method, args) async => child.invoke('reverse', args));
    addTearDown(parent.close);
    addTearDown(child.close);
    left.add([0xff, 0x80, 13, 10]);
    left.add(utf8.encode('The Dart VM service is listening\nALULA_TERMINAL_'));
    left.add(utf8.encode('unrelated startup output\n'));
    const data = {'text': '终端 🦊\r\nLine 2\n\u001b[31m', 'value': null};
    final result = await Future.wait([
      parent.invoke('frame', data),
      child.invoke('focus', true),
    ]);
    expect(result, [
      ['reverse', data],
      ['focus', true],
    ]);
  });

  test(
      'parity-ter-06-window replies can finish out of order and failures redact details',
      () async {
    final left = StreamController<List<int>>();
    final right = StreamController<List<int>>();
    final held = Completer<Object?>();
    final parent = TerminalWindowPipe(
        left.stream, IOSink(right.sink), (_, args) async => args);
    final child = TerminalWindowPipe(right.stream, IOSink(left.sink),
        (method, args) async {
      if (method == 'wait') return held.future;
      if (method == 'fail') throw StateError('private input');
      return args;
    });
    addTearDown(parent.close);
    addTearDown(child.close);
    final first = parent.invoke('wait', null);
    expect(await parent.invoke('status', 42), 42);
    await expectLater(
        parent.invoke('fail', 'private input'),
        throwsA(isA<StateError>().having((error) => error.message, 'message',
            isNot(contains('private input')))));
    held.complete('earlier');
    expect(await first, 'earlier');
    expect(await parent.invoke('ready', null), isNull);
  });

  for (final reason in ['EOF', 'error', 'close', 'malformed']) {
    test('parity-ter-06-window $reason finishes pending requests and done once',
        () async {
      final input = StreamController<List<int>>();
      final output = StreamController<List<int>>();
      final sent = output.stream.first;
      final pipe = TerminalWindowPipe(
          input.stream, IOSink(output.sink), (_, args) async => args);
      addTearDown(pipe.close);
      final rejected =
          expectLater(pipe.invoke('status', null), throwsStateError);
      final line = utf8.decode(await sent);
      expect(line, startsWith(prefix));
      expect(line, endsWith('\n'));
      switch (reason) {
        case 'EOF':
          await input.close();
        case 'error':
          input.addError(StateError('private error'));
        case 'close':
          pipe.close();
        case 'malformed':
          input.add(utf8.encode('${prefix}malformed\n'));
      }
      await rejected;
      await pipe.done;
      pipe.close();
      await expectLater(pipe.invoke('status', null), throwsStateError);
    });
  }

  test('parity-ter-06-window a repeated call cannot replay input', () async {
    final input = StreamController<List<int>>();
    final output = StreamController<List<int>>();
    final writes = output.stream.toList();
    var count = 0;
    final pipe = TerminalWindowPipe(
        input.stream, IOSink(output.sink), (_, args) async => ++count);
    addTearDown(pipe.close);
    final line = utf8.encode('$prefix[1,"input","x"]\n');
    input.add(line);
    input.add(line);
    await pipe.done;
    expect(count, 1);
    await writes;
  });

  test('parity-ter-06-window limits unacknowledged requests without retry',
      () async {
    final input = StreamController<List<int>>();
    final output = StreamController<List<int>>();
    final writes = output.stream.toList();
    final pipe = TerminalWindowPipe(
        input.stream, IOSink(output.sink), (_, args) async => args);
    addTearDown(pipe.close);
    final rejected = [
      for (var i = 0; i < 32; i++)
        expectLater(pipe.invoke('focus', true), throwsStateError),
    ];
    await expectLater(pipe.invoke('focus', true), throwsStateError);
    pipe.close();
    await Future.wait(rejected);
    expect((await writes).length, lessThanOrEqualTo(32));
  });

  test(
      'parity-ter-06-window rejects oversized UTF-8 and unterminated protocol lines',
      () async {
    final input = StreamController<List<int>>();
    final output = StreamController<List<int>>();
    final writes = output.stream.toList();
    final pipe = TerminalWindowPipe(
        input.stream, IOSink(output.sink), (_, args) async => args);
    addTearDown(pipe.close);
    await expectLater(
        pipe.invoke('frame', '🦊' * (4 * 1024 * 1024)), throwsStateError);
    final block = Uint8List(256 * 1024);
    input.add(utf8.encode(prefix));
    for (var i = 0; i < 64; i++) {
      input.add(block);
    }
    await pipe.done;
    expect(await writes, isEmpty);
  });
}
