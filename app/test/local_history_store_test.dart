import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/local_history_store.dart';
import 'package:alula_app/workbench/local_history_timeline.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;
  late String workspace;
  late String history;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('alula-local-history-');
    workspace = p.join(temp.path, 'workspace');
    history = p.join(temp.path, 'history');
    await Directory(workspace).create();
  });

  tearDown(() => temp.delete(recursive: true));

  test('FS-17/DOC-17 fixture persists bytes, merge, manual sources and cap',
      () async {
    final fixture = jsonDecode(
      File('../tools/vscode-parity/fixtures/fs-17/local-history.json')
          .readAsStringSync(),
    ) as Map<String, dynamic>;
    final settings =
        LocalHistorySettings([fixture['settings'] as Map<String, Object?>]);
    final store = LocalHistoryStore(history);
    for (final name in (fixture['files'] as List).cast<String>()) {
      File(p.join(workspace, name)).writeAsStringSync('seed');
    }
    final clock = DateTime.utc(2026, 12, 6);
    final automaticIds = <String>[];
    for (final step
        in (fixture['steps'] as List).cast<Map<String, dynamic>>()) {
      final path = p.join(workspace, step['file'] as String);
      if (step['save'] case final String text) {
        File(path).writeAsStringSync(text * (step['repeat'] as int? ?? 1));
      }
      await store.record(
        path,
        settings,
        workspaceRoot: workspace,
        name: step['manual'] as String?,
        timestamp: clock.add(Duration(seconds: step['seconds'] as int? ?? 0)),
      );
      final entries = await store.entries(path);
      expect([
        for (final entry in entries)
          utf8.decode((await store.readVersion(path, entry.id))!),
      ], step['history'], reason: '$step');
      if (step['file'] == 'main.txt' && step.containsKey('save')) {
        automaticIds.add(entries.single.id);
      }
    }
    expect(automaticIds.first, automaticIds.last);
    final restricted =
        LocalHistoryTimelineProvider(store, entryLimit: (_) => 1);
    final latest = await restricted.provideTimeline(
        p.join(workspace, 'main.txt'),
        cursor: null,
        limit: 10);
    expect(latest.items.single.label, 'Release');
    expect(latest.cursor, isNull);
    final reopened = LocalHistoryStore(history);
    final provider = LocalHistoryTimelineProvider(reopened);
    for (final entry
        in (fixture['reopenedLabels'] as Map<String, dynamic>).entries) {
      final path = p.join(workspace, entry.key);
      final first =
          await provider.provideTimeline(path, cursor: null, limit: 1);
      final second = first.cursor == null
          ? null
          : await provider.provideTimeline(path,
              cursor: first.cursor, limit: 1);
      expect([
        ...first.items.map((item) => item.label),
        if (second != null) ...second.items.map((item) => item.label),
      ], entry.value);
      expect(second?.cursor, isNull);
    }
    expect(
        await reopened.readVersion(
            p.join(workspace, 'main.txt'), automaticIds.first),
        isNull);
    expect(
        Directory(history)
            .listSync(recursive: true)
            .where((entry) => entry.path.endsWith('.snapshot')),
        hasLength(3));
  });

  test('overlapping records snapshot their own committed bytes in order',
      () async {
    final root = File(p.join(workspace, 'note.txt'));
    final settings = LocalHistorySettings([
      {'workbench.localHistory.mergeWindow': 1},
    ]);
    final firstTime = DateTime.utc(2026, 12, 6);
    final store = LocalHistoryStore(history);
    final independent = LocalHistoryStore(history);
    final bytes = <int>[0xef, 0xbb, 0xbf, ...utf8.encode('😀\r\nold')];
    root.writeAsBytesSync(bytes);
    final first = store.record(root.path, settings, timestamp: firstTime);
    root.writeAsStringSync('new');
    final second = independent.record(root.path, settings,
        timestamp: firstTime.add(const Duration(seconds: 2)));
    expect(await Future.wait([first, second]), [true, true]);
    final entries = await store.entries(root.path);
    expect(await store.readVersion(root.path, entries.first.id),
        utf8.encode('new'));
    expect(await store.readVersion(root.path, entries.last.id), bytes);
  });

  test('folder settings override booleans and exclude patterns, zero prunes',
      () async {
    final file = File(p.join(workspace, 'skip.txt'))..writeAsStringSync('base');
    final store = LocalHistoryStore(history);
    final disabled = LocalHistorySettings([
      {'workbench.localHistory.enabled': false},
    ]);
    expect(await store.record(file.path, disabled, name: 'Manual'), isFalse);
    final overridden = LocalHistorySettings([
      {
        'workbench.localHistory.exclude': {'**/*.txt': true}
      },
      {
        'workbench.localHistory.exclude': {'**/*.txt': false}
      },
    ]);
    expect(await store.record(file.path, overridden, workspaceRoot: workspace),
        isTrue);
    final zero = LocalHistorySettings([
      {'workbench.localHistory.maxFileEntries': 0},
    ]);
    expect(await store.record(file.path, zero), isTrue);
    expect(await store.entries(file.path), isEmpty);
    expect(
        Directory(history)
            .listSync(recursive: true)
            .where((entry) => entry.path.endsWith('.snapshot')),
        isEmpty);
  });
}
