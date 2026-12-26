import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/snapshot_compare_preview.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:alula_app/workbench/git_timeline.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/local_history_store.dart';
import 'package:alula_app/workbench/local_history_timeline.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/timeline_view.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  mockNativeDragDrop();
  late Directory profile;
  late Directory root;
  late File file;
  late LocalHistoryStore local;
  const name = '中文 😀.txt';
  const base = '👩‍💻 e\u0301\nbase\n';
  const staged = '👩‍💻 e\u0301\nindex\n';
  const working = '👩‍💻 e\u0301\nworktree\n';
  const source = GitTimelineProvider.sourceId;
  String path(String name) => p.join(profile.path, name);
  GitCli cli(String root) => GitCli(root: root);
  String git(List<String> args) {
    final result = Process.runSync(
        'git',
        [
          '-c',
          'user.name=Alice',
          '-c',
          'user.email=a@example.invalid',
          '-c',
          'commit.gpgsign=false',
          '-c',
          'core.autocrlf=false',
          ...args,
        ],
        workingDirectory: root.path,
        stdoutEncoding: utf8,
        environment: {
          'GIT_AUTHOR_DATE': '2025-01-02T00:00:00Z',
          'GIT_COMMITTER_DATE': '2025-02-03T00:00:00Z',
        });
    expect(result.exitCode, 0, reason: result.stderr.toString());
    return result.stdout as String;
  }

  void write(String s) =>
      file.writeAsStringSync('\uFEFF${s.replaceAll('\n', '\r\n')}');
  setUp(() async {
    profile = Directory.systemTemp.createTempSync('alula-timeline-');
    addTearDown(() => deleteWatchedFixture(profile));
    root = Directory(path('repo'))..createSync();
    local = LocalHistoryStore(path('local-history'));
    git(['init', '-q', '-b', 'main']);
    file = File(p.join(root.path, 'old.txt'));
    write(base);
    git(['add', '.']);
    git(['commit', '-qm', 'first']);
    git(['mv', 'old.txt', name]);
    file = File(p.join(root.path, name));
    git(['commit', '-qm', 'rename']);
    expect(
        await local.record(file.path, LocalHistorySettings(const []),
            name: 'saved'),
        isTrue);
    write(staged);
    git(['add', '.']);
    write(working);
  });

  test(
      'first page changes, pinned rename and independent local history survive index refresh',
      () async {
    final repo = cli(root.path);
    final defaults = await GitTimelineProvider(cli)
        .provideTimeline(file.path, cursor: null, limit: 1);
    expect(defaults.items.map((e) => e.id), [
      'index',
      git(['rev-parse', 'HEAD']).trim()
    ]);
    expect(defaults.items.last.description, 'Alice');
    expect(defaults.items.last.timestamp, DateTime.utc(2025, 2, 3));
    final clock = GitTimelineClock();
    final operation = clock.observe(root.path);
    var enabled = true;
    GitTimelineOptions options(String path) => (
          enabled: enabled,
          showUncommitted: true,
          showAuthor: false,
          authored: true,
          revision: 1,
        );
    final provider =
        GitTimelineProvider(cli, optionsFor: options, clock: clock);
    final controller = TimelineController(
        providers: [provider, LocalHistoryTimelineProvider(local)],
        resource: file.path,
        pageSize: 1);
    addTearDown(controller.dispose);
    List<String> labels() =>
        controller.visibleItems.map((e) => e.item.label).toList();
    await controller.ensureLoaded();
    expect(labels(), ['未提交的更改', '暂存的更改', 'saved', 'rename']);
    final rows = controller.sources.first.items.cast<GitTimelineItem>();
    expect(rows.first.icon, Icons.circle_outlined);
    expect(rows.first.previous, rows[1].version);
    expect(rows[1].timestamp, operation);
    final output = GitOutput(onWrite: clock.wrote);
    addTearDown(output.dispose);
    output.begin(root.path, ['status'])!.complete(0);
    output.begin(root.path, ['add'])!.complete(1);
    output.begin(path('other'), ['add'])!.complete(0);
    expect(clock.observe(root.path), operation);
    output.begin(root.path, ['add'])!.complete(0);
    expect(clock.observe(root.path).isAfter(operation), isTrue);
    expect(rows[1].icon, Icons.commit);
    expect(rows[1].previous, rows[2].version);
    expect(rows[2].timestamp, DateTime.utc(2025, 1, 2));
    expect(rows[2].description, isNull);
    expect(rows[2].previous?.path, 'old.txt');
    final old = rows.first;
    expect(await old.isCurrent(repo), isTrue);
    await controller.loadMore(source);
    expect(labels(), ['未提交的更改', '暂存的更改', 'saved', 'rename', 'first']);
    git(['add', '.']);
    expect(await old.isCurrent(repo), isFalse);
    await controller.invalidateSource(source, load: true);
    expect(labels(), ['暂存的更改', 'saved', 'rename']);
    git(['reset', '-q', 'HEAD', '--', name]);
    await controller.invalidateSource(source, load: true);
    await controller.loadMore(source);
    expect(labels(), ['未提交的更改', 'saved', 'rename', 'first']);
    expect(
        (controller.visibleItems.first.item as GitTimelineItem)
            .previous
            ?.commit,
        git(['rev-parse', 'HEAD']).trim());
    git(['restore', '--', name]);
    await controller.invalidateSource(source, load: true);
    expect(labels(), ['saved', 'rename']);
    enabled = false;
    await controller.invalidateSource(source, load: true);
    expect(labels(), ['saved']);
    expect(old.matches(file.path, options(file.path)), isFalse);
  });

  test(
      'a staged rename pins the old path and late pages never migrate to another root',
      () async {
    git(['restore', '--staged', '--worktree', '--', name]);
    git(['mv', name, 'new.txt']);
    final first = p.join(root.path, 'new.txt');
    final provider = GitTimelineProvider(cli);
    final page = await provider.provideTimeline(first, cursor: null, limit: 1);
    expect((page.items.first as GitTimelineItem).previous?.path, name);
    expect(page.items.last.label, 'rename');
    final second = Directory(path('other'))..createSync();
    root = second;
    git(['init', '-q']);
    file = File(p.join(second.path, 'new.txt'));
    write('other');
    git(['add', '.']);
    git(['commit', '-qm', 'other root']);
    expect(
        (await provider.provideTimeline(file.path,
                cursor: page.cursor!, limit: 1))
            .items,
        isEmpty);
    final controller =
        TimelineController(providers: [provider], resource: first, pageSize: 1);
    addTearDown(controller.dispose);
    await controller.ensureLoaded();
    final late = controller.loadMore(source);
    await controller.setResource(null);
    await controller.setResource(file.path, load: true);
    await late;
    expect(controller.visibleItems.single.item.label, 'other root');
    expect(
        (page.items.first as GitTimelineItem)
            .matches(file.path, defaultGitTimelineOptions),
        isFalse);
  });

  testWidgets(
      'workbench compares HEAD to index and index to unsaved buffer without writing',
      (tester) async {
    final disk = file.readAsBytesSync();
    final index = git(['ls-files', '--stage', '-z']);
    final session = SessionStore(path: path('session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workspace': root.path,
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 10,
            'docs': [
              {'id': 10, 'path': file.path}
            ]
          }
        ],
      });
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'security.workspace.trust.enabled': false,
      'git.autorefresh': false,
      'git.timeline.showUncommitted': true,
    }));
    tester.view.physicalSize = const Size(1450, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
    });
    Finder key(String k) => find.byKey(ValueKey(k));
    Future<void> until(Finder f) async {
      for (int n = 0; n < 250 && f.evaluate().isEmpty; n++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 70));
      }
      expect(f, findsWidgets);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: root.path,
      autoLsp: false,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: session,
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
    )));
    await tester.pumpAndSettle();
    final editor = key('rust-bounded-text-input');
    await until(editor);
    await tester.enterText(editor, 'dirty 😀');
    await tester.tap(key('timeline-section'));
    await until(find.text('saved'));
    final compare = find.byType(SnapshotComparePreview);
    for (final (id, before, after) in [
      ('index', base, staged),
      ('working', staged, 'dirty 😀')
    ]) {
      final row = key('timeline-item-$source-$id');
      await until(row);
      await tester.ensureVisible(row);
      await tester.tap(row);
      await until(compare);
      final diff = tester.widget<SnapshotComparePreview>(compare).diff;
      expect(diff.originalText, before);
      expect(diff.modifiedText, after);
      await tester.tap(key('git-timeline-compare-close'));
      await tester.pumpAndSettle();
    }
    expect(tester.widget<TextField>(editor).controller!.text, 'dirty 😀');
    expect(file.readAsBytesSync(), disk);
    expect(git(['ls-files', '--stage', '-z']), index);
  });
}
