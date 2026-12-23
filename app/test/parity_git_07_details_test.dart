import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/snapshot_compare_preview.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_graph_pane.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  test(
      'root, merge parents, historical rename and delete, binary and missing objects',
      () async {
    final tmp = Directory.systemTemp.createTempSync('alula-details-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final root = Directory(p.join(tmp.path, 'left'))..createSync();
    String git(List<String> args) {
      final result = Process.runSync('git', args,
          workingDirectory: root.path,
          stdoutEncoding: utf8,
          environment: {
            'GIT_AUTHOR_DATE': '2026-01-02T03:04:05Z',
            'GIT_COMMITTER_DATE': '2026-01-02T04:00:05Z'
          });
      expect(result.exitCode, 0, reason: '$args ${result.stderr}');
      return (result.stdout as String).trim();
    }

    File file(String name) => File(p.join(root.path, name));
    String add(String message) {
      git(['add', '-A']);
      git(['commit', '-qm', message]);
      return git(['rev-parse', 'HEAD']);
    }

    GitCommitDetails owner(String path) => GitCommitDetails(GitCli(
        root: path,
        runner: (exe, args, {workingDirectory}) => Process.run(exe, args,
            workingDirectory: workingDirectory,
            stdoutEncoding:
                args.first == 'cat-file' && args[1] == 'blob' ? null : utf8,
            stderrEncoding: utf8)));
    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'SCM Fixture']);
    git(['config', 'user.email', 'fixture@example.invalid']);
    git(['config', 'commit.gpgsign', 'false']);
    git(['config', 'core.autocrlf', 'false']);
    const body = '中文 👩‍💻 e\u0301\r\nsecond\r\n';
    const old = 'old name.txt', renamed = '中文 😀.txt';
    file(old).writeAsStringSync('\ufeff$body');
    file('remove.txt').writeAsStringSync('removed\n');
    file('keep.txt').writeAsStringSync('stable\n');
    final first = add('root\n\ninitial body');
    git(['mv', old, renamed]);
    git(['rm', '-q', 'remove.txt']);
    file('added.txt').writeAsStringSync('created\n');
    file('keep.txt').writeAsStringSync('stable\nlater\n');
    const message = 'rename 😀\n\nfull message\n\nbody line 2';
    final ordinary = add(message);
    git(['switch', '-qc', 'side']);
    file('side.txt').writeAsStringSync('side\n');
    final side = add('side');
    git(['switch', '-q', 'main']);
    file('main.txt').writeAsStringSync('main\n');
    final main = add('main');
    git(['merge', '-q', '--no-ff', '-m', 'merge side\n\nmerge body', 'side']);
    final merge = git(['rev-parse', 'HEAD']);
    git(['rm', '-q', renamed]);
    git(['mv', 'added.txt', 'now.txt']);
    file('binary').writeAsBytesSync([0, 1, 2]);
    final last = add('later changes');
    file('keep.txt').writeAsStringSync('disk stays dirty\n');
    final status = git(['status', '--porcelain']);
    final tree = git(['write-tree']);
    final details = owner(root.path);
    addTearDown(details.close);
    final rootInfo = await details.read(first);
    expect(rootInfo.parents, isEmpty);
    final rootChanges = await details.changes(rootInfo);
    expect(rootChanges.files.map((f) => f.kind), ['A', 'A', 'A']);
    expect(rootChanges.added, 4);
    final info = await details.read(ordinary);
    expect(info.id, ordinary);
    expect(info.message, message);
    expect(info.author, 'SCM Fixture');
    expect(info.email, 'fixture@example.invalid');
    expect(info.timestamp.millisecondsSinceEpoch, 1767323045000);
    expect(info.parents, [first]);
    final changes = await details.changes(info);
    expect(changes.files.map((f) => f.kind).toSet(), {'A', 'M', 'D', 'R'});
    expect(changes.added, 2);
    expect(changes.removed, 1);
    Future<GitCommitSnapshot> open(String kind) => details.snapshot(
        changes, changes.files.singleWhere((f) => f.kind == kind));
    expect(await open('A'), (left: null, right: 'created\n'));
    expect(await open('D'), (left: 'removed\n', right: null));
    expect(await open('M'), (left: 'stable\n', right: 'stable\nlater\n'));
    expect(await open('R'), (left: body, right: body));
    final moved = changes.files.singleWhere((f) => f.kind == 'R');
    expect(moved.before!.path, old);
    expect(moved.after!.path, renamed);
    final merged = await details.read(merge);
    expect(merged.parents, [main, side]);
    expect((await details.changes(merged)).files.single.path, 'side.txt');
    expect((await details.changes(merged, parent: side)).files.single.path,
        'main.txt');
    await expectLater(
        details.changes(merged, parent: first), throwsA(isA<GitError>()));
    await expectLater(open('R'), throwsA(isA<GitError>()));
    final binary = await details.changes(await details.read(last));
    await expectLater(
        details.snapshot(
            binary, binary.files.singleWhere((f) => f.path == 'binary')),
        throwsA(isA<GitError>()));
    await expectLater(details.read('f' * 40), throwsA(isA<GitError>()));
    await expectLater(details.read('HEAD~1'), throwsA(isA<GitError>()));
    expect(git(['rev-parse', 'HEAD']), last);
    expect(git(['write-tree']), tree);
    expect(git(['status', '--porcelain']), status);
    expect(file('keep.txt').readAsStringSync(), 'disk stays dirty\n');
    final shallow = p.join(tmp.path, 'shallow');
    git(['clone', '--no-local', '--depth=1', '-q', root.path, shallow]);
    final sparse = owner(shallow);
    addTearDown(sparse.close);
    final boundary = await sparse.read(last);
    expect(boundary.parents, [merge]);
    await expectLater(sparse.changes(boundary), throwsA(isA<GitError>()));
  }, timeout: const Timeout(Duration(minutes: 2)));

  final head = 'a' * 40, first = 'b' * 40, second = 'c' * 40;
  const message = 'subject 😀\n\nfull body';
  late GlobalKey<GitGraphPaneState> key;
  late GitCli repo;
  late List<String> copied;
  Completer<void>? pending;
  bool missing = false;
  setUp(() {
    key = GlobalKey<GitGraphPaneState>();
    pending = null;
    missing = false;
    copied = [];
    repo = GitCli(
        root: 'left',
        runner: (exe, args, {workingDirectory}) async {
          ProcessResult ok(Object value) => ProcessResult(1, 0, value, '');
          switch (args.first) {
            case 'symbolic-ref':
              return ok('refs/heads/main');
            case 'rev-parse':
              return ok(head);
            case 'log':
              if (args.contains('-1')) {
                if (missing) return ProcessResult(1, 128, '', 'bad object');
                return ok([
                  head,
                  '$first $second',
                  'SCM Fixture',
                  'fixture@example.invalid',
                  '1767323045',
                  '$message\n',
                  ''
                ].join('\x00'));
              }
              return ok([
                head,
                '$first $second',
                'SCM Fixture',
                '1767323045',
                'refs/heads/main',
                message,
                ''
              ].join('\x00'));
            case 'diff':
              if (pending != null) await pending!.future;
              if (args.contains(second)) {
                return ok([
                  ':000000 100644 ${'0' * 40} $head A',
                  'new.txt',
                  '1\t0\tnew.txt',
                  ''
                ].join('\x00'));
              }
              return ok([
                ':100644 100644 $first $head M',
                'keep.txt',
                '1\t1\tkeep.txt',
                ''
              ].join('\x00'));
            case 'cat-file':
              if (args[1] == '-s') return ok('4');
              return ok(
                  utf8.encode(args.last.startsWith(first) ? 'old\n' : 'new\n'));
            default:
              throw StateError('$args');
          }
        });
  });
  Finder by(String name) => find.byKey(ValueKey(name));
  Future<void> pump(WidgetTester tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add(call.arguments['text'] as String);
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData(extensions: [WorkbenchColors.forTheme('Dark Modern')]),
        home: Material(
            child: GitGraphPane(
                key: key,
                repository: repo,
                head: head,
                branch: 'main',
                colors: const {},
                changes: const SizedBox.shrink()))));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String name) async {
    await t.tap(by(name));
    await t.pumpAndSettle();
  }

  testWidgets(
      'graph click, complete clipboard values, read-only diff and second parent snapshot',
      (t) async {
    await pump(t);
    await tap(t, 'git-graph-$head');
    expect(find.text(message), findsOneWidget);
    await tap(t, 'git-details-copy-id');
    await tap(t, 'git-details-copy-message');
    expect(copied, [head, message]);
    await tap(t, 'git-details-file-keep.txt');
    final diff =
        t.widget<SnapshotComparePreview>(find.byType(SnapshotComparePreview));
    expect(diff.diff.originalText, 'old\n');
    expect(diff.diff.modifiedText, 'new\n');
    expect(diff.modifiedEditorBuilder, isNull);
    expect(diff.onStageSelection, isNull);
    await tap(t, 'git-details-diff-close');
    await tap(t, 'git-details-parent');
    await t.tap(find.text('父提交 2 · ccccccc'));
    await t.pumpAndSettle();
    expect(by('git-details-file-keep.txt'), findsNothing);
    await tap(t, 'git-details-file-new.txt');
    expect(t.widget<SelectableText>(by('git-details-text')).data, 'new\n');
    await tap(t, 'git-details-back');
    await tap(t, 'git-details-close');
    expect(FocusManager.instance.primaryFocus?.debugLabel,
        'workbench.scm.history');
  });
  testWidgets('secondary menu, stale target, keyboard and missing objects',
      (t) async {
    await pump(t);
    await t.tap(by('git-graph-$head'), buttons: kSecondaryMouseButton);
    await t.pumpAndSettle();
    await t.tap(find.text('复制提交消息'));
    await t.pumpAndSettle();
    expect(copied, [message]);
    await key.currentState!
        .commitAction('git.copyCommitId', {'root': 'other', 'id': head});
    await t.pumpAndSettle();
    expect(copied, [message]);
    expect(by('git-graph-notice'), findsOneWidget);
    missing = true;
    key.currentState!.focusGraph();
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(by('git-details-error'), findsOneWidget);
    expect(by('git-details-file-keep.txt'), findsNothing);
  });
  testWidgets(
      'refresh retires an in-flight comparison and rejects its late answer',
      (t) async {
    await pump(t);
    pending = Completer<void>();
    await t.tap(by('git-graph-$head'));
    await t.pump(const Duration(milliseconds: 350));
    await t.pump(const Duration(milliseconds: 350));
    key.currentState!.refresh();
    pending!.complete();
    await t.pumpAndSettle();
    expect(by('git-details-error'), findsOneWidget);
    expect(by('git-details-file-keep.txt'), findsNothing);
    expect(by('git-details-copy-id'), findsNothing);
  });
}
