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
      'extension editing uses provider diagnostics, fixes, language defaults and NLS',
      (tester) async {
    const source = '{"name":"demo😀","engines":{"vscode":"^1.75.0"},\n'
        '"activationEvents":["onCommand:demo","*"],"displayName":"%title%",\n'
        '"contributes":{"commands":[{"command":"demo","title":"Test"}],"configurationDefaults":{"[ja]":{}}}}';
    final scratch = Directory.systemTemp.createTempSync('alula-ext-');
    final root = Directory(p.join(scratch.path, '修复😀'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    File write(Directory parent, String name, String text) =>
        File(p.join(parent.path, name))..writeAsStringSync(text);

    String disk(String text) => '\ufeff${text.replaceAll('\n', '\r\n')}';
    final left = Directory(p.join(root.path, 'left'))..createSync();
    Directory(p.join(root.path, 'right')).createSync();
    final workspace = write(
        root,
        'ext.code-workspace',
        jsonEncode({
          'folders': [
            {'path': 'left'},
            {'path': 'right'}
          ]
        }));

    final inputFile = write(left, 'package.json', disk(source));

    const localized = '{"name":"😀","title":"Display name"}';
    write(left, 'package.nls.json', disk(localized));
    write(profile, 'settings.json', '{"json.schemaDownload.enable":false}');
    final core = AlulaCore.load();
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'workspaceFile': workspace.path,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 435001,
            'docs': [
              {'id': 435001, 'path': inputFile.path}
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1540, 1120);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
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

    Future<void> until(bool Function() condition, String reason) async {
      for (var pass = 0; !condition() && pass < 620; pass++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(condition(), isTrue, reason: reason);
    }

    Future<void> execute(String id) async {
      CommandExecutionStatus? status;
      final result = commands.execute(id).then((value) => status = value);
      await until(() => status != null, id);
      expect(await result, CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    final editor = find.byType(RustTextInputField).first;
    final editable =
        find.descendant(of: editor, matching: find.byType(EditableText)).first;
    TextEditingController controller() =>
        tester.widget<EditableText>(editable).controller;
    AlulaDoc document() =>
        tester.widget<RustTextInputField>(editor).inputWindow.document;
    await until(() => editable.evaluate().isNotEmpty, 'open source');
    await tester.showKeyboard(editable);

    Future<void> caret(int offset) async {
      await tester.showKeyboard(editable);
      tester.testTextInput.updateEditingValue(controller()
          .value
          .copyWith(selection: TextSelection.collapsed(offset: offset)));
      await tester.pump();
    }

    String text() => document().resync().content;
    final id = document().id;
    bool diagnosed() => core.lsp.diagnostics(id).any((d) =>
        d['message'].toString().contains('activation event can be removed'));
    await until(diagnosed, 'extension linter attaches');
    expect(text(), source);
    await caret(source.indexOf('[ja]') + 3);
    await execute('editor.completion');
    final js = find.byWidgetPredicate((w) =>
        w is ListTile &&
        w.title is Text &&
        (w.title as Text).data == 'javascript');
    await until(() => js.evaluate().isNotEmpty, 'language override candidates');
    await tester.tap(js);
    await until(() => text() == source.replaceFirst('[ja]', '[javascript]'),
        'replace through closing quote');
    await execute('editor.undo');
    await until(() => text() == source && diagnosed(), 'undo completion');
    await caret(source.indexOf('onCommand:demo') + 4);
    final fix = commands.execute('editor.action.quickFix');
    final label = find.text('Remove activation event');
    await until(() => label.evaluate().isNotEmpty, 'quick fix');
    await tester.tap(label);
    final apply =
        find.byKey(const ValueKey('workbench-bulk-edit-preview-apply'));
    await until(() => apply.evaluate().isNotEmpty, 'preview activation edit');
    expect(text(), source);
    await tester.tap(apply);
    await until(
        () =>
            text() == source.replaceFirst('"onCommand:demo",', '') &&
            !diagnosed(),
        'remove event without dangling comma');
    expect(await fix, CommandExecutionStatus.executed);
    await execute('editor.undo');
    await until(
        () => text() == source && diagnosed(), 'undo one activation fix');
    expect(inputFile.readAsBytesSync(), utf8.encode(disk(source)));
    await caret(source.indexOf('%title%') + 2);
    await execute('editor.action.revealDefinition');
    await until(
        () =>
            text() == localized &&
            controller().selection.start == localized.indexOf('"title"'),
        'open the NLS key at a UTF-16 position');
    await tester.pumpWidget(const SizedBox.shrink());
    await until(
        () =>
            core.lsp
                .workspaceStatus(left.path, family: WorkspaceLspFamily.json)
                .state ==
            'idle',
        'closing releases JSON process');
  }, skip: !native);
}
