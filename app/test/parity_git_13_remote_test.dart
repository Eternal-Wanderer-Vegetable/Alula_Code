import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late String folder, root, head;
  late File config;
  late GitCli client;
  late GitOutput output;
  late AlulaGitRunner commands;
  late List<String> writes;
  bool current() => true;

  String git(List<String> args, {int exit = 0}) {
    final result = Process.runSync(
        'git',
        [
          '-c',
          'user.name=Fixture',
          '-c',
          'user.email=fixture@example.invalid',
          '-c',
          'commit.gpgSign=false',
          '-c',
          'core.hooksPath=disabled-hooks',
          ...args,
        ],
        workingDirectory: root,
        stdoutEncoding: utf8);
    // Never print a config value or a remote command's arguments on failure.
    expect(result.exitCode, exit, reason: args.first);
    return (result.stdout as String).trimRight();
  }

  String bare(String label) {
    final path = p.join(folder, '裸仓 $label 😀.git');
    git([
      'clone',
      '-q',
      '--bare',
      '--local',
      '--no-hardlinks',
      '--',
      '.',
      path
    ]);
    return path;
  }

  String? tracking(String name) {
    final ref = 'refs/remotes/$name/main';
    final oid = git(['for-each-ref', '--format=%(objectname)', ref]);
    return oid.isEmpty ? null : oid;
  }

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-remotes-');
    addTearDown(() => deleteWatchedFixture(temp));
    folder = temp.resolveSymbolicLinksSync();
    root = p.join(folder, 'repo');
    Directory(root).createSync();
    git(['init', '-qb', 'main']);
    git(['commit', '-q', '--allow-empty', '-m', 'base']);
    head = git(['rev-parse', 'HEAD']);
    config = File(p.join(root, '.git', 'config'));
    commands = AlulaGitRunner(AlulaCore.load());
    addTearDown(commands.close);
    writes = [];
    output = GitOutput(onWrite: writes.add)
      ..configure([
        'config',
        'config --get-regexp',
        'remote',
        'remote add',
        'remote remove',
        'fetch'
      ]);
    addTearDown(output.dispose);
    client = GitCli(root: root, commands: commands, output: output);
  });

  test(
      'two bare remotes fetch on add and only the selected upstream is removed',
      () async {
    final first = bare('A');
    final second = Uri.directory(bare('B')).toString();
    final empty = await client.remotes();
    expect(empty.entries, isEmpty);
    expect(writes, isEmpty);
    await client.addRemote(empty, '  team one  ', '  $first  ',
        current: current);
    expect(tracking('team-one'), head);
    expect(writes, [root, root]);
    git(['branch', '--set-upstream-to=team-one/main', 'main']);
    expect((await client.readStatus()).tracking.upstream, 'team-one/main');
    final initial = await client.remotes();
    expect(initial.entries.single.name, 'team-one');
    expect(initial.entries.single.fetchUrl, first);
    expect(initial.entries.single.pushUrl, first);
    await client.addRemote(initial, 'team.two', second, current: current);
    expect(tracking('team.two'), head);
    git(['config', 'remote.team.two.pushurl', first]);
    final both = await client.remotes();
    expect(both.entries.map((e) => e.name), ['team-one', 'team.two']);
    expect(both.entries.last.fetchUrl, second);
    expect(both.entries.last.pushUrl, first);
    await client.removeRemote(both, both.entries.first, current: current);
    expect(tracking('team-one'), isNull);
    expect(tracking('team.two'), head);
    expect(git(['config', '--get', 'remote.team.two.url']), second);
    expect(git(['config', '--get', 'remote.team.two.pushurl']), first);
    expect(git(['config', '--get', 'branch.main.remote'], exit: 1), isEmpty);
    final status = (await client.readStatus()).tracking;
    expect(status.upstream, isNull);
    expect(status.hasRemotes, isTrue);
    expect(writes, List.filled(5, root));
    final remaining = await client.remotes();
    await client.removeRemote(remaining, remaining.entries.single,
        current: current);
    expect((await client.readStatus()).tracking.hasRemotes, isFalse);
    expect(git(['rev-parse', 'HEAD']), head);
    expect(output.exportDiagnostics().contains('裸仓'), isFalse);
  });

  test('a config lock with no local upstream cannot orphan tracking refs',
      () async {
    final source = bare('A');
    await client.addRemote(await client.remotes(), 'one', source,
        current: current);
    expect((await client.readStatus()).tracking.upstream, isNull);
    final before = config.readAsBytesSync();
    final catalog = await client.remotes();
    final lock = File('${config.path}.lock')
      ..writeAsStringSync('other process');
    await expectLater(
        client.removeRemote(catalog, catalog.entries.single, current: current),
        throwsA(isA<GitError>()));
    await expectLater(
        client.addRemote(catalog, 'two', source, current: current),
        throwsA(isA<GitError>()));
    expect(config.readAsBytesSync(), before);
    expect(lock.readAsStringSync(), 'other process');
    expect(tracking('one'), head);
    expect(writes, [root, root]);
  });

  test(
      'stale, foreign and cancelled choices preserve the replacement configuration',
      () async {
    final source = bare('A');
    final empty = await client.remotes();
    await client.addRemote(empty, 'origin', source, current: current);
    final old = await client.remotes();
    git(['config', 'remote.origin.url', bare('B')]);
    final changed = config.readAsBytesSync();
    final fresh = await client.remotes();
    final foreign = GitCli(root: source, commands: commands, output: output);
    for (final remove in [
      () => client.removeRemote(old, old.entries.single, current: current),
      () => client.removeRemote(fresh, old.entries.single, current: current),
      () => foreign.removeRemote(fresh, fresh.entries.single, current: current),
      () => client.removeRemote(fresh, fresh.entries.single,
          current: () => false),
      () => client.addRemote(empty, 'backup', source, current: current),
      () => client.addRemote(fresh, 'backup', source, current: () => false),
    ]) {
      await expectLater(remove(), throwsA(isA<GitError>()));
    }
    expect(config.readAsBytesSync(), changed);
    expect(tracking('origin'), head);
    expect(writes, [root, root]);
  });

  test(
      'normalize before duplicate checks and reject unsafe addresses before dispatch',
      () async {
    final source = bare('A');
    git(['remote', 'add', '--', 'two-words', source]);
    final catalog = await client.remotes();
    final before = config.readAsBytesSync();
    final rows = output.rows.length;
    expect(sanitizeRemoteName('  a b..c/d.lock  '), 'a-b-c/d-');
    for (final name in [
      '  ',
      '--mirror',
      'HEAD',
      '.hidden',
      'bad?',
      'x//y',
      'two words',
      'two-words'
    ]) {
      expect(validateRemoteName(name, catalog), isNotNull);
      await expectLater(
          client.addRemote(catalog, name, source, current: current),
          throwsA(isA<GitError>()));
    }
    for (final url in [
      '',
      '--upload-pack=foo',
      'ext::foo',
      '../repo',
      '//server/share',
      'file:///a/%2e%2e/b',
      'file://other.test/repo',
      'https://fixture-leak@code.example/repo',
      'https://code.example/repo?token=fixture-leak',
      'ssh://user:fixture-leak@code.example/repo',
      'git@code.example:../repo',
      'git@code.example:repo#fixture-leak',
    ]) {
      expect(validateRemoteUrl(url), isNotNull);
      await expectLater(
          client.addRemote(catalog, 'new', url, current: current),
          throwsA(isA<GitError>().having(
              (e) => e.message.contains('fixture-leak'), 'sensitive', false)));
    }
    for (final url in [
      source,
      Uri.directory(source).toString(),
      ' https://code.example/one.git ',
      'ssh://git@code.example:2222/team/one.git',
      'git@code.example:team/one.git'
    ]) {
      expect(validateRemoteUrl(url), isNull);
    }
    expect(config.readAsBytesSync(), before);
    expect(output.rows.length, rows);
    expect(writes, isEmpty);
  });

  test(
      'credentials in existing remote configuration never reach a picker or report',
      () async {
    config.writeAsStringSync('''
[remote "team.legacy"]
    url = https://fixture-leak:fixture-leak@code.example/repo.git
    pushurl = https://code.example/repo.git?token=fixture-leak
[remote "other"]
    url = ssh://fixture-leak@code.example:2222/team/repo
    pushurl = git@code.example:team/repo
''', mode: FileMode.append);
    final catalog = await client.remotes();
    final fields = [
      for (final e in catalog.entries) ...[e.name, e.fetchUrl, e.pushUrl]
    ];
    expect(fields.any((s) => s.contains('fixture-leak')), isFalse);
    expect(catalog.entries.first.fetchUrl, '[已隐藏]');
    expect(catalog.entries.first.pushUrl, '[已隐藏]');
    expect(catalog.entries.last.fetchUrl, 'ssh://code.example:2222/team/repo');
    expect(catalog.entries.last.pushUrl, 'git@code.example:team/repo');
    await client.removeRemote(catalog, catalog.entries.first, current: current);
    expect((await client.remotes()).entries.single.name, 'other');
    expect(output.exportDiagnostics().contains('fixture-leak'), isFalse);
    expect(output.rows.every((row) => row.stdout == null), isTrue);
  });

  test(
      'a failed first fetch leaves the added remote and reports partial success',
      () async {
    final empty = Directory(p.join(folder, 'fixture-leak'))..createSync();
    await expectLater(
        client.addRemote(await client.remotes(), 'empty', empty.path,
            current: current),
        throwsA(isA<GitError>()
            .having(
                (e) => e.message.contains('fixture-leak'), 'sensitive', false)
            .having((e) => e.message, 'message', contains('远端已添加，但首次获取失败'))));
    expect(output.rows.last.command, 'fetch');
    expect(output.rows.last.state, '失败');
    expect(writes, [root]);
    expect((await client.remotes()).entries.single.name, 'empty');
    expect(git(['config', '--get', 'remote.empty.url']), empty.path);
    expect(tracking('empty'), isNull);
    expect(output.exportDiagnostics().contains('fixture-leak'), isFalse);
  });

  test(
      'only read commands can be cancelled and no remote operation previews stdout',
      () {
    void check(List<String> args, {required bool read}) {
      final op = output.begin(root, args)!;
      op.started(() {});
      expect(op.cancellable, read);
      expect(op.logStdout, isFalse);
      op.complete(0, stdoutPreview: '[24 bytes]');
    }

    check(['remote'], read: true);
    check([
      'config',
      '--local',
      '--null',
      '--get-regexp',
      r'^remote\..*\.(url|pushurl)$'
    ], read: true);
    expect(writes, isEmpty);
    check(['remote', 'add', '--', 'origin', 'fixture-leak'], read: false);
    check(['fetch', '--no-recurse-submodules', '--', 'origin', 'fixture-leak'],
        read: false);
    check(['remote', 'remove', '--', 'origin'], read: false);
    expect(writes, [root, root, root]);
    expect(output.rows.every((row) => row.stdout == null), isTrue);
    expect(output.exportDiagnostics().contains('fixture-leak'), isFalse);
  });
}
