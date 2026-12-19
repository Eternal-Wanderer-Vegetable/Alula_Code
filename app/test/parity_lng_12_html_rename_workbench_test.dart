import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/editor/workspace_edit.dart';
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
  final native =
      Directory(p.join('..', 'scripts', 'html-language-server', 'node_modules'))
              .existsSync() &&
          File(p.join('native', 'tsserver',
                  Platform.isWindows ? 'node.exe' : 'node'))
              .existsSync();

  testWidgets('HTML F2 previews the matching tag pair and rejects stale edits',
      (tester) async {
    const source = '😀<section>section\n'
        '  <article><my-card>section</my-card></article>\n'
        '  <script>let section = 1; section++;</script>\n'
        '  <style>.section { color: red; }</style>\n'
        '</section>';
    final scratch = Directory.systemTemp.createTempSync('alula-html-rename-');
    final root = Directory(p.join(scratch.path, 'site'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final bytes = utf8.encode('\ufeff${source.replaceAll('\n', '\r\n')}');
    final file = File(p.join(root.path, 'test.html'))..writeAsBytesSync(bytes);
    File(p.join(profile.path, 'settings.json')).writeAsStringSync(jsonEncode({
      'editor.linkedEditing': false,
      'editor.quickSuggestions': false,
    }));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'workspace': root.path,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 570,
            'docs': [
              {'id': 570, 'path': file.path},
            ],
          }
        ],
      });

    tester.view.physicalSize = const Size(1440, 960);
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

    Future<void> until(bool Function() ready, String reason) async {
      for (var i = 0; i < 500 && !ready(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 18));
      }
      expect(ready(), isTrue, reason: reason);
    }

    final field = find.byType(RustTextInputField);
    final edit =
        find.descendant(of: field, matching: find.byType(EditableText));
    EditableText input() => tester.widget<EditableText>(edit);
    Future<void> caret(int offset) async {
      await tester.showKeyboard(edit);
      tester.testTextInput.updateEditingValue(input()
          .controller
          .value
          .copyWith(selection: TextSelection.collapsed(offset: offset)));
      await tester.pump();
    }

    await until(
        () =>
            edit.evaluate().isNotEmpty &&
            commands.context['editorHasRenameProvider'] == true,
        'native HTML rename attached');
    final doc = tester.widget<RustTextInputField>(field).inputWindow.document;
    String buffer() => doc.resync().content;

    final quick = find.byKey(const ValueKey('quick-input'));
    final name = find.descendant(of: quick, matching: find.byType(TextField));
    final dialog =
        find.byKey(const ValueKey('workbench-bulk-edit-preview-dialog'));
    final apply =
        find.byKey(const ValueKey('workbench-bulk-edit-preview-apply'));
    Future<void> start(int position, String expected) async {
      await caret(position);
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await until(
          () => name.evaluate().isNotEmpty, 'F2 rename input for $expected');
      await tester.pumpAndSettle();
      final controller = tester.widget<TextField>(name).controller!;
      expect(controller.text, expected);
      expect(controller.selection.textInside(controller.text), expected);
    }

    Future<void> submit(String value) async {
      await tester.enterText(name, value);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await until(() => quick.evaluate().isEmpty, 'rename input closes');
    }

    Future<void> preview(int position) async {
      await start(position, 'section');
      await submit('article');
      await until(() => dialog.evaluate().isNotEmpty,
          'the matching pair enters review');
      expect(find.text('已选择 2 / 2 项'), findsOneWidget);
      expect(buffer(), source);
      expect(file.readAsBytesSync(), bytes);
    }

    expect(buffer(), source);
    final version = doc.version;
    await start(source.indexOf('my-card') + 4, 'my-card');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await until(() => quick.evaluate().isEmpty && input().focusNode.hasFocus,
        'cancel restores focus');

    final opening = source.indexOf('section') + 1;
    await start(opening, 'section');
    await submit('section');
    await until(
        () => input().focusNode.hasFocus, 'unchanged names are ignored');
    expect(dialog, findsNothing);

    await start(source.indexOf('.section') + 2, 'section');
    await submit('article');
    await until(() => find.textContaining('未返回改名变更').evaluate().isNotEmpty,
        'style is not a tag');
    expect(dialog, findsNothing);
    expect(doc.version, version);

    await preview(source.lastIndexOf('section') + 2);
    await tester.tap(apply);
    final renamed = source
        .replaceFirst('<section>', '<article>')
        .replaceFirst('</section>', '</article>');
    await until(() => dialog.evaluate().isEmpty && buffer() == renamed,
        'one pair is renamed even when article already exists');
    expect(doc.isDirty, isTrue);
    expect(file.readAsBytesSync(), bytes);
    await commands.execute('editor.undo');
    await until(() => buffer() == source && !doc.isDirty,
        'undo restores the original pair in one step');

    await preview(opening);
    final dynamic state = tester.state(find.byType(WorkbenchPage));
    const extra = '<!-- draft -->';
    expect(
        state.applyWorkspaceEdit(WorkspaceEdit([
          WorkspaceDocumentEdit(uri: workbenchFileUri(file.path), edits: const [
            WorkspaceTextEdit(
                range: WorkspaceTextRange(
                    start: WorkspaceTextPosition(0, 0),
                    end: WorkspaceTextPosition(0, 0)),
                newText: extra),
          ]),
        ])),
        isTrue);
    await tester.pump();
    await tester.tap(apply);
    await until(
        () => find
            .byKey(const ValueKey('workbench-bulk-edit-preview-error'))
            .evaluate()
            .isNotEmpty,
        'apply refuses the stale original version');
    await tester
        .tap(find.byKey(const ValueKey('workbench-bulk-edit-preview-discard')));
    await until(() => dialog.evaluate().isEmpty, 'stale preview discarded');
    expect(buffer(), '$extra$source');
    expect(doc.isDirty, isTrue);
    expect(file.readAsBytesSync(), bytes);
  }, skip: !native);
}
