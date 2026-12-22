import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_cli.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late GitGraphHistory history;
  setUp(() => history = GitGraphHistory());
  tearDown(() => history.close());

  test(
      'equal-date topology, ordered parents, decorations, file history and shallow boundaries',
      () async {
    final tmp = Directory.systemTemp.createTempSync('alula-graph-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final root = Directory(p.join(tmp.path, 'repo'))..createSync();
    final shallow = p.join(tmp.path, 'shallow');
    const date = '2026-01-02T03:04:05Z';
    String git(List<String> args) {
      final result = Process.runSync('git', args,
          workingDirectory: root.path,
          stdoutEncoding: utf8,
          environment: {'GIT_AUTHOR_DATE': date, 'GIT_COMMITTER_DATE': date});
      expect(result.exitCode, 0, reason: '$args ${result.stderr}');
      return (result.stdout as String).trim();
    }

    String tip() => git(['rev-parse', 'HEAD']);
    String add(String name, String subject) {
      File(p.join(root.path, name))
          .writeAsStringSync('$subject\n', mode: FileMode.append);
      git(['add', '--', name]);
      git(['commit', '-qm', subject]);
      return tip();
    }

    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'SCM Fixture']);
    git(['config', 'user.email', 'fixture@example.invalid']);
    git(['config', 'commit.gpgsign', 'false']);
    git(['config', 'tag.gpgsign', 'false']);
    git(['config', 'core.autocrlf', 'false']);
    final repo = GitCli(root: root.path, runner: processRunnerUtf8);
    history.open(repo, pageSize: 2);
    expect((await history.next())!.rows, isEmpty);
    final first = add('a', 'root');
    final base = add('a', 'base');
    git(['switch', '-qc', 'side']);
    final one = add('b', 'one');
    final two = add('b', 'two');
    git(['tag', '-a', 'side-tag', '-m', 'tag']);
    git(['update-ref', 'refs/remotes/origin/side', two]);
    git(['update-ref', 'refs/remotes/origin/HEAD', two]);
    git(['switch', '-q', 'main']);
    final parallel = add('a', 'parallel');
    git(['merge', '-q', '--no-ff', '-m', 'merge side', 'side']);
    final merge = tip();
    git(['switch', '-qc', 'other']);
    final other = add('c', 'other');
    git(['switch', '-q', 'main']);
    final last = add('a', '终点 😀\nsecond line');

    Future<List<GitGraphCommit>> collect(int size) async {
      final rows = <GitGraphCommit>[];
      for (var i = 0; i < 12; i++) {
        final requests = List.generate(32, (_) => history.next());
        expect(requests.every((r) => identical(r, requests.first)), isTrue);
        final page = (await requests.first)!;
        expect(page.skip, rows.length);
        expect(page.rows.length, lessThanOrEqualTo(size));
        expect(history.page, same(page));
        rows.addAll(page.rows);
        if (!page.hasMore) break;
      }
      expect(await history.next(), isNull);
      expect(rows.map((row) => row.id).toSet(), hasLength(rows.length));
      expect(rows.map((row) => row.timestamp).toSet(), {1767323045000});
      return rows;
    }

    final main = await collect(2);
    expect(main.map((row) => row.id),
        [last, merge, two, one, parallel, base, first]);
    expect(main.first.subject, '终点 😀');
    expect(main.first.refs, ['refs/heads/main']);
    expect(main[1].parents, [parallel, two]);
    expect(main[2].refs,
        ['refs/heads/side', 'refs/remotes/origin/side', 'refs/tags/side-tag']);
    expect(main.last.parents, isEmpty);
    expect(main.last.author, 'SCM Fixture');
    final files = await repo.fileLog('b', head: last, skip: 0, limit: 10);
    expect(files.map((c) => c.version.commit), [two, one]);

    history.open(repo,
        pageSize: 2,
        refs: ['refs/heads/main', 'refs/heads/other', 'refs/heads/main']);
    final multi = await collect(2);
    expect(multi.map((row) => row.id),
        git(['rev-list', '--topo-order', last, other]).split('\n'));
    expect(multi, hasLength(8));
    expect(history.page!.tips, [last, other]);
    git(['update-ref', 'refs/heads/other', one, other]);
    final changed = (await history.next())!;
    expect(changed.skip, 0);
    expect(changed.tips, [last, one]);
    git(['branch', '-D', 'other']);
    await expectLater(history.next(), throwsA(isA<GitError>()));
    expect(history.page, isNull);

    git(['clone', '-q', '--no-local', '--depth=2', root.path, shallow]);
    history.open(GitCli(root: shallow, runner: processRunnerUtf8), pageSize: 0);
    final cut = await collect(1);
    expect(cut.map((c) => c.id), [last, merge]);
    expect(cut.last.parents, isEmpty);
    history.open(repo, pageSize: 1);
    await history.next();
    git(['switch', '--detach', last]);
    final detached = (await history.next())!;
    expect(detached.skip, 0);
    expect(detached.branch, isNull);
    git(['update-ref', 'HEAD', merge, last]);
    expect((await history.next())!.rows.first.id, merge);
    history.open(repo, refs: [last], pageSize: 1);
    expect((await history.next())!.rows.first.id, last);
    git(['update-ref', 'HEAD', base, merge]);
    expect((await history.next())!.skip, 1);
  });

  final a = 'a' * 64, b = 'b' * 64;
  String row(String id) => [
        id,
        '',
        '作者',
        '100',
        'refs/heads/topic,1',
        '标题 😀\r\nbody',
        ''
      ].join('\x00');
  GitCli fake(String root, String Function() head,
          Future<String> Function(List<String>) log) =>
      GitCli(
          root: root,
          runner: (exe, args, {workingDirectory}) async {
            expect(workingDirectory, root);
            final output = switch (args.first) {
              'symbolic-ref' => 'refs/heads/main\n',
              'rev-parse' => '${head()}\n',
              'log' => await log(args),
              _ => throw StateError('unexpected command'),
            };
            return ProcessResult(1, 0, output, '');
          });

  test('moving ref during log discards the old page and retries once from zero',
      () async {
    var tip = a;
    final reads = <String>[];
    history.open(
        fake('left', () => tip, (args) async {
          expect(args, containsAll(['--max-count=1001', '--skip=0', tip]));
          reads.add(tip);
          final result = row(tip);
          tip = b;
          return result;
        }),
        pageSize: 2000);
    final page = (await history.next())!;
    expect(reads, [a, b]);
    expect(page.rows.single.id, b);
    expect(page.rows.single.refs, ['refs/heads/topic,1']);
    expect(page.rows.single.subject, '标题 😀');
    tip = a;
    history.open(fake('changing', () => tip, (args) async {
      tip = tip == a ? b : a;
      return row(tip);
    }));
    await expectLater(history.next(), throwsA(isA<GitError>()));
    expect(history.page, isNull);
  });

  test('switch, reopen and close cannot publish or clear another pending read',
      () async {
    final waiting = Completer<void>(), finish = Completer<String>();
    history.open(fake('left', () => a, (_) {
      waiting.complete();
      return finish.future;
    }));
    final obsolete = history.next();
    await waiting.future;
    final other = fake('right', () => b, (_) async => row(b));
    history.open(other);
    expect((await history.next())!.root, 'right');
    final start = Completer<void>(), end = Completer<String>();
    history.open(fake('left', () => b, (_) {
      start.complete();
      return end.future;
    }));
    final pending = history.next();
    await start.future;
    finish.complete(row(a));
    expect(await obsolete, isNull);
    expect(history.next(), same(pending));
    history.close();
    end.completeError(GitError('cancelled'));
    expect(await pending, isNull);
    expect(history.page, isNull);
    expect(await history.next(), isNull);
  });

  test('rejects revision expressions and corrupted pages without advancing',
      () async {
    var reads = 0;
    final repo = fake('left', () => a, (args) async {
      expect(args, containsAll(['--max-count=51', '--skip=0']));
      return ++reads == 1 ? 'truncated' : row(a);
    });
    for (final bad in [
      '--all',
      'refs/heads/a..b',
      'refs/heads/a^',
      'refs/heads/a@{2}',
      'refs/tags/a\x00b'
    ]) {
      expect(() => history.open(repo, refs: [bad]), throwsA(isA<GitError>()));
    }
    expect(() => history.open(repo, refs: List.filled(65, a)),
        throwsA(isA<GitError>()));
    history.open(repo);
    await expectLater(history.next(), throwsA(isA<GitError>()));
    expect(history.page, isNull);
    expect((await history.next())!.rows.single.id, a);
    history.close();
    expect(history.page, isNull);
  });
}
