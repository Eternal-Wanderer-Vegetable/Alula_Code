import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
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
  final native = Directory(p.join('..', 'scripts', 'html-language-server',
              'node_modules', 'vscode-json-languageservice'))
          .existsSync() &&
      File(p.join(
              'native', 'tsserver', Platform.isWindows ? 'node.exe' : 'node'))
          .existsSync();

  testWidgets(
      'JSON and JSONC use current local schemas and preserve saved text',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-json-schema-');
    final profile = p.join(scratch.path, 'profile');
    final left = p.join(scratch.path, 'left [project]');
    final right = p.join(scratch.path, 'right');
    File write(String path, String content) => File(p.join(scratch.path, path))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(content);
    File json(String path, Object content) => write(path, jsonEncode(content));

    File setupSchema(String folder, String choice) {
      json('$folder/.vscode/settings.json', {
        'json.schemas': [
          {
            'fileMatch': [
              r'${workspaceFolder}/*.json',
              r'${workspaceFolder}/*.localdata'
            ],
            'url': './schema/main.json',
          }
        ],
      });
      json('$folder/schema/main.json', {
        'type': 'object',
        'required': ['name'],
        'properties': {
          'mode': {r'$ref': './enum.json'},
          'name': {'type': 'string'},
        },
      });
      return json('$folder/schema/enum.json', {
        'type': 'string',
        'enum': [choice],
        'description': '$choice mode from a local schema',
      });
    }

    final leftValues = setupSchema('left [project]', 'left-fast');
    setupSchema('right', 'right-safe');
    const source = '{\n  // 😀 document\n  "mode":"",\n}\n';
    String disk(String text) => '\uFEFF${text.replaceAll('\n', '\r\n')}';
    final leftDoc = write('left [project]/left-service.json', disk(source));
    final rightSource = source.replaceFirst('😀 document', '😀 right document');
    final rightDoc = write('right/right-service.localdata', disk(rightSource));
    final workspace = json('fixture.code-workspace', {
      'folders': [
        {'path': 'left [project]'},
        {'path': 'right'},
      ],
      'settings': {
        'files.associations': {'*.localdata': 'jsonc'},
        'editor.defaultFormatter': 'vscode.json-language-features',
        'editor.detectIndentation': false,
        'editor.tabSize': 2,
        'editor.insertSpaces': true,
        'editor.quickSuggestions': false,
        'editor.wordBasedSuggestions': 'off',
        'json.schemas': [
          {
            'fileMatch': ['*-service.*'],
            'schema': {
              'required': ['version']
            }
          },
        ],
      },
    });
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile);
    await tester.runAsync(() =>
        trust.setTrustForPaths([left, right, workspace.path], trusted: true));
    final session = SessionStore(path: p.join(profile, 'session.json'))
      ..save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
    final core = AlulaCore.load();

    tester.view.physicalSize = const Size(1560, 1080);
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
        autoFolder: workspace.path,
        useDesktopStartupEditor: true,
        workspaceTrustStore: trust,
        onCommandServiceReady: (service) => commands = service,
        layoutStore: LayoutStore(path: p.join(profile, 'layout.json')),
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: p.join(profile, 'keys.json')),
        recentHistoryPath: p.join(profile, 'recent.json'),
      ),
    ));

    Future<void> until(bool Function() ready, String reason) async {
      for (var count = 0; count < 400 && !ready(); count++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 13)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(ready(), isTrue, reason: reason);
    }

    Future<void> execute(String command, {Object? arguments}) async {
      CommandExecutionStatus? result;
      final pending = commands
          .execute(command, arguments: arguments)
          .then((value) => result = value);
      await until(() => result != null, command);
      expect(await pending, CommandExecutionStatus.executed);
    }

    final fields = find.byType(RustTextInputField);
    final field = fields.first;
    final editable =
        find.descendant(of: field, matching: find.byType(EditableText)).first;
    TextEditingController controller() =>
        tester.widget<EditableText>(editable).controller;
    AlulaDoc document() =>
        tester.widget<RustTextInputField>(field).inputWindow.document;
    String text() => document().resync().content;
    String status(String root) =>
        core.lsp.workspaceStatus(root, family: WorkspaceLspFamily.json).state;
    Map<String, Object?>? marker(int id, String part) => core.lsp
        .diagnostics(id)
        .where((row) => (row['message'] as String).contains(part))
        .firstOrNull;

    Future<int> open(File file) async {
      final label = find.text(p.basename(file.path)).hitTestable();
      await until(
          () => label.evaluate().isNotEmpty, 'Explorer has ${file.path}');
      await tester.tap(label.first);
      await until(
          () =>
              fields.evaluate().isNotEmpty &&
              editable.evaluate().isNotEmpty &&
              controller().text ==
                  (file.path == leftDoc.path ? source : rightSource) &&
              core.lsp.completionProvider(document().id).supported,
          'native JSON completion provider attached to ${file.path}');
      await execute('workbench.action.pinEditor');
      return document().id;
    }

    Future<void> caret(int advance) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.showKeyboard(editable);
      final selection = controller().text.indexOf('"mode":"') + advance;
      tester.testTextInput.updateEditingValue(controller().value.copyWith(
            selection: TextSelection.collapsed(offset: selection),
          ));
      await tester.pump();
    }

    Finder suggestion(String label) => find.byWidgetPredicate((widget) =>
        widget is ListTile &&
        widget.title is Text &&
        (widget.title as Text).data == '"$label"');
    Future<void> suggest(String label) async {
      await caret(8);
      await execute('editor.completion');
      await until(() => suggestion(label).evaluate().isNotEmpty,
          'native enum suggests $label');
    }

    final leftId = await open(leftDoc);
    expect(text(), source);
    await until(() => marker(leftId, 'left-fast') != null,
        'root-local schema resolved');
    expect(status(left), 'ready');
    expect(status(right), 'idle');
    expect(marker(leftId, 'Missing property "name"')?['severity'], 2);
    expect(marker(leftId, 'Missing property "version"')?['severity'], 2);
    expect(marker(leftId, 'Comments are not permitted')?['line'], 1);
    expect(marker(leftId, 'Comments are not permitted')?['character'], 2);
    expect(marker(leftId, 'Trailing comma')?['severity'], 1);
    await suggest('left-fast');

    await caret(8);
    await execute('editor.action.showHover');
    await until(
      () => find
          .textContaining('left-fast mode from a local schema',
              findRichText: true)
          .evaluate()
          .isNotEmpty,
      'hover uses the relative schema description',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    final rightId = await open(rightDoc);
    expect(rightId, isNot(leftId));
    expect(text(), rightSource);
    await until(() => marker(rightId, 'right-safe') != null,
        'the second root resolves its own schema');
    expect(marker(rightId, 'left-fast'), isNull);
    expect(marker(rightId, 'Comments are not permitted'), isNull);
    expect(marker(rightId, 'Trailing comma')?['severity'], 2);
    expect(status(right), 'ready');

    await execute('workbench.action.editor.changeLanguageMode',
        arguments: 'json');
    await until(() => marker(rightId, 'Comments are not permitted') != null,
        'switching the language to JSON changes the syntax diagnostics');
    expect(marker(rightId, 'Trailing comma')?['severity'], 1);
    await execute('workbench.action.editor.changeLanguageMode',
        arguments: 'jsonc');
    await until(
        () =>
            marker(rightId, 'Trailing comma')?['severity'] == 2 &&
            marker(rightId, 'Comments are not permitted') == null,
        'JSONC restores warning severity on the same text');

    leftValues.writeAsStringSync(jsonEncode({
      'type': 'string',
      'enum': ['left-reloaded'],
      'description': 'Updated local schema',
    }));
    await until(() => marker(leftId, 'left-reloaded') != null,
        'schema watcher refreshes diagnostics for a background document');
    expect(marker(leftId, 'left-fast'), isNull);
    expect(marker(rightId, 'right-safe'), isNotNull);

    expect(await open(leftDoc), leftId);
    await suggest('left-reloaded');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await execute('editor.action.formatDocument');
    final formatted = text();
    expect(formatted, contains('  "mode": "",'));
    expect(formatted, contains('// 😀 document'));
    expect(leftDoc.readAsBytesSync(), utf8.encode(disk(source)));
    await execute(saveFileCommandId);
    final expected = base64Encode(utf8.encode(disk(formatted)));
    await until(() => base64Encode(leftDoc.readAsBytesSync()) == expected,
        'JSON formatting preserves the UTF-8 BOM and CRLF on save');

    await tester.pumpWidget(const SizedBox.shrink());
    await until(() => status(left) == 'idle' && status(right) == 'idle',
        'closing the workspace releases both JSON services');
  }, skip: !native);
}
