import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/snapshot_compare_preview.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/local_history_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart' hide LocalHistoryEntry;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  mockNativeDragDrop();
  final fixture = (jsonDecode(File(
    '../tools/vscode-parity/fixtures/fs-17/history-management.json',
  ).readAsStringSync()) as Map<String, dynamic>)
      .cast<String, String>();
  final older = fixture['olderLabel']!;
  final newer = fixture['newerLabel']!;
  final renamed = fixture['renamedLabel']!;
  final historical = fixture['olderText']!;
  final saved = fixture['newerText']!;
  final draft = fixture['draftText']!;
  final historicalBytes =
      utf8.encode('\uFEFF${historical.replaceAll('\n', '\r\n')}');
  final field = find.byKey(const ValueKey('rust-bounded-text-input'));
  final rename = find.byKey(const ValueKey('timeline-rename-input'));

  late Directory profile;
  late File file;
  late LocalHistoryStore store;
  late LocalHistoryEntry baseline;

  String editorText(WidgetTester tester) =>
      tester.widget<TextField>(field).controller!.text;

  Future<void> until(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(finder, findsWidgets);
    await tester.pumpAndSettle();
  }

  Future<void> mount(
    WidgetTester tester, {
    Future<void> Function(String)? beforeWrite,
  }) async {
    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    profile = Directory.systemTemp.createTempSync('alula-history-actions-');
    final workspace = Directory(p.join(profile.path, 'workspace'))
      ..createSync();
    file = File(p.join(workspace.path, fixture['file']!));
    store = LocalHistoryStore(p.join(profile.path, 'local-history'));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await flushLocalHistory(tester, profile);
      await profile.delete(recursive: true);
    });
    await tester.runAsync(() async {
      final settings = LocalHistorySettings([
        {'workbench.localHistory.mergeWindow': 0},
      ]);
      file.writeAsBytesSync(historicalBytes);
      expect(await store.record(file.path, settings, name: older), isTrue);
      baseline = (await store.entries(file.path)).single;
      file.writeAsStringSync(saved);
      expect(await store.record(file.path, settings, name: newer), isTrue);
    });
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: SessionStore(path: p.join(profile.path, 'session.json')),
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keybindings.json')),
        beforeDocumentWrite: beforeWrite,
      ),
    ));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text(fixture['file']!).first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(field, draft);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.byKey(const ValueKey('timeline-section')));
    await tester.pumpAndSettle();
    await until(tester, find.text(older));
  }

  Future<void> action(WidgetTester tester, String label, String name) async {
    final row =
        find.ancestor(of: find.text(label), matching: find.byType(ListTile));
    final popup = find.descendant(
        of: row, matching: find.byType(PopupMenuButton<VoidCallback>));
    await tester.tap(popup);
    await tester.pumpAndSettle();
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
  }

  Future<void> dialogAnswer(
      WidgetTester tester, String operation, String answer) async {
    final button = find.byKey(ValueKey('local-history-$operation-$answer'));
    expect(button, findsOneWidget,
        reason: tester
            .widgetList<Text>(
              find.textContaining('失败'),
            )
            .map((text) => text.data)
            .join('\n'));
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('Timeline opens, renames, deletes and restores existing versions',
      (tester) async {
    await mount(tester);

    await tester.tap(find.text(older));
    final compare = find.byType(SnapshotComparePreview);
    await until(tester, compare);
    expect(tester.widget<SnapshotComparePreview>(compare).originalText,
        historical);
    expect(find.text('当前文件（未保存）（可编辑）'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('local-history-compare-close')));
    await tester.pumpAndSettle();
    expect(editorText(tester), draft);
    expect(file.readAsStringSync(), saved);

    await action(tester, newer, '与上一版本比较');
    await until(tester, compare);
    expect(find.textContaining(older), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('local-history-compare-close')));
    await tester.pumpAndSettle();

    final row =
        find.ancestor(of: find.text(older), matching: find.byType(ListTile));
    await tester.tap(row,
        buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看内容'));
    final contents = find.byKey(const ValueKey('local-history-contents'));
    await until(tester, contents);
    expect(find.descendant(of: contents, matching: find.text(historical)),
        findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, '关闭'));
    await tester.pumpAndSettle();

    await action(tester, older, '重命名');
    await tester.enterText(rename, 'abandoned');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text(older), findsOneWidget);
    await action(tester, older, '重命名');
    await tester.enterText(rename, renamed);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await until(tester, find.text(renamed));

    await action(tester, newer, '删除…');
    await dialogAnswer(tester, 'delete', 'cancel');
    expect(find.text(newer), findsOneWidget);
    await action(tester, newer, '删除…');
    await dialogAnswer(tester, 'delete', 'confirm');
    await flushLocalHistory(tester, profile);
    await until(tester, find.text(renamed));
    expect(find.text(newer), findsNothing);

    await action(tester, renamed, '恢复内容…');
    await dialogAnswer(tester, 'restore', 'cancel');
    expect(file.readAsStringSync(), saved);
    expect(editorText(tester), draft);
    await action(tester, renamed, '恢复内容…');
    await dialogAnswer(tester, 'restore', 'confirm');
    await until(tester, find.text('文件已恢复'));
    expect(file.readAsBytesSync(), historicalBytes);
    expect(editorText(tester), historical);

    await tester.runAsync(() async {
      final reopened = LocalHistoryStore(store.directory);
      final entries = await reopened.entries(file.path);
      expect(entries.map((entry) => entry.name), ['文件已恢复', renamed]);
      expect(entries.last.id, baseline.id);
      expect(
          await reopened.readVersion(file.path, baseline.id), historicalBytes);
    });
  });

  testWidgets('restore rejects an external write after confirmation',
      (tester) async {
    final external = fixture['externalText']!;
    await mount(tester, beforeWrite: (path) async {
      final modified = file.lastModifiedSync();
      file.writeAsStringSync(external);
      file.setLastModifiedSync(modified);
    });
    await action(tester, older, '恢复内容…');
    await dialogAnswer(tester, 'restore', 'confirm');
    await until(tester, find.textContaining('TargetChanged'));
    expect(file.readAsStringSync(), external);
    expect(editorText(tester), draft);
    expect(find.text('文件已恢复'), findsNothing);
  });

  testWidgets('restore preserves the dirty buffer when the snapshot disappears',
      (tester) async {
    await mount(tester, beforeWrite: (path) async {
      Directory(store.directory)
          .listSync(recursive: true)
          .whereType<File>()
          .singleWhere((file) =>
              p.basename(file.path) == '${baseline.revision}.snapshot')
          .deleteSync();
    });
    await action(tester, older, '恢复内容…');
    await dialogAnswer(tester, 'restore', 'confirm');
    await until(tester, find.textContaining('恢复内容…失败'));
    expect(file.readAsStringSync(), saved);
    expect(editorText(tester), draft);
    expect(find.text('文件已恢复'), findsNothing);
  });

  test('a stale Timeline row cannot rename or delete a merged version',
      () async {
    final temp = Directory.systemTemp.createTempSync('alula-history-revision-');
    addTearDown(() => temp.delete(recursive: true));
    final history = LocalHistoryStore(p.join(temp.path, 'history'));
    final path = File(p.join(temp.path, 'doc.txt'))..writeAsStringSync('old');
    final settings = LocalHistorySettings([]);
    final time = DateTime(2026, 12, 6);
    await history.record(path.path, settings, timestamp: time);
    final old = (await history.entries(path.path)).single;
    path.writeAsStringSync('new');
    await history.record(path.path, settings,
        timestamp: time.add(const Duration(seconds: 1)));
    final current = (await history.entries(path.path)).single;
    expect(current.id, old.id);
    expect(current.revision, isNot(old.revision));
    await expectLater(
      history.renameVersion(path.path, old.id, old.revision, 'stale'),
      throwsStateError,
    );
    await expectLater(
      history.deleteVersion(path.path, old.id, old.revision),
      throwsStateError,
    );
    expect((await history.entries(path.path)).single.name, isNull);
    expect(
        await history.readVersion(path.path, current.id), utf8.encode('new'));
  });
}
