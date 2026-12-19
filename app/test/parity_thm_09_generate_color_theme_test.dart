import 'dart:convert';
import 'dart:io';

import 'package:alula_app/configuration/configuration_layers.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/bundled_color_themes.dart';
import 'package:alula_app/workbench/color_theme_settings.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

const _fixtureRoot = String.fromEnvironment(
  'GENERATED_THEME_FIXTURES',
  defaultValue: 'test/fixtures',
);

String _fixture(String suffix) =>
    File(p.join(_fixtureRoot, 'generated_color_theme.$suffix'))
        .readAsStringSync();

void _expectReference(String text, String reference) {
  final actual = const LineSplitter().convert(text);
  final expected = const LineSplitter().convert(reference);
  final length =
      actual.length < expected.length ? actual.length : expected.length;
  for (var index = 0; index < length; index++) {
    expect(actual[index], expected[index], reason: 'Theme line ${index + 1}');
  }
  expect(actual.length, expected.length);
}

Future<void> _waitFor(
    WidgetTester tester, bool Function() ready, String label) async {
  for (var attempt = 0; attempt < 150 && !ready(); attempt++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 60));
  }
  expect(ready(), isTrue, reason: label);
}

Future<void> _command(
    WidgetTester tester, String category, String title) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.f1);
  final picker = find.byKey(const ValueKey('quick-input'));
  await _waitFor(tester, () => picker.evaluate().isNotEmpty, 'command palette');
  final input = find.descendant(of: picker, matching: find.byType(TextField));
  await tester.enterText(input, '>$title');
  final row = find.byKey(ValueKey('qi-$category: $title'));
  await _waitFor(tester, () => row.evaluate().isNotEmpty, title);
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await _waitFor(tester, () => picker.evaluate().isEmpty, 'command selected');
}

void main() => generateColorThemeTests();

