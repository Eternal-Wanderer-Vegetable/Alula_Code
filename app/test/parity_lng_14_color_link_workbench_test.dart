import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/editor_document_colors.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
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
  for (final language in ['json', 'jsonc']) {
    testWidgets('$language uses schema colors and navigates local references',
        (tester) async {
      const source = '{\n  "😀": 1, "accent": "#aBc", "plain": "#556677",\n'
          '  "defs": {"x": {"type": "string"}},\n'
          '  "item": {"\$ref": "#/defs/x"}\n}';
      final scratch = Directory.systemTemp.createTempSync('alula-json-color-');
      final root = Directory(p.join(scratch.path, 'site'))..createSync();
      final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
      final input = File(p.join(root.path, 'fixture.$language'));
      final disk = utf8.encode('\ufeff${source.replaceAll('\n', '\r\n')}');
      input.writeAsBytesSync(disk);
      final settings = File(p.join(profile.path, 'settings.json'));
      void setOptions(bool enabled) {
        settings.writeAsStringSync(jsonEncode({
          'editor.quickSuggestions': false,
          'editor.defaultColorDecorators': 'never',
          'editor.colorDecoratorsActivatedOn': 'click',
          'editor.colorDecorators': enabled,
          'json.schemas': [
            {
              'fileMatch': ['*.$language'],
              'schema': {
                'type': 'object',
                'properties': {
                  'accent': {'type': 'string', 'format': 'color-hex'}
                },
              }
            }
          ]
        }));
      }

      setOptions(true);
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
              'active': 440001,
              'docs': [
                {'id': 440001, 'path': input.path},
              ],
            }
          ],
        });

      tester.view.physicalSize = const Size(1560, 1120);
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
        ),
      ));

      Future<void> until(bool Function() predicate, String description) async {
        for (var count = 0; count < 400 && !predicate(); count++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)));
          await tester.pump(const Duration(milliseconds: 18));
        }
        expect(predicate(), isTrue, reason: description);
      }

      Future<void> execute(String command) async {
        CommandExecutionStatus? result;
        final requested =
            commands.execute(command).then((value) => result = value);
        await until(() => result != null, command);
        expect(await requested, CommandExecutionStatus.executed);
      }

      final fields = find.byType(RustTextInputField);
      final edit = find
          .descendant(of: fields.first, matching: find.byType(EditableText))
          .first;
      AlulaDoc document() =>
          tester.widget<RustTextInputField>(fields.first).inputWindow.document;
      TextEditingController controller() =>
          tester.widget<EditableText>(edit).controller;
      String text() => document().resync().content;
      final swatches = find.byType(EditorColorSwatch);
      await until(
          () => fields.evaluate().isNotEmpty && swatches.evaluate().length == 1,
          'only the schema color has a decoration');
      final item = tester.widget<EditorColorSwatch>(swatches.first).item;
      expect(item.fromServer, isTrue);
      expect(item.start, source.indexOf('"#aBc"'));
      expect(text(), source);
      await tester.tap(swatches.first);
      await until(() => find.text('#aabbcc').evaluate().isNotEmpty,
          'native color presentation');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(text(), source);
      await tester.pump();
      await tester.tap(swatches.first);
      await until(
          () => find.text('#aabbcc').evaluate().isNotEmpty, 'picker reopened');
      await tester.tap(find.byKey(const ValueKey('editor-color-apply')));
      await until(() => text() == source.replaceFirst('#aBc', '#aabbcc'),
          'one quoted literal changed');
      await execute('editor.undo');
      await until(() => text() == source, 'one undo restores exact source');

      Future<void> jump() async {
        await tester.showKeyboard(edit);
        tester.testTextInput.updateEditingValue(controller().value.copyWith(
            selection: TextSelection.collapsed(
                offset: text().indexOf('#/defs/x') + 3)));
        await tester.pump();
        await execute('editor.action.openLink');
        await until(
            () =>
                controller().selection.extentOffset ==
                text().indexOf('{"type"'),
            'resolve the UTF-16 target on the active draft');
      }

      await jump();
      await tester.showKeyboard(edit);
      final changed = source.replaceFirst('"defs":', '\n  "defs":');
      tester.testTextInput.updateEditingValue(TextEditingValue(
          text: changed,
          selection:
              TextSelection.collapsed(offset: changed.indexOf('"defs"'))));
      await tester.pump();
      await until(() => text() == changed, 'target shifts by one line');
      await jump();
      await execute('editor.undo');
      await until(
          () => text() == source, 'navigation did not add a text undo step');
      setOptions(false);
      await until(
          () => swatches.evaluate().isEmpty, 'disabled color decorations');
      expect(input.readAsBytesSync(), disk);
    }, skip: !native);
  }
}
