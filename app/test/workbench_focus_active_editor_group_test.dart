import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/auxiliary_window.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _command = 'workbench.action.focusActiveEditorGroup';
const _title = '将焦点移到活动编辑器组';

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

void main() {
  testWidgets(
      'P05.437 focus active group handles text, hidden panes and empty layout',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final temp =
        Directory.systemTemp.createTempSync('alula-focus-active-group-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final path = temp.path;
    final first = File('$path/first.txt')..writeAsStringSync('left editor\r\n');
    final second = File('$path/second.txt')
      ..writeAsStringSync('\uFEFFright editor 中文 🐙\r\nsecond line\r\n');
    final original = second.readAsBytesSync();
    final layout = LayoutStore(path: '$path/layout.json');
    final root = defaultLayout();
    expect(root.splitLeaf('editor', 'editor-2', Axis.horizontal), isNotNull);
    layout.save(root);
    final session = SessionStore(path: '$path/session.json');
    expect(
        session.save({
          'v': 1,
          'focused': 'editor-2',
          'groups': [
            {
              'region': 'editor',
              'active': 20,
              'docs': [
                {'id': 20, 'path': first.path},
              ],
            },
            {
              'region': 'editor-2',
              'active': 21,
              'docs': [
                {'id': 21, 'path': second.path},
              ],
            },
          ],
        }),
        isTrue);
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        layoutStore: layout,
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: '$path/keybindings.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();
    expect(commands.byId(_command)?.id, _command);
    expect(commands.byId(_command)?.shortcut, isNull);

    Finder region(String id) => find.byKey(ValueKey('wb-region-$id'));
    final target = find.descendant(
      of: region('editor-2'),
      matching: find.byType(RustTextInputField),
    );
    FocusNode targetFocus() =>
        tester.widget<RustTextInputField>(target).focusNode!;

    Future<void> invoke(String id) async {
      final result = commands.execute(id);
      await tester.pumpAndSettle();
      expect(await result, CommandExecutionStatus.executed, reason: id);
    }

    targetFocus().requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    final selection =
        tester.state<RustTextInputFieldState>(target).editingValue.selection;

    await invoke('workbench.action.focusSideBar');
    expect(targetFocus().hasPrimaryFocus, isFalse);
    await _choose(tester, _title);
    expect(targetFocus().hasPrimaryFocus, isTrue);
    await invoke('workbench.action.focusStatusBar');
    expect(targetFocus().hasPrimaryFocus, isFalse);
    await invoke(_command);
    expect(targetFocus().hasPrimaryFocus, isTrue);

    await invoke('workbench.actions.view.problems');
    for (final position in ['Bottom', 'Top', 'Left', 'Right']) {
      await invoke('workbench.action.positionPanel$position');
      await invoke('workbench.action.focusPanel');
      final panelFocus = FocusManager.instance.primaryFocus;
      expect(targetFocus().hasPrimaryFocus, isFalse);
      await invoke('workbench.action.toggleEditorVisibility');
      expect(target, findsNothing);
      await _choose(tester, _title);
      expect(target, findsOneWidget);
      expect(FocusManager.instance.primaryFocus, same(panelFocus));
      await _choose(tester, _title);
      expect(targetFocus().hasPrimaryFocus, isTrue);
      expect(
          tester.state<RustTextInputFieldState>(target).editingValue.selection,
          selection);
    }

    await invoke('workbench.action.positionPanelTop');
    for (final alignment in ['Left', 'Right', 'Justify']) {
      await invoke('workbench.action.alignPanel$alignment');
      await invoke('workbench.action.focusPanel');
      await invoke('workbench.action.toggleEditorVisibility');
      expect(target, findsNothing);
      final panelFocus = FocusManager.instance.primaryFocus;
      await _choose(tester, _title);
      expect(target, findsNothing);
      expect(FocusManager.instance.primaryFocus, same(panelFocus));
      await invoke('workbench.action.toggleEditorVisibility');
      expect(target, findsOneWidget);
    }

    expect(second.readAsBytesSync(), orderedEquals(original));
    await invoke('workbench.action.closeAllGroups');
    expect(find.byType(RustTextInputField), findsNothing);
    await invoke('workbench.action.focusSideBar');
    await _choose(tester, _title);
    final focus = FocusManager.instance.primaryFocus!;
    expect(focus.debugLabel, startsWith('empty editor group'));
    var underEditorRegion = false;
    focus.context?.visitAncestorElements((ancestor) {
      final key = ancestor.widget.key;
      if (key is ValueKey<String> && key.value.startsWith('wb-region-editor')) {
        underEditorRegion = true;
        return false;
      }
      return true;
    });
    expect(underEditorRegion, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('P05.437 auxiliary active group remains in its editor window',
      (tester) async {
    const windowManagerChannel = MethodChannel('window_manager');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      windowManagerChannel,
      (call) async => switch (call.method) {
        'isAlwaysOnTop' => false,
        'isFocused' => true,
        _ => null,
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(windowManagerChannel, null));
    const text = 'auxiliary group\r\n😀beta\r\nlast';
    final payload = AuxiliaryWindowPayload.forDocument(
      documentId: 717,
      name: 'focus-active-group.txt',
      text: text,
      dirty: false,
    );
    await tester
        .pumpWidget(MaterialApp(home: AuxiliaryEditorApp(payload: payload)));
    await tester.pumpAndSettle();
    final editor = find.byType(RustTextInputField);
    final status = find.byKey(const ValueKey('auxiliary-status-bar-focus'));
    final focus = tester.widget<RustTextInputField>(editor).focusNode!;
    focus.requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    final selection =
        tester.state<RustTextInputFieldState>(editor).editingValue.selection;

    await _choose(tester, '将焦点移到状态栏');
    expect(tester.widget<Focus>(status).focusNode!.hasPrimaryFocus, isTrue);
    await _choose(tester, _title);
    expect(focus.hasPrimaryFocus, isTrue);
    expect(tester.state<RustTextInputFieldState>(editor).editingValue.selection,
        selection);

    await tester
        .tap(find.byKey(const ValueKey('auxiliary-compact-mode-button')));
    await tester.pumpAndSettle();
    expect(status, findsNothing);
    focus.requestFocus();
    await tester.pumpAndSettle();
    await _choose(tester, _title);
    expect(focus.hasPrimaryFocus, isTrue);
    final document =
        tester.widget<RustTextInputField>(editor).inputWindow.document;
    expect(document.resync().content, text);
    expect(document.isDirty, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
