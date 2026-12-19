import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/color_theme_settings.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() => editorTextMateCustomizationTests();

Future<void> _waitFor(WidgetTester tester, bool Function() ready) async {
  for (var attempt = 0; attempt < 60 && !ready(); attempt++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 35)));
    await tester.pump(const Duration(milliseconds: 55));
  }
  expect(ready(), isTrue);
}

int _fontStyle(TextStyle style) =>
    (style.fontStyle == FontStyle.italic ? 1 : 0) |
    (style.fontWeight == FontWeight.bold ? 2 : 0) |
    (style.decoration?.contains(TextDecoration.underline) == true ? 4 : 0) |
    (style.decoration?.contains(TextDecoration.lineThrough) == true ? 8 : 0);

bool _matches(TextStyle style, Map<String, Object?> probe) {
  final hex = (probe['foreground']! as String).substring(1);
  return style.color?.toARGB32() == (0xff000000 | int.parse(hex, radix: 16)) &&
      _fontStyle(style) == probe['fontStyle'];
}

void editorTextMateCustomizationTests({bool native = false}) {
  if (!native) setUpAll(mockNativeDragDrop);

  testWidgets('parity-thm-05 paints packaged JSONC scopes and hot settings',
      (tester) async {
    final fixture = jsonDecode(File(const String.fromEnvironment(
      'EDITOR_TEXTMATE_FIXTURE',
      defaultValue: 'test/fixtures/editor_textmate_customizations.json',
    )).readAsStringSync()) as Map<String, Object?>;
    final original = fixture['text']! as String;
    final edited = fixture['edited']! as String;
    final customizations = fixture['customizations']! as Map<String, Object?>;
    final directory = Directory.systemTemp.createTempSync('thm05-jsonc-');
    String path(String name) => p.join(directory.path, name);
    String diskText(String value) => '\ufeff${value.replaceAll('\n', '\r\n')}';
    final sample = File(path('sample.jsonc'))
      ..writeAsStringSync(diskText(original));
    final settings = File(path('settings.json'));
    void writeSettings(String theme, {bool customize = true}) {
      settings.writeAsStringSync(
        jsonEncode({
          colorThemeSettingKey: theme,
          if (customize) tokenColorCustomizationsSettingKey: customizations,
        }),
        flush: true,
      );
    }

    tester.view.physicalSize = const Size(1200, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      await tester.runAsync(() => directory.delete(recursive: true));
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    writeSettings('Dark+');
    await tester.pumpWidget(AlulaApp(
      startupFile: sample.path,
      autoFolder: directory.path,
      recentHistoryPath: path('recent.json'),
      keybindingsStore: KeybindingsStore(path: path('keybindings.json')),
      sessionStore: SessionStore(path: path('session.json')),
      layoutStore: LayoutStore(path: path('layout.json')),
    ));
    final input = find.byType(RustTextInputField).first;
    final editable =
        find.descendant(of: input, matching: find.byType(EditableText)).first;
    RustTextInputField field() => tester.widget<RustTextInputField>(input);
    EditableText editor() => tester.widget<EditableText>(editable);
    int? document;

    List<TextStyle> rendered(String expectedText) {
      final widget = editor();
      final span = widget.controller.buildTextSpan(
        context: tester.element(editable),
        style: widget.style,
        withComposing: false,
      );
      expect(span.toPlainText(), expectedText);
      return [
        for (final child in span.children!.cast<TextSpan>())
          for (var i = 0; i < child.text!.length; i++)
            widget.style.merge(child.style),
      ];
    }

    Future<void> verify(String phase, String theme, String text) async {
      final probes = (fixture[phase]! as List).cast<Map<String, Object?>>();
      final first = probes.first;
      await _waitFor(tester, () {
        if (input.evaluate().isEmpty ||
            WorkbenchColors.of(tester.element(input)).id != theme ||
            field().syntaxTokenStyle == null ||
            field().syntaxVersion != field().inputWindow.version ||
            field().inputWindow.text != text) {
          return false;
        }
        return _matches(rendered(text)[first['offset']! as int], first);
      });
      expect(field().inputWindow.document.id,
          document ??= field().inputWindow.document.id);
      final styles = rendered(text);
      for (final probe in probes) {
        final offset = probe['offset']! as int;
        final marker = probe['marker']! as String;
        expect(text.substring(offset, offset + marker.length), marker);
        for (var i = offset; i < offset + marker.length; i++) {
          final token = field().syntaxTokens.firstWhere(
                (item) =>
                    (item['start_utf16']! as int) <= i &&
                    i < (item['end_utf16']! as int),
              );
          expect(token['scopes'], probe['scopes'],
              reason: '$phase $marker at $i');
          expect(_matches(styles[i], probe), isTrue,
              reason: '$phase $marker at $i expected ${probe['foreground']} '
                  'style ${probe['fontStyle']}, got ${styles[i].color} '
                  'style ${_fontStyle(styles[i])}');
        }
      }
      debugPrint('parity-thm-05 $phase / ${probes.length} reference positions');
    }

    await verify('dark', 'Dark+', original);
    writeSettings('Monokai');
    await verify('monokai', 'Monokai', original);
    final controller = editor().controller;
    await tester.tap(editable);
    await tester.pumpAndSettle();
    final close = original.indexOf('*/');
    controller.selection =
        TextSelection(baseOffset: close, extentOffset: close + 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await verify('editedMonokai', 'Monokai', edited);

    writeSettings('Monokai', customize: false);
    await verify('clearedMonokai', 'Monokai', edited);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await _waitFor(
        tester,
        () => listEquals(
            sample.readAsBytesSync(), utf8.encode(diskText(edited))));
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
