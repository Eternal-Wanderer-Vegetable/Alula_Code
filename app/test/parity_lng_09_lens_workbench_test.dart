import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/editor_code_lens.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/definition_peek.dart';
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
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final loader = FontLoader('AlulaEditorLineGap')
      ..addFont(rootBundle.load('assets/editor/line_gap.ttf'));
    await loader.load();
  });
  setUp(mockNativeDragDrop);

  testWidgets(
      'rust-analyzer references open locally without executing a command',
      (tester) async {
    const source = 'pub mod branch;\n'
        'pub trait Shape { fn area(&self)->u32; }\n'
        'pub struct Circle;\n'
        'impl Shape for Circle { fn area(&self)->u32 { branch::answer() } }\n'
        '#[test]\n'
        'fn works() { assert_eq!(Circle.area(),42); }\n';
    final fixture = await _LensFixture.mount(tester, source);
    final button = find.widgetWithText(TextButton, '1 implementation');
    await fixture.until(() => button.hitTestable().evaluate().isNotEmpty);
    expect(fixture.events(), contains('codeLens.showReferencesOnly'));
    await tester.tap(button.hitTestable());
    final peek = find.byType(DefinitionPeek);
    await fixture.until(() => peek.evaluate().isNotEmpty);
    final target = tester.widget<DefinitionPeek>(peek).entries.single.target;
    expect(target.uri, workbenchFileUri(fixture.source.path));
    expect((target.line, target.character, target.endLine, target.endCharacter),
        (3, 0, 3, 66));
    expect(fixture.requests('workspace/executeCommand'), isEmpty);
    expect(fixture.text(), source);
    expect(fixture.source.readAsStringSync(), source);
  });

  testWidgets(
      'orders lenses on a line, routes pointer and keyboard, and refreshes',
      (tester) async {
    const source =
        '// 😀 FIRST SECOND\nfn folded() {\n    let lens_inside = 1;\n    let value = 2;\n}\n';
    final fixture = await _LensFixture.mount(tester, source);
    final first = find.widgetWithText(TextButton, 'First lens');
    final second = find.widgetWithText(TextButton, 'Second lens');
    final inside = find.widgetWithText(TextButton, 'Inside lens');
    await fixture.until(() =>
        first.evaluate().isNotEmpty &&
        second.evaluate().isNotEmpty &&
        inside.evaluate().isNotEmpty);
    expect(tester.getCenter(first).dx, lessThan(tester.getCenter(second).dx));
    expect(tester.getCenter(first).dy, closeTo(tester.getCenter(second).dy, 1));
    final caret = tester
        .state<EditableTextState>(
          find.descendant(
              of: find.byType(RustTextInputField),
              matching: find.byType(EditableText)),
        )
        .renderEditable;
    final textTop = caret
        .localToGlobal(
            caret.getLocalRectForCaret(const TextPosition(offset: 0)).topLeft)
        .dy;
    expect(tester.getBottomLeft(first).dy, lessThanOrEqualTo(textTop + 1));
    expect(find.text('Invalid UTF-8 lens'), findsNothing);
    final wire = fixture
        .requests('codeLens/resolve')
        .firstWhere((item) => (item['data'] as Map)['name'] == 'First lens');
    expect(((wire['range'] as Map)['start'] as Map)['character'],
        source.indexOf('FIRST') + 2);
    expect(fixture.events(), contains('codeLens.refreshSupport'));

    await tester.tap(second);
    await fixture
        .until(() => fixture.requests('workspace/executeCommand').length == 1);
    final command = fixture.requests('workspace/executeCommand').single;
    expect(command['command'], 'alula.fixture.runLens');
    expect((command['arguments'] as List).first, 'Second lens');
    expect(fixture.text(), source);

    await fixture.input(source, caret: 0);
    unawaited(fixture.commands.execute('codelens.showLensesInCurrentLine'));
    await fixture
        .until(() => find.text('选择当前行的 CodeLens 命令').evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await fixture.until(() =>
        fixture.events().contains('codeLens.refreshAck') &&
        find
            .widgetWithText(TextButton, 'Fresh First lens')
            .evaluate()
            .isNotEmpty);
    expect(
        (fixture.requests('workspace/executeCommand').last['arguments'] as List)
            .first,
        'First lens');

    final semantics = tester.ensureSemantics();
    try {
      await fixture.until(
          () => find.bySemanticsLabel('折叠 folded 区域').evaluate().isNotEmpty);
      await tester.tap(find.bySemanticsLabel('折叠 folded 区域'));
      await tester.pumpAndSettle();
      expect(
          find.widgetWithText(TextButton, 'Fresh Inside lens'), findsNothing);
      expect(
          find.widgetWithText(TextButton, 'Fresh First lens'), findsOneWidget);
      expect(fixture.text(), source);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
      'resolves a bounded viewport of a large document, then cancels on close',
      (tester) async {
    final source = List.generate(
            1600, (line) => '// lens_row ${line.toString().padLeft(4, '0')}')
        .join('\n');
    final fixture = await _LensFixture.mount(tester, source);
    await fixture.until(
        () => find.widgetWithText(TextButton, 'Row 0').evaluate().isNotEmpty);
    final initialResolves = fixture.requests('codeLens/resolve');
    expect(initialResolves.length, lessThan(100));
    expect(fixture.requests('textDocument/codeLens'), hasLength(1));
    fixture.editor().scrollController!.jumpTo(1900);
    await tester.pump();
    await fixture.until(() => fixture.requests('codeLens/resolve').any((item) =>
        (((item['range'] as Map)['start'] as Map)['line'] as int) > 50));
    expect(find.widgetWithText(TextButton, 'Row 0'), findsNothing);
    expect(fixture.requests('codeLens/resolve').length, lessThan(180));
    final beforeClose = fixture.requests('codeLens/resolve').length;
    unawaited(fixture.commands.execute('workbench.action.closeActiveEditor'));
    await fixture
        .until(() => fixture.requests('textDocument/didClose').isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
    final afterClose = fixture.requests('codeLens/resolve').length;
    expect(afterClose, lessThanOrEqualTo(beforeClose + 1));
    expect(fixture.requests('workspace/executeCommand'), isEmpty);
    debugPrint('CodeLens 1600 行夹具，列表 1 次，初始解析 ${initialResolves.length} 次，'
        '关闭前累计 $beforeClose 次，关闭后累计 $afterClose 次');
  });

  testWidgets(
      'invalidates a late resolution and leaves failed resolutions inert',
      (tester) async {
    final fixture =
        await _LensFixture.mount(tester, '// hold 😀 FIRST SECOND\n');
    await fixture.until(() => fixture.requests('codeLens/resolve').isNotEmpty);
    await fixture.input('// fail 😀 FIRST SECOND\n');
    fixture.release.writeAsStringSync('release');
    await fixture.until(() =>
        fixture.events().contains('late lens resolve') &&
        fixture
                .requests('codeLens/resolve')
                .where((item) => (item['data'] as Map)['fail'] == true)
                .length >=
            2);
    expect(fixture.events(), contains(r'$/cancelRequest'));
    final input = fixture.editor().key as GlobalKey<RustTextInputFieldState>;
    List<EditorCodeLens>? prepared;
    unawaited(input.currentState!
        .codeLensCommands(0)
        .then((items) => prepared = items));
    await fixture.until(() => prepared != null);
    expect(prepared, isEmpty);
    expect(find.text('First lens'), findsNothing);
    expect(fixture.requests('workspace/executeCommand'), isEmpty);
  });

  testWidgets(
      'the resource setting toggles CodeLens in both views of the document',
      (tester) async {
    final fixture = await _LensFixture.mount(
        tester, '// FIRST SECOND\n', {'editor.codeLens': false});
    await tester.pump(const Duration(seconds: 1));
    await fixture.commands.execute('codelens.showLensesInCurrentLine');
    expect(fixture.requests('textDocument/codeLens'), isEmpty);
    expect(fixture.requests('workspace/executeCommand'), isEmpty);
    expect(find.text('First lens'), findsNothing);

    await fixture.commands.execute('workbench.action.splitEditorRight');
    await fixture
        .until(() => find.byType(RustTextInputField).evaluate().length == 2);
    fixture.settingsFile
        .writeAsStringSync(jsonEncode({'editor.codeLens': true}));
    final first = find.widgetWithText(TextButton, 'First lens');
    await fixture.until(() => first.evaluate().length == 2);
    fixture.settingsFile
        .writeAsStringSync(jsonEncode({'editor.codeLens': false}));
    await fixture.until(() => first.evaluate().isEmpty);
    expect(fixture.requests('workspace/executeCommand'), isEmpty);
  });
}

class _LensFixture {
  _LensFixture(this.tester, this.workspace, this.source, this.trace,
      this.release, this.settingsFile);
  final WidgetTester tester;
  final Directory workspace;
  final File source;
  final File trace;
  final File release;
  final File settingsFile;
  late CommandService commands;

  static Future<_LensFixture> mount(WidgetTester tester, String text,
      [Map<String, Object?> settings = const {}]) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lng-09-lens');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    final workspace = Directory(p.join(scratch.path, 'workspace'))
      ..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final source = File(p.join(workspace.path, 'source.rs'))
      ..writeAsStringSync(text);
    final trace = File(p.join(scratch.path, 'lens.log'));
    final release = File(p.join(scratch.path, 'lens.lens-release'));
    final settingsFile = File(p.join(profile.path, 'settings.json'))
      ..writeAsStringSync(jsonEncode(settings));
    final fixture =
        _LensFixture(tester, workspace, source, trace, release, settingsFile);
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
              {'id': 12, 'path': source.path}
            ],
          },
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
        autoLsp: true,
        languageServerCommand: [server.path, trace.path, '0', 'code-lens'],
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
        .until(() => fixture.requests('textDocument/didOpen').isNotEmpty);
    fixture.editable().focusNode.requestFocus();
    await tester.pumpAndSettle();
    return fixture;
  }

  RustTextInputField editor() => tester.widget(find.byType(RustTextInputField));
  EditableText editable() => tester.widget(find.descendant(
      of: find.byType(RustTextInputField),
      matching: find.byType(EditableText)));
  String text() => editor().inputWindow.document.resync().content;
  List<String> events() => trace.existsSync() ? trace.readAsLinesSync() : [];

  List<Map<String, Object?>> requests(String method) => [
        for (final line in events())
          if (line.startsWith('$method '))
            jsonDecode(line.substring(method.length + 1))
                as Map<String, Object?>,
      ];

  Future<void> until(bool Function() condition) async {
    for (var i = 0; i < 240 && !condition(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 12)),
      );
      await tester.pump(const Duration(milliseconds: 12));
    }
    expect(condition(), isTrue,
        reason: events()
            .take(25)
            .map((line) => line.length > 180 ? line.substring(0, 180) : line)
            .join('\n'));
  }

  Future<void> input(String text, {int? caret}) async {
    editable().focusNode.requestFocus();
    await tester.pump();
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
    ));
    await tester.pump();
  }
}
