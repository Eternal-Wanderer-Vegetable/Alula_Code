import 'dart:async';
import 'dart:io';

import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_graph_layout.dart';
import 'package:alula_app/git/git_graph_pane.dart';
import 'package:alula_app/workbench/product_icon_theme.dart';
import 'package:alula_app/workbench/workbench_color_customizations.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  String id(int n) => n.toRadixString(16).padLeft(40, '0');
  const main = 'refs/heads/main';
  GitGraphCommit commit(int n, List<int> parents) => (
        id: id(n),
        parents: parents.map(id).toList(),
        author: 'SCM Fixture',
        timestamp: 1767323045000,
        subject: 'row $n 😀',
        refs: n == 20
            ? [main]
            : n == 13
                ? [
                    'refs/heads/side',
                    'refs/remotes/origin/side',
                    'refs/tags/side-tag'
                  ]
                : <String>[]
      );
  final rows = [
    for (var i = 20; i > 14; i--) commit(i, [i - 1]),
    commit(14, [11, 13]),
    commit(13, [12]),
    commit(12, [9]),
    commit(11, [10]),
    commit(10, [9]),
    for (var i = 9; i > 1; i--) commit(i, [i - 1]),
    commit(1, []),
  ];

  test('ordered lanes join the common base and keep colors across pages', () {
    final layout = GitGraphLayout(
        {'scmGraph.historyItemRefColor': 0xff001122}, main, id(20));
    final graph = rows.map(layout.add).toList();
    for (var i = 1; i < graph.length; i++) {
      expect(graph[i].input, same(graph[i - 1].output));
    }
    expect(graph.first.current, isTrue);
    expect(graph.first.color, const Color(0xff001122));
    expect(graph[6].output.map((e) => e.id), [id(11), id(13)]);
    expect(graph[7].column, 1);
    expect(graph[7].width, 33);
    expect(graph[7].color, const Color(0xffffb000));
    expect(graph[11].input.map((e) => e.id), [id(9), id(9)]);
    expect(graph[11].output.single.id, id(8));
    expect(graph[12].width, 22);
    expect(graph.last.output, isEmpty);
    final detached = GitGraphLayout({}, null, id(20)).add(rows.first);
    expect(detached.current, isTrue);
    expect(detached.color, const Color(0xffffb000));
  });

  late GitCli repo;
  late GlobalKey<GitGraphPaneState> pane;
  late List<int> skips;
  var fail = false, detached = false;
  var hover = 0;
  Completer<void>? delay;
  setUp(() {
    skips = [];
    fail = detached = false;
    delay = null;
    hover = 0;
    pane = GlobalKey<GitGraphPaneState>();
    repo = GitCli(
        root: 'left',
        runner: (exe, args, {workingDirectory}) async {
          ProcessResult ok(String out) => ProcessResult(1, 0, out, '');
          switch (args.first) {
            case 'symbolic-ref':
              return detached ? ProcessResult(1, 1, '', '') : ok('$main\n');
            case 'rev-parse':
              return ok(id(20));
            case 'log':
              if (args.contains('--shortstat')) {
                hover++;
                return ok(
                    'row 13 😀\n\nbody side 2\x00\n 1 file changed, 1 insertion(+)');
              }
              final skip = int.parse(args
                  .firstWhere((a) => a.startsWith('--skip='))
                  .split('=')
                  .last);
              skips.add(skip);
              if (delay != null) await delay!.future;
              if (fail) return ProcessResult(1, 128, '', '');
              return ok(rows
                  .skip(skip)
                  .take(4)
                  .map((c) => [
                        c.id,
                        c.parents.join(' '),
                        c.author,
                        '1767323045',
                        c.refs
                            .map((r) =>
                                r.startsWith('refs/tags/') ? 'tag: $r' : r)
                            .join(', '),
                        c.subject,
                        ''
                      ].join('\x00'))
                  .join());
            default:
              throw StateError('unexpected command');
          }
        });
  });

  Finder key(String k) => find.byKey(ValueKey(k));
  Finder item(int n) => key('git-graph-${id(n)}');
  Future<void> pump(WidgetTester tester,
      {bool auto = true,
      bool badges = true,
      String theme = 'Dark Modern',
      bool empty = false,
      double width = 167,
      double height = 500}) async {
    final palette = WorkbenchColors.forTheme(theme);
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData(extensions: [palette]),
        home: Material(
            child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                    width: width,
                    height: height,
                    child: GitGraphPane(
                        key: pane,
                        repository: repo,
                        head: empty ? null : id(20),
                        branch: detached ? 'HEAD' : 'main',
                        pageSize: 3,
                        pageOnScroll: auto,
                        allBadges: badges,
                        colors: resolveGitDecorationColors(theme, {}),
                        changes: const Text('Changes')))))));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'keyboard focus, selection and lane positions survive scroll, hover, theme and badge changes',
      (tester) async {
    await pump(tester);
    expect(skips, [0, 3, 6]);
    expect(tester.getSize(item(20)).height, 22);
    expect(find.text('main'), findsOneWidget);
    final icons =
        find.descendant(of: item(13), matching: find.byType(ProductIcon));
    expect(tester.widgetList<ProductIcon>(icons).map((i) => i.id),
        ['git-branch', 'cloud', 'tag']);
    pane.currentState!.focusGraph();
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    Semantics semantics(int n) => tester.widget<Semantics>(
        find.descendant(of: item(n), matching: find.byType(Semantics)).first);
    expect(semantics(16).properties.selected, isTrue);
    expect(semantics(16).properties.focused, isTrue);
    for (var i = 0; i < 6; i++) {
      await tester.drag(key('git-graph-list'), const Offset(0, -120));
      await tester.pumpAndSettle();
    }
    expect(skips, [0, 3, 6, 9, 12, 15, 18]);
    expect(item(1).hitTestable(), findsOneWidget);
    await tester.drag(key('git-graph-list'), const Offset(0, 500));
    await tester.pumpAndSettle();
    expect(semantics(16).properties.selected, isTrue);
    expect(semantics(16).properties.focused, isTrue);
    for (final theme in ['Light Modern', 'Default High Contrast']) {
      await pump(tester, theme: theme, width: 298, height: 600);
      expect(semantics(16).properties.selected, isTrue);
      expect(skips, hasLength(7));
    }
    expect(hover, 0);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(item(13)));
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpAndSettle();
    expect(hover, 1);
    expect(find.textContaining('body side 2'), findsOneWidget);
    expect(semantics(16).properties.selected, isTrue);
    await mouse.removePointer();
    await tester.pumpAndSettle();
    await pump(tester, badges: false, width: 298, height: 600);
    expect(icons, findsNothing);
    detached = true;
    await pump(tester, badges: false);
    expect(find.text('main'), findsNothing);
    expect(item(20), findsOneWidget);
  });

  testWidgets('empty, retry, manual page and collapse do not leave stale rows',
      (tester) async {
    await pump(tester, auto: false, empty: true);
    expect(key('git-graph-empty'), findsOneWidget);
    expect(skips, isEmpty);
    fail = true;
    await tester.tap(key('git-graph-refresh'));
    await tester.pumpAndSettle();
    expect(find.text('加载失败，重试'), findsOneWidget);
    fail = false;
    await tester.tap(key('git-graph-more'));
    await tester.pumpAndSettle();
    expect(skips, [0, 0]);
    expect(item(17), findsNothing);
    await tester.tap(key('git-graph-more'));
    await tester.pumpAndSettle();
    expect(skips, [0, 0, 3]);
    expect(item(17), findsOneWidget);
    await tester.tap(key('git-graph-header'));
    await tester.pumpAndSettle();
    expect(item(17), findsNothing);
    pane.currentState!.focusGraph();
    await tester.pumpAndSettle();
    expect(item(20), findsOneWidget);
    expect(item(17), findsNothing);
  });

  testWidgets('a late prior root cannot replace an empty repository',
      (tester) async {
    delay = Completer<void>();
    await pump(tester);
    expect(key('git-graph-loading'), findsOneWidget);
    repo = GitCli(root: 'right', runner: processRunnerUtf8);
    await pump(tester, empty: true);
    delay!.complete();
    await tester.pumpAndSettle();
    expect(key('git-graph-empty'), findsOneWidget);
    expect(item(20), findsNothing);
  });
}
