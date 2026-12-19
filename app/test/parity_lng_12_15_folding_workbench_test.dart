import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/editor_rendering.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:alula_app/workbench/jsonc_edit.dart';
import 'package:alula_app/workbench/settings_json.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);
  final native =
      Directory(p.join('..', 'scripts', 'html-language-server', 'node_modules'))
              .existsSync() &&
          File(p.join('native', 'tsserver',
                  Platform.isWindows ? 'node.exe' : 'node'))
              .existsSync();

  // Same line numbers as tools/vscode-parity/p08-provider-behavior.mjs.
  const fixtures = [
    (
      'html',
      '<section>\n  <script>\n    function add(a, b) { return a + b; }\n    const sum = add(1, 2);\n    const broken = ;\n  </script>\n  <style>.a { colr: red; }</style>\n</section>',
      {0, 1}
    ),
    ('css', '.item {\n  colr: red;\n}\n.item { color: blue; }', {0}),
    (
      'json',
      '{\n  "accent": "#aabbcc",\n  "\$defs": {"n":{"type":"string"}},\n  "item": {"\$ref":"#/\$defs/n"},\n  "bad": true,\n}',
      {0}
    ),
    (
      'md',
      '# Scope Alpha\n\n![logo](./logo.png)\n\n[bad](#missing)\n\n## Nested\n\n[text][b]\n\n[b]: ./notes.md\n[a]: ./notes.md\n\n[go](./notes.md)',
      {0, 6}
    ),
  ];
  for (final (ext, source, headers) in fixtures) {
    testWidgets('folding provider controls $ext gutter, expansion and edits',
        (tester) async {
      final scratch = Directory.systemTemp.createTempSync('alula-fold-');
      final root = Directory(p.join(scratch.path, 'site'))..createSync();
      final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
      final bytes = utf8.encode('\ufeff${source.replaceAll('\n', '\r\n')}');
      final file = File(p.join(root.path, 'test.$ext'))
        ..writeAsBytesSync(bytes);
      File(p.join(profile.path, 'settings.json'))
          .writeAsStringSync('{"editor.quickSuggestions":false}');
      final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
      await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
      final session = SessionStore(path: p.join(profile.path, 'session.json'))
        ..save({
          'v': 1,
          'workspace': root.path,
          'focused': 'editor',
          'workbench.editor.useModal': 'off',
          'groups': [
            {
              'region': 'editor',
              'active': 572,
              'docs': [
                {'id': 572, 'path': file.path}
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
        workspaceTrustStore: trust,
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
      final gutter = find.byKey(const ValueKey('rust-editor-gutter'));
      EditorGutterPainter paint() => tester
          .widget<CustomPaint>(
            find.descendant(of: gutter, matching: find.byType(CustomPaint)),
          )
          .painter! as EditorGutterPainter;
      final controls = find.byWidgetPredicate((widget) =>
          widget is Semantics &&
          widget.key is ValueKey<String> &&
          (widget.key as ValueKey<String>)
              .value
              .startsWith('editor-fold-lsp:'));
      Future<void> toggle() async {
        await tester
            .tapAt(tester.getRect(gutter).topLeft + const Offset(6, 10));
        await tester.pump();
      }

      Future<void> until(bool Function() ready, String reason) async {
        for (var i = 0; i < 500 && !ready(); i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)));
          await tester.pump(const Duration(milliseconds: 25));
        }
        expect(ready(), isTrue, reason: reason);
      }

      await until(() => controls.evaluate().length == headers.length,
          '$ext provider headers');
      expect(editor().foldingMaximumRegions, 5000);
      expect(paint().foldableLineIndices, headers);
      final doc = editor().inputWindow.document;
      await toggle();
      expect(paint().collapsedLineIndices, {0});
      expect(paint().hiddenLineIndices, contains(1));
      await toggle();
      expect(paint().collapsedLineIndices, isEmpty);
      expect(paint().foldableLineIndices, headers);
      expect(doc.resync().content, source);
      expect(doc.isDirty, isFalse);

      await tester.showKeyboard(edit);
      await toggle();
      expect(paint().collapsedLineIndices, {0});
      final draft = '\n🌟\n$source';
      tester.testTextInput.updateEditingValue(TextEditingValue(
          text: draft, selection: const TextSelection.collapsed(offset: 0)));
      await tester.pump();
      expect(paint().hiddenLineIndices, isEmpty);
      expect(controls, findsNothing);
      await until(() => controls.evaluate().length == headers.length,
          '$ext provider refreshed after edit');
      expect(
          paint().foldableLineIndices, {for (final line in headers) line + 2});
      expect(paint().collapsedLineIndices, isEmpty);
      expect(doc.resync().content, draft);
      expect(doc.isDirty, isTrue);
      expect(file.readAsBytesSync(), bytes);

      await commands.execute('editor.undo');
      await until(
          () =>
              controls.evaluate().isNotEmpty &&
              paint().foldableLineIndices.contains(0),
          '$ext folds restored after undo');
      expect(paint().foldableLineIndices, headers);
      expect(paint().collapsedLineIndices, isEmpty);
      expect(doc.resync().content, source);
      expect(doc.isDirty, isFalse);
      expect(file.readAsBytesSync(), bytes);
      if (ext != 'css') return;

      Future<void> setting(String key, Object value) async {
        expect(
            await commands.execute(writeSettingsJsonCommandId,
                arguments: SettingsJsonWrite(SettingsJsonScope.user,
                    JsoncPropertyEdit.set([key], value))),
            CommandExecutionStatus.executed);
        await tester.pump();
      }

      await setting('editor.foldingMaximumRegions', 10);
      final many =
          List.generate(12, (i) => '.item$i {\ncolor: red;\n}').join('\n');
      await tester.showKeyboard(edit);
      tester.testTextInput.updateEditingValue(TextEditingValue(
          text: many, selection: const TextSelection.collapsed(offset: 0)));
      await until(
          () => controls.evaluate().length == 10, 'limit automatic ranges');
      expect(paint().foldableLineIndices, {for (var i = 0; i < 10; i++) i * 3});
      await toggle();
      await setting('editor.foldingStrategy', 'indentation');
      await until(() => editor().foldingProviderKey == null,
          'indentation skips provider');
      await tester.pump(const Duration(milliseconds: 600));
      expect(paint().foldableLineIndices, isEmpty);
      expect(paint().hiddenLineIndices, isEmpty);
      await tester.showKeyboard(edit);
      const region = '/* #region card */\n.item {}\n/* #endregion */';
      tester.testTextInput.updateEditingValue(const TextEditingValue(
          text: region, selection: TextSelection.collapsed(offset: 0)));
      await until(
          () => paint().foldableLineIndices.contains(0), 'configured markers');
      expect(controls, findsNothing);
      await setting('editor.foldingStrategy', 'auto');
      await until(() => controls.evaluate().isNotEmpty, 'provider markers');
      // No multiline block, despite the indentation of the second rule.
      const plain = '.a {}\n  .b {}\n.c {}';
      await tester.showKeyboard(edit);
      tester.testTextInput.updateEditingValue(const TextEditingValue(
          text: plain, selection: TextSelection.collapsed(offset: 0)));
      await tester.pump();
      // Probe before the editor debounce expires so the second request
      // cannot cancel the editor's request for this document.
      final result = await tester.runAsync(() =>
          doc.core.lsp.foldingRanges(doc.id, limit: 10, isCurrent: () => true));
      expect(result?.items, isEmpty);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(paint().foldableLineIndices, isEmpty);
      await setting('editor.foldingStrategy', 'indentation');
      await until(() => paint().foldableLineIndices.contains(0),
          'only indentation folds these one-line rules');
      await setting('editor.folding', false);
      await until(() => !editor().enableCodeFolding, 'folding disabled');
      expect(paint().foldableLineIndices, isEmpty);
      expect(doc.resync().content, plain);
      expect(file.readAsBytesSync(), bytes);
    }, skip: !native);
  }
}