void generateColorThemeTests({bool native = false}) {
  if (!native) {
    setUpAll(mockNativeDragDrop);
    test('parity-thm-09 theme document matches every fixed reference line',
        () async {
      final catalog = await ColorThemeCatalog.read();
      final theme = await catalog.loadTheme('Dark+');
      final settings = ColorThemeSettings.read(ConfigurationLayers(
        user: jsonDecode(_fixture('settings.json')) as Map<String, Object?>,
      ));
      final generated = settings.generateDocument(theme);
      _expectReference(generated, _fixture('reference.jsonc'));
      final decoded = decodeJsonc(generated) as Map;
      expect(
          decoded.keys.toList(), [r'$schema', 'type', 'colors', 'tokenColors']);
      expect(decoded.containsKey('semanticTokenColors'), isFalse);
      expect(decoded.containsKey('semanticHighlighting'), isFalse);
    });
  }

  testWidgets(
      'parity-thm-09 generates, edits and saves a theme and locates setting errors',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('thm09-export-');
    final workspace = Directory(p.join(root.path, 'workspace'))..createSync();
    final seed = File(p.join(workspace.path, 'seed.txt'))
      ..writeAsStringSync('seed');
    final settings = File(p.join(root.path, 'settings.json'));
    final decoded =
        jsonDecode(_fixture('settings.json')) as Map<String, Object?>;
    decoded['workbench.editor.useModal'] = 'off';
    final original = '${const JsonEncoder.withIndent('  ').convert(decoded)}\n';
    settings.writeAsStringSync(original);
    final saved = File(p.join(workspace.path, 'edited-color-theme.jsonc'));
    var editor = find.byType(RustTextInputField).first;
    Finder editable() =>
        find.descendant(of: editor, matching: find.byType(EditableText)).first;
    RustTextInputField field() => tester.widget<RustTextInputField>(editor);

    tester.view.physicalSize = const Size(1280, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      await flushLocalHistory(tester, root);
      await tester.runAsync(() => root.delete(recursive: true));
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(AlulaApp(
      startupFile: seed.path,
      autoFolder: workspace.path,
      keybindingsStore: KeybindingsStore(path: p.join(root.path, 'keys.json')),
      sessionStore: SessionStore(path: p.join(root.path, 'session.json')),
      layoutStore: LayoutStore(path: p.join(root.path, 'layout.json')),
      recentHistoryPath: p.join(root.path, 'recent.json'),
    ));
    await _waitFor(tester, () {
      if (editor.evaluate().isEmpty) return false;
      final colors = WorkbenchColors.of(tester.element(editor));
      return colors.id == 'Dark+' &&
          colors['editor.background'] == const Color(0xff234567);
    }, 'custom theme applied');

    await _command(tester, 'Developer', generateColorThemeTitle);
    await _waitFor(tester, () {
      return editable().evaluate().isNotEmpty &&
          field().inputWindow.text.contains('vscode://schemas/color-theme') &&
          field().syntaxTokens.any((token) => token['scopes'] is List);
    }, 'editable JSONC theme with syntax scopes');
    final document = field().inputWindow.document;
    expect(document.readOnly, isFalse);
    final generated = document.resync().content;
    _expectReference(generated, _fixture('reference.jsonc'));

    await tester.tap(editable());
    await tester.pump();
    final previous = tester.widget<EditableText>(editable()).controller.value;
    final text = previous.text.replaceFirst('#234567', '#345678');
    expect(text, isNot(previous.text));
    tester.testTextInput.updateEditingValue(previous.copyWith(
      text: text,
      selection: TextSelection.collapsed(offset: text.indexOf('#345678') + 7),
    ));
    await _waitFor(tester, () => document.resync().content.contains('#345678'),
        'theme edit applied');

    await _command(tester, '文件', '另存为…');
    final path = find.byKey(const ValueKey('save-as-path'));
    await _waitFor(tester, () => path.evaluate().isNotEmpty, 'save as dialog');
    expect(
      tester
          .widget<EditableText>(find.descendant(
            of: path,
            matching: find.byType(EditableText),
          ))
          .controller
          .text,
      endsWith('.jsonc'),
    );
    await tester.enterText(path, saved.path);
    await tester.tap(find.byKey(const ValueKey('save-as-confirm')));
    await _waitFor(tester, saved.existsSync, 'theme file saved');
    expect(
        saved.readAsStringSync(), generated.replaceFirst('#234567', '#345678'));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _waitFor(tester, () {
      return editable().evaluate().isNotEmpty &&
          field().inputWindow.text == 'seed';
    }, 'generated file closed');
    expect(settings.readAsStringSync(), original);

    await _command(tester, '首选项', '打开设置 (JSON)');
    editor = find.byWidgetPredicate((widget) =>
        widget is RustTextInputField &&
        widget.inputWindow.text.contains('workbench.colorCustomizations'));
    await _waitFor(tester, () {
      return editable().evaluate().isNotEmpty &&
          field().inputWindow.text.contains('workbench.colorCustomizations');
    }, 'user settings JSON');
    await tester.tap(editable());
    await tester.pump();
    final contents = field().inputWindow.document.resync().content;
    expect(contents, original);
    final invalid = contents
        .replaceFirst('#234567', 'not-a-color')
        .replaceFirst('bold underline', 'rainbow')
        .replaceFirst('"italic": true', '"italic": "yes"');
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: invalid,
      selection: TextSelection.collapsed(offset: invalid.length),
    ));
    final invalidValues = ['"not-a-color"', '"rainbow"', '"yes"'];
    await _waitFor(tester, () {
      return field()
              .rangeDecorations
              .where((marker) => marker.underlineColor != null)
              .length >=
          3;
    }, 'three customization diagnostics');
    final snapshot = field().inputWindow.document.resync();
    final markers = field()
        .rangeDecorations
        .where((marker) => marker.underlineColor != null);
    for (final value in invalidValues) {
      final marker = markers.singleWhere(
        (marker) => marker.startUtf16 == snapshot.content.indexOf(value),
      );
      expect(marker.documentVersion, snapshot.version);
      expect(snapshot.content.substring(marker.startUtf16, marker.endUtf16),
          value);
    }

    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: original,
      selection: TextSelection.collapsed(offset: original.length),
    ));
    await _waitFor(tester, () {
      return field().inputWindow.document.resync().content == original &&
          field()
              .rangeDecorations
              .every((marker) => marker.underlineColor == null);
    }, 'diagnostics cleared after repair');
    expect(settings.readAsStringSync(), original);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
