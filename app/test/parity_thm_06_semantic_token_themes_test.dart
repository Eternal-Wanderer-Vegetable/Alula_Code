import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/bundled_color_themes.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/semantic_token_theme.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/textmate_theme.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() => semanticTokenThemeTests();

const _source = 'fn demo() {}\nfn next() {}\n';

class _Reference {
  _Reference()
      : json = jsonDecode(File(const String.fromEnvironment(
          'SEMANTIC_TOKEN_FIXTURE',
          defaultValue: 'test/fixtures/semantic_token_themes.json',
        )).readAsStringSync()) as Map<String, Object?>;

  final Map<String, Object?> json;
  List<List<String>> get tokens => (json['tokens']! as List)
      .map((value) => (value as List).cast<String>())
      .toList();

  Iterable<Map<String, Object?>> get cases =>
      (json['cases']! as List).cast<Map<String, Object?>>();

  List<Object?> style(Map<String, Object?> scenario, String kind,
      {String language = 'rust'}) {
    final index =
        tokens.indexWhere((value) => value[0] == kind && value[1] == language);
    final properties = (scenario['styled']! as List)[index] as List;
    final hex = properties.first as String?;
    final color = hex == null
        ? null
        : Color(
            ((hex.length == 9 ? int.parse(hex.substring(7), radix: 16) : 255) <<
                    24) |
                int.parse(hex.substring(1, 7), radix: 16),
          );
    return [
      color,
      properties[1],
      properties[2],
      properties[3] ?? false,
      properties[4] ?? false,
    ];
  }
}

List<Object?> _properties(TextStyle? style) => [
      style?.color,
      style?.fontWeight == null ? null : style?.fontWeight == FontWeight.bold,
      style?.fontStyle == null ? null : style?.fontStyle == FontStyle.italic,
      style?.decoration?.contains(TextDecoration.underline) ?? false,
      style?.decoration?.contains(TextDecoration.lineThrough) ?? false,
    ];

List<String> _server(String option, Directory workspace) => [
      const String.fromEnvironment('SEMANTIC_TEST_LSP').isNotEmpty
          ? const String.fromEnvironment('SEMANTIC_TEST_LSP')
          : p.join(
              Directory.current.parent.path,
              'target',
              'debug',
              Platform.isWindows
                  ? 'async_completion_fake_lsp.exe'
                  : 'async_completion_fake_lsp',
            ),
      p.join(workspace.path, 'fake-server.log'),
      '0',
      option,
    ];

Future<void> _waitFor(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 100 && !ready(); i++) {
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 20),
        ));
    await tester.pump(const Duration(milliseconds: 40));
  }
  expect(ready(), isTrue);
}

