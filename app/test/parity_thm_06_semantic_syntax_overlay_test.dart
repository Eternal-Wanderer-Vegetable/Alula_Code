import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/editor_highlight_tokens.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/color_theme_settings.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/semantic_token_theme.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() => semanticSyntaxOverlayTests();

typedef _Json = Map<String, Object?>;

Future<void> _waitFor(WidgetTester tester, bool Function() ready) async {
  for (var attempt = 0; attempt < 110 && !ready(); attempt++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 44));
  }
  expect(ready(), isTrue);
}

bool _matches(TextStyle style, _Json expected) {
  final flags = (style.fontStyle == FontStyle.italic ? 1 : 0) |
      (style.fontWeight == FontWeight.bold ? 2 : 0) |
      (style.decoration?.contains(TextDecoration.underline) == true ? 4 : 0) |
      (style.decoration?.contains(TextDecoration.lineThrough) == true ? 8 : 0);
  final color =
      int.parse((expected['foreground']! as String).substring(1), radix: 16);
  return style.color?.toARGB32() == (0xff000000 | color) &&
      flags == expected['fontStyle'];
}

void semanticSyntaxOverlayTests({bool native = false}) {
  if (!native) setUpAll(mockNativeDragDrop);

  testWidgets('parity-thm-06 overlays active styles and drops a late snapshot',
      (tester) async {
    final fixture = jsonDecode(File(const String.fromEnvironment(
      'SEMANTIC_OVERLAY_FIXTURE',
      defaultValue: 'test/fixtures/semantic_syntax_overlay.json',
    )).readAsStringSync()) as _Json;
    final original = fixture['text']! as String;
    final profile = Directory.systemTemp.createTempSync('thm06-overlay-');
    String path(String name) => p.join(profile.path, name);
    final source = File(path('sample.rs'))..writeAsStringSync(original);
    final settings = File(path('settings.json'));
    final trace = File(path('fake-server.log'));
    final scenarios = fixture['cases']! as _Json;
    final workspace = profile.path;
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(workspace, trusted: true));
    final core = AlulaCore.load();
    final probe = core.openDoc(9182540, '');
    final server = const String.fromEnvironment('SEMANTIC_TEST_LSP');
    final executable = server.isNotEmpty
        ? server
        : p.join(
            Directory.current.parent.path,
            'target',
            'debug',
            Platform.isWindows
                ? 'async_completion_fake_lsp.exe'
                : 'async_completion_fake_lsp',
          );
    core.lsp.start(probe.id, workspace, [
      executable,
      trace.path,
      '0',
      'semantic-overlay',
    ]);
    tester.view.physicalSize = const Size(1200, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      core.lsp.shutdownWorkspace(workspace);
      probe.close();
      await tester.runAsync(() => profile.delete(recursive: true));
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    void configure(String name) {
      final scenario = scenarios[name]! as _Json;
      settings.writeAsStringSync(
        jsonEncode({
          colorThemeSettingKey: fixture['theme'],
          if (scenario['enabled'] case final bool value)
            semanticHighlightingEnabledKey: value,
          semanticTokenCustomizationsKey: scenario['custom'],
          tokenColorCustomizationsSettingKey: {
            ...fixture['textMate']! as _Json,
            if (scenario['legacy'] case final bool value)
              'semanticHighlighting': value,
          },
        }),
        flush: true,
      );
    }

    bool traced(String event) =>
        trace.existsSync() && trace.readAsLinesSync().contains(event);

    void reply(int request, String text) {
      final lines = text.split('\n');
      File(path('fake-server.semantic-$request.json')).writeAsStringSync(
        jsonEncode([1, lines[1].indexOf('demo'), 4, 0, 0]),
        flush: true,
      );
    }

    configure('theme');
    reply(1, original);
    await tester.pumpWidget(AlulaApp(
      startupFile: source.path,
      autoFolder: workspace,
      autoLsp: true,
      workspaceTrustStore: trust,
      recentHistoryPath: path('recent.json'),
      keybindingsStore: KeybindingsStore(path: path('keybindings.json')),
      sessionStore: SessionStore(path: path('session.json')),
      layoutStore: LayoutStore(path: path('layout.json')),
    ));
    final editor = find.byType(RustTextInputField).first;
    final input =
        find.descendant(of: editor, matching: find.byType(EditableText)).first;
    RustTextInputField field() => tester.widget<RustTextInputField>(editor);
    List<TextStyle> stylesInView() {
      final state = tester.state<EditableTextState>(input);
      final styles = <TextStyle>[];
      void read(TextSpan span, TextStyle inherited) {
        final style = inherited.merge(span.style);
        styles.addAll(List.filled(span.text?.length ?? 0, style));
        for (final nested
            in span.children?.whereType<TextSpan>() ?? const <TextSpan>[]) {
          read(nested, style);
        }
      }

      read(state.renderEditable.text! as TextSpan, state.widget.style);
      return styles;
    }

    Future<void> verify(String name, String text) async {
      final scenario = scenarios[name]! as _Json;
      final markers = (scenario['markers']! as List).cast<_Json>();
      final semantic = scenario['expectSemantic'] == true;
      await _waitFor(tester, () {
        if (editor.evaluate().isEmpty ||
            field().inputWindow.text != text ||
            field().syntaxVersion != field().inputWindow.version ||
            field().syntaxTokenStyle == null) {
          return false;
        }
        final hasSemantic = field().syntaxTokens.any(
              (token) => token.containsKey(semanticSyntaxFallbackKey),
            );
        final styled = stylesInView();
        return hasSemantic == semantic &&
            styled.length == text.length &&
            markers.every((item) => _matches(
                styled[text.indexOf(item['marker']! as String)], item));
      });
      final styled = stylesInView();
      for (final item in markers) {
        final marker = item['marker']! as String;
        final offset = text.indexOf(marker);
        if (text == original) expect(offset, item['offset']);
        final token = field().syntaxTokens.firstWhere(
              (token) =>
                  (token['start_utf16']! as int) <= offset &&
                  (token['end_utf16']! as int) > offset,
            );
        expect(token.containsKey(semanticSyntaxFallbackKey),
            semantic && marker == 'demo',
            reason: '$name $marker');
        if (semantic && marker == 'demo') {
          expect(token['start_utf16'], offset);
          expect(token['end_utf16'], offset + marker.length);
        }
        for (var unit = offset; unit < offset + marker.length; unit++) {
          expect(_matches(styled[unit], item), isTrue,
              reason: '$name $marker at UTF-16 offset $unit');
        }
      }
      debugPrint('parity-thm-06 $name at ${text.indexOf('demo')}');
    }

    await verify('theme', original);
    for (final name in ['forced', 'unmatched', 'disabled', 'legacy', 'theme']) {
      configure(name);
      await verify(name, original);
    }

    final originalVersion = field().inputWindow.version;
    await tester.showKeyboard(input);
    void edit(String text) {
      tester.testTextInput.updateEditingValue(TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.indexOf('demo')),
      ));
    }

    final intermediate = original.replaceFirst('fn ', 'fn  ');
    edit(intermediate);
    await _waitFor(
        tester,
        () =>
            field().inputWindow.version > originalVersion &&
            traced('semantic:request:2'));
    final intermediateVersion = field().inputWindow.version;
    final current = original.replaceFirst('fn ', 'fn   ');
    edit(current);
    await _waitFor(
        tester,
        () =>
            field().inputWindow.version > intermediateVersion &&
            traced('semantic:request:3'));
    reply(2, intermediate);
    await _waitFor(tester, () => traced('semantic:sent:2'));
    // Keep the current reply withheld while the editor processes the late one.
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pumpAndSettle();
    await verify('disabled', current);
    expect(traced('semantic:sent:3'), isFalse);
    reply(3, current);
    await verify('theme', current);
    expect(traced('semantic:sent:3'), isTrue);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
