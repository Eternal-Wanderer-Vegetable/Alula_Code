import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/welcome_page.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _left = 'workbench.action.newGroupLeft';
const _right = 'workbench.action.newGroupRight';
const _above = 'workbench.action.newGroupAbove';
const _below = 'workbench.action.newGroupBelow';
const _titles = {
  _left: '在左侧新建编辑器组',
  _right: '在右侧新建编辑器组',
  _above: '在上方新建编辑器组',
  _below: '在下方新建编辑器组',
};
const _focusActiveTitle = '将焦点移到活动编辑器组';
final _originalRegion = find.byKey(const ValueKey('wb-region-editor'));
final _originalEditor = find.descendant(
  of: _originalRegion,
  matching: find.byType(RustTextInputField),
);

Future<({CommandService commands, File file, SessionStore session})> _mount(
  WidgetTester tester,
) async {
  tester.view.physicalSize = const Size(1440, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final temp = Directory.systemTemp.createTempSync('alula-new-editor-group-');
  addTearDown(() => temp.deleteSync(recursive: true));
  final path = temp.path;
  final file = File('$path/document.txt')
    ..writeAsStringSync('\uFEFFgroup fixture 😀 中文\r\nsecond line\r\n');
  final layout = LayoutStore(path: '$path/layout.json');
  layout.save(defaultLayout());
  final session = SessionStore(path: '$path/session.json');
  expect(
    session.save({
      'v': 1,
      'focused': 'editor',
      'groups': [
        {
          'region': 'editor',
          'active': 20,
          'docs': [
            {'id': 20, 'path': file.path},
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
        layoutStore: layout,
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: '$path/keybindings.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (
    commands: commands,
    file: file,
    session: SessionStore(path: '$path/session.json'),
  );
}

Future<void> _choose(WidgetTester tester, String title) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.f1);
  await tester.pumpAndSettle();
  final palette = find.byKey(const ValueKey('quick-input'));
  expect(palette, findsOneWidget);
  await tester.enterText(
    find.descendant(of: palette, matching: find.byType(TextField)),
    title,
  );
  await tester.pumpAndSettle();
  expect(find.byKey(ValueKey('qi-查看: $title')), findsOneWidget);
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
  expect(palette, findsNothing);
}

Future<void> _invoke(
  WidgetTester tester,
  CommandService commands,
  String id,
) async {
  final result = commands.execute(id);
  await tester.pumpAndSettle();
  expect(await result, CommandExecutionStatus.executed, reason: id);
}

Future<void> _focusDocument(WidgetTester tester) async {
  final text = find.descendant(
    of: _originalEditor,
    matching: find.byType(EditableText),
  );
  // In a narrow split the unwrapped field's center can lie past its viewport.
  final viewport = tester.getRect(
    find.ancestor(
      of: text,
      matching: find.byWidgetPredicate(
        (w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
      ),
    ).first,
  );
  final state = tester.state<EditableTextState>(text);
  final editable = state.renderEditable;
  final origin = editable.localToGlobal(Offset.zero);
  final boxes = editable.getBoxesForSelection(
    TextSelection(
      baseOffset: 0,
      extentOffset: state.widget.controller.text.length,
    ),
  );
  final point = boxes
      .map((box) => box.toRect().shift(origin).intersect(viewport))
      .firstWhere((rect) => !rect.isEmpty)
      .center;
  expect(
    tester.hitTestOnBinding(point).path.map((e) => e.target),
    contains(editable),
  );
  await tester.tapAt(point);
  await tester.pumpAndSettle();
  final editor = tester.widget<RustTextInputField>(_originalEditor);
  expect(editor.focusNode!.hasPrimaryFocus, isTrue);
}

void _expectEmptyFocus([String? region]) {
  final actual = FocusManager.instance.primaryFocus?.debugLabel;
  expect(
    actual,
    region == null
        ? startsWith('empty editor group')
        : 'empty editor group $region',
  );
}

void main() {
  testWidgets(
    'P05.441 four main-window directional commands create empty groups',
    (tester) async {
      final (:commands, :file, :session) = await _mount(tester);
      expect(commands.byId(_left)?.id, _left);
      for (final id in _titles.keys) {
        expect(commands.byId(id)?.shortcut, isNull);
      }
      final original = file.readAsBytesSync();
      final document = tester
          .widget<RustTextInputField>(_originalEditor)
          .inputWindow
          .document;
      var index = 2;
      for (final MapEntry(:key, :value) in _titles.entries) {
        await _focusDocument(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.end);
        await tester.pumpAndSettle();
        final selection = tester
            .state<RustTextInputFieldState>(_originalEditor)
            .editingValue
            .selection;
        if (key == _left) {
          await _invoke(tester, commands, key);
        } else {
          await _choose(tester, value);
        }
        final region = 'editor-$index';
        final newGroup = find.byKey(ValueKey('wb-region-$region'));
        expect(
          find.descendant(
            of: newGroup,
            matching: find.byType(EmptyEditorGroupWatermark),
          ),
          findsOneWidget,
        );
        expect(find.byType(RustTextInputField), findsOneWidget);
        _expectEmptyFocus(region);
        final source = tester.getRect(_originalRegion);
        final fresh = tester.getRect(newGroup);
        expect(fresh.size.isEmpty, isFalse);
        switch (key) {
          case _left:
            expect(fresh.right, lessThanOrEqualTo(source.left));
          case _right:
            expect(fresh.left, greaterThanOrEqualTo(source.right));
          case _above:
            expect(fresh.bottom, lessThanOrEqualTo(source.top));
          case _below:
            expect(fresh.top, greaterThanOrEqualTo(source.bottom));
        }
        expect(
          tester
              .state<RustTextInputFieldState>(_originalEditor)
              .editingValue
              .selection,
          selection,
        );
        expect(document.isDirty, isFalse);
        index++;
      }
      for (final (focusCommand, create) in [
        ('workbench.action.focusSideBar', _right),
        ('workbench.action.focusStatusBar', _above),
      ]) {
        await _focusDocument(tester);
        await _invoke(tester, commands, focusCommand);
        final source = FocusManager.instance.primaryFocus;
        await _choose(tester, _titles[create]!);
        expect(FocusManager.instance.primaryFocus, same(source));
        await tester.pump(const Duration(milliseconds: 560));
        expect(session.tryLoad()?['focused'], 'editor-$index');
        await _choose(tester, _focusActiveTitle);
        _expectEmptyFocus('editor-$index');
        index++;
      }
      expect(file.readAsBytesSync(), orderedEquals(original));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'P05.441 empty group commands preserve panel focus and handle hidden and maximized layouts',
    (tester) async {
      final (:commands, :file, :session) = await _mount(tester);
      expect(commands.byId(_right)?.id, _right);
      final original = file.readAsBytesSync();
      await _focusDocument(tester);
      await _choose(tester, _titles[_right]!);
      await _focusDocument(tester);
      await _invoke(
        tester,
        commands,
        'workbench.action.toggleMaximizeEditorGroup',
      );
      final secondary = find.byKey(const ValueKey('wb-region-editor-2'));
      expect(secondary, findsNothing);
      await _choose(tester, _titles[_below]!);
      _expectEmptyFocus('editor-3');
      expect(secondary, findsOneWidget);

      await _focusDocument(tester);
      await _invoke(tester, commands, 'workbench.actions.view.problems');
      await _invoke(tester, commands, 'workbench.action.focusPanel');
      final panel = FocusManager.instance.primaryFocus;
      await _invoke(
        tester,
        commands,
        'workbench.action.toggleEditorVisibility',
      );
      expect(_originalEditor, findsNothing);
      await _choose(tester, _titles[_right]!);
      expect(_originalEditor, findsOneWidget);
      expect(FocusManager.instance.primaryFocus, same(panel));
      await _choose(tester, _focusActiveTitle);
      _expectEmptyFocus('editor-4');

      await _invoke(tester, commands, 'workbench.action.positionPanelTop');
      var index = 5;
      for (final alignment in ['Left', 'Right', 'Justify']) {
        await _focusDocument(tester);
        await _invoke(
          tester,
          commands,
          'workbench.action.alignPanel$alignment',
        );
        await _invoke(tester, commands, 'workbench.action.focusPanel');
        final retained = FocusManager.instance.primaryFocus;
        await _invoke(
          tester,
          commands,
          'workbench.action.toggleEditorVisibility',
        );
        expect(_originalEditor, findsNothing);
        await _choose(tester, _titles[_right]!);
        expect(_originalEditor, findsNothing);
        expect(FocusManager.instance.primaryFocus, same(retained));
        await tester.pump(const Duration(milliseconds: 560));
        expect(session.tryLoad()?['focused'], 'editor-$index');
        await _invoke(
          tester,
          commands,
          'workbench.action.toggleEditorVisibility',
        );
        expect(_originalEditor, findsOneWidget);
        await _choose(tester, _focusActiveTitle);
        _expectEmptyFocus('editor-$index');
        index++;
      }

      await _focusDocument(tester);
      await _invoke(tester, commands, 'workbench.action.closeAllGroups');
      expect(find.byType(RustTextInputField), findsNothing);
      await _choose(tester, _focusActiveTitle);
      final empty = find.byType(EmptyEditorGroupWatermark);
      final before = empty.evaluate().length;
      expect(before, greaterThan(0));
      await _choose(tester, _titles[_above]!);
      expect(empty, findsNWidgets(before + 1));
      _expectEmptyFocus();
      expect(file.readAsBytesSync(), orderedEquals(original));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
