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

const _taskSource = '{\n // 😀 task\n "version":"2.0.0",\n'
    ' "windows":{"command":false},\n'
    ' "tasks":[{"type":"fixture-task","label":"Demo","ticket":"bad"}]\n}\n';
const _launchSource = '{\n // 😀 launch\n "version":"0.2.0",\n'
    ' "configurations":[{"name":"Demo","type":"fixture-debug","request":"launch",'
    '"programPath":"bad-mode","windows":{"cwd":true}}]\n}\n';
const _packageSource =
    '{\n "name":"package-fixture",\n "description":"😀 package",\n'
    ' "scripts":{"build":false}\n}\n';
const _extension =
    ProfileExtensionSelection(id: 'demo.configure', version: '1.0.0');

void main() {
  setUp(mockNativeDragDrop);
  final native = Directory(p.join('..', 'scripts', 'html-language-server',
              'node_modules', 'vscode-json-languageservice'))
          .existsSync() &&
      File(p.join(
              'native', 'tsserver', Platform.isWindows ? 'node.exe' : 'node'))
          .existsSync();
  final variants = ValueVariant({
    'tasks',
    'user-tasks',
    'launch',
    'package',
    'ordinary-tasks',
    'ordinary-launch',
  });

  testWidgets('configuration schema follows the actual file and saves the edit',
      (tester) async {
    final variant = variants.currentValue!;
    final tasks = variant.endsWith('tasks');
    final ordinary = variant.startsWith('ordinary');
    final package = variant == 'package';
    final scratch =
        Directory.systemTemp.createTempSync('alula-config-schemas-');
    final root = p.join(scratch.path, 'root');
    final profile =
        UserDataProfile.defaultProfile(p.join(scratch.path, 'profile'));
    final profiles = UserDataProfileStore(profile);
    final sessionPath = p.join(scratch.path, 'session.json');
    final path = switch (variant) {
      'user-tasks' => profile.tasksPath,
      'package' => p.join(root, 'client', 'package.json'),
      _ => p.join(root, ordinary ? 'examples' : '.vscode',
          tasks ? 'tasks.json' : 'launch.json'),
    };
    final source = package
        ? _packageSource
        : tasks
            ? _taskSource
            : _launchSource;
    String disk(String text) => '\uFEFF${text.replaceAll('\n', '\r\n')}';
    File write(String path, String text) => File(path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    final file = write(path, disk(source));
    write(
        p.join(root, '.vscode', 'settings.json'),
        jsonEncode({
          'editor.defaultFormatter': 'vscode.json-language-features',
          'editor.detectIndentation': false,
          'editor.tabSize': 2,
          'editor.insertSpaces': true,
          'json.schemaDownload.enable': false,
          'json.schemas': [
            {
              'url': 'https://www.schemastore.org/package',
              'schema': {
                'properties': {
                  'scripts': {
                    'properties': {
                      'build': {
                        'type': 'string',
                        'enum': ['build-ok'],
                        'description':
                            'Controlled package script documentation',
                      },
                    },
                  },
                },
              },
            },
          ],
        }));
    write(
        p.join(profiles.localExtensionsDirectory, 'configure', 'package.json'),
        jsonEncode({
          'publisher': 'demo',
          'name': 'configure',
          'version': '1.0.0',
          'contributes': {
            'taskDefinitions': [
              {
                'type': 'fixture-task',
                'required': ['ticket'],
                'properties': {
                  'ticket': {
                    'type': 'string',
                    'enum': ['ready', 'done']
                  },
                },
              },
            ],
            'debuggers': [
              {
                'type': 'fixture-debug',
                'configurationAttributes': {
                  'launch': {
                    'required': ['programPath'],
                    'properties': {
                      'programPath': {
                        'type': 'string',
                        'enum': ['main.fixture', 'alt.fixture'],
                        'description': 'Fixture program path'
                      },
                      'cwd': {'type': 'string'},
                    },
                  },
                },
              },
            ],
          },
        }));
    await tester.runAsync(
        () => profiles.setExtensionEnabled(profile.id, _extension, true));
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
            'active': 447001,
            'docs': [
              {'id': 447001, 'path': path},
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
        layoutStore: LayoutStore(path: p.join(profile.location, 'layout.json')),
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

    Future<void> execute(String id) async {
      CommandExecutionStatus? result;
      final pending = commands.execute(id).then((value) => result = value);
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
    if (ordinary) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 400)));
      expect(markers(), isEmpty);
      return;
    }
    await until(
        () => markers().isNotEmpty, 'the invalid configuration is diagnosed');
    if (!package) {
      if (tasks) {
        expect(markers().map((row) => row['line']), containsAll([3, 4]));
      } else {
        expect(markers().where((row) => row['line'] == 3), hasLength(2));
      }
    }
    final hoverKey = package
        ? '"build"'
        : tasks
            ? '"windows"'
            : '"programPath"';
    final hover = await tester.runAsync(() => core.lsp
        .hover(doc.id, source.indexOf(hoverKey) + 2, isCurrent: () => true));
    final documentation = hover?.contents.map((part) => part.text).join('\n');
    expect(
        documentation,
        contains(package
            ? 'Controlled package script documentation'
            : tasks
                ? 'Windows specific'
                : 'Fixture program path'));

    final choice = package
        ? '"build-ok"'
        : tasks
            ? '"ready"'
            : '"main.fixture"';
    final anchor = package
        ? 'false'
        : tasks
            ? '"bad"'
            : '"bad-mode"';
    final caret = source.indexOf(anchor) + 1;
    Future<List<String>> labels() async =>
        (await tester.runAsync(
                () => core.lsp.completion(doc.id, caret, timeoutMs: 3000)))
            ?.items ??
        [];
    expect(await labels(), contains(choice));
    if (!package) {
      await tester.runAsync(
          () => profiles.setExtensionEnabled(profile.id, _extension, false));
      List<String> inactive = await labels();
      for (var count = 0; inactive.contains(choice) && count < 30; count++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 40));
        inactive = await labels();
      }
      expect(inactive, isNot(contains(choice)));
      await tester.runAsync(
          () => profiles.setExtensionEnabled(profile.id, _extension, true));
      List<String> active = await labels();
      for (var count = 0; !active.contains(choice) && count < 30; count++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 40));
        active = await labels();
      }
      expect(active, contains(choice));
    }

    final fixed = package
        ? source.replaceFirst('false', '"build-ok"')
        : tasks
            ? source
                .replaceFirst('false', '"echo demo"')
                .replaceFirst('"bad"', '"ready"')
            : source
                .replaceFirst('"bad-mode"', '"main.fixture"')
                .replaceFirst('true', '"/work"');
    final edit =
        find.descendant(of: field, matching: find.byType(EditableText)).first;
    await tester.enterText(edit, fixed);
    await until(() => doc.resync().content == fixed && markers().isEmpty,
        'fixing the configuration clears the original diagnostics');
    await execute('editor.action.formatDocument');
    await until(() => doc.resync().content != fixed,
        'the native formatter updates the buffer');
    final formatted = doc.resync().content;
    expect(formatted, contains('😀'));
    expect(file.readAsBytesSync(), utf8.encode(disk(source)));
    await execute(saveFileCommandId);
    final expected = base64Encode(utf8.encode(disk(formatted)));
    await until(() => base64Encode(file.readAsBytesSync()) == expected,
        'save reads back the newly formatted UTF-8 with BOM and CRLF');
  }, variant: variants, skip: !native);
}
