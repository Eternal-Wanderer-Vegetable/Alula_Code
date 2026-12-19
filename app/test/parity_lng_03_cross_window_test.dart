import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/editor_folding.dart';
import 'package:alula_app/editor/editor_rendering.dart';
import 'package:alula_app/editor/editor_sticky_scroll.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);
  for (final variant in ['brackets', 'indentation', 'long lines']) {
    testWidgets('cross-window $variant keep their full document range',
        (tester) async {
      final source = switch (variant) {
        'brackets' => '(\ufeff😀\n${'x' * (65537 - 6)})',
        'indentation' => ['parent', ...List.filled(4096, '  child')].join('\n'),
        _ => [
            'parent',
            '${' ' * 2049}🌟',
            ...List.filled(129, '  ${'x' * 2048}')
          ].join('\n'),
      };
      final scratch = Directory.systemTemp.createTempSync('alula-582-');
      final root = Directory(p.join(scratch.path, 'site'))..createSync();
      final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
      final bytes = utf8.encode('\ufeff${source.replaceAll('\n', '\r\n')}');
      final file = File(p.join(root.path, 'test.js'))..writeAsBytesSync(bytes);
      File(p.join(profile.path, 'settings.json')).writeAsStringSync(jsonEncode({
        'editor.foldingStrategy': 'indentation',
        'editor.quickSuggestions': false,
        'editor.wordWrap': 'off',
        'editor.detectIndentation': false,
      }));
      final session = SessionStore(path: p.join(profile.path, 'session.json'))
        ..save({
          'v': 1,
          'workspace': root.path,
          'focused': 'editor',
          'workbench.editor.useModal': 'off',
          'groups': [
            {
              'region': 'editor',
              'active': 582,
              'docs': [
                {'id': 582, 'path': file.path}
              ]
            }
          ],
        });
      tester.view.physicalSize = const Size(1520, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.runAsync(() => deleteWatchedFixture(scratch));
      });
      late CommandService commands;
      await tester.pumpWidget(MaterialApp(
          home: WorkbenchPage(
        autoFolder: root.path,
        useDesktopStartupEditor: true,
        onCommandServiceReady: (service) => commands = service,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      )));
      final field = find.byType(RustTextInputField);
      final edit =
          find.descendant(of: field, matching: find.byType(EditableText));
      RustTextInputField editor() => tester.widget<RustTextInputField>(field);
      Future<void> until(bool Function() ready, String reason) async {
        for (var i = 0; i < 500 && !ready(); i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)));
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(ready(), isTrue, reason: reason);
      }

      Future<void> run(String command, [Object? arg]) async {
        CommandExecutionStatus? status;
        commands
            .execute(command, arguments: arg)
            .then((result) => status = result);
        await until(() => status != null, 'finish $command');
        await tester.pump();
        expect(status, CommandExecutionStatus.executed);
      }

      await until(() => edit.evaluate().isNotEmpty, 'bounded field ready');
      await tester.showKeyboard(edit);
      await tester.pump();
      final doc = editor().inputWindow.document;
      final version = doc.version;
      expect(doc.resync().content, source);
      expect(editor().inputWindow.endUtf16, lessThan(source.length));
      if (variant == 'brackets') {
        expect(source.length, 65537);
        int caret() =>
            editor().inputWindow.startUtf16 +
            tester.widget<EditableText>(edit).controller.selection.extentOffset;
        const jump = 'editor.action.jumpToBracket';
        expect(caret(), 0);
        final controller = tester.widget<EditableText>(edit).controller;
        CommandExecutionStatus? stale;
        commands.execute(jump).then((result) => stale = result);
        controller.selection = const TextSelection.collapsed(offset: 1);
        await until(() => stale != null, 'cancelled jump completes');
        expect(caret(), 1, reason: 'a late match must not move the new caret');
        controller.selection = const TextSelection.collapsed(offset: 0);
        await tester.pump();
        await run(jump);
        await until(
            () => caret() == source.length - 1, 'jump to closing bracket');
        expect(editor().inputWindow.startUtf16, greaterThan(0));
        await run(jump);
        await until(() => caret() == 0, 'jump back to opening bracket');
        await run('editor.action.selectToBracket');
        await until(
            () => editor().rangeDecorations.any((item) =>
                item.startUtf16 == 0 &&
                item.endUtf16 == source.length &&
                item.documentVersion == version),
            'full absolute cross-window bracket selection');
      } else {
        final gutter = find.byKey(const ValueKey('rust-editor-gutter'));
        EditorGutterPainter paint() => tester
            .widget<CustomPaint>(
                find.descendant(of: gutter, matching: find.byType(CustomPaint)))
            .painter! as EditorGutterPainter;
        List<EditorDocumentLineRange> folds() => tester
            .widget<EditorStickyScroll>(find.byType(EditorStickyScroll).first)
            .foldedLineRanges;
        await until(() => paint().foldableLineIndices.contains(0),
            'parent header visible');
        Future<void> toggle() async {
          await tester
              .tapAt(tester.getRect(gutter).topLeft + const Offset(6, 10));
          await tester.pump();
          await tester.pump();
        }

        await toggle();
        expect(folds(), [
          EditorDocumentLineRange(
              startLine: 1, endLineExclusive: source.split('\n').length)
        ]);
        expect(paint().collapsedLineIndices, {0});
        await toggle();
        expect(folds(), isEmpty);
      }
      expect(doc.version, version);
      expect(doc.isDirty, isFalse);
      expect(doc.resync().content, source);
      expect(file.readAsBytesSync(), bytes);
    });
  }
}
