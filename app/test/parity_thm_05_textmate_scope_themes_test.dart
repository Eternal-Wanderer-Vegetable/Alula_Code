import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/bundled_color_themes.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/textmate_theme.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() => textMateScopeThemeTests();

class _Fixture {
  _Fixture()
      : json = jsonDecode(File(const String.fromEnvironment(
          'TEXTMATE_SCOPE_FIXTURE',
          defaultValue: 'test/fixtures/textmate_scope_themes.json',
        )).readAsStringSync()) as Map<String, Object?>;

  final Map<String, Object?> json;
  String get source => json['source']! as String;
  List<String> get themes => (json['themes']! as List).cast<String>();
  List<List<Object?>> get rows => (json['tokens']! as List)
      .map((row) => (row as List).cast<Object?>())
      .toList(growable: false);
}

List<Object?> _fontProperties(TextStyle? style) {
  final decoration = style?.decoration;
  return [
    style?.fontWeight == null ? null : style?.fontWeight == FontWeight.bold,
    style?.fontStyle == null ? null : style?.fontStyle == FontStyle.italic,
    decoration?.contains(TextDecoration.underline),
    decoration?.contains(TextDecoration.lineThrough),
  ];
}

Color? _fixtureColor(Object? value) {
  if (value == null) return null;
  final hex = (value as String).substring(1);
  final rgb = int.parse(hex.substring(0, 6), radix: 16);
  final alpha = hex.length == 8 ? int.parse(hex.substring(6), radix: 16) : 255;
  return Color((alpha << 24) | rgb);
}

Future<void> _waitFor(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 60 && !ready(); i++) {
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 20),
        ));
    await tester.pump(const Duration(milliseconds: 40));
  }
  expect(ready(), isTrue);
}

