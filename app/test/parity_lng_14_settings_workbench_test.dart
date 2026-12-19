import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/profile_extension_state.dart';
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

  testWidgets(
      'native settings schema follows resource scope and profile contributions',
      (tester) async {
    final scratch =
        Directory.systemTemp.createTempSync('alula-settings-native-');
    final left = p.join(scratch.path, 'left');
    final right = p.join(scratch.path, 'right');
    final defaultProfile =
        UserDataProfile.defaultProfile(p.join(scratch.path, 'profile'));
    final profiles = UserDataProfileStore(defaultProfile);
    final journal = p.join(scratch.path, 'session.json');
    final named = (await tester
        .runAsync(() => profiles.save(name: '其他档案', icon: 'book')))!;
    File write(String path, String body) => File(path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(body);
    String disk(String text) => '\uFEFF${text.replaceAll('\n', '\r\n')}';
    const userSource =
        '{\n  // 😀 user\n  "workbench.editor.useModal": "off",\n'
        '  "demo.fixture.level": 99,\n  "demo.fixture.mode": "bad",\n'
        '  "git.githubAuthentication": true,\n  "unknown.future": true,\n}\n';
    final user = write(defaultProfile.settingsPath, disk(userSource));
    write(named.settingsPath,
        disk(userSource.replaceFirst('😀 user', '😀 named')));
    const folderSource = '{\n  // 😀 folder\n  "editor.tabSize": "wide",\n'
        '  "window.openFoldersInNewWindow": "on",\n'
        '  "[json]": { "editor.wordWrap": "bad" },\n}\n';
    final folder =
        write(p.join(left, '.vscode', 'settings.json'), disk(folderSource));
    const rightSource = '{\n  // 😀 second root\n  "editor.tabSize": false,\n'
        '  "[json]": { "editor.wordWrap": "on" },\n}\n';
    final secondFolder =
        write(p.join(right, '.vscode', 'settings.json'), disk(rightSource));
    const workspaceSource = '{\n  // 😀 workspace\n'
        '  "folders": [{"path":"left"}, {"path":"right","na":"second"}],\n'
        '  "settings": {"editor.tabSize": "wide"},\n'
        '  "extensions": {"recommendations": [7]},\n'
        '  "tasks": {"version": "9.0.0", "editor.tabSize": "unrelated"},\n'
        '  "launch": {"configurations": false},\n  "futureSection": true,\n}\n';
    final workspace = write(
        p.join(scratch.path, 'fixture.code-workspace'), disk(workspaceSource));
    write(
        p.join(profiles.localExtensionsDirectory, 'fixture', 'package.json'),
        jsonEncode({
          'publisher': 'demo',
          'name': 'fixture',
          'version': '1.0.0',
          'contributes': {
            'configuration': [
              {
                'properties': {
                  'demo.fixture.level': {
                    'type': 'integer',
                    'minimum': 1,
                    'maximum': 10
                  },
                  'demo.fixture.mode': {
                    'type': 'string',
                    'enum': ['safe', 'fast']
                  },
                },
              },
            ],
          },
        }));
    const selection =
        ProfileExtensionSelection(id: 'demo.fixture', version: '1.0.0');
    Future<void> enable(bool enabled) async {
      await tester.runAsync(() =>
          profiles.setExtensionEnabled(defaultProfile.id, selection, enabled));
    }

    await enable(true);
    final trust =
        WorkspaceTrustStore(applicationDataDirectory: defaultProfile.location);
    await tester.runAsync(() =>
        trust.setTrustForPaths([left, right, workspace.path], trusted: true));
    final core = AlulaCore.load();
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
    Future<void> mount(WindowUserDataProfiles window) async {
      final profile = window.current;
      final session = SessionStore(path: journal)
        ..save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: workspace.path,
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
    }

    Future<void> until(bool Function() ready, String reason) async {
      for (var count = 0; count < 520 && !ready(); count++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(ready(), isTrue, reason: reason);
    }

    Future<void> execute(String id) async {
      CommandExecutionStatus? result;
      final pending = commands.execute(id).then((value) => result = value);
      await until(() => result != null, id);
      expect(await pending, CommandExecutionStatus.executed);
    }

    Future<AlulaDoc> editor(String text) async {
      final field = find.byType(RustTextInputField).first;
      AlulaDoc current() =>
          tester.widget<RustTextInputField>(field).inputWindow.document;
      await until(
          () =>
              field.evaluate().isNotEmpty &&
              current().resync().content == text &&
              core.lsp.completionProvider(current().id).supported,
          'the real JSONC service is attached to the requested settings file');
      return current();
    }

    List<Map<String, Object?>> markers(AlulaDoc doc) =>
        core.lsp.diagnostics(doc.id);
    List<Map<String, Object?>> onLine(AlulaDoc doc, int line) =>
        markers(doc).where((item) => item['line'] == line).toList();
    Future<List<String>> labels(AlulaDoc doc, int offset) async {
      final response = await tester
          .runAsync(() => core.lsp.completion(doc.id, offset, timeoutMs: 3000));
      expect(response, isNotNull);
      return response!.items;
    }

    final initial = (await tester
        .runAsync(() => WindowUserDataProfiles.load(profiles, journal)))!;
    await mount(initial);
    await tester.pumpAndSettle();
    await execute('workbench.action.openSettingsJson');
    final userDoc = await editor(userSource);
    await until(
        () => onLine(userDoc, 3).isNotEmpty && onLine(userDoc, 4).isNotEmpty,
        'enabled profile contributes a numeric range and enumeration to the native service');
    expect(onLine(userDoc, 3), hasLength(1));
    expect(onLine(userDoc, 4), hasLength(1));
    expect(onLine(userDoc, 5), isEmpty);
    expect(onLine(userDoc, 6), isEmpty);
    final choices = await labels(userDoc, userSource.indexOf('"bad"') + 1);
    expect(choices, containsAll(['"safe"', '"fast"']));
    await execute('workbench.actions.view.toggleProblems');
    expect(find.textContaining('值应小于或等于 10'), findsOneWidget);
    expect(find.textContaining('maximum of 10'), findsNothing);
    await execute(focusActiveEditorGroupCommandId);
    final edited = userSource.replaceFirst(
        '"unknown.future": true', '"unknown.future": false');
    final input = find
        .descendant(
          of: find.byType(RustTextInputField).first,
          matching: find.byType(EditableText),
        )
        .first;
    await tester.enterText(input, edited);
    await until(
        () => userDoc.resync().content == edited, 'the edit reached Rust');
    await execute(saveFileCommandId);
    final saved = base64Encode(utf8.encode(disk(edited)));
    await until(() => base64Encode(user.readAsBytesSync()) == saved,
        'saving retains comments, BOM, CRLF and the unknown setting');
    await enable(false);
    await until(() => onLine(userDoc, 3).isEmpty && onLine(userDoc, 4).isEmpty,
        'catalog changes remove the contributions without changing the text');
    expect(user.readAsBytesSync(), utf8.encode(disk(edited)));

    await execute('workbench.action.openWorkspaceSettingsFile');
    final workspaceDoc = await editor(workspaceSource);
    await until(() => onLine(workspaceDoc, 6).isNotEmpty,
        'native JSON validates the workspace configuration envelope');
    for (final line in [3, 4, 5, 6]) {
      expect(onLine(workspaceDoc, line), hasLength(1));
    }
    final folderChoices =
        await labels(workspaceDoc, workspaceSource.indexOf('"na"') + 3);
    expect(folderChoices, contains('"name"'));
    expect(workspace.readAsBytesSync(), utf8.encode(disk(workspaceSource)));

    Future<AlulaDoc> openFolderSettings(String name, String source) async {
      final pick = commands.execute('workbench.action.openFolderSettingsFile');
      final choice = find.descendant(
        of: find.byKey(const ValueKey('quick-input')),
        matching: find.text(name),
      );
      await until(() => choice.evaluate().length == 1, 'root selector appears');
      await tester.tap(choice);
      await tester.pumpAndSettle();
      expect(await pick, CommandExecutionStatus.executed);
      return editor(source);
    }

    final folderDoc = await openFolderSettings('left', folderSource);
    await until(() => onLine(folderDoc, 4).isNotEmpty,
        'the language override is validated');
    expect(onLine(folderDoc, 2), hasLength(1));
    expect(onLine(folderDoc, 3), isEmpty);
    expect(folder.readAsBytesSync(), utf8.encode(disk(folderSource)));
    final secondDoc = await openFolderSettings('right', rightSource);
    await until(() => onLine(secondDoc, 2).isNotEmpty,
        'changing roots selects the second folder settings document');
    expect(onLine(secondDoc, 2), hasLength(1));
    expect(onLine(secondDoc, 3), isEmpty);
    expect(secondFolder.readAsBytesSync(), utf8.encode(disk(rightSource)));

    await enable(true);
    await tester.pumpWidget(const SizedBox.shrink());
    await until(
        () =>
            core.lsp
                .workspaceStatus(left, family: WorkspaceLspFamily.json)
                .state ==
            'idle',
        'the outgoing profile releases its settings worker');
    await tester.runAsync(() => initial.activate(named.id, () async {}));
    final incoming = (await tester
        .runAsync(() => WindowUserDataProfiles.load(profiles, journal)))!;
    expect(incoming.current.id, named.id);
    await mount(incoming);
    await tester.pumpAndSettle();
    await execute('workbench.action.openSettingsJson');
    final namedDoc =
        await editor(userSource.replaceFirst('😀 user', '😀 named'));
    final namedChoices =
        await labels(namedDoc, userSource.indexOf('"bad"') + 2);
    expect(namedChoices, isNot(contains('"safe"')));
    expect(onLine(namedDoc, 3), isEmpty);
    expect(onLine(namedDoc, 4), isEmpty);
  }, skip: !native);
}
