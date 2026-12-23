import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_graph_pane.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  const local = 'refs/heads/main',
      upstream = 'refs/remotes/origin/feature',
      baseRef = 'refs/remotes/origin/main';
  test(
      'divergent graph, two endpoints, common ancestor, moved and deleted refs never read the working tree',
      () async {
    final tmp = Directory.systemTemp.createTempSync('alula-compare-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final root = Directory(p.join(tmp.path, 'repo'))..createSync();
    String git(List<String> args) {
      final result = Process.runSync('git', args,
          workingDirectory: root.path, stdoutEncoding: utf8);
      expect(result.exitCode, 0, reason: '$args ${result.stderr}');
      return (result.stdout as String).trim();
    }

    File file(String name) => File(p.join(root.path, name));
    String add(String subject) {
      git(['add', '-A']);
      git(['commit', '-qm', subject]);
      return git(['rev-parse', 'HEAD']);
    }

    git(['init', '-q', '-b', 'main']);
    for (final e in {
      'user.name': 'SCM Fixture',
      'user.email': 'fixture@example.invalid',
      'commit.gpgsign': 'false',
      'tag.gpgsign': 'false',
      'core.autocrlf': 'false'
    }.entries) {
      git(['config', e.key, e.value]);
    }
    file('shared.txt').writeAsStringSync('base\n');
    final base = add('base');
    git(['tag', 'v1']);
    git(['switch', '-qc', 'feature']);
    file('shared.txt').writeAsStringSync('feature\n');
    file('中文 😀.txt').writeAsStringSync('\ufefffeature\r\n');
    final head = add('feature');
    git(['switch', '-q', 'main']);
    file('shared.txt').writeAsStringSync('main\n');
    file('main.txt').writeAsStringSync('main\n');
    final main = add('main');
    git(['switch', '-qc', 'tracking', base]);
    file('side.txt').writeAsStringSync('from remote\n');
    final tracking = add('upstream');
    git(['switch', '--orphan', 'unrelated']);
    file('unrelated').writeAsStringSync('orphan\n');
    add('orphan');
    git(['switch', '-q', 'feature']);
    git(['remote', 'add', 'origin', p.join(tmp.path, 'unused.git')]);
    git(['update-ref', upstream, tracking]);
    git(['update-ref', baseRef, main]);
    file('shared.txt').writeAsStringSync('do not read or save\n');
    final tree = git(['write-tree']);
    final status = git(['status', '--porcelain']);
    var move = false;
    final details = GitCommitDetails(GitCli(
        root: root.path,
        runner: (exe, args, {workingDirectory}) async {
          final result = await Process.run(exe, args,
              workingDirectory: workingDirectory,
              stdoutEncoding:
                  args.first == 'cat-file' && args[1] == 'blob' ? null : utf8,
              stderrEncoding: utf8);
          if (move && args.first == 'diff') git(['update-ref', upstream, main]);
          return result;
        }));
    addTearDown(details.close);
    final info = await details.read(head);
    final descriptions =
        await details.referenceDescriptions(await details.comparisonRefs());
    expect(descriptions[main], contains('SCM Fixture · main'));
    Matcher error(String text) =>
        isA<GitError>().having((e) => e.message, 'message', contains(text));
    await expectLater(
        details.compare(info, GitCompareAction.remote), throwsA(error('没有跟踪')));
    await expectLater(
        details.compare(info, GitCompareAction.base), throwsA(error('没有独立')));
    git(['branch', '--set-upstream-to=origin/feature', 'feature']);
    git(['remote', 'set-head', 'origin', 'main']);
    final defaultBase = await details.compare(info, GitCompareAction.base);
    expect(defaultBase.left, main);
    git(['config', 'branch.feature.vscode-merge-base', 'origin/feature']);
    await expectLater(
        details.compare(info, GitCompareAction.base), throwsA(error('没有独立')));
    git(['config', 'branch.feature.vscode-merge-base', 'origin/deleted']);
    await expectLater(
        details.compare(info, GitCompareAction.base), throwsA(error('已删除')));
    git(['config', 'branch.feature.vscode-merge-base', 'origin/main']);
    final remote = await details.compare(info, GitCompareAction.remote);
    expect(remote.left, tracking);
    expect(remote.right, head);
    expect(remote.ancestor, base);
    expect(
        remote.changes.files.map((f) => f.path), ['shared.txt', '中文 😀.txt']);
    final configured = await details.compare(info, GitCompareAction.base);
    expect(configured.left, main);
    expect(configured.ancestor, base);
    await expectLater(
        details.snapshot(remote.changes, remote.changes.files.first),
        throwsA(error('失效')));
    final graph = await details.compare(info, GitCompareAction.ref,
        ref: local, expected: main);
    expect(graph.left, main);
    expect(graph.changes.files.map((f) => f.path), ['shared.txt', '中文 😀.txt']);
    expect(await details.snapshot(graph.changes, graph.changes.files.first),
        (left: 'main\n', right: 'feature\n'));
    final direct = await details.compare(info, GitCompareAction.ref,
        ref: local, mode: GitCompareMode.endpoints);
    expect(direct.left, main);
    expect(direct.changes.files.map((f) => f.path),
        ['main.txt', 'shared.txt', '中文 😀.txt']);
    expect(await details.snapshot(direct.changes, direct.changes.files.first),
        (left: 'main\n', right: null));
    final fork = await details.compare(info, GitCompareAction.ref,
        ref: local, mode: GitCompareMode.ancestor);
    expect(fork.left, base);
    expect(fork.right, head);
    expect(await details.snapshot(fork.changes, fork.changes.files.first),
        (left: 'base\n', right: 'feature\n'));
    final tag =
        await details.compare(info, GitCompareAction.ref, ref: 'refs/tags/v1');
    expect(tag.left, base);
    final other = await details.read(main);
    final reverse = await details.compare(other, GitCompareAction.ref,
        ref: 'refs/heads/feature');
    expect(reverse.left, head);
    expect(reverse.right, main);
    expect(
        reverse.changes.files.map((f) => f.path), ['main.txt', 'shared.txt']);
    await expectLater(details.compare(info, GitCompareAction.ref, ref: local),
        throwsA(error('失效')));
    final selected = await details.read(head);
    final same = await details.compare(selected, GitCompareAction.ref,
        ref: 'refs/heads/feature');
    expect(same.changes.files, isEmpty);
    await expectLater(
        details.compare(selected, GitCompareAction.ref,
            ref: 'refs/heads/unrelated'),
        throwsA(error('共同祖先')));
    await expectLater(
        details.compare(selected, GitCompareAction.ref,
            ref: local, expected: base),
        throwsA(error('已移动')));
    move = true;
    await expectLater(details.compare(selected, GitCompareAction.remote),
        throwsA(error('已变化')));
    move = false;
    git(['update-ref', '-d', upstream]);
    await expectLater(details.compare(selected, GitCompareAction.remote),
        throwsA(error('已删除')));
    expect(git(['write-tree']), tree);
    expect(git(['status', '--porcelain']), status);
    expect(file('shared.txt').readAsStringSync(), 'do not read or save\n');
  }, timeout: const Timeout(Duration(minutes: 3)));

  late GlobalKey<GitGraphPaneState> pane;
  late List<List<String>> diffs;
  final head = 'a' * 40, left = 'b' * 40, ancestor = 'c' * 40;
  var noTracking = false;
  Completer<void>? pending;
  Finder key(String name) => find.byKey(ValueKey(name));
  Future<void> tap(WidgetTester t, String name) async {
    await t.tap(key(name));
    await t.pumpAndSettle();
  }

  Future<void> pump(WidgetTester t) async {
    pane = GlobalKey<GitGraphPaneState>();
    diffs = [];
    noTracking = false;
    pending = null;
    final repo = GitCli(
        root: 'left',
        runner: (exe, args, {workingDirectory}) async {
          ProcessResult ok(String text) => ProcessResult(1, 0, text, '');
          switch (args.first) {
            case 'rev-parse':
              return ok(head);
            case 'symbolic-ref':
              return ok('refs/heads/feature');
            case 'for-each-ref':
              return ok(['refs/heads/feature', local, upstream, baseRef]
                  .map((name) => [
                        name,
                        name.endsWith('/feature') && name != upstream
                            ? head
                            : left,
                        'commit',
                        '',
                        '',
                        name == 'refs/heads/feature' && !noTracking
                            ? upstream
                            : '',
                        ''
                      ].join('\x00'))
                  .join('\n'));
            case 'config':
              return ok('origin/main');
            case 'log':
              if (args.contains('-1')) {
                return ok([
                  head,
                  ancestor,
                  'Fixture',
                  'fixture@example.invalid',
                  '1767323045',
                  'feature\n',
                  ''
                ].join('\x00'));
              }
              return ok([
                head,
                ancestor,
                'Fixture',
                '1767323045',
                'refs/heads/feature',
                'feature',
                ''
              ].join('\x00'));
            case 'merge-base':
              return ok(ancestor);
            case 'diff':
              diffs.add(args);
              if (pending != null) await pending!.future;
              return ok([
                ':100644 100644 $left $head M',
                'shared.txt',
                '1\t1\tshared.txt',
                ''
              ].join('\x00'));
            default:
              throw StateError('$args');
          }
        });
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(extensions: [WorkbenchColors.forTheme('Dark Modern')]),
        home: Material(
            child: GitGraphPane(
                key: pane,
                repository: repo,
                head: head,
                branch: 'feature',
                colors: const {},
                showReferenceDetails: false,
                changes: const SizedBox.shrink()))));
    await t.pumpAndSettle();
  }

  testWidgets(
      'graph menu picker cancel, confirmation, endpoint switch and ancestor switch',
      (t) async {
    await pump(t);
    await t.tap(key('git-graph-$head'), buttons: kSecondaryMouseButton);
    await t.pumpAndSettle();
    await t.tap(find.text('与引用比较…'));
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(diffs, isEmpty);
    expect(key('git-details'), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel,
        'workbench.scm.history');
    unawaited(pane.currentState!.commitAction('git.graph.compareRef', head));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'main');
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(diffs.single, containsAllInOrder([ancestor, head, '--']));
    expect(
        t.widget<SelectableText>(key('git-compare-left')).data, contains(left));
    await tap(t, 'git-compare-endpoints');
    expect(diffs.last, containsAllInOrder([left, head, '--']));
    await tap(t, 'git-compare-ancestor');
    expect(t.widget<SelectableText>(key('git-compare-left')).data,
        contains(ancestor));
    await tap(t, 'git-details-close');
  });

  testWidgets(
      'untracked branch and late results never expose an unrelated file',
      (t) async {
    await pump(t);
    noTracking = true;
    unawaited(
        pane.currentState!.commitAction('git.graph.compareWithRemote', head));
    await t.pumpAndSettle();
    expect(find.textContaining('没有跟踪分支'), findsOneWidget);
    expect(diffs, isEmpty);
    await tap(t, 'git-details-close');
    noTracking = false;
    pending = Completer<void>();
    unawaited(pane.currentState!
        .commitAction('git.graph.compareWithMergeBase', head));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(diffs, hasLength(1));
    pane.currentState!.refresh();
    pending!.complete();
    await t.pumpAndSettle();
    expect(key('git-details-file-shared.txt'), findsNothing);
    expect(find.textContaining('提交选择已失效'), findsOneWidget);
  });
}
