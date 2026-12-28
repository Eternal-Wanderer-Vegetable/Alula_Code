import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/language_formatting.dart';
import 'package:alula_app/editor/language_provider_registry.dart';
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
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);

  testWidgets('formats document and multiple selections with UTF-8 LSP edits',
      (tester) async {
    const original = 'fn test() { /* 😀 */ let   a = 1; }\n'
        'let   two = 2;\n'
        'let   three = 3;\n'
        '// invalid\n'
        '// delayed\n';
    final fixture = await _Fixture.mount(
      tester,
      text: original,
      autoLsp: true,
      settings: '{"editor.detectIndentation":false,'
          '"editor.tabSize":8,"editor.insertSpaces":false}',
    );
    await fixture
        .until(() => fixture.events().contains('textDocument/didOpen'));
    final initialBytes = fixture.source.readAsBytesSync();

    final before = original.indexOf(' = 1');
    await fixture.caret(before);
    await fixture.keys(LogicalKeyboardKey.keyF, const [
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.altLeft,
    ]);
    await fixture
        .until(() => fixture.buffer() == original.replaceAll('   ', ' '));
    expect(fixture.editable().controller.selection.extentOffset, before - 2);
    final whole = fixture.requests('textDocument/formatting').single;
    final options = whole['options'] as Map<String, Object?>;
    expect(options['tabSize'], 8);
    expect(options['insertSpaces'], false);
    expect(fixture.source.readAsBytesSync(), initialBytes);
    final formattedBytes = utf8.encode(
      '\uFEFF${fixture.buffer().replaceAll('\n', '\r\n')}',
    );
    await fixture.run(saveFileCommandId);
    await fixture.until(() =>
        base64Encode(fixture.source.readAsBytesSync()) ==
        base64Encode(formattedBytes));
    await fixture.undo();
    expect(fixture.buffer(), original);
    await fixture.run(saveFileCommandId);
    await fixture.until(() =>
        base64Encode(fixture.source.readAsBytesSync()) ==
        base64Encode(initialBytes));

    await fixture.caret(original.indexOf('two'));
    await fixture.run('editor.addCursorBelow');
    await fixture
        .until(() => fixture.editor().additionalSelections.length == 1);
    await fixture.run('editor.action.formatSelection');
    await fixture.until(() => fixture.buffer().contains('let three'));
    expect(fixture.buffer(), contains('😀 */ let   a'));
    expect(fixture.buffer(), contains('let two'));
    expect(fixture.editor().additionalSelections, hasLength(1));
    expect(
        fixture.requests('textDocument/rangeFormatting').map((entry) {
          final range = entry['range'] as Map<String, Object?>;
          return (range['start'] as Map<String, Object?>)['line'];
        }),
        [1, 2]);
    await fixture.undo();
    expect(fixture.buffer(), original);

    await fixture.keys(LogicalKeyboardKey.escape, const []);
    expect(fixture.editor().additionalSelections, isEmpty);
    await fixture.caret(original.indexOf('invalid'));
    await fixture.run('editor.action.formatSelection');
    await fixture
        .until(() => find.textContaining('格式化失败').evaluate().isNotEmpty);
    expect(fixture.buffer(), original);

    await fixture.caret(original.indexOf('delayed'));
    final oldRequests = fixture.requests('textDocument/rangeFormatting').length;
    final oldCancels =
        fixture.events().where((line) => line == r'$/cancelRequest').length;
    await fixture.run('editor.action.formatSelection');
    await fixture.until(() =>
        fixture.requests('textDocument/rangeFormatting').length > oldRequests);
    const draft = '$original// user draft\n';
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: 0),
    ));
    await tester.pumpAndSettle();
    await fixture.until(() =>
        fixture.events().where((line) => line == r'$/cancelRequest').length >
        oldCancels);
    fixture.release.createSync();
    await fixture.until(() => fixture.events().contains('late formatting'));
    expect(fixture.buffer(), draft);
    expect(fixture.source.readAsBytesSync(), initialBytes);
  });

  testWidgets(
      'selects resource formatters and repairs a stale language default',
      (tester) async {
    final calls = <String>[];
    LanguageFormatter formatter(String id, String label, String replacement) =>
        LanguageFormatter(
          id: id,
          label: label,
          selectors: [
            LanguageDocumentSelector(languageId: 'rust', scheme: 'file')
          ],
          format: (request) async {
            calls.add(id);
            return [
              WorkspaceTextEdit(
                range: WorkspaceTextRange(
                  start: const WorkspaceTextPosition(0, 0),
                  end: WorkspaceTextPosition(0, request.text.indexOf('\n')),
                ),
                newText: replacement,
              ),
            ];
          },
        );
    final fixture = await _Fixture.mount(
      tester,
      text: 'fn input() {}\n',
      settings: '// keep profile comment\n'
          '{"[rust]":{"editor.defaultFormatter":"obsolete.formatter"},'
          '"editor.wordWrap":"off"}\n',
      formatters: [
        formatter('fixture.a', 'Fixture A', 'fn first() {}'),
        formatter('fixture.b', 'Fixture B', 'fn second() {}'),
      ],
      addPlainText: true,
    );
    final picker = find.byKey(const ValueKey('quick-input'));

    await fixture.run('editor.action.formatDocument');
    await fixture
        .until(() => find.text('选择默认格式器 · rust').evaluate().isNotEmpty);
    expect(find.textContaining('当前默认格式器不可用'), findsOneWidget);
    await fixture.choose('Fixture B');
    await fixture.until(() => fixture.buffer() == 'fn second() {}\n');
    expect(calls, ['fixture.b']);
    final settings = fixture.settings.readAsStringSync();
    expect(settings, contains('// keep profile comment'));
    final json = jsonDecode(settings.substring(settings.indexOf('\n') + 1))
        as Map<String, Object?>;
    expect(json['[rust]'], {'editor.defaultFormatter': 'fixture.b'});
    expect(json['editor.wordWrap'], 'off');

    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    await fixture.run('editor.action.formatDocument');
    await fixture.until(() => calls.length == 2);
    expect(calls.last, 'fixture.b');
    expect(picker, findsNothing);

    await fixture.run('editor.action.formatDocument.multiple');
    await fixture.choose('Fixture A');
    await fixture.until(() => fixture.buffer() == 'fn first() {}\n');
    expect(calls, ['fixture.b', 'fixture.b', 'fixture.a']);
    expect(fixture.settings.readAsStringSync(), settings);

    await tester.tap(find.byKey(const ValueKey('editor-tab-label-editor-13')));
    await tester.pumpAndSettle();
    await fixture.run('editor.action.formatDocument');
    await fixture.until(() => find.text('当前文档没有可用的格式器').evaluate().isNotEmpty);
    expect(fixture.buffer(), 'plain notes\n');
    expect(calls, hasLength(3));
  });
}