void semanticTokenThemeTests({bool native = false}) {
  if (!native) setUpAll(mockNativeDragDrop);

  test('parity-thm-06 uses pinned type, modifier and language scores',
      () async {
    final reference = _Reference();
    final catalog = await ColorThemeCatalog.read();
    expect(catalog.sourceRef, reference.json['sourceRef']);
    for (final scenario in reference.cases) {
      final theme = await catalog.loadTheme(scenario['theme']! as String);
      final styling = SemanticTokenTheme(
        theme,
        TextMateTheme(theme.tokenColors),
        customizations: scenario['customizations']! as Map<String, Object?>,
      );
      expect(styling.enabled, scenario['enabled']);
      for (final [kind, language] in reference.tokens) {
        expect(
          _properties(styling.resolve(kind, language)),
          reference.style(scenario, kind, language: language),
          reason:
              '${theme.entry.id} / $kind:$language / ${scenario["customizations"]}',
        );
      }
    }
  });

  test('parity-thm-06 resolves index zero against each live provider legend',
      () async {
    final core = AlulaCore.load();
    const modes = {
      'semantic-legend-a': ['function.readonly.static', 'function.readonly'],
      'semantic-legend-b': ['property.static.readonly', 'property.static'],
      'semantic-legend-invalid': <String>[],
    };
    for (final (index, MapEntry(:key, :value)) in modes.entries.indexed) {
      final workspace = Directory.systemTemp.createTempSync('thm06-legend-');
      final doc = core.openDoc(9182460 + index, _source);
      try {
        core.lsp.start(doc.id, workspace.path, _server(key, workspace));
        core.lsp.setUri(
            doc.id, File(p.join(workspace.path, 'sample.rs')).uri.toString());
        core.lsp.didOpen(doc.id, languageId: 'rust');
        final request = core.lsp.semanticTokens(doc.id);
        if (value.isEmpty) {
          await expectLater(
              request,
              throwsA(isA<AlulaException>().having(
                  (error) => error.code, 'code', 'InvalidSemanticTokens')));
        } else {
          final result = await request;
          expect(result!.version, doc.version);
          expect(result.tokens.map((token) => token['kind']), value);
          expect(result.tokens.map((token) => token['start_utf16']), [3, 16]);
          expect(result.tokens.map((token) => token['end_utf16']), [7, 20]);
          final reference = _Reference();
          final theme =
              await (await ColorThemeCatalog.read()).loadTheme('Dark+');
          final styling =
              SemanticTokenTheme(theme, TextMateTheme(theme.tokenColors));
          final colors = result.tokens.map(styling.styleForLanguage('rust'));
          final initial = reference.cases.first;
          final firstKind = index == 0
              ? 'function.readonly.static'
              : 'property.readonly.static';
          expect(
              _properties(colors.first), reference.style(initial, firstKind));
        }
      } finally {
        core.lsp.shutdownWorkspace(workspace.path);
        doc.close();
        workspace.deleteSync(recursive: true);
      }
    }
  });

  testWidgets('parity-thm-06 repaints on theme and user rule changes',
      (tester) async {
    final reference = _Reference();
    final temp = Directory.systemTemp.createTempSync('thm06-workbench-');
    String file(String name) => p.join(temp.path, name);
    final source = File(file('sample.rs'))..writeAsStringSync(_source);
    final configuration = File(file('settings.json'));
    final trust = WorkspaceTrustStore(applicationDataDirectory: temp.path);
    await tester.runAsync(() => trust.setTrust(temp.path, trusted: true));
    final core = AlulaCore.load();
    final probe = core.openDoc(9182477, '');
    core.lsp.start(probe.id, temp.path, _server('semantic-legend-a', temp));
    tester.view.physicalSize = const Size(1200, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      core.lsp.shutdownWorkspace(temp.path);
      probe.close();
      temp.deleteSync(recursive: true);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    Map<String, Object?> scenario(String id, {required bool custom}) =>
        reference.cases.firstWhere((value) {
          final rules = value['customizations']! as Map;
          return value['theme'] == id &&
              !rules.containsKey('enabled') &&
              rules.isNotEmpty == custom;
        });

    void write(Map<String, Object?> value, {bool disabled = false}) {
      configuration.writeAsStringSync(
          jsonEncode({
            'workbench.colorTheme': value['theme'],
            if ((value['customizations']! as Map).isNotEmpty)
              semanticTokenCustomizationsKey: value['customizations'],
            if (disabled) '[rust]': {semanticHighlightingEnabledKey: false},
          }),
          flush: true);
    }

    final dark = scenario('Dark+', custom: true);
    final monokai = scenario('Monokai', custom: true);
    final defaults = scenario('Monokai', custom: false);
    write(dark);
    await tester.pumpWidget(AlulaApp(
      startupFile: source.path,
      autoFolder: temp.path,
      autoLsp: true,
      workspaceTrustStore: trust,
      recentHistoryPath: file('recent.json'),
      keybindingsStore: KeybindingsStore(path: file('keybindings.json')),
      sessionStore: SessionStore(path: file('session.json')),
      layoutStore: LayoutStore(path: file('layout.json')),
    ));

    final editor = find.byType(RustTextInputField);
    final input =
        find.descendant(of: editor, matching: find.byType(EditableText));
    RustTextInputField field() =>
        tester.widget<RustTextInputField>(editor.first);
    List<Object?> paintStyle(String token) {
      final edit = tester.widget<EditableText>(input.first);
      final span = edit.controller.buildTextSpan(
        context: tester.element(input.first),
        style: edit.style,
        withComposing: false,
      );
      expect(span.toPlainText(), _source);
      final styled = span.children
          ?.whereType<TextSpan>()
          .where((text) => text.text == token)
          .firstOrNull;
      return _properties(styled?.style);
    }

    Future<void> compare(Map<String, Object?> value) async {
      await _waitFor(
          tester,
          () =>
              editor.evaluate().isNotEmpty &&
              WorkbenchColors.of(tester.element(editor.first)).id ==
                  value['theme'] &&
              field().syntaxTokens.any(
                  (token) => token['kind'] == 'function.readonly.static') &&
              paintStyle('demo')[0] ==
                  reference.style(value, 'function.readonly.static')[0]);
      expect(paintStyle('demo'),
          reference.style(value, 'function.readonly.static'));
      expect(paintStyle('next'), reference.style(value, 'function.readonly'));
    }

    await compare(dark);
    final initialId = field().inputWindow.document.id;
    write(monokai);
    await compare(monokai);
    write(defaults);
    await compare(defaults);
    write(defaults, disabled: true);
    await _waitFor(
        tester, () => field().syntaxTokens.firstOrNull?['kind'] == 'textmate');
    expect(field().syntaxTokens.first['scopes'], contains('source.rust'));
    expect(field().inputWindow.document.id, initialId);
    expect(source.readAsStringSync(), _source);
    debugPrint(
        'parity-thm-06 theme reload, user rule removal and Rust-only disabled fallback passed');
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
