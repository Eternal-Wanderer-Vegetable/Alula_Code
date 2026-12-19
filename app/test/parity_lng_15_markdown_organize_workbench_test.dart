import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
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

  const source =
      '# Scope Alpha\n\n![logo](./logo.png)\n\n[bad](#missing)\n\n## Nested\n\n[text][b]\n\n[b]: ./notes.md\n[a]: ./notes.md\n\n[go](./notes.md)';
  const kind = 'source.organizeLinkDefinitions';
  const command = 'editor.action.sourceAction';
  const draft =
      '🌟 [beta][b] [alpha][a] [bad][missing]\n\n[b]: b.md\n[a]: a.md\n[c]: unused.md\n';
  const sorted =
      '🌟 [beta][b] [alpha][a] [bad][missing]\n\n[a]: a.md\n[b]: b.md\n';
  for (final mode in ['manual', 'explicit', 'never']) {
    testWidgets('Markdown organize definitions with $mode actions',
        (tester) async {
      final scratch = Directory.systemTemp.createTempSync('alula-md-organize-');
      final root = Directory(p.join(scratch.path, 'site'))..createSync();
      final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
      final bytes = utf8.encode('\ufeff${source.replaceAll('\n', '\r\n')}');
      final file = File(p.join(root.path, 'test.md'))..writeAsBytesSync(bytes);
      File(p.join(profile.path, 'settings.json')).writeAsStringSync(jsonEncode({
        'editor.quickSuggestions': false,
        if (mode != 'manual')
          '[markdown]': {
            'editor.codeActionsOnSave': {
              if (mode == 'never') 'source': 'explicit',
              kind: mode,
            }
          }
      }));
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
              'active': 577,
              'docs': [
                {'id': 577, 'path': file.path}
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
          'Markdown code action provider');
      final doc = editor().inputWindow.document;
      final input = tester.widget<EditableText>(edit).controller;
      final quick = find.byKey(const ValueKey('quick-input'));
      final preview =
          find.byKey(const ValueKey('workbench-bulk-edit-preview-dialog'));
      final apply =
          find.byKey(const ValueKey('workbench-bulk-edit-preview-apply'));
      final action = find.text('Organize link definitions');
      String text() => doc.resync().content;
      if (mode != 'manual') {
        await tester.enterText(edit, draft);
        await until(
            () => text() == draft && doc.isDirty, 'unsaved markdown draft');
        await run(saveFileCommandId);
        final expected = mode == 'explicit' ? sorted : draft;
        await until(() => !doc.isDirty, 'explicit save completed');
        expect(text(), expected);
        expect(preview, findsNothing);
        expect(quick, findsNothing);
        final saved = utf8.encode('\ufeff${expected.replaceAll('\n', '\r\n')}');
        expect(file.readAsBytesSync(), saved);
        await run('editor.undo');
        expect(text(), mode == 'explicit' ? draft : source);
        expect(doc.isDirty, isTrue);
        expect(file.readAsBytesSync(), saved);
        return;
      }

      await run('editor.action.quickFix');
      expect(action, findsNothing);
      expect(quick, findsNothing);
      CommandExecutionStatus? status;
      Future<void> open({bool exact = true}) async {
        status = null;
        commands
            .execute(command, arguments: exact ? {'kind': kind} : null)
            .then((value) => status = value);
        await until(() => action.evaluate().isNotEmpty, 'one source action');
        await tester.pumpAndSettle();
        expect(action, findsOneWidget);
        expect(find.text(kind), findsOneWidget);
      }

      Future<void> finished() async {
        await until(() => status != null, 'source action completed');
        await tester.pumpAndSettle();
        expect(status, CommandExecutionStatus.executed);
        expect(preview, findsNothing);
        expect(quick, findsNothing);
      }

      await open(exact: false);
      await tester.tap(action);
      await until(() => preview.evaluate().isNotEmpty,
          'manual action resolves to preview');
      await tester.pumpAndSettle();
      await tester.tap(apply);
      await finished();
      final body = source.replaceFirst('[b]: ./notes.md\n[a]: ./notes.md', '');
      final organized = '$body\n\n[b]: ./notes.md';
      expect(text(), organized);
      expect(doc.isDirty, isTrue);
      expect(file.readAsBytesSync(), bytes);
      await run('editor.undo');
      expect(text(), source);
      expect(doc.isDirty, isFalse);

      await open();
      const unresolved = '# No definitions\n[bad][missing]';
      input.value = const TextEditingValue(
          text: unresolved, selection: TextSelection.collapsed(offset: 0));
      await until(
          () => text() == unresolved, 'draft changes while the picker is open');
      await tester.tap(action);
      await finished();
      expect(text(), unresolved);
      final version = doc.version;
      await open();
      await tester.tap(action);
      await finished();
      expect(doc.version, version);
      expect(text(), unresolved);
      await run('editor.undo');
      expect(text(), source);
      expect(file.readAsBytesSync(), bytes);
    }, skip: !native);
  }
}
