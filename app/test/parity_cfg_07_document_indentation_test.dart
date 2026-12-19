import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/local_history.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';
import 'helpers/save_chord.dart';

void main() => documentIndentationTests();

void documentIndentationTests({bool native = false}) {
  if (!native) setUp(mockNativeDragDrop);

  testWidgets(
      'CFG-07 scopes indentation to the document and shares it in splits',
      (tester) async {
    tester.view.physicalSize = const Size(1220, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final home = Directory.systemTemp.createTempSync('alula-indent-settings-');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await flushLocalHistory(tester, home);
      await tester.runAsync(() => deleteWatchedFixture(home));
    });

    File file(String path) => File(p.join(home.path, path));
    void write(String path, String contents) {
      file(path)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(contents);
    }

    const left = 'left/.vscode/settings.json';
    Map<String, Object?> leftSettings(int rustWidth) => {
          'editor.detectIndentation': false,
          '[rust]': {'editor.tabSize': rustWidth},
          '[python]': {'editor.tabSize': 6, 'editor.indentSize': 3},
        };
    write(left, jsonEncode(leftSettings(5)));
    write(
      'right/.vscode/settings.json',
      jsonEncode({'editor.tabSize': 8, 'editor.detectIndentation': true}),
    );
    write(
      'project.code-workspace',
      jsonEncode({
        'folders': [
          {'path': 'left'},
          {'path': 'right'},
        ],
        'settings': {'editor.tabSize': 4},
      }),
    );
    write('left/blank.rs', '');
    write('right/tabbed.rs', 'fn main() {\n\tlet value = 1;\n}\n');
    write('right/spaced.py', 'if ready:\n  run()\n  finish()\n');
    const original = 'let label = "😀";\n\tone();\n     two();\n';
    const withTab = 'let label = "😀";\n\t\tone();\n     two();\n';
    const withSpaces = 'let label = "😀";\n            one();\n     two();\n';
    List<int> diskBytes(String body) =>
        [0xef, 0xbb, 0xbf, ...utf8.encode(body.replaceAll('\n', '\r\n'))];
    final edited = file('left/edit.rs')..writeAsBytesSync(diskBytes(original));
    late CommandService commands;
    Future<void> mount() async {
      final session = SessionStore(path: file('session.json').path);
      session.save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: file('project.code-workspace').path,
          useDesktopStartupEditor: true,
          layoutStore: LayoutStore(path: file('layout.json').path),
          sessionStore: session,
          keybindingsStore:
              KeybindingsStore(path: file('profile/keys.json').path),
          recentHistoryPath: file('recent.json').path,
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      await tester.pumpAndSettle();
    }

    final status = find.byKey(const ValueKey('status-indentation'));
    final editors = find.byType(RustTextInputField);
    Finder input(int index) => find.descendant(
          of: editors.at(index),
          matching: find.byType(TextField),
        );
    TextEditingController controller(int index) =>
        tester.widget<TextField>(input(index)).controller!;
    void expectStatus(String label) => expect(
        find.descendant(of: status, matching: find.text(label)),
        findsOneWidget);
    Future<void> choose(String label) async {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    Future<void> language(String label) async {
      unawaited(commands.execute('workbench.action.editor.changeLanguageMode'));
      await tester.pumpAndSettle();
      final search = find.descendant(
        of: find.byKey(const ValueKey('quick-input')),
        matching: find.byType(TextField),
      );
      await tester.enterText(search, label);
      await tester.pumpAndSettle();
      await choose(label);
    }

    Future<void> indentAction(String label) async {
      await tester.tap(status);
      await tester.pumpAndSettle();
      await choose(label);
    }

    await mount();
    await choose('blank.rs');
    expectStatus('空格: 5');
    await choose('tabbed.rs');
    expectStatus('制表符宽度: 8');
    await choose('spaced.py');
    expectStatus('空格: 2');
    await choose('edit.rs');
    expectStatus('空格: 5');
    await language('Python');
    expectStatus('空格: 3（制表符宽度: 6）');
    expect(tester.widget<RustTextInputField>(editors).tabSize, 6);
    await language('Rust');
    expectStatus('空格: 5');
    expect(edited.readAsBytesSync(), diskBytes(original));

    await tester.tap(find.byMaterialTooltip('拆分编辑器').first);
    await tester.pumpAndSettle();
    await choose('edit.rs');
    expect(editors, findsNWidgets(2));
    await indentAction('使用制表符缩进');
    await choose('6');
    expectStatus('制表符宽度: 6');
    expect(
        tester
            .widgetList<RustTextInputField>(editors)
            .map((view) => view.tabSize),
        everyElement(6));

    await tester.tap(input(1));
    await tester.showKeyboard(input(1));
    controller(1).selection =
        TextSelection.collapsed(offset: original.indexOf('one'));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(controller(0).text, withTab);
    expect(controller(1).text, withTab);

    await indentAction('将缩进转换为空格');
    expectStatus('空格: 6');
    expect(controller(0).text, withSpaces);
    expect(controller(1).text, withSpaces);
    expect(controller(1).selection.extentOffset, withSpaces.indexOf('one'));

    await tester.tap(input(1));
    await tester.showKeyboard(input(1));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(controller(0).text, withTab);
    expect(controller(1).text, withTab);

    await indentAction('将缩进转换为空格');
    await tester.tap(input(1));
    await tester.showKeyboard(input(1));
    await sendDefaultSaveChord(tester);
    await tester.pumpAndSettle();
    expect(edited.readAsBytesSync(), diskBytes(withSpaces));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await mount();
    await choose('edit.rs');
    expect(controller(0).text, withSpaces);
    expectStatus('空格: 5');
    await tester
        .runAsync(() => file(left).writeAsString(jsonEncode(leftSettings(7))));
    for (var i = 0; i < 75 && find.text('空格: 7').evaluate().isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expectStatus('空格: 7');
    expect(edited.readAsBytesSync(), diskBytes(withSpaces));
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
