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
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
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
      'Markdown Ctrl+T follows both roots, unopened files and dirty buffers',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-md-symbols-');
    final profile = p.join(scratch.path, 'profile');
    final left = p.join(scratch.path, 'left');
    final right = p.join(scratch.path, 'right');
    File write(String relative, String content) =>
        File(p.join(scratch.path, relative))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(content);
    const guide =
        '# Scope Alpha\n\n![logo](./logo.png)\n\n[bad](#missing)\n\n## Nested\n\n[text][b]\n\n[b]: ./notes.md\n[a]: ./notes.md\n\n[go](./notes.md)';
    String disk(String text) => '\ufeff${text.replaceAll('\n', '\r\n')}';
    final source = write('left/test.md', disk(guide));
    write('left/notes.md', disk('# Scope Notes\n'));
    const other = '# Scope Disk\n\n## Scope 🌟\n';
    final unopened = write('left/unopened.md', disk(other));
    final second = write('right/unopened.md', disk('# Scope Second\n'));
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

    await until(
        () =>
            fields.evaluate().isNotEmpty &&
            editable.evaluate().isNotEmpty &&
            controller().text == guideText &&
            commands.isEnabled('markdown.findAllFileReferences'),
        'Markdown ready');
    final originalWorkers = workers();
    expect(originalWorkers, hasLength(1));
    final doc =
        tester.widget<RustTextInputField>(fields.first).inputWindow.document;
    final quick = find.byKey(const ValueKey('quick-input'));
    final input = find.descendant(of: quick, matching: find.byType(TextField));
    Finder row(String name) => find.byKey(ValueKey('qi-$name'));
    Future<void> search(String query, String name) async {
      await tester.showKeyboard(editable);
      final key = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(key);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
      await tester.sendKeyUpEvent(key);
      await until(
          () => input.evaluate().isNotEmpty, 'Ctrl+T opens symbol picker');
      await tester.pumpAndSettle();
      await tester.enterText(input, '#$query');
      await until(() => row(name).evaluate().isNotEmpty, '$name in $query');
      await tester.pumpAndSettle();
    }

    await search('Scope', '# Scope Alpha');
    for (final item in [
      '# Scope Notes',
      '# Scope Disk',
      '## Scope 🌟',
      '# Scope Second'
    ]) {
      expect(row(item), findsOneWidget);
    }

    const draft = '🌟\n\n# Scope Draft\n\n## Topic';
    final editor = controller();
    editor.value = const TextEditingValue(
        text: draft, selection: TextSelection.collapsed(offset: draft.length));
    await until(
        () => doc.resync().content == draft, 'dirty buffer while picker open');
    await tester.tap(row('# Scope Alpha'));
    await until(() => quick.evaluate().isEmpty, 'old picker closes');
    await tester.pumpAndSettle();
    expect(editor.selection.extentOffset, draft.length);
    await search('SCP', '# Scope Draft');
    expect(row('# Scope Alpha'), findsNothing);
    expect(row('# Scope Second'), findsOneWidget);
    await tester.tap(row('# Scope Draft'));
    await until(
        () => editor.selection.extentOffset == draft.indexOf('# Scope Draft'),
        'dirty heading uses UTF-16 position');
    expect(source.readAsBytesSync(), utf8.encode(disk(guide)));
    await execute('editor.undo');
    await until(() => doc.resync().content == guide && !doc.isDirty,
        'undo returns to the original heading');

    await search('Scope', '## Scope 🌟');
    expect(row('# Scope Alpha'), findsOneWidget);
    await tester.tap(row('## Scope 🌟'));
    await until(
        () =>
            controller().text == other &&
            controller().selection.extentOffset == other.indexOf('## Scope'),
        'navigate into unopened file');
    expect(unopened.readAsBytesSync(), utf8.encode(disk(other)));
    await execute('removeRootFolder', arguments: right);
    await until(
        () =>
            workers().length == 1 &&
            workers().intersection(originalWorkers).isEmpty &&
            commands.isEnabled('markdown.findAllFileReferences'),
        'changed roots replace Markdown worker');
    await search('Scope', '# Scope Notes');
    expect(row('# Scope Second'), findsNothing);
    expect(row('# Scope Disk'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(second.readAsBytesSync(), utf8.encode(disk('# Scope Second\n')));

    write('left/limit.md',
        List.generate(2001, (n) => '# LimitCase $n').join('\n'));
    final target =
        tester.widget<RustTextInputField>(fields.first).inputWindow.document;
    final capped = await tester
        .runAsync(() => core.lsp.workspaceSymbols(target.id, 'LimitCase'));
    expect(capped, hasLength(2000));
    expect(capped!.first['name'], '# LimitCase 0');
    expect(capped.last['name'], '# LimitCase 1999');
    await tester.pumpWidget(const SizedBox.shrink());
    await until(() => workers().isEmpty,
        'closing the workspace releases Markdown worker');
    await tester.pump(const Duration(milliseconds: 30));
  }, skip: !native);
}
