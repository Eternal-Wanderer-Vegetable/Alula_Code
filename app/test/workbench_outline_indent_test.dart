import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _symbols = ValueKey('outline-symbols-focus');

Finder get _editor => find.byType(RustTextInputField);
FocusNode _treeFocus(WidgetTester tester) =>
    tester.widget<Focus>(find.byKey(_symbols)).focusNode!;

RustTextInputFieldState _editorState(WidgetTester tester) =>
    tester.state<RustTextInputFieldState>(_editor);

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<({CommandService commands, File file, List<int> bytes})> _mount(
  WidgetTester tester,
  String source,
) async {
  tester.view.physicalSize = const Size(1440, 940);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final root = Directory.systemTemp.createTempSync('alula-outline-indent-');
  addTearDown(() => root.deleteSync(recursive: true));
  final workspace = Directory('${root.path}/workspace')..createSync();
  final file = File('${workspace.path}/lib.rs')
    ..writeAsBytesSync([0xef, 0xbb, 0xbf, ...utf8.encode(source)]);
  final bytes = file.readAsBytesSync();
  final session = SessionStore(path: '${root.path}/session.json');
  expect(
    session.save({
      'v': 1,
      'workspace': workspace.path,
      'focused': 'editor',
      'groups': [
        {
          'region': 'editor',
          'active': 25,
          'docs': [
            {'id': 25, 'path': file.path},
          ],
        },
      ],
    }),
    isTrue,
  );
  late CommandService commands;
  await tester.pumpWidget(
    MaterialApp(
      home: WorkbenchPage(
        layoutStore: LayoutStore(path: '${root.path}/layout.json'),
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: '${root.path}/keys.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ),
  );
  await tester.pumpAndSettle();
  for (var i = 0; i < 2; i++) {
    expect(
      await commands.execute('outline.focus'),
      CommandExecutionStatus.executed,
    );
    await tester.pumpAndSettle();
  }
  expect(_treeFocus(tester).hasPrimaryFocus, isTrue);
  return (commands: commands, file: file, bytes: bytes);
}

Future<void> _finish(WidgetTester tester, File file, List<int> bytes) async {
  expect(file.readAsBytesSync(), orderedEquals(bytes));
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

const _findInput = ValueKey('outline-filter');
const _sample = 'mod outer {\r\n'
    '  mod inner {\r\n'
    '    fn deepLeaf() {}\r\n'
    '  }\r\n'
    '  fn wantedAlpha() {}\r\n'
    '  fn other() {}\r\n'
    '}\r\n'
    'fn unrelated() {}\r\n';

Finder _rowNamed(String name) => find.descendant(
      of: find.byKey(_symbols),
      matching: find.byWidgetPredicate((widget) {
        if (widget is! ListTile || widget.title is! Text) return false;
        final title = widget.title! as Text;
        return (title.data ?? title.textSpan?.toPlainText()) == name;
      }),
    );

Future<List<List<int>>> _guidePixels(WidgetTester tester, String name) async {
  final painting = find.ancestor(
    of: _rowNamed(name),
    matching: find.byWidgetPredicate((widget) {
      return widget is CustomPaint &&
          widget.foregroundPainter != null &&
          widget.child is RawGestureDetector;
    }),
  );
  expect(painting, findsOneWidget, reason: 'Outline guide painter for $name');
  final painter = tester.widget<CustomPaint>(painting).foregroundPainter!;
  final recorder = ui.PictureRecorder();
  painter.paint(ui.Canvas(recorder), const Size(80, 22));
  final picture = recorder.endRecording();
  try {
    final image = picture.toImageSync(80, 22);
    try {
      final bytes = (await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
      ))!;
      return [
        for (final x in [16, 17, 24, 25])
          [
            for (var channel = 0; channel < 4; channel++)
              bytes.getUint8((80 * 11 + x) * 4 + channel),
          ],
      ];
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

void main() {
  testWidgets(
    'P05.459 Outline labels follow 8px hierarchy and leading folding',
    (tester) async {
      final fixture = await _mount(tester, _sample);
      final caret = _editorState(tester).editingValue.selection;
      final root = find.byKey(_symbols);
      final rowFocus = find.byKey(
        const ValueKey('outline-keyboard-focused-row'),
      );

      double labelInset(String name) {
        final row = _rowNamed(name);
        final title = find.byWidget(tester.widget<ListTile>(row).title!);
        return tester.getTopLeft(title).dx - tester.getTopLeft(row).dx;
      }

      Finder toggle(String name) => find.descendant(
            of: _rowNamed(name),
            matching: find.byType(IconButton),
          );

      void shape(Map<String, double> expected) {
        for (final label in expected.entries) {
          expect(
            labelInset(label.key),
            closeTo(label.value, .01),
            reason: label.key,
          );
        }
      }

      expect(labelInset('inner') - labelInset('outer'), closeTo(8, .01));
      shape({
        'outer': 52,
        'inner': 60,
        'deepLeaf': 68,
        'wantedAlpha': 60,
        'other': 60,
        'unrelated': 52,
      });
      final innerBounds = tester.getRect(_rowNamed('inner'));
      expect(
        tester.getCenter(toggle('inner')).dx - innerBounds.left,
        closeTo(27, .5),
      );
      expect(toggle('deepLeaf'), findsNothing);

      await tester.tap(toggle('inner'));
      await tester.pumpAndSettle();
      expect(_rowNamed('deepLeaf'), findsNothing);
      expect(
        find.descendant(of: rowFocus, matching: find.text('inner')),
        findsOneWidget,
      );
      expect(tester.widget<Focus>(root).focusNode!.hasPrimaryFocus, isTrue);
      expect(_editorState(tester).editingValue.selection, caret);
      await tester.tap(toggle('inner'));
      await tester.pumpAndSettle();
      expect(labelInset('deepLeaf'), closeTo(68, .01));

      await tester.tap(toggle('outer'));
      await tester.pumpAndSettle();
      expect(_rowNamed('inner'), findsNothing);
      shape({'outer': 52, 'unrelated': 52});
      expect(_editorState(tester).editingValue.selection, caret);
      await tester.tap(toggle('outer'));
      await tester.pumpAndSettle();

      await _press(tester, LogicalKeyboardKey.f3);
      final input = find.byKey(_findInput);
      await tester.enterText(input, 'deepLeaf');
      await tester.pumpAndSettle();
      expect(_rowNamed('wantedAlpha'), findsNothing);
      shape({'outer': 52, 'inner': 60, 'deepLeaf': 68});
      expect(_editorState(tester).editingValue.selection, caret);
      await _finish(tester, fixture.file, fixture.bytes);
    },
  );
  testWidgets('P05.460 Outline guides follow hover, focus and selection', (
    tester,
  ) async {
    final fixture = await _mount(tester, _sample);
    final hold = _editorState(tester).editingValue.selection;
    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    final outside = tester.getCenter(_editor);
    await mouse.addPointer(location: outside);
    await tester.pumpAndSettle();
    const hidden = [0, 0, 0, 0];
    const active = [88, 88, 88, 255];
    // rawRgba stores RGB channels premultiplied by alpha.
    const inactive = [35, 35, 35, 102];

    Future<void> expectGuides(
      String name,
      List<int> first,
      List<int> second,
    ) async {
      expect(
          await _guidePixels(tester, name),
          [
            first,
            hidden,
            second,
            hidden,
          ],
          reason: name);
    }

    await expectGuides('deepLeaf', hidden, hidden);
    await mouse.moveTo(tester.getCenter(_rowNamed('deepLeaf')));
    await tester.pumpAndSettle();
    await expectGuides('deepLeaf', inactive, inactive);
    await mouse.moveTo(outside);
    await tester.pumpAndSettle();
    await expectGuides('deepLeaf', hidden, hidden);

    await _press(tester, LogicalKeyboardKey.arrowDown);
    await expectGuides('deepLeaf', active, hidden);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await expectGuides('deepLeaf', hidden, active);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    expect(_rowNamed('deepLeaf'), findsNothing);
    await expectGuides('wantedAlpha', active, hidden);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    await expectGuides('deepLeaf', hidden, active);
    expect(_editorState(tester).editingValue.selection, hold);

    await tester.tap(_rowNamed('deepLeaf'));
    await tester.pumpAndSettle();
    final selected = _editorState(tester).editingValue.selection;
    expect(selected, isNot(hold));
    await expectGuides('deepLeaf', hidden, active);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await expectGuides('deepLeaf', active, active);
    await expectGuides('wantedAlpha', active, hidden);

    await _press(tester, LogicalKeyboardKey.f3);
    await tester.enterText(find.byKey(_findInput), 'deepLeaf');
    await tester.pumpAndSettle();
    expect(_rowNamed('wantedAlpha'), findsNothing);
    await expectGuides('deepLeaf', hidden, active);
    await _press(tester, LogicalKeyboardKey.escape);
    await expectGuides('deepLeaf', active, active);
    expect(_editorState(tester).editingValue.selection, selected);
    await mouse.removePointer();
    await _finish(tester, fixture.file, fixture.bytes);
  });
}
