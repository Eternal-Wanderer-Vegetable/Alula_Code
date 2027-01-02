import 'dart:convert';
import 'dart:io';

import 'package:alula_app/terminal/terminal_history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('parity-ter-16-history', () {
    late Directory root;
    late File file;
    late Map<String, String> env;
    Object? limit;
    TerminalHistory open() => TerminalHistory(
        path: file.path, setting: () => limit, environment: env);
    List<String> values(List<TerminalHistoryEntry> list) =>
        list.map((e) => e.value).toList();
    setUp(() {
      root = Directory.systemTemp.createTempSync('ter16-');
      file = File(p.join(root.path, 'terminal-history.json'));
      env = {'HOME': root.path, 'APPDATA': root.path};
      limit = null;
    });
    tearDown(() => root.deleteSync(recursive: true));

    test(
        'disable before scheduled write, clear keeps only previous directories',
        () async {
      final owner = open();
      final session = owner.session('pwsh');
      session.record([
        {'command': 'old'},
        {'cwd': '/old'}
      ]);
      await owner.flush();
      session.record([
        {'command': 'pending'},
        {'cwd': '/pending'}
      ]);
      limit = 0;
      await owner.clearPrevious();
      expect(jsonDecode(file.readAsStringSync()), {
        'version': 1,
        'commands': {},
        'dirs': {'/old': ''}
      });
    });

    test('current previous native, cache and clearing', () async {
      final source = terminalShellSource('pwsh',
          windows: Platform.isWindows, environment: env)!;
      final native = File(source.path)..createSync(recursive: true);
      const contents = 'old\nshared\nnative 😀\nold\n';
      native.writeAsStringSync(contents);
      final one = open(), two = open();
      one.session('pwsh').record([
        {'command': ' old '},
        {'command': 'previous'},
        {'cwd': '/one'}
      ]);
      await one.flush();
      final current = two.session('pwsh');
      current.record([
        {'command': 'shared'},
        {'cwd': '/two'},
        {'command': 'latest'},
        {'command': 'shared'}
      ]);
      final list = await current.entries();
      expect(
          values(list), ['shared', 'latest', 'previous', 'old', 'native 😀']);
      expect(list.map((e) => e.source.name),
          ['current', 'current', 'previous', 'previous', 'native']);
      expect(list.last.file, source);
      expect(values(await current.entries(executing: ' latest ')),
          isNot(contains('latest')));
      expect(values(await one.session('pwsh').entries()), values(list));
      expect(await one.session('bash').entries(), isEmpty);
      expect(values(await one.session('bash').entries(directories: true)),
          ['/two', '/one']);
      expect(
          await one
              .session('pwsh', authority: 'other')
              .entries(directories: true),
          isEmpty);
      expect(values(await one.session('pwsh', authority: 'other').entries()),
          isNot(contains('native 😀')));
      expect(native.readAsStringSync(), contents);
      native.writeAsStringSync('after');
      expect(values(await current.entries()), values(list));
      await two.clearPrevious();
      expect(two.lastWriteSucceeded, isTrue);
      expect(values(await current.entries()), ['shared', 'latest', 'after']);
      expect(await one.session('pwsh').entries(native: false), isEmpty);
      expect(values(await open().session('pwsh').entries(directories: true)),
          ['/two', '/one']);
      expect(native.readAsStringSync(), 'after');
      expect(values(await one.session('pwsh').entries()),
          ['native 😀', 'shared', 'old']);
    });

    test('limits, shell reassignment, restart, removal and disable', () async {
      final owner = open();
      expect(owner.limit, 100);
      limit = 100000;
      expect(owner.limit, 1000);
      limit = 2;
      owner.session('pwsh').record([
        for (final v in ['first', 'second', 'third', 'second']) {'command': v}
      ]);
      await owner.flush();
      expect(
          values(await open().session('pwsh').entries()), ['second', 'third']);
      owner.session('bash').record([
        {'command': 'second'},
        {'cwd': '/two'}
      ]);
      await owner.flush();
      expect(values(await open().session('pwsh').entries()), ['third']);
      expect(values(await open().session('bash').entries()), ['second']);
      await owner.remove('second');
      await owner.remove('/two', directory: true);
      expect(await open().session('bash').entries(), isEmpty);
      expect(await open().session('bash').entries(directories: true), isEmpty);
      expect(
          await TerminalHistory(
              path: p.join(root.path, 'other.json'),
              setting: () => 100,
              environment: {}).session('pwsh').entries(),
          isEmpty);
      final before = file.readAsStringSync();
      limit = 0;
      final off = owner.session('pwsh');
      off.record([
        {'command': 'not stored'},
        {'cwd': '/off'}
      ]);
      expect(await off.entries(), isEmpty);
      await owner.flush();
      expect(file.readAsStringSync(), before);
    });

    test('ignores malformed records and unrelated payloads', () async {
      final owner = open();
      final session = owner.session('pwsh');
      session.record([
        null,
        {},
        {'command': 1},
        {'command': '   '},
        {'command': 'a\x00b'},
        {'command': 'a' * 4097},
        {'env': 'secret'}
      ]);
      await owner.flush();
      expect(file.existsSync(), isFalse);
      session.record([
        {
          'command': 'ok 😀',
          'env': 'secret',
          'nonce': 'secret',
          'output': 'secret'
        }
      ]);
      await owner.flush();
      expect(jsonDecode(file.readAsStringSync()), {
        'version': 1,
        'commands': {'ok 😀': 'pwsh'},
        'dirs': {}
      });
    });

    test('corrupt, oversized and unavailable files remain untouched', () async {
      final native = File(p.join(root.path, '.python_history'));
      for (final bytes in [
        [255],
        utf8.encode('{bad'),
        utf8.encode('{"version":1,"commands":{"x":1},"dirs":{}}'),
        List<int>.filled(4194305, 65)
      ]) {
        file.writeAsBytesSync(bytes);
        native.writeAsBytesSync(bytes);
        final owner = open();
        final session = owner.session('python');
        if (bytes.first != 123) expect(await session.entries(), isEmpty);
        session.record([
          {'command': 'local'}
        ]);
        expect(values(await session.entries(native: false)), ['local']);
        expect(owner.lastWriteSucceeded, isFalse);
        expect(file.lengthSync(), bytes.length);
        expect(native.lengthSync(), bytes.length);
      }
      native.deleteSync();
      file.deleteSync();
      Directory(native.path).createSync();
      Directory(file.path).createSync();
      final owner = open();
      expect(await owner.session('python').entries(), isEmpty);
      await owner.clearPrevious();
      expect(owner.lastWriteSucceeded, isFalse);
      expect(Directory(file.path).existsSync(), isTrue);
    });

    test('negative native cache is window-local', () async {
      final owner = open();
      expect(await owner.session('python').entries(), isEmpty);
      final native = File(p.join(root.path, '.python_history'))
        ..writeAsStringSync('print(42)\n');
      expect(await owner.session('python').entries(), isEmpty);
      expect(values(await open().session('python').entries()), ['print(42)']);
      await owner.clearPrevious();
      expect(values(await owner.session('python').entries()), ['print(42)']);
      expect(native.readAsStringSync(), 'print(42)\n');
    });

    test('Windows contention, denied reads and case-insensitive paths',
        () async {
      final one = open(), two = open();
      one.session('pwsh').record([
        {'cwd': r'C:\Work'},
        {'command': 'a'}
      ]);
      two.session('pwsh').record([
        {'cwd': 'c:/work'},
        {'command': 'b'}
      ]);
      await Future.wait([one.flush(), two.flush()]);
      expect(values(await open().session('pwsh').entries()),
          unorderedEquals(['a', 'b']));
      expect(await open().session('pwsh').entries(directories: true),
          hasLength(1));
      final before = file.readAsStringSync();
      final native = File(p.join(root.path, '.python_history'))
        ..writeAsStringSync('private');
      final handle = native.openSync(mode: FileMode.append)..lockSync();
      final lock = File('${file.path}.lock').openSync(mode: FileMode.append)
        ..lockSync();
      try {
        expect(await one.session('python').entries(), isEmpty);
        await one.clearPrevious();
        expect(one.lastWriteSucceeded, isFalse);
        expect(file.readAsStringSync(), before);
      } finally {
        lock.closeSync();
        handle.closeSync();
      }
      expect(native.readAsStringSync(), 'private');
    }, skip: !Platform.isWindows);

    test('fixed shell paths and parsers', () {
      TerminalShellSource? source(String name, {bool windows = false}) =>
          terminalShellSource(name, windows: windows, environment: {
            'HOME': windows ? r'C:\home' : '/home',
            'APPDATA': r'C:\data',
            'XDG_DATA_HOME': '/xdg'
          });
      for (final name in ['bash', 'zsh', 'fish']) {
        expect(source(name, windows: true), isNull);
      }
      expect(source('cmd'), isNull);
      expect(source('pwsh', windows: true)?.label,
          r'$APPDATA\Microsoft\Windows\PowerShell\PSReadLine\ConsoleHost_history.txt');
      expect(source('python', windows: true)?.path, r'C:\home\.python_history');
      expect(source('bash')?.path, '/home/.bash_history');
      expect(source('zsh')?.path, '/home/.zsh_history');
      expect(source('fish')?.path, '/xdg/fish/fish_history');
      expect(source('pwsh')?.label,
          '~/.local/share/powershell/PSReadline/ConsoleHost_history.txt');
      expect(
          terminalShellSource('fish',
              windows: false, environment: {'HOME': '/a'})?.path,
          '/a/.local/share/fish/fish_history');
      expect(
          terminalShellSource('bash',
              windows: false, environment: {'HOME': 'relative'}),
          isNull);
      expect(
          parseTerminalShellHistory('bash', "a\necho 'one\ntwo'\na\n'broken"),
          ["echo 'one\ntwo'", 'a']);
      expect(
          parseTerminalShellHistory('zsh', ': 1:0;one\n: 2:3;two\\\nlines\n'),
          ['two\nlines', 'one']);
      expect(parseTerminalShellHistory('zsh', 'one\ntwo\\\nlines\n'),
          ['two\nlines', 'one']);
      expect(
          parseTerminalShellHistory(
              'fish', '- cmd:one\\ntwo\n  when: 4\n- cmd: keep\\\\n\n'),
          [r'keep\\n', 'one\ntwo']);
      expect(parseTerminalShellHistory('pwsh', 'one`\ntwo\nthree``\n'),
          ['three``', 'one\ntwo']);
      expect(
          parseTerminalShellHistory(
              'python', 'print(1)\r\nprint(2)\nprint(1)\n'),
          ['print(2)', 'print(1)']);
      expect(parseTerminalShellHistory('python', 'bad\x00grep'), isEmpty);
      expect(
          parseTerminalShellHistory(
              'python', List.generate(1001, (i) => '$i').join('\n')),
          hasLength(1000));
    });
  });
}
