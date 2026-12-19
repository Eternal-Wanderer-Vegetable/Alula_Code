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
              'node_modules', 'vscode-markdown-languageservice'))
          .existsSync() &&
      File(p.join(
              'native', 'tsserver', Platform.isWindows ? 'node.exe' : 'node'))
          .existsSync();

  testWidgets(
      'Markdown Outline, definition and file references use the native service',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-md-workbench-');
    final profile = p.join(scratch.path, 'profile');
    final left = p.join(scratch.path, 'left');
    final right = p.join(scratch.path, 'right');
    File write(String relative, String content) =>
        File(p.join(scratch.path, relative))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(content);
    final escaped = Uri.encodeComponent('文 档.md');
    final guide = '# Overview\r\n\r\n## Repeat\r\n\r\n## Repeat\r\n\r\n'
        '😀 [jump](./$escaped#repeat-1)\r\n\r\n'
        '[local][section]\r\n\r\n[section]: #overview\r\n\r\n'
        '~~~md\r\n# False Outline\r\n[fake](./$escaped)\r\n~~~\r\n';
    const target = '# Repeat\r\n\r\n# Repeat\r\n';
    final source = write('left/guide.md', '\ufeff$guide');
    write('left/文 档.md', '\ufeff$target');
    write('right/文 档.md', '# Different root\r\n');
    write('right/cross.md', '[cross](../left/$escaped#repeat-1)\r\n');
    write('right/independent.md', '[independent](./$escaped)\r\n');
    final workspace = write(
        'notes.code-workspace',
        jsonEncode({
          'folders': [
            {'path': 'left'},
            {'path': 'right'}
          ],
          'settings': {'editor.wordBasedSuggestions': 'off'},
        }));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile);
    await tester.runAsync(() =>
        trust.setTrustForPaths([left, right, workspace.path], trusted: true));
    final session = SessionStore(path: p.join(profile, 'session.json'))
      ..save({
        'v': 1,
        'workbench.editor.useModal': 'off',
        'groups': [],
      });

    tester.view.physicalSize = const Size(1540, 1090);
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
        startupFile: source.path,
        useDesktopStartupEditor: true,
        workspaceTrustStore: trust,
        layoutStore: LayoutStore(path: p.join(profile, 'layout.json')),
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: p.join(profile, 'keys.json')),
        recentHistoryPath: p.join(profile, 'recent.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));

    Future<void> until(bool Function() predicate, String reason) async {
      for (var count = 0; count < 420 && !predicate(); count++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 18));
      }
      expect(predicate(), isTrue, reason: reason);
    }

    Future<void> execute(String id, {Object? arguments}) async {
      CommandExecutionStatus? result;
      final pending = commands
          .execute(id, arguments: arguments)
          .then((value) => result = value);
      await until(() => result != null, id);
      expect(await pending, CommandExecutionStatus.executed);
    }

    final core = AlulaCore.load();
    Set<int> workers() => core.runtime
        .processSnapshot()
        .where((process) =>
            process.kind == 'languageServer' &&
            p.equals(process.workspace ?? '', left))
        .map((process) => process.rootPid)
        .toSet();
    final fields = find.byType(RustTextInputField);
    final editable = find
        .descendant(of: fields.first, matching: find.byType(EditableText))
        .first;
    TextEditingController controller() =>
        tester.widget<EditableText>(editable).controller;
    final guideText = guide.replaceAll('\r\n', '\n');
    final targetText = target.replaceAll('\r\n', '\n');
    await until(
        () =>
            fields.evaluate().isNotEmpty &&
            editable.evaluate().isNotEmpty &&
            controller().text.replaceAll('\r\n', '\n') == guideText &&
            commands.isEnabled('markdown.findAllFileReferences'),
        'Markdown provider attached');
    final originalWorkers = workers();
    expect(originalWorkers, hasLength(1));

    await execute('outline.focus');
    final outline = find.byKey(const ValueKey('outline-symbols-focus'));
    Finder symbol(String text) =>
        find.descendant(of: outline, matching: find.text(text));
    await until(
        () =>
            symbol('# Overview').evaluate().isNotEmpty &&
            symbol('## Repeat').evaluate().length == 2 &&
            symbol('[section]').evaluate().isNotEmpty,
        'hierarchical native Markdown Outline');
    expect(symbol('# False Outline'), findsNothing);

    Future<void> selectLink() async {
      await tester.showKeyboard(editable);
      final value = controller().value;
      tester.testTextInput.updateEditingValue(value.copyWith(
          selection: TextSelection.collapsed(
              offset: value.text.indexOf('#repeat-1') + 3)));
      await tester.pump();
    }

    await selectLink();
    await execute('editor.action.revealDefinition');
    await until(
        () =>
            editable.evaluate().isNotEmpty &&
            controller().text.replaceAll('\r\n', '\n') == targetText,
        'opens unopened Unicode Markdown target');
    expect(controller().selection.start,
        controller().text.lastIndexOf('# Repeat'));
    final peek = find.byKey(const ValueKey('references-peek'));
    Finder count(int value) =>
        find.descendant(of: peek, matching: find.text('引用 ($value)'));
    await execute('markdown.findAllFileReferences');
    await until(() => count(2).evaluate().isNotEmpty,
        'both roots contribute only links to this exact target');
    await execute('closeReferenceSearch');

    await execute('removeRootFolder', arguments: right);
    await until(
        () =>
            workers().length == 1 &&
            workers().intersection(originalWorkers).isEmpty &&
            commands.isEnabled('markdown.findAllFileReferences'),
        'root change reclaims old process and snapshot');
    await execute('markdown.findAllFileReferences');
    await until(() => count(1).evaluate().isNotEmpty,
        'removed root does not contribute references');
    await execute('closeReferenceSearch');

    final guideTab = find.text('guide.md').hitTestable().first;
    await tester.tap(guideTab);
    await until(
        () =>
            editable.evaluate().isNotEmpty &&
            controller().text.replaceAll('\r\n', '\n') == guideText,
        'guide tab active');
    await selectLink();
    await execute('editor.action.openLink');
    await until(
        () =>
            editable.evaluate().isNotEmpty &&
            controller().text.replaceAll('\r\n', '\n') == targetText,
        'native link resolves the anchor');
    expect(controller().selection.start,
        controller().text.lastIndexOf('# Repeat'));
    expect(source.readAsBytesSync(), utf8.encode('\ufeff$guide'));
    await tester.pumpWidget(const SizedBox.shrink());
    await until(() => workers().isEmpty,
        'closing the workbench exits the native worker');
    await tester.pump(const Duration(milliseconds: 30));
  }, skip: !native);
}
