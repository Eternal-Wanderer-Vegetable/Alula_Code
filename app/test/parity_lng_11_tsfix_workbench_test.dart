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

const _script = 'import { Box } from "./lib";\n'
    '/* 😀 */ materialize(2);\n'
    'materialize(3);\n'
    'const box = new Box();\n'
    'box.missing();\n'
    'export function calculate(left: number, right: number) {\n'
    '  return left + right;\n'
    '}\n';
const _library =
    'export function materialize(x: number) { return x; }\nexport class Box {}\n';

enum _Mode { batch, member, extract, stale }

void main() {
  setUp(mockNativeDragDrop);
  final runtime = File(p.join(
    'native',
    'tsserver',
    Platform.isWindows ? 'node.exe' : 'node',
  )).existsSync();
  final modes = ValueVariant(_Mode.values.toSet());
  testWidgets(
      'native diagnostics, fixes and refactors use the workspace preview',
      (tester) async {
    final mode = modes.currentValue!;
    final scratch = Directory.systemTemp.createTempSync('alula-tsfix-');
    final root = Directory(p.join(scratch.path, '修复😀'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    File write(Directory parent, String name, String text) =>
        File(p.join(parent.path, name))..writeAsStringSync(text);

    String disk(String text) => '\ufeff${text.replaceAll('\n', '\r\n')}';
    final inputFile = write(root, 'entry.ts', disk(_script));
    final libFile = write(root, 'lib.ts', disk(_library));
    write(root, 'tsconfig.json',
        '{"compilerOptions":{"module":"Preserve","moduleResolution":"Bundler","strict":true}}');
    write(
        profile,
        'settings.json',
        jsonEncode({
          'editor.quickSuggestions': false,
          'editor.tabSize': 2,
          'js/ts.tsserver.automaticTypeAcquisition.enabled': false,
          'js/ts.preferences.quoteStyle': 'double',
        }));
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
        autoFolder: root.path,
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
    }

    final editor = find.byType(RustTextInputField).first;
    final editable =
        find.descendant(of: editor, matching: find.byType(EditableText)).first;
    TextEditingController controller() =>
        tester.widget<EditableText>(editable).controller;
    AlulaDoc document() =>
        tester.widget<RustTextInputField>(editor).inputWindow.document;
    String text() => document().resync().content;
    final preview =
        find.byKey(const ValueKey('workbench-bulk-edit-preview-dialog'));
    final apply =
        find.byKey(const ValueKey('workbench-bulk-edit-preview-apply'));
    final close =
        find.byKey(const ValueKey('workbench-bulk-edit-preview-close'));

    await until(() => commands.isEnabled('editor.action.quickFix'),
        'native provider attaches');
    final core = AlulaCore.load();
    expect(core.typescript.status(435001)?['alive'], true);
    final original = document();
    await execute('workbench.actions.view.problems');
    final problems = find.byKey(const ValueKey('problems-results-focus'));
    final importProblem = find.descendant(
      of: problems,
      matching: find.textContaining("Cannot find name 'materialize'",
          findRichText: true),
    );
    await until(() => importProblem.evaluate().length == 2,
        'two current TS2304 diagnostics');

    Future<void> select(String word, {bool range = false}) async {
      await tester.showKeyboard(editable);
      final value = controller().value;
      final start = value.text.indexOf(word);
      expect(start, greaterThanOrEqualTo(0));
      tester.testTextInput.updateEditingValue(value.copyWith(
        selection: range
            ? TextSelection(
                baseOffset: start, extentOffset: start + word.length)
            : TextSelection.collapsed(offset: start + 1),
      ));
      await tester.pump();
    }

    Future<void> choose(String title) async {
      final row = find.text(title);
      await until(() => row.evaluate().isNotEmpty, title);
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pump();
    }

    Future<void> cancelPreview() async {
      await tester.tap(close);
      await until(() => preview.evaluate().isEmpty, 'preview closes');
    }

    if (mode == _Mode.batch || mode == _Mode.stale) {
      await select('materialize');
      final action = commands.execute('editor.action.quickFix');
      await choose('Add all missing imports');
      await until(() => preview.evaluate().isNotEmpty,
          'preview the combined native fix');
      if (mode == _Mode.batch) {
        await tester.tap(apply);
        final expected =
            _script.replaceFirst('{ Box }', '{ Box, materialize }');
        await until(() => original.resync().content == expected,
            'both uses share one new import');
        expect(await action, CommandExecutionStatus.executed);
        expect(RegExp('Box, materialize').allMatches(text()), hasLength(1));
        expect(inputFile.readAsBytesSync(), utf8.encode(disk(_script)));
        await execute('editor.undo');
        await until(() => original.resync().content == _script,
            'undo the native fix once');
      } else {
        final oldVersion = original.version;
        original.applyWith(oldVersion, [TextOp.insert(0, '// changed\n')]);
        await tester.tap(apply);
        await until(() => find.textContaining('工作区编辑未应用').evaluate().isNotEmpty,
            'the stale diagnostic preview cannot apply');
        expect(original.resync().content, '// changed\n$_script');
        await cancelPreview();
        expect(await action, CommandExecutionStatus.executed);
        expect(inputFile.readAsBytesSync(), utf8.encode(disk(_script)));
      }
    } else if (mode == _Mode.member) {
      await select('missing');
      final action = commands.execute('editor.action.quickFix');
      await choose("Declare method 'missing'");
      await until(
          () => preview.evaluate().isNotEmpty, 'cross-file method preview');
      final changed = '$_library// changed on disk\n';
      libFile.writeAsStringSync(disk(changed));
      await tester.tap(apply);
      await until(() => find.textContaining('工作区编辑未应用').evaluate().isNotEmpty,
          'changed cold target prevents the full transaction');
      expect(original.resync().content, _script);
      expect(libFile.readAsBytesSync(), utf8.encode(disk(changed)));
      await cancelPreview();
      expect(await action, CommandExecutionStatus.executed);
      libFile.writeAsStringSync(disk(_library));
      await select('missing');
      final retry = commands.execute('editor.action.quickFix');
      await choose("Declare method 'missing'");
      await until(() => preview.evaluate().isNotEmpty, 'preview member again');
      await tester.tap(apply);
      expect(await retry, CommandExecutionStatus.executed);
      await until(() => find.text('lib.ts •').evaluate().isNotEmpty,
          'updated cold file is dirty');
      expect(libFile.readAsBytesSync(), utf8.encode(disk(_library)));
      await tester.tap(find.text('lib.ts •'));
      await until(() => text().contains('missing() {'),
          'method and newline edits merge');
      expect(
          text(),
          _library.replaceFirst('Box {}',
              'Box {\n  missing() {\n    throw new Error("Method not implemented.");\n  }\n}'));
      await execute('editor.undo');
      await until(() => text() == _library, 'undo the cross-file fix');
    } else {
      await select('import', range: true);
      final invalid = commands.execute('editor.action.refactor');
      final finder = find.descendant(
        of: find.byKey(const ValueKey('quick-input')),
        matching: find.byType(TextField),
      );
      await until(() => finder.evaluate().isNotEmpty, 'refactor picker opens');
      await tester.enterText(finder.first, 'Extract function');
      await until(
          () => find
              .text('Statement or expression expected.')
              .evaluate()
              .isNotEmpty,
          'upstream disabled reason is preserved');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await until(() => finder.evaluate().isEmpty, 'close the disabled list');
      expect(await invalid, CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
      expect(text(), _script);
      await select('left + right', range: true);
      bool closed = false;
      final valid = commands.execute('editor.action.refactor').then((result) {
        closed = true;
        return result;
      });
      const title = "Extract to inner function in function 'calculate'";
      await until(
          () => finder.evaluate().isNotEmpty, 'open the refactor picker');
      await tester.enterText(finder.first, title);
      await until(() => find.text(title).hitTestable().evaluate().isNotEmpty,
          'the exact native refactor is visible');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      final name = find.widgetWithText(TextField, '命名提取的符号');
      await until(() => closed || name.evaluate().isNotEmpty,
          'wait for native extraction result');
      expect(name, findsOneWidget,
          reason: tester
              .widgetList<Text>(find.byType(Text))
              .map((widget) => widget.data)
              .whereType<String>()
              .lastOrNull);
      expect(tester.widget<TextField>(name).controller!.text, 'newFunction');
      await tester.enterText(name, 'combineValues');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await until(
          () => preview.evaluate().isNotEmpty, 'preview named extraction');
      expect(text(), _script);
      await tester.tap(apply);
      await until(() => text().contains('function combineValues()'),
          'extracted function added');
      expect(await valid, CommandExecutionStatus.executed);
      expect(
          text(),
          _script.replaceFirst('  return left + right;\n',
              '  return combineValues();\n\n  function combineValues() {\n    return left + right;\n  }\n'));
      await until(
        () =>
            controller().selection.textInside(controller().text) ==
            'combineValues',
        'the generated identifier is selected in the editor',
      );
      await execute('editor.undo');
      await until(
          () => text() == _script, 'one undo restores extraction and naming');
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
  }, variant: modes, skip: !runtime);
}
