import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/editor_document_colors.dart';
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
  final native =
      Directory(p.join('..', 'scripts', 'html-language-server', 'node_modules'))
              .existsSync() &&
          File(p.join('native', 'tsserver',
                  Platform.isWindows ? 'node.exe' : 'node'))
              .existsSync();

  testWidgets('embedded HTML features track the original editor document',
      (tester) async {
    const host = '😀<main title="#bbaacc">colr: red; const x = ;</main>\n';
    const style =
        '😀<style>.card {colr: red; color: #48a0cc; background: url("./ch");}</style>\n';
    const attribute =
        '<div style="color:re; border-color:#00ff00" onclick="document.bo"></div>\n';
    const script = '<script>const x = ; document.bo</script>\n';
    const tail = '<style>.tail {color: blue;}';
    const source = '$host$style$attribute$script$tail';
    final scratch = Directory.systemTemp.createTempSync('alula-htmlembed-');
    final root = Directory(p.join(scratch.path, 'site'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final input = File(p.join(root.path, 'fixture.html'))
      ..writeAsStringSync('\ufeff${source.replaceAll('\n', '\r\n')}');
    File(p.join(root.path, 'child.png')).writeAsStringSync('');
    final settings = File(p.join(profile.path, 'settings.json'));
    void setValidation({required bool scripts, required bool styles}) {
      settings.writeAsStringSync(jsonEncode({
        'html.validate.scripts': scripts,
        'html.validate.styles': styles,
        'html.autoClosingTags': false,
        'editor.quickSuggestions': false,
        'editor.defaultColorDecorators': 'never',
        'editor.colorDecoratorsActivatedOn': 'click',
      }));
    }

    setValidation(scripts: true, styles: true);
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
            'active': 440001,
            'docs': [
              {'id': 440001, 'path': input.path},
            ],
          }
        ],
      });

    tester.view.physicalSize = const Size(1560, 1120);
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

    Future<void> until(bool Function() predicate, String description) async {
      for (var count = 0; count < 400 && !predicate(); count++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 18));
      }
      expect(predicate(), isTrue, reason: description);
    }

    Future<void> execute(String command) async {
      CommandExecutionStatus? result;
      final requested =
          commands.execute(command).then((value) => result = value);
      await until(() => result != null, command);
      expect(await requested, CommandExecutionStatus.executed);
    }

    final fields = find.byType(RustTextInputField);
    final edit = find
        .descendant(of: fields.first, matching: find.byType(EditableText))
        .first;
    AlulaDoc document() =>
        tester.widget<RustTextInputField>(fields.first).inputWindow.document;
    TextEditingController controller() =>
        tester.widget<EditableText>(edit).controller;
    String text() => document().resync().content;

    final core = AlulaCore.load();
    await until(
        () =>
            fields.evaluate().isNotEmpty &&
            core.lsp.completionProvider(document().id).supported,
        'the restored document has a native HTML provider');
    expect(text(), source);

    Finder row(String name) => find.byWidgetPredicate((widget) =>
        widget is ListTile &&
        widget.title is Text &&
        (widget.title as Text).data == name);
    Future<void> suggest(String part, String name) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.showKeyboard(edit);
      final at = text().indexOf(part);
      expect(at, greaterThanOrEqualTo(0));
      tester.testTextInput.updateEditingValue(controller().value.copyWith(
          selection: TextSelection.collapsed(offset: at + part.length)));
      await tester.pump();
      await execute('editor.completion');
      await until(() => row(name).evaluate().isNotEmpty,
          'native completion for $name at $part');
    }

    await suggest('url("./ch', 'child.png');
    await suggest('style="color:re', 'red');
    await suggest('onclick="document.bo', 'body');
    await tester.tap(row('body').first);
    final accepted =
        source.replaceFirst('onclick="document.bo', 'onclick="document.body');
    await until(() => text() == accepted,
        'accept replaces only the JavaScript property');
    await execute('editor.undo');
    await until(
        () => text() == source, 'one undo restores the embedded attribute');
    await suggest('const x = ; document.bo', 'body');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);

    final swatches = find.byType(EditorColorSwatch);
    await until(() => swatches.evaluate().length == 4,
        'native CSS colors include the unterminated style block');
    final colors = tester
        .widgetList<EditorColorSwatch>(swatches)
        .map((s) => s.item)
        .toList();
    final expectedStarts = [
      source.indexOf('red', source.indexOf('<style>')),
      source.indexOf('#48a0cc'),
      source.indexOf('#00ff00'),
      source.indexOf('blue'),
    ];
    expect(colors.map((color) => color.start), expectedStarts);
    await tester.tap(swatches.at(1));
    await until(
        () =>
            find
                .byKey(const ValueKey('editor-color-picker'))
                .evaluate()
                .isNotEmpty &&
            find.text('#48a0cc').evaluate().isNotEmpty,
        'the HTML stylesheet color has native presentations');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);

    await execute('workbench.actions.view.problems');
    final css = find.textContaining("Unknown property: 'colr'");
    final js = find.textContaining('Expression expected.');
    bool visible(Finder finder) => finder.evaluate().isNotEmpty;
    await until(() => visible(css) && visible(js),
        'Problems lists the style and script diagnostics');
    expect(css, findsOneWidget,
        reason: 'the HTML host text has no CSS warning');
    expect(js, findsOneWidget,
        reason: 'the HTML host text has no script error');

    setValidation(scripts: false, styles: true);
    await until(
        () => visible(css) && !visible(js), 'disable script validation only');
    expect(swatches, findsNWidgets(4),
        reason: 'validation leaves the color provider active');
    setValidation(scripts: true, styles: false);
    await until(
        () => !visible(css) && visible(js), 'disable style validation only');
    setValidation(scripts: true, styles: true);
    await until(() => visible(css) && visible(js), 'restore both validators');

    await tester.showKeyboard(edit);
    final previousVersion = document().version;
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: host,
      selection: TextSelection.collapsed(offset: host.length),
    ));
    await tester.pump();
    await until(
        () =>
            document().version > previousVersion &&
            text() == host &&
            !visible(css) &&
            !visible(js) &&
            swatches.evaluate().isEmpty,
        'removing all embedded regions clears their versioned markers and swatches');
    expect(input.readAsBytesSync(),
        utf8.encode('\ufeff${source.replaceAll('\n', '\r\n')}'));
  }, skip: !native);
}
