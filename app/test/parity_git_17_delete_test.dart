import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_delete.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  const name = '子 目录/中文 CANARY[1] 😀.txt';
  const sibling = '子 目录/中文 CANARY1 😀.txt';
  final content = utf8.encode('\uFEFF测试 👩‍💻 e\u0301\r\n');
  late String root;
  late GitCli cli;
  late GitOutput output;
  late List<String> writes;
  File file(String relative) => File(p.joinAll([root, ...relative.split('/')]));
  String git(List<String> args) {
    final result = Process.runSync('git', args,
        workingDirectory: root, stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args ${result.stderr}');
    return result.stdout as String;
  }

  String index() => git(['ls-files', '--stage', '-z']);
  Future<GitDeletePlan> prepare([String target = name]) =>
      GitDeletePlan.prepare(cli, target);
  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-delete-');
    addTearDown(() => deleteWatchedFixture(temp));
    root = temp.resolveSymbolicLinksSync();
    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'Fixture']);
    git(['config', 'user.email', 'delete@example.invalid']);
    git(['config', 'commit.gpgSign', 'false']);
    git(['config', 'core.autocrlf', 'false']);
    file(name).parent.createSync();
    for (final path in [name, sibling, '-file.txt']) {
      file(path).writeAsBytesSync(content);
    }
    git(['add', '--all']);
    git(['commit', '-qm', 'base']);
    file(sibling).writeAsStringSync('unrelated staged');
    git(['add', '--', sibling]);
    writes = [];
    output = GitOutput(onWrite: writes.add)..configure(['rm', 'ls-files']);
    final commands = AlulaGitRunner(AlulaCore.load());
    cli = GitCli(root: root, commands: commands, output: output);
    addTearDown(commands.close);
    addTearDown(output.dispose);
    addTearDown(() {
      expect(output.running, isEmpty);
      expect(output.exportDiagnostics(), isNot(contains('CANARY')));
    });
  });

  test(
      'literal delete stages D and unstage plus discard restores the original bytes',
      () async {
    final before = index();
    final plan = await prepare();
    await plan.execute(current: () => true);
    expect(writes, [root]);
    expect(file(name).existsSync(), isFalse);
    expect(index(), isNot(contains('\t$name\x00')));
    expect(file(sibling).readAsStringSync(), 'unrelated staged');
    expect((await cli.status()).singleWhere((e) => e.path == name).x, 'D');
    await cli.unstage([name]);
    expect((await cli.status()).singleWhere((e) => e.path == name).y, 'D');
    final receipt = await cli.inspectDiscard(name, deleted: true);
    await cli.discardTracked(name, receipt, () => true);
    expect(index(), before);
    expect(file(name).readAsBytesSync(), content);
    await expectLater(
        plan.execute(current: () => true), throwsA(isA<GitError>()));
  });

  test('refuse working, staged, new, missing, nested and escaping paths',
      () async {
    final before = index();
    file(name).writeAsStringSync('local');
    file('new').writeAsStringSync('untracked');
    for (final target in [
      name,
      sibling,
      'new',
      'missing',
      '.git/config',
      '../outside',
      '子 目录'
    ]) {
      await expectLater(prepare(target), throwsA(isA<GitError>()));
    }
    git(['init', '-q', '子 目录']);
    await expectLater(prepare(name), throwsA(anything));
    expect(index(), before);
    expect(writes, isEmpty);
    expect(file(name).readAsStringSync(), 'local');
  });

  test('cancel or replace before dispatch never removes the new file',
      () async {
    final before = index();
    final first = await prepare();
    await expectLater(
        first.execute(current: () => false), throwsA(isA<GitError>()));
    final second = await prepare();
    file(name).renameSync(file('previous').path);
    file(name).writeAsStringSync('external replacement');
    await expectLater(
        second.execute(current: () => true), throwsA(isA<GitRunFailure>()));
    expect(index(), before);
    expect(writes, isEmpty);
    expect(file(name).readAsStringSync(), 'external replacement');
    expect(file('previous').readAsBytesSync(), content);
  });

  test('an existing index lock prevents disk deletion', () async {
    final before = index();
    final plan = await prepare('-file.txt');
    file('.git/index.lock').writeAsStringSync('external owner');
    await expectLater(
        plan.execute(current: () => true), throwsA(isA<GitError>()));
    expect(index(), before);
    expect(file('-file.txt').readAsBytesSync(), content);
    expect(file('.git/index.lock').readAsStringSync(), 'external owner');
    expect(writes, isEmpty);
  });
}
