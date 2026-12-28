import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late String src, root;
  late GitCli client;
  late GitOutput output;
  final bytes = utf8.encode('\u0000\uFEFF克隆 😀\r\n');
  String path(String leaf) => p.join(root, leaf);
  String run(String cwd, List<String> args) {
    final result = Process.runSync(
        'git',
        [
          '-c',
          'user.name=Fixture',
          '-c',
          'user.email=test@example.invalid',
          '-c',
          'commit.gpgSign=false',
          '-c',
          'core.hooksPath=disabled-hooks',
          ...args
        ],
        workingDirectory: cwd,
        stdoutEncoding: utf8,
        environment: {
          'GIT_CONFIG_NOSYSTEM': '1',
          'GIT_CONFIG_GLOBAL': Platform.isWindows ? 'NUL' : '/dev/null'
        });
    expect(result.exitCode, 0, reason: args.first);
    return (result.stdout as String).trimRight();
  }

  Future<String> clone(String url, {bool live = true}) =>
      client.cloneRepository(GitCloneSource.parse(url), current: () => live);
  Matcher failure(String code) =>
      throwsA(isA<GitError>().having((e) => e.diagnostic, 'reason', code));
  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-clone-');
    addTearDown(() => deleteWatchedFixture(temp));
    final dir = temp.resolveSymbolicLinksSync();
    root = p.join(dir, 'checkout');
    src = p.join(dir, '项目 space 😀.git');
    Directory(root).createSync();
    Directory(src).createSync();
    final runner = AlulaGitRunner(AlulaCore.load());
    addTearDown(runner.close);
    output = GitOutput()..configure(['clone']);
    addTearDown(output.dispose);
    client = GitCli(root: root, output: output, commands: runner);
    run(src, ['init', '-b', 'topic']);
  });

  test(
      'quoted local paths and encoded file URLs preserve bytes, origin and branch',
      () async {
    final existing = Directory(path('项目 space 😀'))..createSync();
    final keep = File(p.join(existing.path, 'keep'))..writeAsStringSync('user');
    File(p.join(src, 'data.bin')).writeAsBytesSync(bytes);
    run(src, ['add', 'data.bin']);
    run(src, ['commit', '-m', 'source']);
    final fileUrl =
        Uri.directory(src).toString().replaceFirst(RegExp(r'/$'), '');
    for (final (url, suffix) in [('  git clone "$src"  ', 1), (fileUrl, 2)]) {
      final target = await clone(url);
      expect(target, path('项目 space 😀-$suffix'));
      expect(p.equals(run(target, ['rev-parse', '--show-toplevel']), target),
          isTrue);
      expect(run(target, ['branch', '--show-current']), 'topic');
      expect(
          run(target, ['rev-parse', 'HEAD']), run(src, ['rev-parse', 'HEAD']));
      final remote = run(target, ['config', 'remote.origin.url']);
      expect(suffix == 1 ? p.equals(remote, src) : remote == fileUrl, isTrue);
      expect(File(p.join(target, 'data.bin')).readAsBytesSync(), bytes);
    }
    expect(keep.readAsStringSync(), 'user');
    expect(output.rows.length, 2);
    expect(
        output.rows.every(
            (r) => r.command == 'clone' && r.stdout == null && r.exitCode == 0),
        isTrue);
    expect(output.exportDiagnostics(), isNot(contains('项目')));
  });

  test(
      'empty checkout, no available suffix, stale owner and invalid local repo',
      () async {
    await expectLater(clone(src, live: false), failure('cancelled'));
    expect(Directory(root).listSync(), isEmpty);
    final empty = await clone(src);
    expect(run(empty, ['for-each-ref']), isEmpty);
    for (var i = 1; i < 20; i++) {
      File('$empty-$i').writeAsStringSync('keep');
    }
    await expectLater(clone(src), failure('cloneDestination'));
    expect(File('$empty-19').readAsStringSync(), 'keep');
    final bad = Directory(p.join(p.dirname(root), 'secret-fixture'))
      ..createSync();
    await expectLater(clone(bad.path), failure('cloneFailed'));
    expect(Directory(root).listSync().length, 20);
    expect(output.exportDiagnostics(), isNot(contains('secret-fixture')));
    expect(output.running, isEmpty);
  });

  test(
      'source parsing never forwards options, credentials, traversal or unsafe names',
      () {
    for (final input in [
      '',
      '--bare',
      'https://a:TOKEN@example.org/x.git',
      'git clone https://example.org/x?TOKEN',
      'file://host/foo',
      'https://example.org/CON.git',
      'https://example.org/.git.git',
      'ssh://git@example.org/../x'
    ]) {
      expect(() => GitCloneSource.parse(input), failure('invalidSource'));
    }
    for (final input in [
      'git@example.org:team/x.git',
      'https://example.org/team/x.git/',
      'ssh://git@example.org/team/x.git'
    ]) {
      expect(GitCloneSource.parse(input).name, 'x');
    }
    expect(GitCloneSource.parse('https://example.org/.git').name, 'repository');
  });
}
