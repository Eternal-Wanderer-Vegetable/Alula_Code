import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/snapshot_compare_preview.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/local_history_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart' hide LocalHistoryEntry;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  mockNativeDragDrop();
  final fixture = (jsonDecode(File(
    '../tools/vscode-parity/fixtures/fs-18/deleted-history.json',
  ).readAsStringSync()) as Map<String, dynamic>)
      .cast<String, String>();
  final older = fixture['olderLabel']!;
  final newer = fixture['newerLabel']!;
  final latest = fixture['newerText']!;
  final draft = fixture['draftText']!;
  final name = fixture['file']!;
  final latestBytes = utf8.encode('\uFEFF${latest.replaceAll('\n', '\r\n')}');
  final editor = find.byKey(const ValueKey('rust-bounded-text-input'));
  Finder pickerWithHint(String hint) => find.byWidgetPredicate(
      (widget) => widget is TextField && widget.decoration?.hintText == hint);
  final picker = pickerWithHint('选择具有本地历史记录的文件');
  final preview = find.byKey(const ValueKey('local-history-missing-preview'));
  final restore = find.byKey(const ValueKey('local-history-missing-restore'));
  late Directory profile;
  late Directory workspace;
  late File file;
  late File other;
  late File notes;
  late LocalHistoryStore store;
  late String snapshotRevision;

  String editorText(WidgetTester tester) =>
      tester.widget<TextField>(editor).controller!.text;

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
    profile = Directory.systemTemp.createTempSync('alula-fs18-');
    workspace = Directory(p.join(profile.path, 'workspace'))..createSync();
    file = File(p.join(workspace.path, fixture['folder']!, name));
    other = File(p.join(workspace.path, fixture['otherFolder']!, name));
    notes = File(p.join(workspace.path, 'notes.txt'))
      ..writeAsStringSync('saved notes');
    store = LocalHistoryStore(p.join(profile.path, 'local-history'));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await flushLocalHistory(tester, profile);
      await profile.delete(recursive: true);
    });
    await tester.runAsync(() async {
      final settings = LocalHistorySettings([]);
      file.parent.createSync();
      other.parent.createSync();
      file.writeAsStringSync(fixture['olderText']!);
      await store.record(file.path, settings, name: older);
      // Verify catalogue discovery from a pre-picker index.
      final legacy = Directory(store.directory)
          .listSync(recursive: true)
          .whereType<File>()
          .singleWhere((entry) => p.basename(entry.path) == 'entries.json');
      final index =
          jsonDecode(legacy.readAsStringSync()) as Map<String, dynamic>;
      legacy.writeAsStringSync(jsonEncode(index..remove('path')));
      expect(await LocalHistoryStore(store.directory).resources().toList(),
          [index['resource']]);
      file.writeAsBytesSync(latestBytes);
      await store.record(file.path, settings, name: newer);
      snapshotRevision = (await store.entries(file.path)).first.revision;
      other.writeAsStringSync('other file contents');
      await store.record(other.path, settings, name: 'Other file checkpoint');
      file.deleteSync();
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
    await tester.tap(find.text(p.basename(notes.path)).first);
    await tester.pumpAndSettle();
    await tester.enterText(editor, draft);
    await tester.pump(const Duration(milliseconds: 250));
  }

  Future<void> openPicker(WidgetTester tester, {required bool explorer}) async {
    if (explorer) {
      final button = find.byKey(const ValueKey('timeline-find-history'));
      if (button.hitTestable().evaluate().isEmpty) {
        await tester.tap(find.byKey(const ValueKey('timeline-section')));
        await tester.pumpAndSettle();
      }
      await tester.tap(button);
    } else {
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      await tester.enterText(pickerWithHint('输入命令名（> 前缀可省）'), '查找要恢复的条目');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(picker, findsOneWidget);
  }

  Future<void> selectVersion(WidgetTester tester, {bool missing = true}) async {
    await tester.enterText(picker, '${fixture['folder']}/$name');
    await until(
        tester,
        find.descendant(
            of: find.byKey(const ValueKey('quick-input')),
            matching: find.text(name)));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await until(tester, find.text(newer));
    expect(find.text('Other file checkpoint'), findsNothing);
    await tester.tap(find.text(newer));
    if (!missing) return;
    await until(tester, preview);
    expect(find.descendant(of: preview, matching: find.text(latest)),
        findsOneWidget);
  }

  Future<void> answer(WidgetTester tester, String answer) async {
    await tester.tap(restore);
    await tester.pumpAndSettle();
    final button =
        find.byKey(ValueKey('local-history-missing-confirm-$answer'));
    expect(button, findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'Explorer and command discover and restore by original path after restart',
      (tester) async {
    await mount(tester);
    await openPicker(tester, explorer: true);
    await selectVersion(tester);
    await tester.tap(find.text('与上一版本比较'));
    final comparison = find.byType(SnapshotComparePreview);
    await until(tester, comparison);
    final diff = tester.widget<SnapshotComparePreview>(comparison);
    expect(diff.originalLabel, contains(older));
    expect(diff.modifiedLabel, contains(newer));
    await tester
        .tap(find.byKey(const ValueKey('local-history-missing-compare-close')));
    await tester.pumpAndSettle();
    await answer(tester, 'cancel');
    expect(file.existsSync(), isFalse);
    expect(editorText(tester), draft);
    expect(notes.readAsStringSync(), 'saved notes');
    expect(preview, findsOneWidget);
    await tester.tap(find.descendant(
        of: preview, matching: find.widgetWithText(TextButton, '关闭')));
    await tester.pumpAndSettle();

    await openPicker(tester, explorer: false);
    await selectVersion(tester);
    await answer(tester, 'confirm');
    await until(tester, find.text('文件已恢复'));
    await flushLocalHistory(tester, profile);
    expect(file.readAsBytesSync(), latestBytes);
    expect(editorText(tester), latest);
    expect(other.readAsStringSync(), 'other file contents');
    await tester.runAsync(() async {
      final reopened = LocalHistoryStore(store.directory);
      expect((await reopened.entries(file.path)).first.name, '文件已恢复');
      expect(await reopened.resources().toList(), contains(file.path));
    });
  });

  testWidgets(
      'a file recreated after confirmation is preserved with the dirty editor',
      (tester) async {
    await mount(tester, beforeWrite: (path) async {
      expect(path, file.path);
      file.writeAsStringSync(fixture['externalText']!);
    });
    await openPicker(tester, explorer: false);
    await selectVersion(tester);
    await answer(tester, 'confirm');
    await until(tester, find.textContaining('TargetChanged'));
    expect(preview, findsOneWidget);
    expect(file.readAsStringSync(), fixture['externalText']);
    expect(editorText(tester), draft);
    expect(find.text('文件已恢复'), findsNothing);
  });

  testWidgets('an already recreated file opens a comparison with the snapshot',
      (tester) async {
    await mount(tester);
    file.writeAsStringSync(fixture['externalText']!);
    await openPicker(tester, explorer: false);
    await selectVersion(tester, missing: false);
    final comparison = find.byType(SnapshotComparePreview);
    await until(tester, comparison);
    expect(
        tester.widget<SnapshotComparePreview>(comparison).originalText, latest);
    expect(file.readAsStringSync(), fixture['externalText']);
    await tester.tap(find.byKey(const ValueKey('local-history-compare-close')));
    await tester.pumpAndSettle();
    expect(editorText(tester), fixture['externalText']);
    await tester.tap(find.text(p.basename(notes.path)).first);
    await tester.pumpAndSettle();
    expect(editorText(tester), draft);
    expect(notes.readAsStringSync(), 'saved notes');
  });

  testWidgets('a lost snapshot leaves the original path and editor untouched',
      (tester) async {
    await mount(tester, beforeWrite: (_) async {
      Directory(store.directory)
          .listSync(recursive: true)
          .whereType<File>()
          .singleWhere(
              (file) => p.basename(file.path) == '$snapshotRevision.snapshot')
          .deleteSync();
    });
    await openPicker(tester, explorer: false);
    await selectVersion(tester);
    await answer(tester, 'confirm');
    await until(tester, find.text('恢复已删除的文件失败'));
    expect(preview, findsOneWidget);
    expect(file.existsSync(), isFalse);
    expect(editorText(tester), draft);
    expect(find.text('文件已恢复'), findsNothing);
  });
}
