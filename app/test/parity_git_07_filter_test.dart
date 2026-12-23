import 'dart:async';
import 'dart:io';

import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_graph_filters.dart';
import 'package:alula_app/git/git_graph_layout.dart';
import 'package:alula_app/git/git_graph_pane.dart';
import 'package:alula_app/git/git_repository_selection.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  const main = 'refs/heads/main';
  const side = 'refs/heads/side';
  const remote = 'refs/remotes/origin/side';
  const tag = 'refs/tags/base-1';
  const all = GitGraphFilters.all;

  test('real refs, peeled tags, tracking and changes between pages', () async {
    final root = Directory.systemTemp.createTempSync('alula-filter-');
    final history = GitGraphHistory();
    addTearDown(() {
      history.close();
      root.deleteSync(recursive: true);
    });
    String git(List<String> args) {
      final result = Process.runSync('git', args, workingDirectory: root.path);
      expect(result.exitCode, 0, reason: '$args ${result.stderr}');
      return (result.stdout as String).trim();
    }

    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.name', 'SCM Fixture']);
    git(['config', 'user.email', 'fixture@example.invalid']);
    git(['config', 'commit.gpgsign', 'false']);
    git(['config', 'tag.gpgsign', 'false']);
    final repo = GitCli(root: root.path, runner: processRunnerUtf8);
    history.open(repo, filter: const [all]);
    expect((await history.next())!.rows, isEmpty);
    void add(String name) => git(['commit', '--allow-empty', '-qm', name]);
    add('root');
    add('base');
    git(['tag', 'base-1']);
    git(['switch', '-qc', 'side']);
    add('one');
    add('two');
    git(['tag', '-a', 'annotated', '-m', 'tag']);
    git(['update-ref', remote, 'HEAD']);
    git(['switch', '-q', 'main']);
    add('tip');
    final head = git(['rev-parse', 'HEAD']);
    history.open(repo);
    final catalog = await history.references();
    expect(catalog.map((r) => r.id),
        [main, side, remote, 'refs/tags/annotated', tag]);
    expect(catalog[3].tip, git(['rev-parse', side]));
    Future<List<String>> subjects(List<String> refs) async {
      history.open(repo, filter: refs, pageSize: 2);
      final out = <String>[];
      do {
        final page = (await history.next())!;
        expect(page.skip, out.length);
        expect(page.head, head);
        expect(page.rows.length, lessThanOrEqualTo(2));
        out.addAll(page.rows.map((row) => row.subject));
      } while (history.page!.hasMore);
      return out;
    }

    expect(await subjects([]), ['tip', 'base', 'root']);
    for (final id in [side, remote, 'refs/tags/annotated']) {
      expect(await subjects([id]), ['two', 'one', 'base', 'root']);
      expect(history.page!.names, [id]);
    }
    expect(await subjects([tag]), ['base', 'root']);
    final union = await subjects([main, remote, tag]);
    expect(union.toSet(), {'tip', 'two', 'one', 'base', 'root'});
    expect(union.length, 5);
    expect(await subjects([all]), union);
    git(['branch', '--set-upstream-to=side', 'main']);
    expect(await subjects([]), union);
    expect(history.page!.upstream, side);
    expect(history.page!.fork, git(['rev-parse', tag]));
    git(['branch', '--unset-upstream']);
    history.open(repo, filter: [side, tag], pageSize: 1);
    expect((await history.next())!.rows.single.subject, 'two');
    git(['branch', '-D', 'side']);
    final reduced = (await history.next())!;
    expect(reduced.skip, 0);
    expect(reduced.names, [tag]);
    expect(reduced.rows.single.subject, 'base');
    git(['branch', 'side', remote]);
    expect((await history.next())!.rows.single.subject, 'root');
    git(['tag', '-d', 'base-1']);
    final reset = (await history.next())!;
    expect(reset.skip, 0);
    expect(reset.names, [main]);
    expect(reset.rows.single.id, head);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('physical roots restore only within the same workspace and are bounded',
      () {
    final a = p.absolute('a'), b = p.absolute('b');
    final state = GitRepositorySelection()..bind('ws', [a, b]);
    state.graphFilters.save(a, [side, remote]);
    state.graphFilters.save(b, [all]);
    final copy = GitRepositorySelection()
      ..pendingRestore = state.encode()
      ..bind('ws', [a, b]);
    expect(copy.graphFilters.forRoot(a), [side, remote]);
    expect(copy.graphFilters.forRoot(b), [all]);
    copy.bind('ws', [b]);
    expect(copy.graphFilters.forRoot(a), isEmpty);
    copy.bind('other', [b]);
    expect(copy.graphFilters.forRoot(b), isEmpty);
    final bounded = GitGraphFilters(2);
    for (final root in ['a', 'b', 'c']) {
      bounded.save(root, [side]);
    }
    expect(bounded.encode().keys, ['b', 'c']);
    expect(bounded.save('c', List.filled(65, tag)), isFalse);
    expect(bounded.save('b', ['--all']), isFalse);
    expect(bounded.forRoot('b'), [side]);
  });

  String id(int i) => i.toRadixString(16).padLeft(40, '0');
  late Map<String, int> refs;
  late GitCli repo;
  late GlobalKey<GitGraphPaneState> pane;
  late GitGraphFilters filters;
  late List<int> skips;
  Completer<void>? pending;
  var tracked = false;
  setUp(() {
    filters = GitGraphFilters(64);
    pane = GlobalKey<GitGraphPaneState>();
    refs = {main: 3, side: 7, remote: 7, tag: 2};
    skips = [];
    pending = null;
    tracked = false;
    repo = GitCli(
        root: 'left',
        runner: (exe, args, {workingDirectory}) async {
          ProcessResult ok(String value) => ProcessResult(1, 0, value, '');
          switch (args.first) {
            case 'symbolic-ref':
              return ok(main);
            case 'merge-base':
              return ok(id(2));
            case 'for-each-ref':
              return ok(refs.entries
                  .map((e) => [
                        e.key,
                        id(e.value),
                        'commit',
                        '',
                        '',
                        tracked && e.key == main ? remote : '',
                        ''
                      ].join('\x00'))
                  .join('\n'));
            case 'rev-parse':
              return ok(id(3));
            case 'log':
              final skip = int.parse(args
                  .firstWhere((a) => a.startsWith('--skip='))
                  .split('=')
                  .last);
              skips.add(skip);
              final first = args.contains(id(7))
                  ? 7
                  : args.contains(id(3))
                      ? 3
                      : 2;
              if (pending != null) await pending!.future;
              return ok([
                for (var n = first - skip; n > 0 && n > first - skip - 3; n--)
                  [
                    id(n),
                    n == 1 ? '' : id(tracked && n == 4 ? 2 : n - 1),
                    'Fixture',
                    '1767323045',
                    refs.keys.where((k) => refs[k] == n).join(', '),
                    'row $n',
                    ''
                  ].join('\x00')
              ].join());
            default:
              throw StateError('$args');
          }
        });
  });

  Finder key(String k) => find.byKey(ValueKey(k));
  Finder row(int n) => key('git-graph-${id(n)}');
  Future<void> pump(WidgetTester t,
      {GitCli? other, bool incoming = true, bool outgoing = true}) async {
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(extensions: [WorkbenchColors.forTheme('Dark Modern')]),
        home: Material(
            child: GitGraphPane(
                key: pane,
                repository: other ?? repo,
                head: other == null ? id(3) : null,
                branch: 'main',
                colors: const {},
                filters: filters,
                showIncoming: incoming,
                showOutgoing: outgoing,
                pageSize: 2,
                pageOnScroll: false,
                changes: const SizedBox.shrink()))));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String name) async {
    final finder = key(name);
    await t.ensureVisible(finder);
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  Future<void> accept(WidgetTester t, {bool escape = false}) async {
    await t.sendKeyEvent(
        escape ? LogicalKeyboardKey.escape : LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
  }

  bool checked(WidgetTester t, String name) =>
      t.widget<Icon>(key('qi-check-$name')).icon == Icons.check_box;
  GitGraphRow graphRow(WidgetTester t, int n) => t
      .widgetList<CustomPaint>(
          find.descendant(of: row(n), matching: find.byType(CustomPaint)))
      .map((w) => w.painter)
      .whereType<GitGraphPainter>()
      .single
      .row;

  testWidgets(
      'exclusive presets, multi-ref refresh, Escape and focus restoration',
      (t) async {
    await pump(t);
    await tap(t, 'git-graph-filter');
    expect(key('quick-input-check-all'), findsNothing);
    expect(checked(t, '自动'), isTrue);
    await tap(t, 'qi-check-side');
    expect(checked(t, '自动'), isFalse);
    await tap(t, 'qi-check-base-1');
    await accept(t);
    expect(filters.forRoot('left'), [side, tag]);
    expect(graphRow(t, 7).current, isFalse);
    expect(t.widget<InkWell>(key('git-graph-reveal')).onTap, isNull);
    expect(row(3), findsNothing);
    await tap(t, 'git-graph-filter');
    expect(checked(t, 'side'), isTrue);
    await tap(t, 'qi-check-全部');
    expect(checked(t, 'base-1'), isFalse);
    await accept(t, escape: true);
    expect(filters.forRoot('left'), [side, tag]);
    refs.remove(side);
    await tap(t, 'git-graph-refresh');
    expect(filters.forRoot('left'), [tag]);
    expect(row(7), findsNothing);
    expect(row(2), findsOneWidget);
    refs.remove(tag);
    await tap(t, 'git-graph-refresh');
    expect(filters.forRoot('left'), isEmpty);
    expect(graphRow(t, 3).current, isTrue);
    await tap(t, 'git-graph-filter');
    await tap(t, 'qi-check-origin/side');
    await accept(t);
    expect(filters.forRoot('left'), [remote]);
    await tap(t, 'git-graph-filter');
    await tap(t, 'qi-check-自动');
    await accept(t);
    expect(filters.forRoot('left'), isEmpty);
    expect(FocusManager.instance.primaryFocus?.debugLabel,
        'workbench.scm.history');
  });

  testWidgets('reveal pages to HEAD even with automatic paging disabled',
      (t) async {
    filters.save('left', [all]);
    await pump(t);
    expect(skips, [0]);
    expect(graphRow(t, 7).current, isFalse);
    await tap(t, 'git-graph-reveal');
    expect(skips, [0, 2, 4]);
    expect(graphRow(t, 3).current, isTrue);
    final semantics = t.widget<Semantics>(
        find.descendant(of: row(3), matching: find.byType(Semantics)).first);
    expect(semantics.properties.selected, isTrue);
    expect(semantics.properties.focused, isTrue);
  });

  testWidgets(
      'tracking settings add only in-scope markers without consuming a page slot',
      (t) async {
    tracked = true;
    filters.save('left', [all]);
    for (final enabled in [true, false]) {
      skips.clear();
      await pump(t, incoming: enabled, outgoing: enabled);
      await tap(t, 'git-graph-more');
      await tap(t, 'git-graph-more');
      expect(skips, [0, 2, 4]);
      expect(key('git-graph-incoming-changes'),
          enabled ? findsOneWidget : findsNothing);
      expect(key('git-graph-outgoing-changes'),
          enabled ? findsOneWidget : findsNothing);
      expect(row(2), findsOneWidget);
    }
    filters.save('left', [main]);
    await pump(t);
    expect(key('git-graph-outgoing-changes'), findsOneWidget);
    expect(key('git-graph-incoming-changes'), findsNothing);
  });

  testWidgets('cancel, switch, and return reject retired rows and picks',
      (t) async {
    filters.save('left', [side]);
    pending = Completer<void>();
    await pump(t);
    await tap(t, 'git-graph-cancel');
    pending!.complete();
    await t.pumpAndSettle();
    expect(row(7), findsNothing);
    expect(key('git-graph-empty'), findsOneWidget);
    pending = Completer<void>();
    await tap(t, 'git-graph-refresh');
    final blank = GitCli(root: 'right', runner: processRunnerUtf8);
    await pump(t, other: blank);
    pending!.complete();
    await t.pumpAndSettle();
    expect(row(7), findsNothing);
    expect(key('git-graph-empty'), findsOneWidget);
    await pump(t);
    expect(row(7), findsOneWidget);
    await tap(t, 'git-graph-filter');
    await tap(t, 'qi-check-全部');
    await pump(t, other: blank);
    await accept(t);
    expect(filters.forRoot('right'), isEmpty);
    expect(filters.forRoot('left'), [side]);
  });
}
