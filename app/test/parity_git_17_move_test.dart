import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_move.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  const from = '原 目录/中文 CANARY[1] 😀.txt';
  const to = '新 目录/改名 CANARY 👋.txt';
  const clean = '-clean.txt';
  final base = '\ufeff${'共同内容 😀\r\n' * 14}';
  final staged = '$base已暂存\r\n';
  final working = utf8.encode('$staged磁盘后续编辑\r\n');
  final refused = throwsA(isA<GitError>()
      .having((e) => e.message, 'redacted', isNot(contains('CANARY'))));
  late String root, before;
  late GitCli client;
  late GitOutput output;
  late List<String> writes;
  File file(String path) => File(p.joinAll([root, ...path.split('/')]));
  String git(List<String> args) {
    final result = Process.runSync('git', args,
        workingDirectory: root, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return result.stdout as String;
  }

  String index() => git(['ls-files', '--stage', '-z']);
  Future<GitMovePlan> prepare([String target = to]) =>
      GitMovePlan.prepare(client, from, target);

  void expectMove(String source, String target) {
    // Compare every mode, stage and blob, allowing only the rename and sort.
    expect(
        index().split('\x00'),
        unorderedEquals(before
            .replaceFirst('\t$source\x00', '\t$target\x00')
            .split('\x00')));
    expect(writes, [root]);
    expect(output.rows.where((r) => r.command == 'mv').single.exitCode, 0);
    expect(output.rows.any((r) => r.command == 'add'), isFalse);
  }

  void expectUntouched() {
    expect(index(), before);
    expect(file(from).readAsBytesSync(), working);
    expect(file(to).existsSync(), isFalse);
    expect(writes, isEmpty);
  }

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-move-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = temp.resolveSymbolicLinksSync();
    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Fixture']);
    git(['config', 'user.email', 'fixture@example.invalid']);
    git(['config', 'commit.gpgSign', 'false']);
    git(['config', 'core.autocrlf', 'false']);
    file(from).parent.createSync();
    file(to).parent.createSync();
    file(from).writeAsStringSync(base);
    file(clean).writeAsStringSync('unchanged\n');
    file('keep').writeAsStringSync('base\n');
    git(['add', '--all']);
    git(['commit', '-qm', 'base']);
    file('keep').writeAsStringSync('staged\n');
    file(from).writeAsStringSync(staged);
    git(['add', '--', from, 'keep']);
    file(from).writeAsBytesSync(working);
    file('keep').writeAsStringSync('local edit\n');
    before = index();
    writes = [];
    output = GitOutput(onWrite: writes.add)..configure(['mv', 'ls-files']);
    final commands = AlulaGitRunner(AlulaCore.load());
    client = GitCli(root: root, commands: commands, output: output);
    addTearDown(commands.close);
    addTearDown(output.dispose);
    addTearDown(() {
      expect(output.running, isEmpty);
      final report = output.exportDiagnostics();
      expect(report, isNot(contains('CANARY')));
      expect(report, isNot(contains(root)));
      expect(report, isNot(contains('磁盘后续编辑')));
    });
  });

  test('Git mv preserves staged bytes and later edits across directories',
      () async {
    final plan = await prepare('  $to  ');
    expect((plan.from, plan.to, plan.moved), (from, to, false));
    await plan.execute(current: () => true);
    expect(plan.moved, isTrue);
    expectMove(from, to);
    expect(file(from).existsSync(), isFalse);
    expect(file(to).readAsBytesSync(), working);
    expect(file('keep').readAsStringSync(), 'local edit\n');
    final row = (await client.status()).singleWhere((e) => e.path == to);
    expect((row.origPath, row.x, row.y), (from, 'R', 'M'));
    await expectLater(plan.execute(), refused);
  });

  test('clean file with a leading dash can change only case', () async {
    const target = '-CLEAN.txt';
    final plan = await GitMovePlan.prepare(client, clean, target);
    await plan.execute();
    expectMove(clean, target);
    final names = Directory(root).listSync().map((e) => p.basename(e.path));
    expect(names, contains(target));
    expect(names, isNot(contains(clean)));
    expect(file(target).readAsStringSync(), 'unchanged\n');
    expect(file(from).readAsBytesSync(), working);
  });

  test('refuses path escapes, repositories, directories and untracked sources',
      () async {
    git(['init', '-q', 'nested']);
    file('local').writeAsStringSync('private');
    for (final target in [
      ' ',
      from,
      clean,
      'local',
      '新 目录',
      'missing/x',
      '../x',
      'a//b',
      '.Git/config',
      'a/../x',
      'a/./x',
      'bad\x00',
      '/x',
      r'C:\x',
      r'\\host\x',
      'nested/destination',
    ]) {
      await expectLater(prepare(target), refused, reason: target);
    }
    for (final source in ['../outside', '.git/index', '原 目录', 'local']) {
      await expectLater(GitMovePlan.prepare(client, source, to), refused);
    }
    if (!Platform.isWindows) {
      Link(file('alias').path).createSync(file(to).parent.path);
      Link(file(to).path).createSync(file('local').path);
      await expectLater(prepare('alias/file'), refused);
      await expectLater(prepare(), refused);
    }
    expect(index(), before);
    expect(file(from).readAsBytesSync(), working);
    expect(file('local').readAsStringSync(), 'private');
    expect(writes, isEmpty);
  });

  test('cancel, new collision and missing tracked destination', () async {
    final cancel = await prepare();
    await expectLater(cancel.execute(current: () => false), refused);
    expectUntouched();
    final plan = await prepare();
    file(to).writeAsStringSync('external');
    await expectLater(plan.execute(), refused);
    expect(file(to).readAsStringSync(), 'external');
    expect(index(), before);
    git(['add', '--', to]);
    file(to).deleteSync();
    final occupied = index();
    await expectLater(prepare(), refused);
    expect(index(), occupied);
    expect(file(from).readAsBytesSync(), working);
    expect(file(to).existsSync(), isFalse);
    expect(writes, isEmpty);
  });

  test('stale worktree bytes and index are rejected independently', () async {
    final first = await prepare();
    file(from).writeAsStringSync('external');
    await expectLater(first.execute(), refused);
    expect(index(), before);
    final second = await prepare();
    git(['add', '--', from]);
    final updated = index();
    await expectLater(second.execute(), refused);
    expect(index(), updated);
    expect(file(from).readAsStringSync(), 'external');
    expect(file(to).existsSync(), isFalse);
    expect(writes, isEmpty);
  });

  test('native dispatch rechecks bytes after Dart validation', () async {
    final plan = await prepare();
    var changed = false;
    output.addListener(() {
      if (!changed && output.running.any((op) => op.command == 'mv')) {
        changed = true;
        file(from).writeAsStringSync('last moment');
      }
    });
    await expectLater(
        plan.execute(),
        throwsA(isA<GitRunFailure>()
            .having((e) => e.status, 'guard', 'writeChanged')));
    expect(changed, isTrue);
    expect(plan.moved, isFalse);
    expect(index(), before);
    expect(file(from).readAsStringSync(), 'last moment');
    expect(file(to).existsSync(), isFalse);
    expect(writes, isEmpty);
  });

  test('index.lock failure retains both endpoints', () async {
    final plan = await prepare();
    final lock = file('.git/index.lock')..writeAsStringSync('owner');
    await expectLater(
        plan.execute(),
        throwsA(isA<GitError>()
            .having((e) => e.diagnostic, 'reason', 'indexLocked')));
    expect(lock.readAsStringSync(), 'owner');
    expect(plan.moved, isFalse);
    expectUntouched();
  });

  test('a successful move stays recorded if verification loses the target',
      () async {
    final plan = await prepare();
    output.addListener(() {
      if (writes.isNotEmpty && file(to).existsSync()) {
        file(to).renameSync(file('external').path);
      }
    });
    await expectLater(plan.execute(), refused);
    expect(plan.moved, isTrue);
    expect(file('external').readAsBytesSync(), working);
    expectMove(from, to);
  });
}
