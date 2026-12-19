import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:alula_app/editor/editor_highlight_tokens.dart';
import 'package:alula_app/workbench/color_theme_settings.dart';
import 'package:alula_app/workbench/semantic_token_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

const _full = 'textDocument/semanticTokens/full';
const _delta = 'textDocument/semanticTokens/full/delta';
const _range = 'textDocument/semanticTokens/range';

void main() {
  setUp(mockNativeDragDrop);

  testWidgets(
      'uses document-scoped deltas and a full fallback after invalid bases',
      (tester) async {
    const original = '/* 😀 */ fn alpha() {}\n';
    final fixture = await _SemanticFixture.mount(
        tester, original, _settings('Dark+', '#cf5023', 'italic underline'),
        other: '/* 🤔 */ fn beta() {}\n');
    await fixture
        .until(() => fixture.semanticAt('alpha', 'function.readonly.static'));
    expect(fixture.renderedStyle('alpha').color, const Color(0xffcf5023));
    expect(fixture.renderedStyle('alpha').fontStyle, FontStyle.italic);
    expect(fixture.renderedStyle('alpha').decoration, TextDecoration.underline);

    fixture.settingsFile.writeAsStringSync(jsonEncode(
      _settings('Light+', '#295cb4', 'bold strikethrough'),
    ));
    await fixture.until(
        () => fixture.renderedStyle('alpha').color == const Color(0xff295cb4));
    expect(fixture.renderedStyle('alpha').fontWeight, FontWeight.bold);
    expect(
        fixture.renderedStyle('alpha').decoration, TextDecoration.lineThrough);

    final before = fixture.forDocument(_full, 'source.rs').length;
    final changed = '/* 😀😀 */ fn alpha() {} // property\n';
    await fixture.input(changed);
    await fixture
        .until(() => fixture.semanticAt('alpha', 'property.readonly.static'));
    expect(fixture.forDocument(_full, 'source.rs'), hasLength(before));
    expect(fixture.forDocument(_delta, 'source.rs').last['previousResultId'],
        startsWith('source.rs:'));
    expect(fixture.renderedStyle('alpha').color, const Color(0xff295cb4));

    final malformed = '/* 😀😀 */ fn alpha() {} // bad delta\n';
    await fixture.input(malformed);
    await fixture.until(() =>
        fixture.forDocument(_full, 'source.rs').length == before + 1 &&
        fixture.semanticAt('alpha', 'function.readonly.static'));
    expect(fixture.forDocument(_delta, 'source.rs'), hasLength(2));

    await fixture.input('/* 😀😀 */ fn alpha() {} // stale id\n');
    await fixture.until(() =>
        fixture.forDocument(_full, 'source.rs').length == before + 2 &&
        fixture.semanticAt('alpha', 'function.readonly.static'));
    expect(fixture.forDocument(_delta, 'source.rs'), hasLength(3));
    final sources = fixture.forDocument(_delta, 'source.rs');
    expect(sources.map((value) => value['previousResultId']).toSet(),
        hasLength(3));

    await fixture.input('/* 😀 */ fn alpha() {} // refresh semantic\n');
    await fixture.until(() =>
        fixture.events().contains('semantic.refreshAck') &&
        fixture.forDocument(_full, 'source.rs').length == before + 3 &&
        fixture.semanticAt('alpha', 'function.readonly.static'));

    fixture.settingsFile.writeAsStringSync(jsonEncode(
      _settings('Light+', '#295cb4', 'bold strikethrough', enabled: false),
    ));
    await fixture.until(() => !fixture.hasSemantic());
    final requests = fixture.forDocument(_full, 'source.rs').length +
        fixture.forDocument(_delta, 'source.rs').length;
    final disabled = '/* 😀😀 */ fn alpha() {} // disabled\n';
    await fixture.input(disabled);
    await tester.pump(const Duration(milliseconds: 300));
    expect(
        fixture.forDocument(_full, 'source.rs').length +
            fixture.forDocument(_delta, 'source.rs').length,
        requests);

    fixture.settingsFile.writeAsStringSync(jsonEncode(
      _settings('Light+', '#295cb4', 'bold strikethrough'),
    ));
    await fixture
        .until(() => fixture.semanticAt('alpha', 'function.readonly.static'));

    await tester.tap(find.text('other.rs').first);
    await fixture.until(() => fixture.semanticAt('beta', 'property.readonly'));
    await fixture.input('/* 🤔🤔 */ fn beta() {}\n');
    await fixture.until(() =>
        fixture.forDocument(_delta, 'other.rs').isNotEmpty &&
        fixture.semanticAt('beta', 'property.readonly'));
    expect(fixture.forDocument(_delta, 'other.rs').single['previousResultId'],
        startsWith('other.rs:'));

    fixture
        .editor()
        .inputWindow
        .document
        .core
        .lsp
        .shutdownWorkspace(fixture.workspace.path);
    await fixture.until(() => !fixture.hasSemantic());
  });

  testWidgets('decodes a range-only provider in absolute UTF-16 positions',
      (tester) async {
    const source = '// 😀\n/* 😀 */ fn alpha() {}\n';
    final fixture = await _SemanticFixture.mount(
        tester, source, _settings('Dark+', '#cf5023', 'bold'),
        provider: 'semantic-range');
    await fixture
        .until(() => fixture.semanticAt('alpha', 'function.readonly.static'));
    final requests = fixture.forDocument(_range, 'source.rs');
    expect(requests, isNotEmpty);
    final range = requests.first['range'] as Map<String, Object?>;
    expect(range['start'], {'line': 0, 'character': 0});
    expect(range['end'], {'line': 2, 'character': 0});
    expect(fixture.forDocument(_full, 'source.rs'), isEmpty);
    expect(fixture.renderedStyle('alpha').color, const Color(0xffcf5023));
    expect(fixture.renderedStyle('alpha').fontWeight, FontWeight.bold);
    expect(fixture.text(), source);
  });
}

