import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/editor_highlight_tokens.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() => tokenScopeInspectorTests();

typedef _Json = Map<String, Object?>;

const _fixtureRoot = String.fromEnvironment(
  'TOKEN_INSPECTOR_FIXTURES',
  defaultValue: 'test/fixtures',
);

_Json _fixture(String name) =>
    jsonDecode(File(p.join(_fixtureRoot, name)).readAsStringSync()) as _Json;

Future<void> _waitFor(WidgetTester tester, bool Function() ready) async {
  for (var attempt = 0; attempt < 100 && !ready(); attempt++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 55));
  }
  expect(ready(), isTrue);
}

final _panel = find.byKey(const ValueKey('editor-token-inspector'));
final _input = find.byType(RustTextInputField).first;
final _editable =
    find.descendant(of: _input, matching: find.byType(EditableText)).first;
final _title = find.byKey(const ValueKey('editor-token-inspector-token'));

Future<void> _runInspector(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.f1);
  final picker = find.byKey(const ValueKey('quick-input'));
  await _waitFor(tester, () => picker.evaluate().isNotEmpty);
  final query = find.descendant(of: picker, matching: find.byType(TextField));
  await tester.enterText(query, inspectEditorTokensTitle);
  final command = find.byKey(
    const ValueKey('qi-Developer: $inspectEditorTokensTitle'),
  );
  await _waitFor(tester, () => command.evaluate().isNotEmpty);
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await _waitFor(tester, () => _panel.evaluate().isNotEmpty);
}

String _normalizeRule(String value) {
  final newline = value.indexOf('\n{');
  if (newline < 0) return value;
  final rule = jsonDecode(value.substring(newline + 1));
  return '${value.substring(0, newline)}\n${jsonEncode(rule)}';
}

Future<void> _compare(WidgetTester tester, _Json expected) async {
  final rows = (expected['rows']! as List)
      .map((row) => (row as List).cast<String>())
      .toList();
  String? field(int index, String column) {
    final item = find.byKey(ValueKey('token-inspector-$column-$index'));
    return item.evaluate().isEmpty ? null : tester.widget<Text>(item).data;
  }

  await _waitFor(tester, () {
    return _title.evaluate().isNotEmpty &&
        tester.widget<Text>(_title).data == expected['token'] &&
        field(2, 'value') == rows[2][1] &&
        field(3, 'value') == rows[3][1];
  });
  expect(
      tester
          .widget<Text>(find.byKey(
            const ValueKey('editor-token-inspector-length'),
          ))
          .data,
      expected['length']);
  expect(
    [
      for (var i = 0; i < rows.length; i++)
        [field(i, 'label'), _normalizeRule(field(i, 'value') ?? '')],
    ],
    [
      for (final row in rows) [row.first, _normalizeRule(row.last)],
    ],
  );
  expect(field(rows.length, 'label'), isNull);
}

void _move(WidgetTester tester, int offset) =>
    tester.widget<EditableText>(_editable).controller.selection =
        TextSelection.collapsed(offset: offset);

Widget _workbench(Directory root, File startup, {WorkspaceTrustStore? trust}) => AlulaApp(
      startupFile: startup.path,
      autoFolder: root.path,
      autoLsp: trust != null,
      workspaceTrustStore: trust,
      recentHistoryPath: p.join(root.path, 'recent.json'),
      keybindingsStore:
          KeybindingsStore(path: p.join(root.path, 'keybindings.json')),
      sessionStore: SessionStore(path: p.join(root.path, 'session.json')),
      layoutStore: LayoutStore(path: p.join(root.path, 'layout.json')),
    );

