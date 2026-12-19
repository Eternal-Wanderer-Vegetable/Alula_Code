import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/bundled_language_associations.dart';
import 'package:alula_app/editor/configured_language_associations.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc_edit.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/settings_json.dart';
import 'package:alula_app/workbench/status_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() => languageModeTests();

void languageModeTests({bool native = false}) {
  if (!native) setUp(mockNativeDragDrop);

  test('uses fixed resource matches before and after clearing associations',
      () {
    final fixture = jsonDecode(
      File('../tools/vscode-parity/fixtures/lng-03/associations.json')
          .readAsStringSync(),
    ) as Map<String, Object?>;
    final configured = ConfiguredLanguageAssociations(fixture['associations']);
    final cleared = ConfiguredLanguageAssociations(null);
    final catalog = BundledLanguageAssociations.instance;
    for (final row in (fixture['cases'] as List).cast<Map<String, Object?>>()) {
      final path = row['path']! as String;
      expect(
          configured.byPath(path) ?? catalog.byPath(path), row['configured']);
      expect(cleared.byPath(path) ?? catalog.byPath(path), row['cleared']);
    }
  });
  test('configured patterns use the full path, length and registration order',
      () {
    final associations = ConfiguredLanguageAssociations({
      '*.json': 'json',
      's*.json': 'jsonc',
      '*e.json': 'python',
      '**/left/*.json': 'rust',
      '**/right/same.json': 'invalid-mode',
      '*.txt': true,
      '[': 'shellscript',
    });
    expect(associations.byPath('/root/right/same.json'), 'python');
    expect(associations.byPath('/root/left/SAME.JSON'), 'rust');
    expect(associations.byPath(r'C:\Root\Left\SAME.JSON'), 'rust');
    expect(associations.byPath('/root/right/x.json'), 'json');
    expect(associations.byPath('/root/right/other.txt'), isNull);
  });

  testWidgets('LNG-03 switches shared modes and persists associations',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final home = Directory.systemTemp.createTempSync('alula-lng03-');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(home));
    });

    File file(String name) => File(p.joinAll([home.path, ...name.split('/')]));
    const original = '{"emoji":"👩‍💻 e\u0301"}\n';
    const edited = '$original# local\n';
    final disk = utf8.encode('\uFEFF${original.replaceAll('\n', '\r\n')}');
    for (final root in ['left', 'right']) {
      final sample = file('$root/same.json');
      sample.parent.createSync();
      sample.writeAsBytesSync(disk);
    }
    const leftGlob = '**/left/*.json';
    final workspace = file('multi.code-workspace')
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': 'left'},
          {'path': 'right'},
        ],
        'settings': {
          fileAssociationsSetting: {leftGlob: 'jsonc'},
          'editor.detectIndentation': false,
          '[jsonc]': {'editor.tabSize': 5},
          '[rust]': {'editor.tabSize': 7},
        },
      }));
    final settings = file('settings.json')
      ..writeAsStringSync('{\n  // keep comment\n  "files.associations": '
          '{"*.json":"python","*.note":"markdown"}\n}\n');
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        useDesktopStartupEditor: true,
        layoutStore: LayoutStore(path: file('layout.json').path),
        sessionStore: SessionStore(path: file('session.json').path),
        keybindingsStore: KeybindingsStore(path: file('keys.json').path),
        recentHistoryPath: file('recent.json').path,
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();

    final statusItem = find.byKey(const ValueKey('status-language'));
    final quickInput = find.descendant(
      of: find.byKey(const ValueKey('quick-input')),
      matching: find.byType(TextField),
    );
    final editors = find.byType(RustTextInputField);
    Finder field(int index) => find.descendant(
          of: editors.at(index),
          matching: find.byType(TextField),
        );
    void expectMode(String label) {
      expect(
          tester
              .widget<AlulaStatusBar>(find.byType(AlulaStatusBar))
              .languageLabel,
          label);
    }

    Future<void> run(String id, [Object? argument]) async {
      expect(await commands.execute(id, arguments: argument),
          CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    Future<void> open(String root) async {
      final operation = commands.execute('workbench.action.files.openFile');
      await tester.pumpAndSettle();
      final input = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(input, file('$root/same.json').path);
      await tester.tap(find.widgetWithText(FilledButton, '打开'));
      await tester.pumpAndSettle();
      expect(await operation, CommandExecutionStatus.executed);
      await run('workbench.action.pinEditor');
    }

    Future<void> pick(String label) async {
      await tester.enterText(quickInput, label);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('qi-$label')));
      await tester.pumpAndSettle();
    }

    Future<void> showLanguagePicker() async {
      await tester.tap(statusItem);
      await tester.pumpAndSettle();
    }

    Future<void> settingsEdit(
        SettingsJsonScope scope, JsoncPropertyEdit edit) async {
      await run(writeSettingsJsonCommandId, SettingsJsonWrite(scope, edit));
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
    }

    await open('right');
    expectMode('Python');
    await open('left');
    expectMode('JSON with Comments');
    expect(tester.widget<RustTextInputField>(editors).tabSize, 5);
    await tester.tap(find.byMaterialTooltip('拆分编辑器').first);
    await tester.pumpAndSettle();
    expect(editors, findsNWidgets(2));
    await tester.tap(field(1));
    await tester.enterText(field(1), edited);
    await tester.pumpAndSettle();
    final doc =
        tester.widget<RustTextInputField>(editors.last).inputWindow.document;
    final version = doc.version;
    final selection = tester.widget<TextField>(field(1)).controller!.selection;

    await showLanguagePicker();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await run('workbench.action.editor.changeLanguageMode', 'no-such-language');
    expectMode('JSON with Comments');
    expect(doc.version, version);
    expect(tester.widget<TextField>(field(1)).controller!.selection, selection);
    await showLanguagePicker();
    await pick('Rust');
    expectMode('Rust');
    expect(
        tester
            .widgetList<RustTextInputField>(editors)
            .map((view) => view.tabSize),
        everyElement(7));
    expect(doc.resync().content, edited);
    expect(doc.version, version);
    expect(tester.widget<TextField>(field(1)).controller!.selection, selection);

    await settingsEdit(SettingsJsonScope.workspace,
        const JsoncPropertyEdit.remove([fileAssociationsSetting, leftGlob]));
    expectMode('Rust');
    await showLanguagePicker();
    await pick('自动识别语言');
    expectMode('Python');

    await showLanguagePicker();
    await pick('配置 .json 的文件关联…');
    expect(quickInput, findsOneWidget);
    await pick('Shell Script');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    expectMode('Shell Script');
    expect(settings.readAsStringSync(), contains('// keep comment'));
    expect(settings.readAsStringSync(), contains('"*.note":"markdown"'));

    await settingsEdit(SettingsJsonScope.user,
        const JsoncPropertyEdit.remove([fileAssociationsSetting, '*.json']));
    expectMode('JSON');
    expect(doc.version, version);
    expect(doc.resync().content, edited);
    expect(file('left/same.json').readAsBytesSync(), disk);
    await tester.tap(field(1));
    await tester.pumpAndSettle();
    await run('editor.undo');
    expect(doc.resync().content, original);
    await run('editor.redo');
    expect(doc.resync().content, edited);
    await open('right');
    expectMode('JSON');
    await run('workbench.action.closeActivePinnedEditor');
    await open('right');
    expectMode('JSON');

    await run('workbench.action.files.newUntitledFile');
    expectMode('Plain Text');
    await showLanguagePicker();
    expect(find.textContaining('文件关联'), findsNothing);
    await pick('Python');
    expectMode('Python');
  });
}
