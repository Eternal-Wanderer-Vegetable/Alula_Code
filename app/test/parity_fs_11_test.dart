import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/recent_history_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/window_open_routing.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_file.dart';
import 'package:alula_app/workspace/local_file_uri.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory directory, first, second, nested;
  late File config, invalid;
  late String fixtureText;
  late SessionStore session;
  late RecentHistoryStore recent;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('alula-fs-11-');
    first = Directory(p.join(directory.path, 'left', 'same'))
      ..createSync(recursive: true);
    second = Directory(p.join(directory.path, 'right', 'same'))
      ..createSync(recursive: true);
    nested = Directory(p.join(first.path, 'nested'))..createSync();
    final configs = Directory(p.join(directory.path, 'projects'))..createSync();
    config = File(p.join(configs.path, 'multi-root.code-workspace'));
    fixtureText =
        File('../tools/vscode-parity/fixtures/fs-11/multi-root.code-workspace')
            .readAsStringSync()
            .replaceAll('@ABSOLUTE_PATH@', jsonEncode(second.path))
            .replaceAll('@FILE_URI@', jsonEncode(localFileUri(nested.path)));
    config.writeAsStringSync(fixtureText);
    invalid = File(p.join(configs.path, 'invalid.code-workspace'))
      ..writeAsStringSync('{\r\n  /* comment 🐙 */\r\n  "folders": [?,]\r\n}');
    session = SessionStore(path: p.join(directory.path, 'session.json'));
    recent = RecentHistoryStore(path: p.join(directory.path, 'recent.json'));
    addTearDown(() => directory.deleteSync(recursive: true));
  });

  test('reads shared JSONC fixture, ordered local roots and config sections',
      () {
    config.writeAsStringSync('\uFEFF${fixtureText.replaceAll('\n', '\r\n')}');
    final workspace = WorkspaceFile.read(config.path);
    expect(workspace.path, config.path);
    expect(workspace.label, 'multi-root');
    expect(workspace.roots.paths.map(localFilePathKey),
        [first.path, second.path, nested.path].map(localFilePathKey));
    expect(workspace.roots.paths.map(workspace.roots.label),
        [' Relative 🐙 ', 'Absolute', 'Nested']);
    expect(workspace.schema, workspaceFileSchema);
    expect(workspace.settings, {
      'editor.tabSize': 2,
      'fixture.literal': 'https://example.test/*keep*/',
    });
    expect(workspace.tasks, {'version': '2.0.0', 'tasks': []});
    expect(workspace.launch, {'version': '0.2.0', 'configurations': []});
  });

  test('reports syntax positions and identifies malformed fields', () {
    Matcher error(String detail) => isA<FormatException>()
        .having((error) => error.message, 'message', contains(detail));
    expect(
        () => WorkspaceFile.read(invalid.path), throwsA(error('第 3 行，第 15 列')));
    for (final (source, detail) in [
      ('{"folders": [,]}', '第 1 行'),
      ('{"folders": []} /*', 'Unterminated block comment'),
      ('{"settings": {}}', 'folders'),
      ('{"folders": [{"name": "No path"}]}', 'folders[0]'),
      ('{"folders": [{"path": ".", "name": 5}]}', 'folders[0].name'),
      ('{"folders": [{"uri": "https://example.test/"}]}', 'folders[0].uri'),
      ('{"folders": [], "settings": []}', 'settings'),
      ('{"folders": [], "tasks": false}', 'tasks'),
      ('{"folders": [], "launch": null}', 'launch'),
      (r'{"folders": [], "$schema": null}', r'$schema'),
    ]) {
      expect(() => WorkspaceFile.parse(config.path, source),
          throwsA(error(detail)));
    }
    final empty = WorkspaceFile.parse(
      config.path,
      r'{"folders": [], "$schema": "https://example.test/custom.json"}',
    );
    expect(empty.roots.paths, isEmpty);
    expect(empty.schema, 'https://example.test/custom.json');
  });

  test('history retains workspace files and suffixed directories', () async {
    final folder = Directory(p.join(directory.path, 'folder.code-workspace'))
      ..createSync();
    final wrongType = File(p.join(directory.path, 'wrong.txt'))..createSync();
    recent.recordWorkspace(folder.path);
    recent.recordWorkspace(config.path);
    recent.recordWorkspace(wrongType.path);
    expect(
        (await recent.pruneMissingPaths())
            .workspaces
            .map((entry) => entry.path),
        [config.path, folder.path]);
    config.deleteSync();
    expect(
        (await recent.pruneMissingPaths()).workspaces.single.path, folder.path);
  });

  Future<CommandService> mount(
    WidgetTester tester, {
    String? startup,
    WorkbenchWindowLauncher? launcher,
    SessionStore? store,
  }) async {
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: startup,
        useDesktopStartupEditor: true,
        layoutStore: LayoutStore(path: p.join(directory.path, 'layout.json')),
        keybindingsStore:
            KeybindingsStore(path: p.join(directory.path, 'keys.json')),
        sessionStore: store ?? session,
        recentHistoryPath: recent.path,
        workspaceWindowLauncher: launcher,
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
    return commands;
  }

  Future<void> open(
    WidgetTester tester,
    CommandService commands,
    String path,
  ) async {
    final command = commands.execute('workbench.action.openWorkspace');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
          of: find.byType(AlertDialog), matching: find.byType(TextField)),
      path,
    );
    await tester.tap(find.widgetWithText(FilledButton, '打开'));
    await tester.pumpAndSettle();
    await command;
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }

  Future<void> chooseSavePath(
    WidgetTester tester,
    CommandService commands,
    String path, {
    bool? overwrite,
  }) async {
    final command = commands.execute('workbench.action.saveWorkspaceAs');
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('save-workspace-as-path')), path);
    await tester.tap(find.byKey(const ValueKey('save-workspace-as-confirm')));
    await tester.pumpAndSettle();
    if (overwrite != null) {
      expect(find.text('覆盖工作区文件？'), findsOneWidget);
      await tester.tap(overwrite
          ? find.widgetWithText(FilledButton, '覆盖')
          : find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();
    }
    await command;
  }

  testWidgets(
      'saves across directories and reopens with the same roots and JSONC data',
      (tester) async {
    config.writeAsStringSync(
        '\uFEFF${fixtureText.replaceAll('\r\n', '\n').replaceAll('\n', '\r\n')}');
    final target = File(
        p.join(directory.path, 'archive', '2026', 'relocated.code-workspace'));
    target.parent.createSync(recursive: true);
    final initial = WorkspaceFile.read(config.path);
    final commands = await mount(tester, startup: config.path);

    // Include a settings change made on disk after the workspace was opened.
    final source = config.readAsBytesSync();
    final updated = utf8
        .decode(source)
        .replaceFirst('"editor.tabSize": 2', '"editor.tabSize": 8')
        .replaceFirst('"name": "Absolute",',
            '"name": "Absolute", "custom": {"tag": "root"},');
    config.writeAsStringSync('\uFEFF$updated');
    final before = config.readAsBytesSync();
    await chooseSavePath(tester, commands, target.path);
    expect(find.text('relocated'), findsOneWidget);
    expect(recent.load().workspaces.first.path, target.path);
    expect(config.readAsBytesSync(), before);
    expect(target.readAsBytesSync().take(3), [0xef, 0xbb, 0xbf]);
    final written = target.readAsStringSync();
    expect(written,
        contains('/* Section payloads use the same JSONC grammar. */\r\n'));
    final json = decodeJsonc(written) as Map<String, Object?>;
    final folders = (json['folders'] as List).cast<Map<String, Object?>>();
    expect(folders.first['path'], '../../left/same');
    expect(folders[1]['custom'], {'tag': 'root'});
    expect(p.isAbsolute(folders[1]['path'] as String), isTrue);
    expect(p.isAbsolute(folders[2]['path'] as String), isTrue);
    expect(json['fixture.extra'], {
      'folders': [1, 2],
      'literal': '🐙 [ ]'
    });

    final reopened = WorkspaceFile.read(target.path);
    expect(reopened.roots.paths.map(localFilePathKey),
        initial.roots.paths.map(localFilePathKey));
    expect(reopened.roots.paths.map(reopened.roots.label),
        initial.roots.paths.map(initial.roots.label));
    expect(reopened.settings['editor.tabSize'], 8);
    expect(reopened.tasks, initial.tasks);
    expect(reopened.launch, initial.launch);
    await unmount(tester);
    expect(session.tryLoad()?['workspaceFile'], target.path);
    await mount(tester);
    expect(find.text('relocated'), findsOneWidget);
    expect(find.text(' Relative 🐙 '), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('saves live ordered untitled roots with names and relative paths',
      (tester) async {
    session.save({
      'groups': const [],
      'workspaceFolders': [second.path, first.path],
      'workspaceFolderNames': {second.path: 'First 🐙', first.path: 'Second'},
    });
    final commands = await mount(tester);
    final target = p.join(directory.path, 'untitled-result');
    await chooseSavePath(tester, commands, target);
    final workspace = WorkspaceFile.read('$target.code-workspace');
    expect(workspace.roots.paths.map(localFilePathKey),
        [second.path, first.path].map(localFilePathKey));
    expect(workspace.roots.paths.map(workspace.roots.label),
        ['First 🐙', 'Second']);
    expect(File(workspace.path).readAsStringSync(),
        contains('"path": "right/same"'));
    await unmount(tester);
    expect(session.tryLoad()?['workspaceFile'], workspace.path);
  });

  testWidgets(
      'cancel and write failure leave the dirty editor and workspace usable',
      (tester) async {
    final source = File(p.join(first.path, 'draft.txt'))
      ..writeAsStringSync('disk');
    final commands = await mount(tester, startup: config.path);
    await tester.tap(find.byKey(ValueKey((first.path, source.path))));
    await tester.pumpAndSettle();
    await commands.execute(focusActiveEditorGroupCommandId);
    await tester.pumpAndSettle();
    tester.testTextInput.enterText('unsaved 🐙');
    await tester.pumpAndSettle();
    final canceled = commands.execute('workbench.action.saveWorkspaceAs');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();
    await canceled;

    final existing = File(p.join(directory.path, 'existing.code-workspace'))
      ..writeAsStringSync('keep destination');
    await chooseSavePath(tester, commands, existing.path, overwrite: false);
    expect(existing.readAsStringSync(), 'keep destination');

    final invalid = p.join(directory.path, 'missing', 'failure.code-workspace');
    await chooseSavePath(tester, commands, invalid);
    expect(find.textContaining('无法保存工作区'), findsWidgets);
    expect(File(invalid).existsSync(), isFalse);
    expect(recent.load().workspaces.single.path, config.path);
    final editor =
        tester.widget<RustTextInputField>(find.byType(RustTextInputField));
    expect(editor.inputWindow.document.resync().content, 'unsaved 🐙');
    expect(source.readAsStringSync(), 'disk');

    await chooseSavePath(tester, commands, existing.path, overwrite: true);
    expect(WorkspaceFile.read(existing.path).roots.paths.length, 3);
    expect(editor.inputWindow.document.resync().content, 'unsaved 🐙');
    await commands.execute(saveFileCommandId);
    await tester.pumpAndSettle();
    expect(source.readAsStringSync(), 'unsaved 🐙');
    await unmount(tester);
    expect(session.tryLoad()?['workspaceFile'], existing.path);
  });

  testWidgets('opens via workspace command and reopens by config-file identity',
      (tester) async {
    final commands = await mount(tester);
    await open(tester, commands, config.path);
    expect(find.text('multi-root'), findsOneWidget);
    expect(find.text(' Relative 🐙 '), findsOneWidget);
    expect(find.text('Absolute'), findsOneWidget);
    expect(find.text('Nested'), findsOneWidget);
    expect(recent.load().workspaces.single.path, config.path);
    await unmount(tester);
    expect(session.tryLoad()?['workspaceFile'], config.path);

    config.writeAsStringSync(
        fixtureText.replaceFirst('"Absolute"', '"Reloaded"'));
    await mount(tester);
    expect(find.text('Reloaded'), findsOneWidget);
    await unmount(tester);

    final fresh = await mount(tester,
        store: SessionStore(path: p.join(directory.path, 'fresh.json')));
    final picker = fresh.execute('file.openRecent');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('quick-input')),
        matching: find.byType(TextField),
      ),
      'multi-root.code-workspace',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await picker;
    expect(find.text('multi-root'), findsOneWidget);
    expect(find.text('Reloaded'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets(
      'invalid open leaves dirty editor usable and skips new-window launch',
      (tester) async {
    final source = File(p.join(first.path, 'draft.txt'))
      ..writeAsStringSync('disk');
    File(p.join(directory.path, 'settings.json'))
        .writeAsStringSync('{"window.openFoldersInNewWindow": "on",}');
    final launched = <RecentHistoryEntry>[];
    final commands = await mount(tester, startup: first.path,
        launcher: (entry, {additionalFiles}) async {
      launched.add(entry);
    });
    await tester.tap(find.byKey(ValueKey('explorer-node:${source.path}')));
    await tester.pumpAndSettle();
    await commands.execute(focusActiveEditorGroupCommandId);
    await tester.pumpAndSettle();
    tester.testTextInput.enterText('unsaved 🐙');
    await tester.pumpAndSettle();

    await open(tester, commands, invalid.path);
    expect(find.textContaining('第 3 行，第 15 列'), findsWidgets);
    expect(launched, isEmpty);
    expect(recent.load().workspaces.single.path, first.path);
    expect(source.readAsStringSync(), 'disk');
    final editor =
        tester.widget<RustTextInputField>(find.byType(RustTextInputField));
    expect(editor.inputWindow.document.resync().content, 'unsaved 🐙');

    await commands.execute(focusActiveEditorGroupCommandId);
    await tester.pumpAndSettle();
    tester.testTextInput.enterText('edited after failure 🐙');
    await tester.pumpAndSettle();
    await commands.execute(saveFileCommandId);
    await tester.pumpAndSettle();
    expect(source.readAsStringSync(), 'edited after failure 🐙');

    await open(tester, commands, config.path);
    expect(launched.single.path, config.path);
    expect(launched.single.kind, RecentHistoryKind.workspace);
    await unmount(tester);
  });

  testWidgets('startup route preserves saved identity even for zero folders',
      (tester) async {
    config.writeAsStringSync('{"folders": [],}');
    await mount(tester, startup: config.path);
    expect(find.text('multi-root'), findsOneWidget);
    expect(find.text('将文件夹添加到工作区…'), findsOneWidget);
    await unmount(tester);
    expect(session.tryLoad()?['workspaceFile'], config.path);
    expect(session.tryLoad()?['workspaceFolders'], isEmpty);
  });
}
