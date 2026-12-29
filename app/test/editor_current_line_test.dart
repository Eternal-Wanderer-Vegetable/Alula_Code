import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/editor_rendering.dart';
import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_color_customizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);

  test('the active number, fill and border follow the pinned theme rules', () {
    const palette = {'editorLineNumber.activeForeground': '#CCCCCC'};
    final modern = resolveCurrentLineColors('Dark Modern', palette, const {});
    expect(modern.number, 0xffcccccc);
    expect(modern.border, 0xff282828);
    expect(modern.background, isNull);
    const rules = {
      'editor.lineHighlightBackground': '#223344',
      '[Dark Modern]': {
        'editor.lineHighlightBorder': '#123456',
        'editorLineNumber.activeForeground': '#abcdef',
        'editor.inactiveLineHighlightBackground': '#554433',
      },
    };
    final light = resolveCurrentLineColors('Light Modern', palette, rules);
    expect(light.border, isNull);
    expect(light.background, 0xff223344);
    expect(light.inactiveBackground, light.background);
    final dark = resolveCurrentLineColors('Dark Modern', palette, rules);
    expect(dark.number, 0xffabcdef);
    expect(dark.border, 0xff123456);
    expect(dark.inactiveBackground, 0xff554433);
    expect(
        resolveCurrentLineColors('Default High Contrast', const {}, const {})
            .highContrast,
        isTrue);
  });

  test('content requires only carets, gutter also follows a selection', () {
    const style = TextStyle(fontSize: 16, fontFamily: 'Ahem', height: 1);
    const text = 'ab\r\ncd\n';
    final painter = TextPainter(
      text: const TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 100);
    addTearDown(painter.dispose);

    List<Rect> rectangles(String mode,
        {bool gutter = false,
        bool onlyWhenFocused = false,
        bool selected = false}) {
      final line = EditorCurrentLine(
        style: (
          mode: mode,
          onlyWhenFocused: onlyWhenFocused,
          number: null,
          background: null,
          inactiveBackground: null,
          border: Colors.blue,
          borderWidth: 2,
        ),
        focused: false,
        selection: TextSelection(baseOffset: selected ? 0 : 4, extentOffset: 4),
        additional: const [
          TextSelection.collapsed(offset: 5),
          TextSelection.collapsed(offset: 7),
        ],
        wordWrap: false,
        terminalGapHeight: 10,
      );
      final canvas = TestRecordingCanvas();
      line.paint(canvas, const Size(100, 80), painter, text, -2,
          gutter: gutter);
      return [
        for (final call in canvas.invocations)
          if (call.invocation.memberName == #drawRect)
            call.invocation.positionalArguments.first as Rect,
      ];
    }

    expect(rectangles('line'), hasLength(2));
    final rows = rectangles('line');
    expect(rows.first.top, closeTo(painter.preferredLineHeight - 1, 0.001));
    expect(rows.last.top, closeTo(painter.preferredLineHeight * 2 + 9, 0.001));
    expect(rectangles('line', gutter: true), isEmpty);
    expect(rectangles('gutter'), isEmpty);
    expect(rectangles('gutter', gutter: true), hasLength(2));
    expect(rectangles('all', selected: true), isEmpty);
    expect(rectangles('all', selected: true, gutter: true), hasLength(2));
    expect(rectangles('all', onlyWhenFocused: true), isEmpty);
    expect(rectangles('none', gutter: true), isEmpty);
    expect(rectangles('none'), isEmpty);
  });

  testWidgets(
      'workbench paints a snapped caret and follows the local selection',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('current-line-');
    String path(String name) => p.join(root.path, name);
    final folder = Directory(path('project'))..createSync();
    const source = 'ab😀\r\ncd\r\n';
    final sample = File(p.join(folder.path, 'sample.txt'))
      ..writeAsStringSync(source);
    File(path('settings.json')).writeAsStringSync(jsonEncode({
      'workbench.colorTheme': 'Dark Modern',
      'editor.renderLineHighlight': 'all',
      'editor.renderLineHighlightOnlyWhenFocus': true,
      'workbench.colorCustomizations': {
        'editorLineNumber.activeForeground': '#3388cc',
        'editor.lineHighlightBorder': '#aa5533',
      },
    }));
    tester.view.physicalSize = const Size(850, 750);
    tester.view.devicePixelRatio = 1.25;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      await tester.runAsync(() => root.delete(recursive: true));
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(AlulaApp(
      autoFolder: folder.path,
      startupFile: sample.path,
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      recentHistoryPath: path('recent.json'),
    ));
    final input = find.byKey(const ValueKey('rust-bounded-text-input'));
    for (var i = 0; i < 30 && input.evaluate().isEmpty; ++i) {
      await tester.pump(const Duration(milliseconds: 75));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
    }
    await tester.pumpAndSettle();
    EditorCurrentLine line() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<EditorGutterPainter>()
        .single
        .currentLine!;
    final field = tester.widget<TextField>(input);
    expect(field.cursorWidth, 1.6);
    expect(line().style.mode, 'all');
    expect(line().style.number, const Color(0xff3388cc));
    expect(line().style.border, const Color(0xffaa5533));
    expect(line().style.borderWidth, 1.6);
    expect(line().hasContent, isTrue);
    expect(line().style.onlyWhenFocused, isTrue);
    field.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    expect(line().focused, isTrue);
    field.focusNode!.unfocus();
    await tester.pumpAndSettle();
    expect(line().focused, isFalse);
    field.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    expect(line().focused, isTrue);
    final editable = find.descendant(
      of: input,
      matching: find.byType(EditableText),
    );
    final client = tester.state<EditableTextState>(editable);
    expect(tester.testTextInput.hasAnyClients, isTrue);
    final controller = field.controller!;
    final second = controller.text.indexOf('cd');
    controller.selection = TextSelection.collapsed(offset: second);
    await tester.pump();
    expect(line().selection.extentOffset, second);
    controller.selection = TextSelection(baseOffset: second, extentOffset: 0);
    await tester.pump();
    expect(line().hasContent, isFalse);
    expect(line().selection.extentOffset, 0);
    expect(tester.state<EditableTextState>(editable), same(client));
    expect(tester.testTextInput.hasAnyClients, isTrue);
    expect(sample.readAsStringSync(), source);
  });
}
