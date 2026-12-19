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
  final hasHtmlRuntime = Directory(
        p.join('..', 'scripts', 'html-language-server', 'node_modules'),
      ).existsSync() &&
      File(p.join(
        'native',
        'tsserver',
        Platform.isWindows ? 'node.exe' : 'node',
      )).existsSync();

  testWidgets(
      'pinned HTML providers use the document root and release services',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lng12-');
    final profile = p.join(scratch.path, 'profile');
    final left = p.join(scratch.path, 'left');
    final right = p.join(scratch.path, 'right');
    File write(String name, String value) => File(p.join(scratch.path, name))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(value);
    File writeJson(String name, Object value) => write(name, jsonEncode(value));
    writeJson(
        'profile/settings.json', {'emmet.showExpandedAbbreviation': 'never'});
    Map<String, Object> custom(String tag) => {
          'version': 1.1,
          'tags': [
            {
              'name': tag,
              'description': 'Documentation for $tag',
              'attributes': [
                {
                  'name': 'mode',
                  'values': [
                    {'name': 'ready'}
                  ]
                },
              ],
            },
          ],
        };
    writeJson('left/.vscode/settings.json', {
      'html.customData': ['data.json'],
      'html.completion.attributeDefaultValue': 'singlequotes',
    });
    writeJson('right/.vscode/settings.json', {
      'html.customData': ['data.json'],
      'html.suggest.html5': false,
    });
    final data = writeJson('left/data.json', custom('alula-left'));
    writeJson('right/data.json', custom('alula-right'));
    const leftText = '😀<alu>\n<alula-left mo>\n<input dis>\n'
        '<a href="./chi">partial</a>\n<a href="./child.html">open</a>\n';
    const rightText = '<alu>\n<butt>\n';
    final leftFile =
        write('left/left.html', '\ufeff${leftText.replaceAll('\n', '\r\n')}');
    final rightFile = write('right/right.html', rightText);
    final child = write('left/child.html', '<p>local link target</p>\n');
    final rustFile = write('left/test.rs', 'fn main() {}\n');
    final workspace = writeJson('sample.code-workspace', {
      'folders': [
        {'path': 'left'},
        {'path': 'right'}
      ],
      'settings': {
        'editor.quickSuggestions': false,
        'editor.wordBasedSuggestions': 'off'
      },
    });
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile);
    await tester.runAsync(() =>
        trust.setTrustForPaths([left, right, workspace.path], trusted: true));
    final session = SessionStore(path: p.join(profile, 'session.json'));
    session.save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
    final fake = File(p.join(
            '..',
            'target',
            'debug',
            Platform.isWindows
                ? 'async_completion_fake_lsp.exe'
                : 'async_completion_fake_lsp'))
        .absolute;
    final core = AlulaCore.load();
    tester.view.physicalSize = const Size(1500, 1080);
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
        useDesktopStartupEditor: true,
        languageServerCommand: [
          fake.path,
          p.join(scratch.path, 'rust.log'),
          '0'
        ],
        layoutStore: LayoutStore(path: p.join(profile, 'layout.json')),
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: p.join(profile, 'keys.json')),
        recentHistoryPath: p.join(profile, 'recent.json'),
        workspaceTrustStore: trust,
        onCommandServiceReady: (service) => commands = service,
      ),
    ));

    bool ready(String root, {bool html = true}) =>
        core.lsp.workspaceStatus(root, html: html).state == 'ready';
    Set<int> processRoots(String root) => core.runtime
        .processSnapshot()
        .where((row) =>
            row.kind == 'languageServer' && p.equals(row.workspace ?? '', root))
        .map((row) => row.rootPid)
        .toSet();

    Future<void> until(bool Function() condition, String reason) async {
      for (var attempt = 0; attempt < 350 && !condition(); attempt++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 18));
      }
      expect(condition(), true, reason: reason);
    }

    Future<void> command(String id) async {
      CommandExecutionStatus? status;
      final call = commands.execute(id).then((value) => status = value);
      await until(() => status != null, id);
      expect(await call, CommandExecutionStatus.executed);
    }

    final fields = find.byType(RustTextInputField);
    final input = fields.first;
    final editable =
        find.descendant(of: input, matching: find.byType(EditableText)).first;
    TextEditingController controller() =>
        tester.widget<EditableText>(editable).controller;
    AlulaDoc document() =>
        tester.widget<RustTextInputField>(input).inputWindow.document;
    Future<void> open(File file, String text) async {
      final name = find.text(p.basename(file.path)).hitTestable();
      await until(
          () => name.evaluate().isNotEmpty, 'explorer has ${file.path}');
      await tester.tap(name.first);
      await until(
          () =>
              fields.evaluate().isNotEmpty &&
              editable.evaluate().isNotEmpty &&
              controller().text == text,
          '${file.path} is open');
    }

    Future<void> caret(String part) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.showKeyboard(editable);
      final current = controller().value;
      final index = current.text.indexOf(part);
      expect(index, greaterThanOrEqualTo(0), reason: part);
      tester.testTextInput.updateEditingValue(current.copyWith(
        selection: TextSelection.collapsed(offset: index + part.length),
      ));
      await tester.pump();
    }

    Finder row(String label) => find.byWidgetPredicate((widget) =>
        widget is ListTile &&
        widget.title is Text &&
        (widget.title as Text).data == label);
    Future<void> suggest(String part, String label,
        {bool present = true}) async {
      await caret(part);
      await command('editor.completion');
      if (present) {
        await until(
            () => row(label).evaluate().isNotEmpty, 'suggest $label at $part');
      }
      expect(row(label), present ? findsOneWidget : findsNothing, reason: part);
    }

    expect(processRoots(left), isEmpty);
    expect(processRoots(right), isEmpty);
    await open(leftFile, leftText);
    await until(
        () =>
            ready(left) && core.lsp.completionProvider(document().id).supported,
        'left HTML starts without the Rust auto-start option');
    expect(processRoots(left), hasLength(1));
    expect(processRoots(right), isEmpty);
    expect(ready(left, html: false), false);

    await suggest('😀<alu', 'alula-left');
    expect(row('alula-right'), findsOneWidget);
    await suggest('<alula-left mo', 'mode');
    await tester.tap(row('mode'));
    await until(() => document().resync().content.contains("mode=''"),
        'apply HTML attribute snippet');
    expect(controller().selection.extentOffset,
        controller().text.indexOf("mode=''") + "mode='".length);
    await command('editor.undo');
    await until(
        () => controller().text == leftText, 'undo HTML attribute snippet');
    await suggest('<input dis', 'disabled');
    await suggest('href="./chi', 'child.html');
    await caret('<alula');
    await command('editor.action.showHover');
    await until(
        () => find
            .textContaining('Documentation for alula-left', findRichText: true)
            .evaluate()
            .isNotEmpty,
        'hover displays the project tag documentation');

    writeJson('left/data.json', custom('alula-updated'));
    await suggest('😀<alu', 'alula-updated');
    expect(row('alula-left'), findsNothing);
    data.writeAsStringSync('{bad json');
    await suggest('😀<alu', 'alula-updated', present: false);
    await command('workbench.actions.view.problems');
    await until(
        () => find
            .textContaining('HTML custom data data.json')
            .evaluate()
            .isNotEmpty,
        'the invalid project source is reported by the language service');
    writeJson('left/data.json', custom('alula-left'));
    await command(focusActiveEditorGroupCommandId);
    await suggest('😀<alu', 'alula-left');

    await caret('href="./child');
    await command('editor.action.openLink');
    await until(() => controller().text == '<p>local link target</p>\n',
        'open native HTML link');
    expect(child.readAsStringSync(), '<p>local link target</p>\n');
    expect(leftFile.readAsBytesSync(),
        utf8.encode('\ufeff${leftText.replaceAll('\n', '\r\n')}'));

    await open(rustFile, 'fn main() {}\n');
    await command('lsp.start');
    await until(() => ready(left, html: false),
        'Rust and HTML share a folder without sharing a process');
    expect(ready(left), true);
    expect(processRoots(left), hasLength(2));

    await open(rightFile, rightText);
    await until(
        () =>
            ready(right) &&
            core.lsp.completionProvider(document().id).supported,
        'right HTML starts independently');
    await suggest('<alu', 'alula-right');
    expect(row('alula-left'), findsOneWidget);
    await suggest('<butt', 'button', present: false);
    expect(processRoots(right), hasLength(1));

    await tester.pumpWidget(const SizedBox.shrink());
    await until(() => processRoots(left).isEmpty && processRoots(right).isEmpty,
        'closing the workbench waits for both HTML services and the Rust service');
    expect(ready(left), false);
    expect(ready(right), false);
    expect(ready(left, html: false), false);
  }, skip: !hasHtmlRuntime);
}
