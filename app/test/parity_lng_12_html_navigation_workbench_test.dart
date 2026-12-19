import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/definition_peek.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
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

  testWidgets(
      'HTML script navigation and parameter hints use the current draft',
      (tester) async {
    const source = '<section>\n'
        '  <script>\n'
        '    function add(a, b) { return a + b; }\n'
        '    const sum = add(1, 2);\n'
        '    const broken = ;\n'
        '  </script>\n'
        '  <style>.a { colr: red; }</style>\n'
        '</section>';
    final scratch = Directory.systemTemp.createTempSync('alula-html-nav-');
    final root = Directory(p.join(scratch.path, 'site'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final bytes = utf8.encode('\ufeff${source.replaceAll('\n', '\r\n')}');
    final file = File(p.join(root.path, 'test.html'))..writeAsBytesSync(bytes);
    File(p.join(profile.path, 'settings.json')).writeAsStringSync(jsonEncode({
      'html.validate.scripts': false,
      'editor.parameterHints.enabled': false,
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
            'active': 568,
            'docs': [
              {'id': 568, 'path': file.path},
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
            commands.context['editorHasSignatureHelpProvider'] == true,
        'the embedded script provider attaches to HTML');
    final doc = tester.widget<RustTextInputField>(field).inputWindow.document;
    expect(doc.resync().content, source);
    final version = doc.version;
    await caret(source.indexOf('section') + 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.f12);
    await until(() => find.text('未找到「section」的定义').evaluate().isNotEmpty,
        'F12 does not resolve an HTML tag as JavaScript');
    expect(doc.version, version);

    final draft = source
        .replaceFirst('function', '/*🌟*/function')
        .replaceFirst('const sum', '/*🌟*/const sum');
    final call = draft.indexOf('add(1');
    await tester.showKeyboard(edit);
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: call + 1),
    ));
    await until(() => doc.version > version && doc.resync().content == draft,
        'the service sees an unsaved UTF-16 shift on both lines');
    final editedVersion = doc.version;
    await tester.sendKeyEvent(LogicalKeyboardKey.f12);
    await until(
        () =>
            input().controller.selection ==
                TextSelection.collapsed(offset: draft.indexOf('add(a')) &&
            input().focusNode.hasFocus,
        'F12 focuses the declaration in the same editor');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f12);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    final peek = find.byType(DefinitionPeek);
    await until(() => peek.evaluate().isNotEmpty,
        'Shift+F12 includes the declaration and the call');
    final entries = tester.widget<DefinitionPeek>(peek).entries;
    expect(entries.every((entry) => p.equals(entry.path, file.path)), isTrue);
    expect(
      entries.map((entry) {
        final target = entry.target;
        return (
          target.line,
          target.character,
          target.endLine,
          target.endCharacter
        );
      }),
      unorderedEquals([(2, 19, 2, 22), (3, 22, 3, 25)]),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await until(() => peek.evaluate().isEmpty, 'Escape closes the references');

    final modifier = defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    final label = find.byKey(const ValueKey('signature-label'));
    for (final (offset, parameter) in [(4, 'a: any'), (7, 'b: any')]) {
      await caret(call + offset);
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(modifier);
      await until(() => label.evaluate().isNotEmpty,
          'manual signature help works with automatic hints disabled');
      final span = tester.widget<Text>(label).textSpan! as TextSpan;
      expect(span.toPlainText(), 'add(a: any, b: any): any');
      expect(
          span.children!
              .where((child) => child.style?.fontWeight == FontWeight.bold)
              .single
              .toPlainText(),
          parameter);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(label, findsNothing);
      expect(input().focusNode.hasFocus, isTrue);
    }
    expect(doc.version, editedVersion);
    expect(doc.resync().content, draft);
    expect(doc.isDirty, isTrue);
    expect(file.readAsBytesSync(), bytes);
    await commands.execute('editor.undo');
    await until(() => doc.resync().content == source && !doc.isDirty,
        'a single undo restores the clean document');
    expect(file.readAsBytesSync(), bytes);
    await tester.pumpWidget(const SizedBox.shrink());
    // Let the last outline poll observe disposal before timer verification.
    await tester.pump(const Duration(milliseconds: 20));
  }, skip: !native);
}
