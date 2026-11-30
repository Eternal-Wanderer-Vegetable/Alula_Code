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
const _sample =
    'mod outer {\r\n'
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

const _symbolKindsSample =
    '// 🦀 Outline symbol types\r\n'
    'mod outer {\r\n'
    '  fn deepLeaf() {}\r\n'
    '  struct Shape;\r\n'
    '  enum Mode { First }\r\n'
    '  trait Trait {}\r\n'
    '  impl Trait for Shape {}\r\n'
    '  const COUNT: usize = 1;\r\n'
    '  static ACTIVE: bool = true;\r\n'
    '  type Alias = Shape;\r\n'
    '  macro_rules! trace { () => {} }\r\n'
    '}\r\n'
    'fn unrelated() {}\r\n';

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
      expect(await _guidePixels(tester, name), [
        first,
        hidden,
        second,
        hidden,
      ], reason: name);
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
  testWidgets('P05.461 Outline renders the default symbol kind glyphs', (
    tester,
  ) async {
    final fixture = await _mount(tester, _symbolKindsSample);
    const expected = {
      'outer': (0xea8b, Color(0xffbfbfbf)),
      'deepLeaf': (0xea8c, Color(0xffb180d7)),
      'Shape': (0xea91, Color(0xffbfbfbf)),
      'Mode': (0xea95, Color(0xffee9d28)),
      'Trait': (0xeb61, Color(0xff75beff)),
      'Trait for Shape': (0xeb5b, Color(0xffee9d28)),
      'COUNT': (0xeb5d, Color(0xffbfbfbf)),
      'ACTIVE': (0xea88, Color(0xff75beff)),
      'Alias': (0xea88, Color(0xff75beff)),
      'trace': (0xea8c, Color(0xffb180d7)),
      'unrelated': (0xea8c, Color(0xffb180d7)),
    };

    void verifyGlyph(String name, double labelX) {
      final row = _rowNamed(name);
      final tile = tester.widget<ListTile>(row);
      final lane = find.byWidget((tile.leading! as Row).children.last);
      final glyph = find.descendant(
        of: lane,
        matching: find.byWidgetPredicate((widget) {
          return widget is Icon && widget.icon?.fontFamily == 'AlulaCodicon';
        }),
      );
      expect(glyph, findsOneWidget, reason: 'Outline glyph for $name');
      final icon = tester.widget<Icon>(glyph);
      final (codePoint, color) = expected[name]!;
      expect(icon.icon!.codePoint, codePoint);
      expect(icon.color, color);
      expect(icon.size, 16);
      expect(tester.getSize(lane).width, 22);
      final label = find.byWidget(tile.title!);
      expect(tester.getTopLeft(label).dx - tester.getTopLeft(row).dx, labelX);
    }

    for (final name in expected.keys) {
      verifyGlyph(name, name == 'outer' || name == 'unrelated' ? 52 : 60);
    }
    await tester.tap(_rowNamed('deepLeaf'));
    await tester.pumpAndSettle();
    final selected = _editorState(tester).editingValue.selection;
    verifyGlyph('deepLeaf', 60);
    await _press(tester, LogicalKeyboardKey.f3);
    await tester.enterText(find.byKey(_findInput), 'Mode');
    await tester.pumpAndSettle();
    expect(_rowNamed('deepLeaf'), findsNothing);
    verifyGlyph('outer', 52);
    verifyGlyph('Mode', 60);
    expect(_editorState(tester).editingValue.selection, selected);
    await _press(tester, LogicalKeyboardKey.escape);
    verifyGlyph('deepLeaf', 60);
    final font = await tester.runAsync(
      () => rootBundle.load('assets/outline_symbols/outline-symbols.ttf'),
    );
    expect(font!.lengthInBytes, greaterThan(0));
    await _finish(tester, fixture.file, fixture.bytes);
  });
  testWidgets('P05.463 Outline paints focus and selection independently', (
    tester,
  ) async {
    final fixture = await _mount(tester, _sample);
    tester.view.devicePixelRatio = 1.25;
    await tester.pumpAndSettle();
    const active = Color(0xFF373839);
    const inactive = Color(0xFF2C2D2E);
    const outline = Color(0xFF387995);

    ListTile tile(String name) => tester.widget<ListTile>(_rowNamed(name));

    BorderSide? stroke(String name) {
      final decorations = find.ancestor(
        of: _rowNamed(name),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.position == DecorationPosition.foreground &&
              widget.decoration is BoxDecoration,
        ),
      );
      return tester
          .widgetList<DecoratedBox>(decorations)
          .map((widget) => (widget.decoration as BoxDecoration).border)
          .whereType<Border>()
          .firstOrNull
          ?.top;
    }

    void expectStroke(String name) {
      final side = stroke(name);
      expect(side?.color, outline, reason: name);
      expect(side!.width * tester.view.devicePixelRatio, closeTo(1, .001));
    }

    Color? foreground(String name) => (tile(name).title! as Text).style?.color;

    final caret = _editorState(tester).editingValue.selection;
    expect(stroke('outer'), isNull);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(tile('outer').tileColor, active);
    expectStroke('outer');
    expect(foreground('outer'), const Color(0xFFBFBFBF));
    expect(_editorState(tester).editingValue.selection, caret);

    await tester.tap(_rowNamed('deepLeaf'));
    await tester.pumpAndSettle();
    final revealed = _editorState(tester).editingValue.selection;
    expect(revealed, isNot(caret));
    expect(tile('deepLeaf').selected, isTrue);
    expect(tile('deepLeaf').selectedTileColor, active);
    expect(foreground('deepLeaf'), const Color(0xFFEDEDED));
    expectStroke('deepLeaf');

    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(tile('deepLeaf').selected, isTrue);
    expect(stroke('deepLeaf'), isNull);
    expect(tile('wantedAlpha').selected, isFalse);
    expect(tile('wantedAlpha').tileColor, active);
    expectStroke('wantedAlpha');

    await _press(tester, LogicalKeyboardKey.f3);
    expect(_treeFocus(tester).hasPrimaryFocus, isFalse);
    expect(tile('deepLeaf').selectedTileColor, inactive);
    expect(tile('wantedAlpha').tileColor, isNull);
    expect(stroke('wantedAlpha'), isNull);
    expect(_editorState(tester).editingValue.selection, revealed);

    await _press(tester, LogicalKeyboardKey.escape);
    expect(tile('deepLeaf').selectedTileColor, active);
    expectStroke('wantedAlpha');
    await tester.tapAt(tester.getTopLeft(_editor) + const Offset(75, 24));
    await tester.pumpAndSettle();
    expect(tile('deepLeaf').selectedTileColor, inactive);
    expect(tile('wantedAlpha').tileColor, isNull);
    expect(stroke('wantedAlpha'), isNull);
    expect(_treeFocus(tester).hasPrimaryFocus, isFalse);

    await fixture.commands.execute('outline.focus');
    await tester.pumpAndSettle();
    expect(tile('deepLeaf').selectedTileColor, active);
    expectStroke('wantedAlpha');
    await _finish(tester, fixture.file, fixture.bytes);
  });
  testWidgets('P05.464 Outline row surfaces inset without reflowing labels', (
    tester,
  ) async {
    final fixture = await _mount(tester, _sample);
    final viewport = tester.getRect(find.byKey(_symbols));
    final caret = _editorState(tester).editingValue.selection;

    void expectSurface(String name, double labelInset) {
      final row = _rowNamed(name);
      final bounds = tester.getRect(row);
      final title = find.byWidget(tester.widget<ListTile>(row).title!);
      expect(bounds.left - viewport.left, closeTo(4, .001), reason: name);
      expect(viewport.right - bounds.right, closeTo(4, .001), reason: name);
      expect(bounds.height, closeTo(22, .001), reason: name);
      expect(
        tester.getTopLeft(title).dx - bounds.left,
        closeTo(labelInset, .001),
      );
      final rounding = find.ancestor(
        of: row,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is ClipRRect &&
              widget.borderRadius == BorderRadius.circular(4),
        ),
      );
      expect(rounding, findsOneWidget);
      expect(tester.getRect(rounding), bounds);
    }

    expectSurface('outer', 52);
    expectSurface('inner', 60);
    expectSurface('deepLeaf', 68);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expectSurface('outer', 52);
    await _press(tester, LogicalKeyboardKey.f3);
    await tester.enterText(find.byKey(_findInput), 'deepLeaf');
    await tester.pumpAndSettle();
    expectSurface('deepLeaf', 68);
    expect(_editorState(tester).editingValue.selection, caret);
    await _press(tester, LogicalKeyboardKey.escape);
    expectSurface('inner', 60);
    expect(_editorState(tester).editingValue.selection, caret);
    await _finish(tester, fixture.file, fixture.bytes);
  });
  testWidgets('P05.465 hover paint preserves Outline focus and selection', (
    tester,
  ) async {
    final fixture = await _mount(tester, _sample);
    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    final sourcePoint = tester.getTopLeft(_editor) + const Offset(75, 24);
    await mouse.addPointer(location: sourcePoint);
    await tester.pumpAndSettle();
    const hoverColor = Color(0xFF2B2C2D);

    Finder highlight(String name) => find.ancestor(
      of: _rowNamed(name),
      matching: find.byWidgetPredicate(
        (widget) => widget is ColoredBox && widget.color == hoverColor,
      ),
    );
    Future<void> hover(String name) async {
      await mouse.moveTo(tester.getCenter(_rowNamed(name)));
      await tester.pumpAndSettle();
    }

    final entry = _editorState(tester).editingValue.selection;
    await hover('deepLeaf');
    expect(highlight('deepLeaf'), findsOneWidget);
    expect(highlight('outer'), findsNothing);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(highlight('deepLeaf'), findsOneWidget);
    await hover('outer');
    expect(highlight('outer'), findsNothing);
    expect(highlight('deepLeaf'), findsNothing);
    expect(_editorState(tester).editingValue.selection, entry);

    await hover('deepLeaf');
    await mouse.down(tester.getCenter(_rowNamed('deepLeaf')));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(highlight('deepLeaf'), findsNothing);
    expect(tester.widget<ListTile>(_rowNamed('deepLeaf')).selected, isTrue);

    await tester.tapAt(sourcePoint);
    await tester.pumpAndSettle();
    final afterBlur = _editorState(tester).editingValue.selection;
    await hover('deepLeaf');
    expect(highlight('deepLeaf'), findsNothing);
    await hover('wantedAlpha');
    expect(highlight('wantedAlpha'), findsOneWidget);
    final outer = tester.getRect(_rowNamed('outer'));
    await mouse.moveTo(Offset(outer.left - 2, outer.center.dy));
    await tester.pumpAndSettle();
    expect(highlight('outer'), findsNothing);
    expect(highlight('wantedAlpha'), findsNothing);

    await mouse.moveTo(sourcePoint);
    await tester.pumpAndSettle();
    expect(_editorState(tester).editingValue.selection, afterBlur);
    expect(_treeFocus(tester).hasPrimaryFocus, isFalse);
    await mouse.removePointer();
    await _finish(tester, fixture.file, fixture.bytes);
  });
  testWidgets('P05.466 Outline symbol hover shows a delayed kind tooltip', (
    tester,
  ) async {
    final fixture = await _mount(tester, _sample);
    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    final sourcePoint = tester.getTopLeft(_editor) + const Offset(75, 24);
    await mouse.addPointer(location: sourcePoint);
    await tester.pump();
    final rootTip = find.text('outer (module)');
    final leafTip = find.text('deepLeaf (function)');

    Offset labelPoint(String name) {
      final row = _rowNamed(name);
      final title = find.byWidget(tester.widget<ListTile>(row).title!);
      final bounds = tester.getRect(title);
      return Offset(bounds.left + 8, bounds.center.dy);
    }

    Future<void> move(Offset point) async {
      await mouse.moveTo(point);
      await tester.pump();
    }

    await _press(tester, LogicalKeyboardKey.arrowDown);
    final caret = _editorState(tester).editingValue.selection;
    expect(rootTip, findsNothing);
    await move(labelPoint('outer'));
    await tester.pump(const Duration(milliseconds: 440));
    expect(rootTip, findsNothing);
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(rootTip, findsOneWidget);
    expect(_editorState(tester).editingValue.selection, caret);
    await move(sourcePoint);
    await tester.pumpAndSettle();
    expect(rootTip, findsNothing);

    final leaf = tester.getRect(_rowNamed('deepLeaf'));
    await move(Offset(leaf.left + 54, leaf.center.dy));
    await tester.pump(const Duration(milliseconds: 700));
    expect(leafTip, findsNothing);
    await move(Offset(leaf.right - 24, leaf.center.dy));
    await tester.pump(const Duration(milliseconds: 700));
    expect(leafTip, findsNothing);

    final leafLabel = labelPoint('deepLeaf');
    await move(leafLabel);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(leafTip, findsOneWidget);
    await mouse.down(leafLabel);
    await mouse.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(leafTip, findsNothing);
    expect(tester.widget<ListTile>(_rowNamed('deepLeaf')).selected, isTrue);
    final selectedCaret = _editorState(tester).editingValue.selection;
    await move(sourcePoint);
    await move(leafLabel);
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(leafTip, findsOneWidget);
    await move(sourcePoint);
    await tester.pumpAndSettle();
    expect(leafTip, findsNothing);
    expect(_editorState(tester).editingValue.selection, selectedCaret);

    await _press(tester, LogicalKeyboardKey.f3);
    await tester.enterText(find.byKey(_findInput), 'deepLeaf');
    await tester.pumpAndSettle();
    await move(labelPoint('deepLeaf'));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(leafTip, findsOneWidget);
    expect(_editorState(tester).editingValue.selection, selectedCaret);
    await move(sourcePoint);
    await mouse.removePointer();
    await _finish(tester, fixture.file, fixture.bytes);
  });
  testWidgets('P05.467 Outline tooltip follows the horizontal mouse anchor', (
    tester,
  ) async {
    final fixture = await _mount(tester, _sample);
    final mouse = await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
    final sourcePoint = tester.getTopLeft(_editor) + const Offset(75, 24);
    await mouse.addPointer(location: sourcePoint);
    await tester.pump();

    const message = 'deepLeaf (function)';
    final leaf = _rowNamed('deepLeaf');
    final title = find.byWidget(tester.widget<ListTile>(leaf).title!);
    final bounds = tester.getRect(title);
    final leftPoint = Offset(bounds.left + 6, bounds.center.dy);
    final rightPoint = Offset(bounds.left + 34, bounds.center.dy);
    final text = find.text(message);
    final caret = _editorState(tester).editingValue.selection;

    Future<Offset> tipAt(Offset point) async {
      await mouse.moveTo(sourcePoint);
      await tester.pumpAndSettle();
      expect(text, findsNothing);
      await mouse.moveTo(point);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(text, findsOneWidget);
      return tester.getTopLeft(text);
    }

    final left = await tipAt(leftPoint);
    final right = await tipAt(rightPoint);
    expect(right.dx - left.dx,
        closeTo(rightPoint.dx.floor() - leftPoint.dx.floor(), .01));
    expect(right.dy, left.dy);
    final tooltip = tester.widget<Tooltip>(find.byWidgetPredicate(
      (widget) => widget is Tooltip && widget.message == message,
    ));
    final nearEdge = tooltip.positionDelegate!(const TooltipPositionContext(
      target: Offset(130, 70),
      targetSize: Size(52, 17),
      tooltipSize: Size(120, 25),
      overlaySize: Size(140, 220),
      verticalOffset: 12,
      preferBelow: true,
    ));
    expect(nearEdge.dx, 20);
    expect(nearEdge.dy, 82);
    expect(_editorState(tester).editingValue.selection, caret);
    expect(_treeFocus(tester).hasPrimaryFocus, isTrue);
    await mouse.moveTo(sourcePoint);
    await tester.pumpAndSettle();
    expect(text, findsNothing);
    await mouse.removePointer();
    await _finish(tester, fixture.file, fixture.bytes);
  });
}
