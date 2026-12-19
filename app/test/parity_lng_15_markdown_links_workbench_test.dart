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
              'node_modules', 'vscode-markdown-languageservice'))
          .existsSync() &&
      File(p.join(
              'native', 'tsserver', Platform.isWindows ? 'node.exe' : 'node'))
          .existsSync();

  testWidgets(
      'Markdown applies path edits and refreshes Problems from disk and resource settings',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-mdlinks-ui-');
    final profile = p.join(scratch.path, 'profile');
    final left = p.join(scratch.path, 'left');
    final right = p.join(scratch.path, 'right');
    File write(String path, String content) => File(p.join(scratch.path, path))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(content);
    const source =
        '# Guide\r\n\r\n😀 [file](./Sa)\r\n\r\n[missing](./gone.md)\r\n'
        '[image](./ignored.png)\r\n[remote](https://127.0.0.1:9/file#gone)\r\n'
        '[folder](./Fo)\r\n';
    final guide = write('left/guide.md', '\ufeff$source');
    write('left/Sample Name.md', '# First\r\n\r\n# First\r\n');
    write('left/Folder/Child.md', '# Nested\r\n');
    write('right/Sample Wrong.md', '# Wrong root\r\n');
    write('right/other.md', '# Other\r\n[missing](./gone.md)\r\n');
    File configureLeft({bool suggest = true, String severity = 'error'}) =>
        write(
            'left/.vscode/settings.json',
            jsonEncode({
              'markdown.suggest.paths.enabled': suggest,
              'markdown.validate.enabled': true,
              'markdown.validate.fileLinks.enabled': severity,
              'markdown.validate.ignoredLinks': ['./ignored.png'],
            }));
    configureLeft();
    write(
        'right/.vscode/settings.json',
        jsonEncode({
          'markdown.validate.enabled': true,
          'markdown.validate.fileLinks.enabled': 'ignore',
        }));
    final workspace = write(
        'notes.code-workspace',
        jsonEncode({
          'folders': [
            {'path': 'left'},
            {'path': 'right'}
          ],
          'settings': {
            'editor.wordBasedSuggestions': 'off',
            'editor.quickSuggestions': false,
            'editor.suggest.insertMode': 'replace',
          },
        }));

    final trust = WorkspaceTrustStore(applicationDataDirectory: profile);
    await tester.runAsync(() =>
        trust.setTrustForPaths([left, right, workspace.path], trusted: true));
    final session = SessionStore(path: p.join(profile, 'session.json'))
      ..save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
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
        startupFile: guide.path,
        useDesktopStartupEditor: true,
        workspaceTrustStore: trust,
        layoutStore: LayoutStore(path: p.join(profile, 'layout.json')),
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: p.join(profile, 'keys.json')),
        recentHistoryPath: p.join(profile, 'recent.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));

    Future<void> until(bool Function() predicate, String reason,
        {Object Function()? details}) async {
      for (var attempt = 0; attempt < 420 && !predicate(); attempt++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 16)));
        await tester.pump(const Duration(milliseconds: 18));
      }
      expect(predicate(), isTrue,
          reason: details == null ? reason : '$reason ${details()}');
    }

    Future<void> execute(String id) async {
      CommandExecutionStatus? status;
      final pending = commands.execute(id).then((value) => status = value);
      await until(() => status != null, id);
      expect(await pending, CommandExecutionStatus.executed);
    }

    final fields = find.byType(RustTextInputField);
    final edit = find
        .descendant(of: fields.first, matching: find.byType(EditableText))
        .first;
    final core = AlulaCore.load();
    AlulaDoc active() =>
        tester.widget<RustTextInputField>(fields.first).inputWindow.document;
    TextEditingController controller() =>
        tester.widget<EditableText>(edit).controller;
    await until(
        () =>
            fields.evaluate().isNotEmpty &&
            edit.evaluate().isNotEmpty &&
            controller().text.contains('# Guide'),
        'guide editor is active');
    await until(() => core.lsp.completionProvider(active().id).supported,
        'native Markdown provider');
    final guideId = active().id;
    bool marker(int id, String basename, {int? severity}) =>
        core.lsp.diagnostics(id).any((row) =>
            row['code'] == 'link.no-such-file' &&
            (row['message'] as String).endsWith(basename) &&
            (severity == null || row['severity'] == severity));

    await until(() => marker(guideId, 'gone.md', severity: 1),
        'missing file is a left-root error',
        details: () => core.lsp.diagnostics(guideId));
    expect(marker(guideId, 'ignored.png'), isFalse);
    expect(marker(guideId, 'file#gone'), isFalse);
    final initialBytes = guide.readAsBytesSync();

    Future<void> select(String value) async {
      await tester.showKeyboard(edit);
      final current = controller().value;
      final start = current.text.indexOf(value);
      expect(start, greaterThanOrEqualTo(0), reason: value);
      tester.testTextInput.updateEditingValue(current.copyWith(
          selection: TextSelection.collapsed(offset: start + value.length)));
      await tester.pump();
    }

    Finder option(String name) => find.byWidgetPredicate((widget) =>
        widget is ListTile &&
        widget.title is Text &&
        (widget.title as Text).data == name);
    await select('./Sa');
    await execute('editor.completion');
    await until(() => option('Sample Name.md').evaluate().isNotEmpty,
        'local native path candidate');
    expect(option('Sample Wrong.md'), findsNothing);
    await tester.tap(option('Sample Name.md').first);
    await until(
        () => controller().text.contains('😀 [file](./Sample%20Name.md)'),
        'accepted completion edits exactly the partial path after Emoji');
    expect(guide.readAsBytesSync(), initialBytes);
    await until(() => !marker(guideId, 'Sa'),
        'unsaved completion refreshes diagnostics');

    await select('./Fo');
    await execute('editor.completion');
    await until(() => option('Folder/').evaluate().isNotEmpty,
        'folder is a native path candidate');
    await tester.tap(option('Folder/').first);
    await until(() => option('Child.md').evaluate().isNotEmpty,
        'accepting a folder automatically opens its nested candidates');
    await tester.tap(option('Child.md').first);
    await until(() => controller().text.contains('[folder](./Folder/Child.md)'),
        'nested completion keeps the relative directory prefix');

    final diskTarget =
        await tester.runAsync(() async => write('left/gone.md', '# Found\r\n'));
    await until(() => !marker(guideId, 'gone.md'),
        'unopened file creation clears its diagnostic');
    await tester.runAsync(() async {
      diskTarget!.deleteSync();
      configureLeft(suggest: false, severity: 'warning');
    });
    await until(() => marker(guideId, 'gone.md', severity: 2),
        'target deletion and hot setting reload produce a warning');

    await select('./Sample');
    await execute('editor.completion');
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(option('Sample Name.md'), findsNothing);

    final rightTab = find.text('other.md').hitTestable();
    if (rightTab.evaluate().isEmpty) {
      final root = find.text('right').hitTestable();
      await until(() => root.evaluate().isNotEmpty, 'right root available');
      await tester.tap(root.first);
    }
    await until(
        () => rightTab.evaluate().isNotEmpty, 'second root document available');
    await tester.tap(rightTab.first);
    await until(
        () =>
            fields.evaluate().isNotEmpty &&
            edit.evaluate().isNotEmpty &&
            controller().text.contains('# Other'),
        'right root editor activated');
    expect(marker(active().id, 'gone.md'), isFalse,
        reason: 'the right resource keeps its ignore severity');
    expect(marker(guideId, 'gone.md', severity: 2), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 60));
  }, skip: !native);
}
