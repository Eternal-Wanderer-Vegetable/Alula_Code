import 'dart:convert';
import 'dart:io';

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
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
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

  const source = '.item {\n  colr: red;\n}\n.item { color: blue; }';
  const draft = '/*🌟*/ .item {\n/*🌟*/ colr: red;\n}';
  for (final ext in ['css', 'scss', 'less']) {
    testWidgets('$ext quick fixes follow the published diagnostic and draft',
        (tester) async {
      final scratch = Directory.systemTemp.createTempSync('alula-css-fix-');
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
              'active': 574,
              'docs': [
                {'id': 574, 'path': file.path}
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

      await until(
          () =>
              edit.evaluate().isNotEmpty &&
              commands.context['editorHasCodeActionsProvider'] == true,
          '$ext code action provider');
      final doc = editor().inputWindow.document;
      final input = tester.widget<EditableText>(edit).controller;
      bool warned() => doc.core.lsp.diagnostics(doc.id).any((marker) =>
          marker['message'] == "Unknown property: 'colr'" &&
          marker['source'] == ext);
      final quick = find.byKey(const ValueKey('quick-input'));
      final preview =
          find.byKey(const ValueKey('workbench-bulk-edit-preview-dialog'));
      final apply =
          find.byKey(const ValueKey('workbench-bulk-edit-preview-apply'));
      Future<void> fixes(String text) async {
        await until(warned, 'real $ext unknownProperties');
        await tester.showKeyboard(edit);
        input.selection =
            TextSelection.collapsed(offset: text.indexOf('colr') + 2);
        await tester.pumpAndSettle();
        final key = defaultTargetPlatform == TargetPlatform.macOS
            ? LogicalKeyboardKey.metaLeft
            : LogicalKeyboardKey.controlLeft;
        await tester.sendKeyDownEvent(key);
        await tester.sendKeyEvent(LogicalKeyboardKey.period);
        await tester.sendKeyUpEvent(key);
        await until(() => find.text("Rename to 'color'").evaluate().isNotEmpty,
            '$ext quick fixes via shortcut');
        await tester.pumpAndSettle();
        expect(
            find.descendant(
                of: quick, matching: find.textContaining("Rename to '")),
            findsNWidgets(3));
        for (final name in ['color', 'clear', 'clip']) {
          expect(find.text("Rename to '$name'"), findsOneWidget);
        }
      }

      await fixes(source);
      final previousVersion = doc.version;
      input.value = TextEditingValue(
          text: draft,
          selection:
              TextSelection.collapsed(offset: draft.indexOf('colr') + 2));
      await until(() => doc.version > previousVersion,
          'draft modified with picker open');
      await tester.tap(find.text("Rename to 'color'"));
      await tester.pumpAndSettle();
      expect(quick, findsNothing);
      expect(preview, findsNothing);
      expect(doc.resync().content, draft);

      await fixes(draft);
      await tester.tap(find.text("Rename to 'color'"));
      await until(() => preview.evaluate().isNotEmpty, 'preview exact version');
      await tester.pumpAndSettle();
      await tester.tap(apply);
      await until(
          () =>
              doc.resync().content == draft.replaceFirst('colr', 'color') &&
              !warned(),
          'fresh fix clears marker');
      // The diagnostic can clear before the Material dialog exit animation.
      await tester.pumpAndSettle();
      expect(preview, findsNothing);
      expect(doc.isDirty, isTrue);
      expect(file.readAsBytesSync(), bytes);
      await run('editor.undo');
      await until(() => doc.resync().content == draft && warned(),
          'restore original marker with one undo');
      expect(doc.isDirty, isTrue);

      await run(
          writeSettingsJsonCommandId,
          SettingsJsonWrite(
              SettingsJsonScope.user,
              JsoncPropertyEdit.set(
                  ['$ext.lint.unknownProperties'], 'ignore')));
      await until(() => !warned(), 'lint off clears $ext marker');
      await tester.showKeyboard(edit);
      input.selection =
          TextSelection.collapsed(offset: draft.indexOf('colr') + 2);
      await tester.pump();
      await run('editor.action.quickFix');
      expect(quick, findsNothing);
      expect(preview, findsNothing);
      expect(doc.resync().content, draft);
      await run('editor.undo');
      expect(doc.resync().content, source);
      expect(doc.isDirty, isFalse);
      expect(file.readAsBytesSync(), bytes);
    }, skip: !native);
  }
}