void textMateScopeThemeTests({bool native = false}) {
  if (!native) setUpAll(mockNativeDragDrop);

  test('parity-thm-05 matches pinned grammar and ordered rule winners',
      () async {
    final fixture = _Fixture();
    final catalog = await ColorThemeCatalog.read();
    expect(catalog.sourceRef, fixture.json['sourceRef']);
    final resolvers = [
      for (final id in fixture.themes)
        TextMateTheme((await catalog.loadTheme(id)).tokenColors),
      TextMateTheme(
          (fixture.json['probeRules']! as List).cast<Map<String, Object?>>()),
    ];
    for (final row in fixture.rows) {
      final (start, end, text, scopes) = (
        row[0] as int,
        row[1] as int,
        row[2],
        (row[3] as List).cast<String>()
      );
      expect(fixture.source.substring(start, end), text);
      for (final (index, resolver) in resolvers.indexed) {
        final expected = (row[4 + index] as List).cast<Object?>();
        final match = resolver.resolve(scopes);
        expect([
          match.style.color,
          ..._fontProperties(match.style),
          match.foregroundRule,
          match.fontStyleRule,
        ], [
          _fixtureColor(expected.first),
          ...expected.skip(1),
        ], reason: '$text at $start / resolver $index / $scopes');
      }
    }
  });

  testWidgets('parity-thm-05 current Rust document repaints with each theme',
      (tester) async {
    final fixture = _Fixture();
    final directory = Directory.systemTemp.createTempSync('thm05-');
    String path(String name) => p.join(directory.path, name);
    final file = File(path('sample.rs'))..writeAsStringSync(fixture.source);
    final settings = File(path('settings.json'))
      ..writeAsStringSync(
          jsonEncode({'workbench.colorTheme': fixture.themes.first}));
    final before = file.readAsBytesSync();
    tester.view.physicalSize = const Size(1200, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      if (directory.existsSync()) directory.deleteSync(recursive: true);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(AlulaApp(
      startupFile: file.path,
      autoFolder: directory.path,
      recentHistoryPath: path('recent.json'),
      keybindingsStore: KeybindingsStore(path: path('keybindings.json')),
      sessionStore: SessionStore(path: path('session.json')),
      layoutStore: LayoutStore(path: path('layout.json')),
    ));
    final input = find.byType(RustTextInputField);
    final editable =
        find.descendant(of: input, matching: find.byType(EditableText));
    RustTextInputField field() =>
        tester.widget<RustTextInputField>(input.first);
    WorkbenchColors palette() =>
        WorkbenchColors.of(tester.element(input.first));
    await _waitFor(tester,
        () => input.evaluate().isNotEmpty && field().syntaxTokenStyle != null);
    final initialDocument = field().inputWindow.document.id;
    final initialText = field().inputWindow.text;
    // The file loader stores the BOM and CRLF convention as metadata.
    expect(initialText, fixture.source.substring(1).replaceAll('\r\n', '\n'));
    int editorOffset(Object? offset) {
      final end = offset! as int;
      return end == 0
          ? 0
          : fixture.source.substring(1, end).replaceAll('\r\n', '\n').length;
    }

    Future<void> compareRenderedTokens(int themeIndex) async {
      final id = fixture.themes[themeIndex];
      await _waitFor(
          tester, () => palette().id == id && field().syntaxTokenStyle != null);
      final edit = tester.widget<EditableText>(editable.first);
      final span = edit.controller.buildTextSpan(
        context: tester.element(editable.first),
        style: edit.style,
        withComposing: false,
      );
      expect(span.toPlainText(), initialText);
      expect(field().inputWindow.document.id, initialDocument);
      expect(field().syntaxVersion, field().inputWindow.version);
      final children = span.children!.cast<TextSpan>();
      var offset = 0;
      final styles = <int, TextStyle?>{};
      for (final child in children) {
        for (var i = 0; i < child.text!.length; i++) {
          styles[offset++] = child.style;
        }
      }

      var compared = 0;
      final trace = <String>[];
      for (final token in field().syntaxTokens) {
        final start = token['start_utf16']! as int;
        final end = token['end_utf16']! as int;
        final term = initialText.substring(start, end);
        final expectedRows = fixture.rows.where(
          (row) => editorOffset(row[0]) < end && editorOffset(row[1]) > start,
        );
        expect(expectedRows, isNotEmpty, reason: term);
        List<Object?>? traceStyle;
        for (final row in expectedRows) {
          final expected = (row[4 + themeIndex] as List).cast<Object?>();
          traceStyle = expected;
          final rowStart = editorOffset(row[0]);
          final rowEnd = editorOffset(row[1]);
          for (var i = start; i < end; i++) {
            if (i < rowStart || i >= rowEnd) continue;
            final style = styles[i];
            expect([
              style?.color,
              ..._fontProperties(style),
            ], [
              _fixtureColor(expected[0]),
              ...expected.getRange(1, 5),
            ], reason: '$id / $term / UTF-16 offset $i');
          }
        }
        trace.add('$term ${traceStyle!.sublist(5)}');
        compared++;
      }
      expect(compared, greaterThanOrEqualTo(7));
      debugPrint('parity-thm-05 $id / $compared captures / winners $trace');
    }

    await compareRenderedTokens(0);
    await tester.tap(editable.first);
    await tester.pumpAndSettle();
    final focus = tester.widget<EditableText>(editable.first).focusNode;
    expect(focus.hasPrimaryFocus, isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    final picker = find.byKey(const ValueKey('quick-input'));
    await _waitFor(tester, () => picker.evaluate().isNotEmpty);
    final choice = fixture.themes.last;
    final query = find.descendant(of: picker, matching: find.byType(TextField));
    await tester.enterText(query, choice);
    await tester.pump(const Duration(milliseconds: 230));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('qi-$choice')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await compareRenderedTokens(1);
    await tester.pumpAndSettle();
    expect(settings.readAsStringSync(), contains(choice));
    expect(file.readAsBytesSync(), before);
    expect(focus.hasPrimaryFocus, isTrue);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
