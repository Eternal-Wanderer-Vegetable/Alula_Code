import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/bundled_language_associations.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/status_bar.dart';
import 'package:alula_app/workbench/title_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  const fixtures = '../tools/vscode-parity/fixtures/lng-01';
  final catalog = BundledLanguageAssociations.instance;
  final recognition = jsonDecode(
    File('$fixtures/recognition.json').readAsStringSync(),
  )['cases'] as Map<String, dynamic>;

  for (final MapEntry(key: id, value: fixture) in recognition.entries) {
    test('registered language $id', () {
      expect(catalog.ids, contains(id));
      if (fixture['registeredId'] == true) {
        expect(catalog.modes.map((mode) => mode.id), isNot(contains(id)));
      } else {
        expect(
          catalog.byPath(fixture['path'] as String) ??
              catalog.byFirstLine(fixture['firstLine'] as String? ?? ''),
          id,
        );
      }
    });
  }

  final cases = jsonDecode(
    File('$fixtures/associations.json').readAsStringSync(),
  ) as List<dynamic>;
  for (final fixture in cases) {
    final path = fixture['path'] as String;
    test('association for $path', () {
      String resolve(String path) =>
          catalog.byPath(path) ??
          catalog.byFirstLine(fixture['firstLine'] as String? ?? '') ??
          'plaintext';
      expect(resolve('/root/$path'), fixture['expected']);
      expect(resolve('C:\\Root\\${path.replaceAll('/', '\\')}'),
          fixture['expected']);
    });
  }

  test('first-line matching does not read later lines or an unbounded prefix',
      () {
    expect(catalog.byFirstLine('notes\r\n#!/usr/bin/env python3'), isNull);
    expect(catalog.byFirstLine('\uFEFF#!/usr/bin/env python3\r\n😀'), 'python');
    expect(
      catalog.byFirstLine('#!${' ' * editorLanguageFirstLineLimit}python'),
      isNull,
    );
  });

  testWidgets('open, Save As, rename, undo and reopen use the selected mode',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-lng-01-');
    final root = Directory(p.join(temp.path, 'workspace'))..createSync();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      temp.deleteSync(recursive: true);
    });
    tester.view.physicalSize = const Size(1350, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    File(p.join(temp.path, 'settings.json')).writeAsStringSync(jsonEncode({
      'window.title': r'${activeEditorLanguageId}',
    }));
    const original = '#!/usr/bin/env python3\n# 👩‍💻 e\u0301\n';
    const edited = '${original}print(1)\n';
    List<int> bytes(String text) =>
        utf8.encode('\uFEFF${text.replaceAll('\n', '\r\n')}');

    File file(String name) => File(p.join(root.path, name));
    Finder row(String name) =>
        find.byKey(ValueKey('explorer-node:${file(name).path}'));
    final script = file('script')..writeAsBytesSync(bytes(original));
    final unrelated = file('README.md')..writeAsStringSync('# Neighbour\n');
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: root.path,
        useDesktopStartupEditor: true,
        layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
        sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
        keybindingsStore:
            KeybindingsStore(path: p.join(temp.path, 'keys.json')),
        recentHistoryPath: p.join(temp.path, 'recent.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();

    String mode() =>
        tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar)).windowTitle;
    AlulaDoc doc() => tester
        .widget<RustTextInputField>(
          find.byType(RustTextInputField),
        )
        .inputWindow
        .document;
    final textField = find.byKey(const ValueKey('rust-bounded-text-input'));
    final quickInput = find.descendant(
      of: find.byKey(const ValueKey('quick-input')),
      matching: find.byType(TextField),
    );
    AlulaStatusBar status() =>
        tester.widget<AlulaStatusBar>(find.byType(AlulaStatusBar));

    Future<void> open(String name, String expectedMode) async {
      await tester.tap(row(name));
      await tester.pumpAndSettle();
      expect(mode(), expectedMode);
      expect(await commands.execute('workbench.action.pinEditor'),
          CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    await open('README.md', 'markdown');
    final neighbour = doc();
    final neighbourVersion = neighbour.version;
    await open('script', 'python');
    final id = doc().id;
    final encoding = status().encodingLabel;
    final lineEnding = status().lineEndingLabel;
    expect(doc().resync().content, original);

    await tester.enterText(textField, edited);
    await tester.pumpAndSettle();
    final editVersion = doc().version;
    final save = commands.execute('workbench.action.files.saveAs');
    await tester.pumpAndSettle();
    final target = file('sample.AGENT.MD');
    await tester.enterText(
        find.byKey(const ValueKey('save-as-path')), target.path);
    await tester.tap(find.byKey(const ValueKey('save-as-confirm')));
    await tester.pumpAndSettle();
    expect(await save, CommandExecutionStatus.executed);
    expect(mode(), 'chatagent');
    expect(doc().id, id);
    expect(doc().version, editVersion);
    expect(doc().resync().content, edited);
    expect(target.readAsBytesSync(), bytes(edited));
    expect(script.readAsBytesSync(), bytes(original));

    Future<void> rename(String from, String to) async {
      await tester.tap(row(from), buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PopupMenuItem<String>, '重命名…'));
      await tester.pumpAndSettle();
      await tester.enterText(quickInput, to);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(file(from).existsSync(), isFalse);
    }

    await rename('sample.AGENT.MD', 'tool');
    expect(mode(), 'python');
    expect(doc().id, id);
    expect(doc().version, editVersion);
    expect(status().encodingLabel, encoding);
    expect(status().lineEndingLabel, lineEnding);
    expect(file('tool').readAsBytesSync(), bytes(edited));

    await tester.tap(textField);
    await tester.pumpAndSettle();
    final pick = commands.execute('workbench.action.editor.changeLanguageMode');
    await tester.pumpAndSettle();
    await tester.enterText(quickInput, 'zsh');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('qi-Shell Script')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('qi-Shell Script')));
    await tester.pumpAndSettle();
    expect(await pick, CommandExecutionStatus.executed);
    expect(mode(), 'shellscript');
    expect(doc().version, editVersion);

    await rename('tool', 'tool.json');
    expect(mode(), 'shellscript');
    await tester.tap(textField);
    await tester.pumpAndSettle();
    expect(
        await commands.execute('editor.undo'), CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
    expect(doc().resync().content, original);
    expect(
        await commands.execute('editor.redo'), CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
    expect(doc().resync().content, edited);
    expect(neighbour.version, neighbourVersion);
    expect(neighbour.resync().content, '# Neighbour\n');
    expect(unrelated.readAsStringSync(), '# Neighbour\n');

    expect(await commands.execute('workbench.action.closeActivePinnedEditor'),
        CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
    expect(mode(), 'markdown', reason: 'the renamed editor is closed');
    await open('tool.json', 'json');
    expect(doc().id, isNot(id));
    expect(doc().resync().content, edited);
    expect(status().encodingLabel, encoding);
    expect(status().lineEndingLabel, lineEnding);
    expect(file('tool.json').readAsBytesSync(), bytes(edited));
  });
}