void _configureView(WidgetTester tester, Directory root,
    {VoidCallback? beforeDelete}) {
  tester.view.physicalSize = const Size(1280, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 550));
    beforeDelete?.call();
    await tester.runAsync(() => root.delete(recursive: true));
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void tokenScopeInspectorTests({bool native = false}) {
  if (!native) setUpAll(mockNativeDragDrop);
  final cases = _fixture('token_scope_inspector.json')['cases']! as _Json;
  _Json scenario(String name) => cases[name]! as _Json;

  testWidgets(
      'parity-lng-02-paint shares a selected grammar across split views',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('lng02-paint-');
    _configureView(tester, root);
    final fixture = _fixture('editor_textmate_customizations.json');
    final original = fixture['text']! as String;
    final edited = fixture['edited']! as String;
    List<int> diskText(String text) =>
        utf8.encode('\uFEFF${text.replaceAll('\n', '\r\n')}');
    final file = File(p.join(root.path, 'sample.txt'))
      ..writeAsBytesSync(diskText(original));
    final settings = File(p.join(root.path, 'settings.json'));
    void writeSettings(String theme, {bool custom = true}) {
      settings.writeAsStringSync(
          jsonEncode({
            'workbench.colorTheme': theme,
            if (custom)
              'editor.tokenColorCustomizations': fixture['customizations'],
          }),
          flush: true);
    }

    Future<void> execute(String query, String label) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      final picker = find.byKey(const ValueKey('quick-input'));
      await _waitFor(tester, () => picker.evaluate().isNotEmpty);
      await tester.enterText(
          find.descendant(of: picker, matching: find.byType(TextField)), query);
      final item = find.byKey(ValueKey('qi-$label'));
      await _waitFor(tester, () => item.evaluate().isNotEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    }

    Future<void> mode(String label) async {
      await execute('更改语言模式', '编辑器: 更改语言模式');
      final picker = find.byKey(const ValueKey('quick-input'));
      final input =
          find.descendant(of: picker, matching: find.byType(TextField));
      await tester.pumpAndSettle();
      await tester.enterText(input, label);
      final item = find.byKey(ValueKey('qi-$label'));
      await _waitFor(tester, () => item.evaluate().isNotEmpty);
      await tester.tap(item);
      await _waitFor(tester, () => picker.evaluate().isEmpty);
    }

    final fields = find.byType(RustTextInputField);
    final editors =
        find.descendant(of: fields, matching: find.byType(EditableText));
    Iterable<RustTextInputField> inputs() => tester.widgetList(fields);
    bool tokenAt(_Json token, int offset) =>
        (token['start_utf16']! as int) <= offset &&
        offset < (token['end_utf16']! as int);
    TextStyle paintedStyle(int view, int offset) {
      final editable = editors.at(view);
      final editor = tester.widget<EditableText>(editable);
      final span = editor.controller.buildTextSpan(
        context: tester.element(editable),
        style: editor.style,
        withComposing: false,
      );
      var start = 0;
      for (final child in span.children!.cast<TextSpan>()) {
        final end = start + child.text!.length;
        if (offset < end) return editor.style.merge(child.style);
        start = end;
      }
      throw StateError('Missing painted UTF-16 position $offset');
    }

    int flags(TextStyle style) =>
        (style.fontStyle == FontStyle.italic ? 1 : 0) |
        (style.fontWeight == FontWeight.bold ? 2 : 0) |
        (style.decoration?.contains(TextDecoration.underline) == true ? 4 : 0) |
        (style.decoration?.contains(TextDecoration.lineThrough) == true
            ? 8
            : 0);

    Future<void> verify(String phase, String text) async {
      final probes = (fixture[phase]! as List).cast<_Json>();
      final sample = probes.firstWhere((probe) => probe['marker'] == '42');
      final sampleOffset = sample['offset']! as int;
      await _waitFor(tester, () {
        return inputs().length == 2 &&
            inputs().every((field) =>
                field.inputWindow.text == text &&
                field.syntaxVersion == field.inputWindow.document.version &&
                field.syntaxTokenStyle != null &&
                field.syntaxTokens
                    .any((token) => tokenAt(token, sampleOffset))) &&
            paintedStyle(0, sampleOffset).color!.toARGB32() ==
                (0xff000000 |
                    int.parse((sample['foreground']! as String).substring(1),
                        radix: 16));
      });
      for (final (index, field) in inputs().indexed) {
        for (final probe in probes) {
          final offset = probe['offset']! as int;
          final expectedColor = 0xff000000 |
              int.parse((probe['foreground']! as String).substring(1),
                  radix: 16);
          for (var i = offset;
              i < offset + (probe['marker']! as String).length;
              i++) {
            expect(
                field.syntaxTokens
                    .firstWhere((token) => tokenAt(token, i))['scopes'],
                probe['scopes'],
                reason: '$phase view $index at $i');
            final painted = paintedStyle(index, i);
            expect(painted.color?.toARGB32(), expectedColor);
            expect(flags(painted), probe['fontStyle']);
          }
        }
      }
    }

    writeSettings('Dark+');
    await tester.pumpWidget(_workbench(root, file));
    await _waitFor(
        tester,
        () =>
            fields.evaluate().length == 1 &&
            inputs().single.inputWindow.text == original);
    final document = inputs().single.inputWindow.document;
    final initialVersion = document.version;
    expect(inputs().single.syntaxTokens, isEmpty);
    await mode('JSON with Comments');
    await execute('向右拆分编辑器', '编辑器: 向右拆分编辑器');
    await verify('dark', original);
    expect(inputs().map((field) => field.inputWindow.document.id),
        everyElement(document.id));

    final number = original.indexOf('42');
    Future<void> inspectBoth(String foreground) async {
      for (var index = 0; index < 2; index++) {
        await tester.tap(editors.at(index));
        await tester.pump();
        tester.widget<EditableText>(editors.at(index)).controller.selection =
            TextSelection.collapsed(offset: number);
        await _runInspector(tester);
        expect(tester.widget<Text>(_title).data, '42');
        expect(
            find.textContaining(
                'meta.structure.dictionary.value.json.comments constant.numeric.json.comments'),
            findsOneWidget);
        expect(find.textContaining(foreground), findsWidgets);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
      }
    }

    await inspectBoth('#219567');
    writeSettings('Monokai');
    await verify('monokai', original);
    await inspectBoth('#DF8444');
    await mode('自动识别语言');
    expect(inputs().every((view) => view.syntaxTokens.isEmpty), isTrue);
    await mode('JSON with Comments');
    expect(document.version, initialVersion);
    final controller = tester.widget<EditableText>(editors.last).controller;
    final close = original.indexOf('*/');
    controller.selection =
        TextSelection(baseOffset: close, extentOffset: close + 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await verify('editedMonokai', edited);
    writeSettings('Monokai', custom: false);
    await verify('clearedMonokai', edited);
    expect(document.resync().content, edited);
    expect(file.readAsBytesSync(), diskText(original));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _waitFor(
        tester,
        () =>
            utf8.decode(file.readAsBytesSync()) ==
            utf8.decode(diskText(edited)));
    expect(file.readAsBytesSync(), diskText(edited));
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets('parity-lng-02-paint replaces tokens as the large window moves',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('lng02-paint-view-');
    _configureView(tester, root);
    final padding = 'long comment continuation line\n' * 2500;
    final before = '/* 🦀👩‍💻 e\u0301\n$padding';
    final text = '${before}comment body\n*/\n{"answer": true}\n$padding';
    final file = File(p.join(root.path, 'large.jsonc'))
      ..writeAsStringSync(text);
    await tester.pumpWidget(_workbench(root, file));
    RustTextInputField field() => tester.widget<RustTextInputField>(_input);
    await _waitFor(
        tester,
        () =>
            _input.evaluate().isNotEmpty &&
            field().inputWindow.text.startsWith('/*') &&
            field().syntaxTokens.isNotEmpty);

    Future<void> go(int line) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      final picker = find.byKey(const ValueKey('quick-input'));
      await _waitFor(tester, () => picker.evaluate().isNotEmpty);
      await tester.enterText(
          find.descendant(of: picker, matching: find.byType(TextField)),
          ':$line');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _waitFor(tester, () => picker.evaluate().isEmpty);
    }

    final answer = text.indexOf('answer');
    final comment = before.length;
    final initialVersion = field().inputWindow.version;
    await go(2504);
    await tester.pump(const Duration(milliseconds: 100));
    debugPrint(
        'far window ${field().inputWindow.startUtf16}..${field().inputWindow.endUtf16} '
        'syntax ${field().syntaxVersion}, ${field().syntaxTokens.length} tokens');
    Iterable<_Json> at(int offset) => field().syntaxTokens.where((token) =>
        (token['start_utf16']! as int) <= offset &&
        offset < (token['end_utf16']! as int));
    await _waitFor(
        tester,
        () =>
            field().inputWindow.startUtf16 > maxDocReadRangeUtf16 &&
            at(answer).isNotEmpty);
    expect(
        at(comment).single['scopes'], contains('comment.block.json.comments'));
    expect(at(answer).single['scopes'],
        contains('support.type.property-name.json.comments'));
    expect(field().syntaxVersion, initialVersion);
    expect(at(0), isEmpty);

    await go(1);
    await _waitFor(
        tester, () => field().inputWindow.startUtf16 == 0 && at(0).isNotEmpty);
    expect(at(answer), isEmpty);
    expect(field().inputWindow.document.version, initialVersion);
    expect(file.readAsStringSync(), text);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets(
      'parity-thm-09 inspects JSONC, whitespace and a live theme switch',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('thm09-jsonc-');
    _configureView(tester, root);
    final text =
        _fixture('editor_textmate_customizations.json')['text']! as String;
    final nested = File(p.join(root.path, 'nested.jsonc'))
      ..writeAsStringSync(text);
    final second = File(p.join(root.path, 'other.jsonc'))
      ..writeAsStringSync('{"other": true}\n');
    final settings = File(p.join(root.path, 'settings.json'));
    void theme(String id) =>
        settings.writeAsStringSync(jsonEncode({'workbench.colorTheme': id}),
            flush: true);

    theme('Dark+');
    await tester.pumpWidget(_workbench(root, nested));
    await _waitFor(
        tester,
        () =>
            _input.evaluate().isNotEmpty &&
            tester.widget<RustTextInputField>(_input).syntaxTokenStyle != null);
    await tester.tap(_editable);
    await tester.pump();
    _move(tester, text.indexOf('label') + 1);
    await _runInspector(tester);
    await _compare(tester, scenario('nested'));

    _move(tester, text.indexOf('    "label"') + 1);
    await _compare(tester, scenario('whitespace'));
    _move(tester, text.indexOf('label') + 1);
    theme('Monokai');
    await _compare(tester, scenario('nestedMonokai'));

    await tester.tap(find.text('other.jsonc').first);
    await _waitFor(
        tester,
        () =>
            _editable.evaluate().isNotEmpty &&
            tester
                .widget<EditableText>(_editable)
                .controller
                .text
                .contains('"other"'));
    expect(_panel, findsNothing);
    await tester.tap(find.text('nested.jsonc').first);
    await _waitFor(
        tester,
        () =>
            _editable.evaluate().isNotEmpty &&
            tester.widget<EditableText>(_editable).controller.text == text);
    expect(_panel, findsNothing);

    await tester.tap(_editable);
    await tester.pump();
    _move(tester, text.indexOf('label') + 1);
    await _runInspector(tester);
    await _compare(tester, scenario('nestedMonokai'));
    await tester.tap(find.byMaterialTooltip('Close token inspector'));
    await tester.pump();
    _move(tester, text.indexOf('outer') + 1);
    await tester.pump();
    expect(_panel, findsNothing);
    expect(second.existsSync(), isTrue);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets('parity-lng-02 inspects and styles embedded HTML tokens',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('lng02-html-');
    _configureView(tester, root);
    const text = '<div data-x="🦀">\n'
        '<script>const x = "ok";</script>\n'
        '<style>p { color: red; }</style>\n'
        '<p>after</p>\n';
    final source = File(p.join(root.path, 'embedded.HTM'))
      ..writeAsStringSync(text);
    File(p.join(root.path, 'settings.json')).writeAsStringSync(jsonEncode({
      'workbench.colorTheme': 'Dark+',
      'editor.tokenColorCustomizations': {
        'textMateRules': [
          {
            'scope': 'text.html.derivative source.js storage.type.js',
            'settings': {'foreground': '#fd6040'},
          },
        ],
      },
    }));
    await tester.pumpWidget(_workbench(root, source));
    await _waitFor(tester, () {
      if (_input.evaluate().isEmpty) return false;
      final input = tester.widget<RustTextInputField>(_input);
      return input.syntaxTokens.any((token) =>
          token['language_id'] == 'javascript' &&
          input.syntaxTokenStyle?.call(token)?.color ==
              const Color(0xfffd6040));
    });
    await tester.tap(_editable);
    await tester.pump();
    _move(tester, text.indexOf('const'));
    await _runInspector(tester);

    String value(int row) => tester
        .widget<Text>(find.byKey(ValueKey('token-inspector-value-$row')))
        .data!;
    expect(value(0), 'javascript');
    expect(value(2), '#FD6040');
    _move(tester, text.indexOf('🦀'));
    await tester.pump();
    expect(value(0), 'html');
    expect(value(1), 'Other');
    _move(tester, text.indexOf('color'));
    await tester.pump();
    expect(value(0), 'css');
    _move(tester, text.indexOf('after'));
    await tester.pump();
    expect(value(0), 'html');

    final edited = text.replaceFirst('<script>', '<span>');
    await tester.enterText(_editable, edited);
    await _waitFor(tester, () {
      final input = tester.widget<RustTextInputField>(_input);
      final start = edited.indexOf('const');
      return input.syntaxTokens.any((token) =>
          token['language_id'] == 'html' &&
          (token['start_utf16'] as int) <= start &&
          (token['end_utf16'] as int) > start);
    });
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets('parity-thm-09 exposes the live semantic type and modifier order',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('thm09-rust-');
    String path(String name) => p.join(root.path, name);
    const text = '// 🍎\nfn demo() {}\n';
    final source = File(path('scope-semantic.rs'))..writeAsStringSync(text);
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'workbench.colorTheme': 'Dark+',
      'editor.semanticHighlighting.enabled': true,
      'editor.semanticTokenColorCustomizations': {
        'rules': {
          'function.readonly.static:rust': {
            'foreground': '#fd6040',
            'fontStyle': 'bold italic',
          },
        },
      },
    }));
    File(path('fake-server.semantic-1.json'))
        .writeAsStringSync(jsonEncode([1, 3, 4, 1, 3]));
    final trust = WorkspaceTrustStore(applicationDataDirectory: root.path);
    await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
    final core = AlulaCore.load();
    final probe = core.openDoc(9182550, '');
    final binary = const String.fromEnvironment('SEMANTIC_TEST_LSP');
    core.lsp.start(probe.id, root.path, [
      binary.isNotEmpty
          ? binary
          : p.join(
              Directory.current.parent.path,
              'target',
              'debug',
              Platform.isWindows
                  ? 'async_completion_fake_lsp.exe'
                  : 'async_completion_fake_lsp'),
      path('fake-server.log'),
      '0',
      'semantic-overlay',
    ]);
    _configureView(tester, root, beforeDelete: () {
      core.lsp.shutdownWorkspace(root.path);
      probe.close();
    });
    await tester.pumpWidget(_workbench(root, source, trust: trust));
    await _waitFor(
        tester,
        () =>
            _input.evaluate().isNotEmpty &&
            tester.widget<RustTextInputField>(_input).syntaxTokens.any(
                  (token) => token.containsKey(semanticSyntaxFallbackKey),
                ));
    await tester.tap(_editable);
    await tester.pump();
    _move(tester, text.indexOf('demo') + 1);
    await _runInspector(tester);
    await _compare(tester, scenario('semantic'));
    final state = tester.state<EditableTextState>(_editable);
    final span = state.renderEditable.text! as TextSpan;
    final displayed = span.children!.whereType<TextSpan>().singleWhere(
          (span) => span.text == 'demo',
        );
    expect(displayed.style?.color, const Color(0xfffd6040));
    expect(displayed.style?.fontWeight, FontWeight.bold);
    expect(displayed.style?.fontStyle, FontStyle.italic);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(_panel, findsNothing);
    _move(tester, 1);
    await tester.pump();
    expect(_panel, findsNothing);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
