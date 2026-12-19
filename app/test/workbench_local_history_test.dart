import 'dart:convert';
import 'dart:io';

import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/local_history_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';
import 'helpers/save_chord.dart';

void main() {
  mockNativeDragDrop();
  testWidgets(
      'Save and Create Entry publish committed bytes to Explorer Timeline',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-history-ui-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final workspace = Directory(p.join(temp.path, 'workspace'))..createSync();
    final file = File(p.join(workspace.path, 'note.txt'))
      ..writeAsStringSync('seed');
    final app = AlulaApp(
      autoFolder: workspace.path,
      layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
      sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
      keybindingsStore:
          KeybindingsStore(path: p.join(temp.path, 'keybindings.json')),
    );

    Future<void> settleUntil(bool Function() found) async {
      for (var i = 0; i < 100 && !found(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(found(), isTrue);
    }

    await tester.pumpWidget(app);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('note.txt').first);
    await tester.pump(const Duration(milliseconds: 200));

    final editor = find.byType(TextField).first;
    await tester.enterText(editor, 'saved text');
    await tester.pump(const Duration(milliseconds: 500));
    await sendDefaultSaveChord(tester);
    expect(file.readAsStringSync(), 'saved text');

    await tester.tap(find.byKey(const ValueKey('timeline-section')));
    await tester.pumpAndSettle();
    await settleUntil(() => find.text('文件已保存').evaluate().isNotEmpty);

    await tester.enterText(editor, 'dirty draft');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '创建条目');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Checkpoint');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await settleUntil(() => find.text('Checkpoint').evaluate().isNotEmpty);
    expect(file.readAsStringSync(), 'saved text');

    await tester.pumpWidget(const SizedBox.shrink());
    final reopened = LocalHistoryStore(p.join(temp.path, 'local-history'));
    await tester.runAsync(() async {
      final entries = await reopened.entries(file.path);
      expect(entries.map((entry) => entry.name), ['Checkpoint', null]);
      for (final entry in entries) {
        expect(await reopened.readVersion(file.path, entry.id),
            utf8.encode('saved text'));
      }
    });
  });
}
