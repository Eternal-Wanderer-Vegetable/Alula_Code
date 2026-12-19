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

const _function = 'export function twice(x: number) { return x * 2; }';
const _script = '$_function\nexport const answer = twice(21);\n';
const _library = 'export const other = 1;\n';

enum _Mode { existing, create, stale, cancel, conflict }

void main() {
  setUp(mockNativeDragDrop);
  test('only a single zero-based sentinel can request a new file', () {
    const zero = {'line': 0, 'offset': 0};
    const insert = {'start': zero, 'end': zero, 'newText': '😀\r\n'};
    final change = [
      {
        'fileName': 'twice.ts',
        'textChanges': [insert]
      },
    ];
    expect(typeScriptCodeActionEdits(change), isNull);
    final file = typeScriptCodeActionEdits(change, allowNewFiles: true)!.single;
    expect(file.create, isTrue);
    expect(file.edits.single.text, '😀\n');
    change.single['textChanges'] = [insert, insert];
    expect(typeScriptCodeActionEdits(change, allowNewFiles: true), isNull);
  });
  final runtime = File(p.join(
    'native',
    'tsserver',
    Platform.isWindows ? 'node.exe' : 'node',
  )).existsSync();
  final modes = ValueVariant(_Mode.values.toSet());
  testWidgets('Move to file uses a checked destination and a linked preview',
      (tester) async {
    final mode = modes.currentValue!;
    final scratch = Directory.systemTemp.createTempSync('alula-tsmove-');
    final root = Directory(p.join(scratch.path, '修复😀'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    File write(Directory parent, String name, String text) =>
        File(p.join(parent.path, name))..writeAsStringSync(text);

    String disk(String text) => '\ufeff${text.replaceAll('\n', '\r\n')}';
    final inputFile = write(root, 'a.ts', disk(_script));
    final newFile = File(p.join(root.path, '计算😀.ts'));
    final libFile = write(root, 'b.ts', disk(_library));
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
            'active': 587001,
            'docs': [
              {'id': 587001, 'path': inputFile.path}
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

    await until(() => commands.isEnabled('editor.action.refactor'),
        'native provider attaches');
    final core = AlulaCore.load();
    expect(core.typescript.status(587001)?['alive'], true);
    final original = document();

    final quick = find.byKey(const ValueKey('quick-input'));
    final picker = find.descendant(of: quick, matching: find.byType(TextField));
    Future<void> choose(String title) async {
      final option = find.descendant(of: quick, matching: find.text(title));
      await until(() => option.hitTestable().evaluate().isNotEmpty, title);
      await tester.tap(option);
      await tester.pump();
    }

    await tester.showKeyboard(editable);
    tester.testTextInput.updateEditingValue(controller().value.copyWith(
          selection:
              TextSelection(baseOffset: 0, extentOffset: _function.length),
        ));
    await tester.pump();
    final pending = commands.execute('editor.action.refactor');
    await until(() => picker.evaluate().isNotEmpty, 'refactor list');
    await tester.enterText(picker.first, 'Move to fi');
    await choose('Move to file');
    await until(
        () => find.text('输入新文件路径…').evaluate().isNotEmpty, 'destinations');
    expect(find.descendant(of: quick, matching: find.text('b.ts')),
        findsOneWidget);
    expect(
        find.descendant(of: quick, matching: find.text('a.ts')), findsNothing);
    final create = mode == _Mode.create || mode == _Mode.conflict;
    if (mode == _Mode.cancel) {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    } else if (create) {
      await choose('输入新文件路径…');
      final field = find.widgetWithText(TextField, '输入新文件路径');
      await until(() => field.evaluate().isNotEmpty, 'new target prompt');
      expect(tester.widget<TextField>(field).controller!.text, 'twice.ts');
      for (final (path, message) in [
        ('a.ts', '不能移动到当前文件。'),
        ('b.ts', '该文件已存在，请选择其他名称。'),
        ('../outside.ts', '目标必须位于工作区内。'),
        ('notes.md', '目标必须是 JavaScript 或 TypeScript 文件。'),
      ]) {
        await tester.enterText(field, path);
        await until(() => find.text(message).evaluate().isNotEmpty, path);
      }
      await tester.enterText(field, p.basename(newFile.path));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    } else if (mode == _Mode.stale) {
      await choose('选择现有文件…');
      final field = find.widgetWithText(TextField, '输入现有文件路径');
      await until(() => field.evaluate().isNotEmpty, 'existing target prompt');
      await tester.enterText(field, libFile.path);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    } else {
      await choose('b.ts');
    }
    if (mode != _Mode.cancel) {
      await until(() => preview.evaluate().isNotEmpty, 'preview both files');
      expect(text(), _script);
      expect(newFile.existsSync(), isFalse);
      expect(libFile.readAsBytesSync(), utf8.encode(disk(_library)));
      if (mode == _Mode.existing) {
        final checkbox = find.byKey(
            const ValueKey('workbench-bulk-edit-preview-resource-checkbox-1'));
        await tester.tap(checkbox);
        await tester.pump();
        await tester.tap(apply);
        await until(() => find.textContaining('工作区编辑未应用').evaluate().isNotEmpty,
            'a partial selection cannot delete only the source');
        expect(text(), _script);
        await tester.tap(checkbox);
        await tester.pump();
      }
      if (mode == _Mode.stale || mode == _Mode.conflict) {
        final changed = create ? newFile : libFile;
        changed.writeAsStringSync('// independent change');
        await tester.tap(apply);
        await until(() => find.textContaining('工作区编辑未应用').evaluate().isNotEmpty,
            'target identity changed before confirmation');
        expect(changed.readAsStringSync(), '// independent change');
        await tester.tap(close);
      } else {
        await tester.tap(apply);
        await until(() => preview.evaluate().isEmpty, 'linked changes apply');
        final name = create ? '计算😀' : 'b';
        expect(original.resync().content,
            'import { twice } from "./$name";\n\nexport const answer = twice(21);\n');
        expect(newFile.existsSync(), create);
        if (create) expect(newFile.readAsBytesSync(), isEmpty);
        expect(libFile.readAsBytesSync(), utf8.encode(disk(_library)));
        final tab = find.text('$name.ts •');
        await until(() => tab.evaluate().isNotEmpty, 'target stays dirty');
        await tester.tap(tab);
        await until(() => text().contains('export function twice'),
            'moved declaration');
        expect(text(), '${create ? '' : _library}$_function\n');
        await execute('editor.undo');
        await until(() => original.resync().content == _script,
            'single undo restores source');
        if (!create) expect(text(), _library);
      }
    }
    await until(() => quick.evaluate().isEmpty && preview.evaluate().isEmpty,
        'picker dismissed');
    expect(await pending, CommandExecutionStatus.executed);
    expect(original.resync().content, _script);
    expect(inputFile.readAsBytesSync(), utf8.encode(disk(_script)));
    if (mode != _Mode.stale) {
      expect(libFile.readAsBytesSync(), utf8.encode(disk(_library)));
    }
    expect(newFile.existsSync(), mode == _Mode.conflict);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
  }, variant: modes, skip: !runtime);
}
