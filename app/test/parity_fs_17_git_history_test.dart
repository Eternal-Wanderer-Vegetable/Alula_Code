import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/snapshot_compare_preview.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/workbench/git_timeline.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/local_history_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/timeline_view.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  mockNativeDragDrop();
  final fixture = jsonDecode(File(
    '../tools/vscode-parity/fixtures/fs-17/git-history.json',
  ).readAsStringSync()) as Map<String, dynamic>;
  final commits = (fixture['commits'] as List).cast<Map<String, dynamic>>();
  final labels = commits.reversed.map((commit) => commit['label'] as String);
  final firstText = commits.first['text'] as String;
  final latestText = commits.last['text'] as String;
  final localLabel = fixture['localLabel'] as String;
  const gitSource = GitTimelineProvider.sourceId;
  const provider = GitTimelineProvider(_gitForDirectory);

  late Directory profile;
  late Directory repository;
  late File resource;
  late List<int> firstBytes;

  Future<void> git(List<String> args) async {
    final result = await Process.run(
      'git',
      [
        '-c',
        'user.name=Timeline fixture',
        '-c',
        'user.email=timeline@example.invalid',
        '-c',
        'commit.gpgsign=false',
        '-c',
        'core.autocrlf=false',
        ...args,
      ],
      workingDirectory: repository.path,
      environment: {
        'GIT_AUTHOR_DATE': '2025-01-01T12:00:00Z',
        'GIT_COMMITTER_DATE': '2025-01-01T12:00:00Z',
      },
    );
    expect(result.exitCode, 0, reason: '${args.join(' ')}: ${result.stderr}');
  }

  Future<void> seedRepository() async {
    repository = Directory(p.join(profile.path, 'repository'))..createSync();
    final oldFile = File(p.join(repository.path, fixture['oldFile']));
    resource = File(p.join(repository.path, fixture['file']));
    oldFile.parent.createSync();
    firstBytes = utf8.encode('\uFEFF${firstText.replaceAll('\n', '\r\n')}');
    await git(['init', '--quiet']);
    for (final (index, commit) in commits.indexed) {
      if (index == 0) {
        oldFile.writeAsBytesSync(firstBytes);
        await git(['add', '--', fixture['oldFile']]);
      } else if (index == 1) {
        await git(['mv', '--', fixture['oldFile'], fixture['file']]);
      } else {
        resource.writeAsStringSync(commit['text'] as String);
        await git(['add', '--', fixture['file']]);
      }
      await git(['commit', '--quiet', '-m', commit['label'] as String]);
    }
    final other = File(p.join(resource.parent.path, 'unrelated.txt'))
      ..writeAsStringSync('from another file');
    await git(['add', '--', p.relative(other.path, from: repository.path)]);
    await git(['commit', '--quiet', '-m', 'unrelated update']);
  }

  setUp(() {
    profile = Directory.systemTemp.createTempSync('alula-git-timeline-test-');
    addTearDown(() => profile.delete(recursive: true));
  });

  test('Git pages follow renames, keep equal-date order and pin their HEAD',
      () async {
    await seedRepository();
    final controller = TimelineController(
      providers: const [provider],
      resource: resource.path,
      pageSize: fixture['pageSize'] as int,
    );
    addTearDown(controller.dispose);
    List<String> visibleLabels() =>
        controller.visibleItems.map((entry) => entry.item.label).toList();

    await controller.ensureLoaded();
    expect(controller.sources.single.error, isNull);
    expect(visibleLabels(), labels.take(2));
    expect(controller.sources.single.hasMore, isTrue);
    final lastOnPage = controller.visibleItems.last.item as GitTimelineItem;
    expect(lastOnPage.previous?.path, fixture['file']);

    resource.writeAsStringSync('new HEAD');
    await git(['commit', '-qam', 'later HEAD']);
    await controller.loadMore(gitSource);
    expect(controller.sources.single.error, isNull);
    expect(visibleLabels(), labels);
    expect(controller.sources.single.hasMore, isFalse);
    final rename = controller.visibleItems[2].item as GitTimelineItem;
    final oldest = controller.visibleItems.last.item as GitTimelineItem;
    expect(rename.previous, oldest.version);
    expect(oldest.version.path, fixture['oldFile']);
    expect(
      await _gitForDirectory(resource.parent.path)
          .readFileVersion(oldest.version, maxBytes: 1024),
      firstBytes,
    );
    await controller.refresh();
    expect(visibleLabels().first, 'later HEAD');
    await controller.setSourceEnabled(gitSource, false);
    expect(visibleLabels(), isEmpty);
    await controller.setSourceEnabled(gitSource, true);
    expect(visibleLabels().first, 'later HEAD');
  });

  test('Git history distinguishes missing Git, missing repo and no commits',
      () async {
    Future<TimelinePage> page(GitTimelineProvider provider, String path) =>
        provider.provideTimeline(path, cursor: null, limit: 2);

    final loose = p.join(profile.path, 'loose.txt');
    expect((await page(provider, loose)).emptyMessage, '当前文件不在 Git 仓库中');
    final withoutGit = GitTimelineProvider((directory) => GitCli(
          root: directory,
          runner: (command, args, {workingDirectory}) async =>
              throw ProcessException(command, args, 'Git missing'),
        ));
    expect((await page(withoutGit, loose)).emptyMessage, '无法启动 Git，请检查 Git 安装');
    repository = Directory(p.join(profile.path, 'empty-repo'))..createSync();
    await git(['init', '--quiet']);
    final untracked = p.join(repository.path, fixture['untrackedFile']);
    expect((await page(provider, untracked)).emptyMessage, '当前文件没有 Git 提交记录');
    File(untracked).writeAsStringSync('untracked');
    await git(['commit', '--quiet', '--allow-empty', '-m', 'other history']);
    expect((await page(provider, untracked)).emptyMessage, '当前文件没有 Git 提交记录');
  });

  testWidgets(
      'Explorer Timeline filters sources and opens read-only commit data',
      (tester) async {
    final store = LocalHistoryStore(p.join(profile.path, 'local-history'));
    await tester.runAsync(() async {
      await seedRepository();
      File(p.join(repository.path, fixture['untrackedFile']))
          .writeAsStringSync('untracked');
      expect(
        await store.record(
          resource.path,
          LocalHistorySettings(const []),
          name: localLabel,
        ),
        isTrue,
      );
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await flushLocalHistory(tester, profile);
    });
    tester.view.physicalSize = const Size(1100, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: repository.path,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: SessionStore(path: p.join(profile.path, 'session.json')),
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keybindings.json')),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text(p.basename(resource.parent.path)).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(p.basename(resource.path)).first);
    await tester.pump(const Duration(milliseconds: 300));
    final editor = find.byKey(const ValueKey('rust-bounded-text-input'));
    await tester.enterText(editor, 'unsaved buffer');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.byKey(const ValueKey('timeline-section')));
    await tester.pumpAndSettle();

    Future<void> until(Finder finder) async {
      for (var i = 0; i < 150 && finder.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(finder, findsWidgets);
      await tester.pumpAndSettle();
    }

    final newest = find.text(labels.first);
    final oldest = find.text(labels.last);
    // Git and Local History complete independently on the real filesystem.
    await until(find.text(localLabel));
    await until(newest);
    expect(find.text(localLabel), findsOneWidget);
    final filter = find.byKey(const ValueKey('timeline-source-$gitSource'));
    await tester.tap(filter);
    await tester.pumpAndSettle();
    expect(newest, findsNothing);
    expect(find.text(localLabel), findsOneWidget);
    await tester.tap(filter);
    await tester.pumpAndSettle();
    expect(newest, findsOneWidget);

    // The timeline list lazily mounts rows as they scroll into view.
    final list = find.byKey(const ValueKey('timeline-items'));
    await tester.scrollUntilVisible(oldest.hitTestable(), 75,
        scrollable: find.descendant(
          of: list,
          matching: find.byType(Scrollable),
        ));
    await tester.tap(oldest);
    final preview = find.byKey(const ValueKey('git-timeline-compare-preview'));
    await until(preview);
    final diff = tester
        .widget<SnapshotComparePreview>(
          find.byType(SnapshotComparePreview),
        )
        .diff;
    expect(diff.originalText, isEmpty);
    expect(diff.modifiedText, firstText);
    await tester.tap(find.byKey(const ValueKey('git-timeline-compare-close')));
    await tester.pumpAndSettle();

    final row = find.ancestor(of: oldest, matching: find.byType(ListTile));
    await tester.tap(find.descendant(
      of: row,
      matching: find.byType(PopupMenuButton<VoidCallback>),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看提交版本'));
    final contents = find.byKey(const ValueKey('git-timeline-contents'));
    await until(contents);
    expect(
        tester
            .widget<SelectableText>(find.descendant(
              of: contents,
              matching: find.byType(SelectableText),
            ))
            .data,
        firstText);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(editor).controller!.text, 'unsaved buffer');
    expect(resource.readAsStringSync(), latestText);

    await tester.tap(find.text(fixture['untrackedFile'] as String).first);
    await tester.pumpAndSettle();
    await until(find.text('当前文件没有 Git 提交记录'));
    expect(newest, findsNothing);
  });
}

GitCli _gitForDirectory(String directory) => GitCli(root: directory);