class _Fixture {
  _Fixture(this.tester, this.source, this.settings, this.trace, this.release);

  final WidgetTester tester;
  final File source;
  final File settings;
  final File trace;
  final File release;
  late CommandService commands;

  static Future<_Fixture> mount(
    WidgetTester tester, {
    required String text,
    required String settings,
    bool autoLsp = false,
    bool addPlainText = false,
    List<LanguageFormatter> formatters = const [],
  }) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lng-09-format');
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(scratch, tester: tester);
    });
    final workspace = Directory(p.join(scratch.path, 'workspace'))
      ..createSync();
    final source = File(p.join(workspace.path, 'source.rs'))
      ..writeAsStringSync('\uFEFF${text.replaceAll('\n', '\r\n')}');
    final notes = File(p.join(workspace.path, 'notes.txt'));
    if (addPlainText) notes.writeAsStringSync('plain notes\n');
    final settingsFile = File(p.join(profile.path, 'settings.json'))
      ..writeAsStringSync(settings);
    final trace = File(p.join(scratch.path, 'format.log'));
    final release = File(p.join(scratch.path, 'format.format-release'));
    final fixture = _Fixture(tester, source, settingsFile, trace, release);
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(workspace.path, trusted: true));
    final binary = Platform.isWindows
        ? 'async_completion_fake_lsp.exe'
        : 'async_completion_fake_lsp';
    final server = File.fromUri(
      Directory.current.parent.uri.resolve('target/debug/$binary'),
    );
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 12,
            'docs': [
              {'id': 12, 'path': source.path},
              if (addPlainText) {'id': 13, 'path': notes.path},
            ],
          }
        ],
      });
    tester.view.physicalSize = const Size(1500, 980);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.windows),
      home: WorkbenchPage(
        autoFolder: workspace.path,
        autoLsp: autoLsp,
        languageServerCommand: [server.path, trace.path, '0', 'format-list'],
        formattingProviders: formatters,
        onCommandServiceReady: (commands) => fixture.commands = commands,
        workspaceTrustStore: trust,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      ),
    ));
    await fixture
        .until(() => find.byType(RustTextInputField).evaluate().isNotEmpty);
    return fixture;
  }

  RustTextInputField editor() => tester.widget(find.byType(RustTextInputField));
  EditableText editable() => tester.widget(find.descendant(
        of: find.byType(RustTextInputField),
        matching: find.byType(EditableText),
      ));
  String buffer() => editor().inputWindow.document.resync().content;
  List<String> events() => trace.existsSync() ? trace.readAsLinesSync() : [];

  List<Map<String, Object?>> requests(String method) => [
        for (final line in events())
          if (line.startsWith('$method '))
            jsonDecode(line.substring(method.length + 1))
                as Map<String, Object?>,
      ];

  Future<void> until(bool Function() condition) async {
    for (var i = 0; i < 190 && !condition(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 12)),
      );
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(condition(), isTrue, reason: events().join('\n'));
  }

  Future<void> caret(int offset) async {
    editable().focusNode.requestFocus();
    editable().controller.selection = TextSelection.collapsed(offset: offset);
    await tester.pumpAndSettle();
  }

  Future<void> run(String command) async {
    unawaited(commands.execute(command));
    await tester.pump();
  }

  Future<void> choose(String label) async {
    await until(() => find.text(label).evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  Future<void> keys(
      LogicalKeyboardKey key, List<LogicalKeyboardKey> modifiers) async {
    for (final modifier in modifiers) {
      await tester.sendKeyDownEvent(modifier);
    }
    await tester.sendKeyEvent(key);
    for (final modifier in modifiers.reversed) {
      await tester.sendKeyUpEvent(modifier);
    }
    await tester.pumpAndSettle();
  }

  Future<void> undo() async {
    editable().focusNode.requestFocus();
    await tester.pumpAndSettle();
    await keys(LogicalKeyboardKey.keyZ, const [LogicalKeyboardKey.controlLeft]);
  }
}