Map<String, Object?> _settings(String theme, String color, String font,
        {bool enabled = true}) =>
    {
      colorThemeSettingKey: theme,
      semanticHighlightingEnabledKey: enabled,
      semanticTokenCustomizationsKey: {
        'rules': {
          'function.readonly.static': {'foreground': color, 'fontStyle': font},
          'property.readonly.static': {'foreground': color, 'fontStyle': font},
        },
      },
    };

class _SemanticFixture {
  _SemanticFixture(
      this.tester, this.workspace, this.source, this.trace, this.settingsFile);
  final WidgetTester tester;
  final Directory workspace;
  final File source;
  final File trace;
  final File settingsFile;
  late CommandService commands;

  static Future<_SemanticFixture> mount(
    WidgetTester tester,
    String text,
    Map<String, Object?> settings, {
    String provider = 'semantic-delta',
    String? other,
  }) async {
    final scratch =
        Directory.systemTemp.createTempSync('alula-lng-09-semantic');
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
    final trace = File(p.join(scratch.path, 'semantic.log'));
    final second = other == null
        ? null
        : (File(p.join(workspace.path, 'other.rs'))..writeAsStringSync(other));
    final settingsFile = File(p.join(profile.path, 'settings.json'))
      ..writeAsStringSync(jsonEncode(settings));
    final fixture =
        _SemanticFixture(tester, workspace, source, trace, settingsFile);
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
              if (second != null) {'id': 13, 'path': second.path},
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.windows),
      home: WorkbenchPage(
        autoFolder: workspace.path,
        autoLsp: true,
        languageServerCommand: [server.path, trace.path, '0', provider],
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

  bool hasSemantic() => editor()
      .syntaxTokens
      .any((token) => token.containsKey(semanticSyntaxFallbackKey));

  bool semanticAt(String word, String kind) {
    final offset = editor().inputWindow.text.indexOf(word);
    return offset >= 0 &&
        editor().syntaxVersion == editor().inputWindow.version &&
        editor().syntaxTokens.any((token) =>
            token.containsKey(semanticSyntaxFallbackKey) &&
            token['kind'] == kind &&
            token['start_utf16'] == offset &&
            token['end_utf16'] == offset + word.length);
  }

  TextStyle renderedStyle(String word) {
    final target = editor().inputWindow.text.indexOf(word);
    final finder = find.descendant(
        of: find.byType(RustTextInputField),
        matching: find.byType(EditableText));
    final state = tester.state<EditableTextState>(finder);
    final styles = <TextStyle>[];
    void add(TextSpan span, TextStyle inherited) {
      final style = inherited.merge(span.style);
      styles.addAll(List.filled(span.text?.length ?? 0, style));
      for (final child
          in span.children?.whereType<TextSpan>() ?? const <TextSpan>[]) {
        add(child, style);
      }
    }

    add(state.renderEditable.text! as TextSpan, state.widget.style);
    return styles[target];
  }

  List<Map<String, Object?>> forDocument(String method, String path) => [
        for (final value in requests(method))
          if (((value['textDocument'] as Map)['uri'] as String)
              .endsWith('/$path'))
            value,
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

  Future<void> input(String text,
      {int? caret, TextSelection? selection}) async {
    editable().focusNode.requestFocus();
    await tester.pump();
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: text,
      selection:
          selection ?? TextSelection.collapsed(offset: caret ?? text.length),
    ));
    await tester.pump();
  }
}
