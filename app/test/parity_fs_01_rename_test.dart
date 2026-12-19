import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/save_chord.dart';

void main() {
  testWidgets('FS-01 rename preserves open document identities and undo',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-fs01-rename-');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      temp.deleteSync(recursive: true);
    });
    tester.view.physicalSize = const Size(1200, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final root = Directory(p.join(temp.path, 'workspace'))..createSync();
    File(p.join(temp.path, 'settings.json'))
        .writeAsStringSync('{"explorer.compactFolders": false}');
    String path(String relative) => p.normalize(p.join(root.path, relative));
    Finder row(String relative) =>
        find.byKey(ValueKey('explorer-node:${path(relative)}'));

    const original = 'saved 🐙\nline\n';
    const dirty = 'edited 🐙\nline\n';
    const originalBytes = '\ufeffsaved 🐙\r\nline\r\n';
    const initial = 'folder/nested/keep.txt';
    const second = 'folder/nested/second.txt';
    const unrelated = 'folder-other/unrelated.txt';
    for (final name in [
      initial,
      second,
      unrelated,
      'folder/nested/existing.txt'
    ]) {
      final file = File(path(name));
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(originalBytes);
    }

    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: root.path,
        useDesktopStartupEditor: true,
        layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
        sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
        keybindingsStore:
            KeybindingsStore(path: p.join(temp.path, 'keys.json')),
        recentHistoryPath: p.join(temp.path, 'recent.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
    for (final folder in ['folder', 'folder/nested', 'folder-other']) {
      await tester.tap(row(folder));
      await tester.pumpAndSettle();
    }

    AlulaDoc editor() => tester
        .widget<RustTextInputField>(find.byType(RustTextInputField))
        .inputWindow
        .document;
    Future<int> open(String relative) async {
      await tester.tap(row(relative));
      await tester.pumpAndSettle();
      expect(await commands.execute('workbench.action.pinEditor'),
          CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
      return editor().id;
    }

    final unrelatedId = await open(unrelated);
    final secondId = await open(second);
    final dirtyId = await open(initial);
    await tester.enterText(
        find.byKey(const ValueKey('rust-bounded-text-input')), dirty);
    await tester.pumpAndSettle();
    expect(editor().resync().content, dirty);

    final field = find.descendant(
      of: find.byKey(const ValueKey('quick-input')),
      matching: find.byType(TextField),
    );
    final treeFocus = tester
        .widget<Focus>(find.byKey(const ValueKey('explorer-tree-focus')))
        .focusNode!;
    final cases = (jsonDecode(
      File('../tools/vscode-parity/fixtures/fs-01/rename.json')
          .readAsStringSync(),
    ) as List)
        .cast<Map<String, dynamic>>();
    for (final test in cases) {
      final source = test['source'] as String;
      final input = test['input'] as String;
      final result = test['result'] as String;
      if (test['keyboard'] == true) {
        treeFocus.requestFocus();
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      } else {
        await tester.tap(row(source), buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(PopupMenuItem<String>, '重命名…'));
      }
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text,
          p.posix.basename(source));
      await tester.enterText(field, input);
      await tester.pumpAndSettle();

      final file = File(path(source));
      final oldParent = file.parent;
      if (result == 'missing') file.renameSync('${file.path}.held');
      try {
        if (result != 'cancel') {
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pumpAndSettle();
        }
        if (result == 'invalid' || result == 'conflict') {
          expect(field, findsOneWidget);
          expect(
              find.text(result == 'conflict'
                  ? '目标位置已存在同名文件或文件夹。'
                  : '请输入有效的文件或文件夹名称。'),
              findsOneWidget);
        }
        if (result == 'cancel' || result == 'invalid' || result == 'conflict') {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
        }
        if (result == 'missing') {
          expect(find.textContaining('NotFound'), findsWidgets);
        }
      } finally {
        if (result == 'missing') {
          File('${file.path}.held').renameSync(file.path);
        }
      }
      expect(field, findsNothing);
      expect(treeFocus.hasPrimaryFocus, isTrue);
      final names = oldParent.listSync().map((entry) => p.basename(entry.path));
      if (result == 'rename') {
        final destination = p.posix.join(p.posix.dirname(source), input);
        expect(names, contains(input));
        expect(names, isNot(contains(p.posix.basename(source))));
        expect(row(destination), findsOneWidget);
        expect(row(source), findsNothing);
      } else {
        expect(names, contains(p.posix.basename(source)));
        expect(row(source), findsOneWidget);
      }
      expect(editor().id, dirtyId);
      expect(editor().resync().content, dirty);
    }

    const movedDirty = 'moved/nested/RENAMED-🐙.txt';
    expect(
        File(path(movedDirty)).readAsBytesSync(), utf8.encode(originalBytes));
    expect(File(path('moved/nested/existing.txt')).readAsBytesSync(),
        utf8.encode(originalBytes));
    expect(await open(unrelated), unrelatedId);
    expect(await open('moved/nested/second.txt'), secondId);
    expect(await open(movedDirty), dirtyId);
    expect(editor().resync().content, dirty);
    expect(
        await commands.execute('editor.undo'), CommandExecutionStatus.executed);
    expect(editor().resync().content, original);
    expect(
        await commands.execute('editor.redo'), CommandExecutionStatus.executed);
    expect(editor().resync().content, dirty);
    await sendDefaultSaveChord(tester);
    await tester.pumpAndSettle();
    expect(File(path(movedDirty)).readAsBytesSync(),
        utf8.encode('\ufeffedited 🐙\r\nline\r\n'));
    expect(File(path(initial)).existsSync(), isFalse);
  });

  test('FS-01 bridge refuses to replace a file, directory or dangling link',
      () {
    final core = AlulaCore.load();
    final root = Directory.systemTemp.createTempSync('alula-fs01-rename-api-');
    addTearDown(() => root.deleteSync(recursive: true));
    final source = File(p.join(root.path, 'source.txt'))
      ..writeAsStringSync('source');
    final file = File(p.join(root.path, 'target.txt'))
      ..writeAsStringSync('target');
    final sourceDir = Directory(p.join(root.path, 'source'))..createSync();
    final directory = Directory(p.join(root.path, 'target'))..createSync();
    final error = throwsA(isA<AlulaException>());
    expect(() => core.workspace.renameEntry(source.path, 'target.txt'), error);
    expect(() => core.workspace.renameEntry(sourceDir.path, 'target'), error);
    expect(() => core.workspace.renameEntry(source.path, '../outside'), error);
    expect(file.readAsStringSync(), 'target');
    expect(source.readAsStringSync(), 'source');
    expect(directory.existsSync(), isTrue);
    expect(sourceDir.existsSync(), isTrue);
    if (!Platform.isWindows) {
      final link = Link(p.join(root.path, 'dangling'))
        ..createSync('missing.txt');
      expect(() => core.workspace.renameEntry(source.path, 'dangling'), error);
      expect(link.targetSync(), 'missing.txt');
    }
  });
}
