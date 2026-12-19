import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';
import 'package:alula_app/workbench/window_user_data_profiles.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);
  final native = Directory(p.join('..', 'scripts', 'html-language-server',
              'node_modules', 'vscode-json-languageservice'))
          .existsSync() &&
      File(p.join(
              'native', 'tsserver', Platform.isWindows ? 'node.exe' : 'node'))
          .existsSync();
  const source = '{\n// 🌟\n"greet":{"scope":"css","prefix":"hi",},\n}\n';
  for (final variant in ['global', 'user', 'ordinary']) {
    testWidgets(
        '$variant snippets schema follows the resource through language changes',
        (tester) async {
      final scratch =
          Directory.systemTemp.createTempSync('alula-snippet-schema-');
      final root = p.join(scratch.path, 'root');
      final profile =
          UserDataProfile.defaultProfile(p.join(scratch.path, 'profile'));
      final profiles = UserDataProfileStore(profile);
      final sessionPath = p.join(scratch.path, 'session.json');
      final path = switch (variant) {
        'global' => p.join(root, 'sample.code-snippets'),
        'user' => p.join(profile.snippetsDirectory, 'css.json'),
        _ => p.join(root, 'snippets', 'css.json'),
      };
      Directory(root).createSync(recursive: true);
      String disk(String text) => '\uFEFF${text.replaceAll('\n', '\r\n')}';
      File write(String path, String text) => File(path)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);
      final file = write(path, disk(source));
      write(
          profile.settingsPath,
          jsonEncode({
            'editor.defaultFormatter': 'vscode.json-language-features',
            'editor.detectIndentation': false,
            'editor.tabSize': 2,
            'editor.insertSpaces': true,
            'editor.quickSuggestions': false,
            'json.schemaDownload.enable': false,
          }));
      final window = (await tester
          .runAsync(() => WindowUserDataProfiles.load(profiles, sessionPath)))!;
      final trust =
          WorkspaceTrustStore(applicationDataDirectory: profile.location);
      await tester.runAsync(() => trust.setTrust(root, trusted: true));
      final session = SessionStore(path: sessionPath)
        ..save({
          'v': 1,
          'workspace': root,
          'focused': 'editor',
          'workbench.editor.useModal': 'off',
          'groups': [
            {
              'region': 'editor',
              'active': 576001,
              'docs': [
                {'id': 576001, 'path': path},
              ],
            },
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
          autoFolder: root,
          useDesktopStartupEditor: true,
          workspaceTrustStore: trust,
          windowProfiles: window,
          onCommandServiceReady: (service) => commands = service,
          layoutStore:
              LayoutStore(path: p.join(profile.location, 'layout.json')),
          sessionStore: session,
          keybindingsStore: KeybindingsStore(path: profile.keybindingsPath),
          recentHistoryPath: p.join(profile.location, 'recent.json'),
        ),
      ));
      Future<void> until(bool Function() ready, String reason) async {
        for (var count = 0; count < 450 && !ready(); count++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 12)));
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(ready(), isTrue, reason: reason);
      }

      Future<void> execute(String id, [Object? arguments]) async {
        CommandExecutionStatus? result;
        final pending = commands
            .execute(id, arguments: arguments)
            .then((value) => result = value);
        await until(() => result != null, id);
        expect(await pending, CommandExecutionStatus.executed);
      }

      final field = find.byType(RustTextInputField).first;
      AlulaDoc document() =>
          tester.widget<RustTextInputField>(field).inputWindow.document;
      final core = AlulaCore.load();
      await until(
          () =>
              field.evaluate().isNotEmpty &&
              document().resync().content == source &&
              core.lsp.completionProvider(document().id).supported,
          'native JSON service attached to the real configuration file');
      final doc = document();
      List<Map<String, Object?>> markers() => core.lsp.diagnostics(doc.id);

      String? language() => tester.widget<RustTextInputField>(field).languageId;
      bool has(String fragment) =>
          markers().any((m) => (m['message'] as String).contains(fragment));
      final user = variant == 'user';
      if (variant == 'ordinary') {
        expect(language(), 'json');
        await until(
            () => has('Comments are not permitted') && has('Trailing comma'),
            'unrelated snippets folder is strict JSON');
        expect(has('body'), isFalse);
        expect(has('scope'), isFalse);
        expect(file.readAsBytesSync(), utf8.encode(disk(source)));
        return;
      }
      Future<void> verify(String expectedLanguage) async {
        await until(
            () =>
                language() == expectedLanguage &&
                has('body') &&
                (!user || has('scope')),
            '$expectedLanguage service uses the resource schema');
        expect(has('scope'), user);
        expect(markers(), hasLength(user ? 2 : 1));
        expect(has('Comments are not permitted'), isFalse);
        expect(has('Trailing comma'), isFalse);
      }

      await verify('snippets');
      const change = 'workbench.action.editor.changeLanguageMode';
      await execute(change, 'plaintext');
      await until(
          () =>
              language() == 'plaintext' &&
              !core.lsp.completionProvider(doc.id).supported,
          'plaintext detaches the JSON service');
      await execute(change, 'json');
      await verify('json');
      await execute(change, 'snippets');
      await verify('snippets');
      expect(document().id, doc.id);
      final edit =
          find.descendant(of: field, matching: find.byType(EditableText)).first;
      final valid = source
          .replaceFirst('"scope":"css",', user ? '' : '"scope":"css",')
          .replaceFirst('"prefix":"hi",', '"prefix":"hi","body":["hello 🌟"],');
      await tester.enterText(edit, valid);
      await until(() => doc.resync().content == valid && markers().isEmpty,
          'valid snippet clears the body and scope diagnostics');
      expect(doc.isDirty, isTrue);
      await execute('editor.action.formatDocument');
      await until(
          () => doc.resync().content != valid, 'snippet document formatted');
      final formatted = doc.resync().content;
      expect(formatted, contains('// 🌟'));
      expect(formatted, contains('  "greet": {'));
      expect(formatted, contains('    "body": ['));
      expect(formatted, contains('hello 🌟'));
      expect(formatted.contains('"scope"'), !user);
      await execute('editor.undo');
      expect(doc.resync().content, valid);
      await execute('editor.redo');
      expect(doc.resync().content, formatted);
      expect(file.readAsBytesSync(), utf8.encode(disk(source)));
      await execute(saveFileCommandId);
      final expected = base64Encode(utf8.encode(disk(formatted)));
      await until(
          () =>
              !doc.isDirty && base64Encode(file.readAsBytesSync()) == expected,
          'saved UTF-8 BOM and CRLF exactly');
      expect(markers(), isEmpty);
    }, skip: !native);
  }
}
