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
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);
  final node = File(p.join(
    'native',
    'tsserver',
    Platform.isWindows ? 'node.exe' : 'node',
  )).existsSync();
  final helper = Directory(p.join(
    '..',
    'scripts',
    'html-language-server',
    'node_modules',
    '@vscode',
    'emmet-helper',
  )).existsSync();
  final runtime = node && helper;

  testWidgets('Emmet command, completion and Tab share the snippet transaction',
      (tester) async {
    const original = '<!-- 😀 -->\n  ul>li*2\n';
    const expanded =
        '<!-- 😀 -->\n  <ul>\n    <li></li>\n    <li></li>\n  </ul>\n';
    final fixture =
        await _Fixture.open(tester, filename: '索引 😀.html', text: original);
    await fixture.caret(original.lastIndexOf('\n'));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await fixture.until(() => fixture.text == original.replaceAll('*2', '*2 '),
        'disabled Emmet Tab uses normal indentation');
    await fixture.execute('editor.undo');
    await fixture.until(
        () => fixture.text == original, 'undo normal indentation');

    await fixture.caret(original.lastIndexOf('\n'));
    await fixture.execute('editor.emmet.action.expandAbbreviation');
    await fixture.until(
        () => fixture.text == expanded, 'expand the UTF-16 range');
    expect(fixture.selection.baseOffset, expanded.indexOf('</li>'));

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await fixture.until(
        () => fixture.selection.baseOffset == expanded.lastIndexOf('</li>'),
        'Tab moves to the second Emmet placeholder');
    await fixture.execute('editor.undo');
    await fixture.until(
        () => fixture.text == original, 'one undo restores the abbreviation');

    await fixture.caret(original.lastIndexOf('\n'));
    await fixture.execute('editor.completion');
    final candidate = find.byWidgetPredicate((widget) =>
        widget is ListTile &&
        widget.title is Text &&
        (widget.title as Text).data == 'ul>li*2');
    await fixture.until(
        () => candidate.evaluate().isNotEmpty, 'show the Emmet candidate');
    await tester.tap(candidate.first);
    await fixture.until(
        () => fixture.text == expanded, 'accept the candidate as a snippet');
    await fixture.execute('editor.undo');
    await fixture.until(() => fixture.text == original,
        'one undo restores the completion edit');
    expect(fixture.nativeProcesses, isNotEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await fixture.until(() => fixture.nativeProcesses.isEmpty,
        'close the Emmet language worker');
  },
      skip: !runtime,
      variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets(
      'mapped Tab expands all carets and invalid input falls back to indentation',
      (tester) async {
    const original = 'p.note\np.note\n';
    final fixture = await _Fixture.open(
      tester,
      filename: 'notes.txt',
      text: original,
      tab: true,
    );
    await fixture.caret(original.indexOf('\n'));
    await fixture.execute('editor.addCursorBelow');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await fixture.until(
        () => fixture.text == '<p class="note"></p>\n<p class="note"></p>\n',
        'apply expansions at both caret ranges');
    await fixture.execute('editor.undo');
    await fixture.until(() => fixture.text == original,
        'both replacements share a single undo step');

    await fixture.edit('ul>>');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await fixture.until(() => fixture.text == 'ul>>  ',
        'invalid abbreviation leaves ordinary Tab');
  },
      skip: !runtime,
      variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets('a user Tab shortcut takes priority over Emmet expansion',
      (tester) async {
    const original = 'ul>li';
    final fixture = await _Fixture.open(
      tester,
      filename: 'notes.txt',
      text: original,
      tab: true,
      overrideTab: true,
    );
    await fixture.caret(original.length);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await fixture.until(
      () =>
          fixture.selection ==
          const TextSelection(baseOffset: 0, extentOffset: 5),
      'execute the user Tab binding',
    );
    expect(fixture.text, original);
    expect(fixture.nativeProcesses, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  },
      skip: !runtime,
      variant: const TargetPlatformVariant({TargetPlatform.windows}));
}

final class _Fixture {
  _Fixture(this.tester, this.workspace);

  final WidgetTester tester;
  final Directory workspace;
  late CommandService commands;

  static Future<_Fixture> open(
    WidgetTester tester, {
    required String filename,
    required String text,
    bool tab = false,
    bool overrideTab = false,
  }) async {
    final scratch = Directory.systemTemp.createTempSync('alula-emmet-');
    final workspace = Directory(p.join(scratch.path, '项目 😀'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final file = File(p.join(workspace.path, filename))
      ..writeAsStringSync('\ufeff${text.replaceAll('\n', '\r\n')}');
    final settings = File(p.join(workspace.path, '.vscode', 'settings.json'));
    settings.parent.createSync();
    settings.writeAsStringSync(jsonEncode({
      'emmet.includeLanguages': {'plaintext': 'html'},
      'emmet.triggerExpansionOnTab': tab,
      'editor.quickSuggestions': false,
      'editor.wordBasedSuggestions': 'off',
      'editor.insertSpaces': true,
      'editor.tabSize': 2,
      'editor.detectIndentation': false,
    }));
    final keybindingsFile = File(p.join(profile.path, 'keybindings.json'));
    if (overrideTab) {
      keybindingsFile.writeAsStringSync(jsonEncode([
        {
          'key': 'tab',
          'command': 'editor.action.selectAll',
          'when': 'editorTextFocus'
        },
      ]));
    }
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(workspace.path, trusted: true));
    const id = 454221;
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': id,
            'docs': [
              {'id': id, 'path': file.path},
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1540, 1040);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    final fixture = _Fixture(tester, workspace);
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        autoLsp: false,
        useDesktopStartupEditor: true,
        workspaceTrustStore: trust,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: keybindingsFile.path),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
        onCommandServiceReady: (service) => fixture.commands = service,
      ),
    ));
    await fixture.until(
      () => fixture.editor.evaluate().isNotEmpty && fixture.document.id == id,
      'restore document',
    );
    return fixture;
  }

  Finder get editor => find.byType(RustTextInputField).first;
  Finder get input =>
      find.descendant(of: editor, matching: find.byType(EditableText)).first;
  AlulaDoc get document =>
      tester.widget<RustTextInputField>(editor).inputWindow.document;
  String get text => document.resync().content;
  TextSelection get selection =>
      tester.widget<EditableText>(input).controller.selection;

  Set<int> get nativeProcesses => AlulaCore.load()
      .runtime
      .processSnapshot()
      .where((process) =>
          p.basenameWithoutExtension(process.label) == 'node' &&
          p.equals(process.workspace ?? '', workspace.path))
      .map((process) => process.rootPid)
      .toSet();

  Future<void> until(bool Function() condition, String reason) async {
    for (var attempt = 0; !condition() && attempt < 450; attempt++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 18));
    }
    if (condition()) return;
    final detail = editor.evaluate().isEmpty
        ? reason
        : '$reason. Text: ${jsonEncode(text)}; selection: $selection; workers: $nativeProcesses';
    fail(detail);
  }

  Future<void> execute(String command) async {
    CommandExecutionStatus? status;
    final pending = commands.execute(command).then((value) => status = value);
    await until(() => status != null, command);
    expect(await pending, CommandExecutionStatus.executed);
  }

  Future<void> caret(int offset) async {
    await tester.showKeyboard(input);
    final value = tester.widget<EditableText>(input).controller.value;
    tester.testTextInput.updateEditingValue(value.copyWith(
      selection: TextSelection.collapsed(offset: offset),
    ));
    await tester.pump();
  }

  Future<void> edit(String text) async {
    await tester.showKeyboard(input);
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    ));
    await tester.pump();
  }
}
