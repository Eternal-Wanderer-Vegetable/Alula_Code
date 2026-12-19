import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/auxiliary_window.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _first = 'workbench.action.focusFirstEditorGroup';
const _last = 'workbench.action.focusLastEditorGroup';
const _lastTitle = '将焦点移到最后一个编辑器组';

Future<void> _firstKey(WidgetTester tester) async {
  final modifier = defaultTargetPlatform == TargetPlatform.macOS
      ? LogicalKeyboardKey.metaLeft
      : LogicalKeyboardKey.controlLeft;
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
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

void main() {
  testWidgets(
    'P05.439 the first and last editor groups follow visual order',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 920);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final temp = Directory.systemTemp.createTempSync(
        'alula-edge-group-focus-',
      );
      addTearDown(() => temp.deleteSync(recursive: true));
      final path = temp.path;
      final top = File('$path/top.txt')
        ..writeAsStringSync('\uFEFFfirst text 😀\r\nnext line\r\n');
      final bottom = File('$path/bottom.txt')
        ..writeAsStringSync('\uFEFFlast text 狗\r\nlonger second line\r\n');
      final expectedTop = top.readAsBytesSync();
      final expectedBottom = bottom.readAsBytesSync();
      final layout = LayoutStore(path: '$path/layout.json');
      final tree = defaultLayout();
      expect(tree.splitLeaf('editor', 'editor-2', Axis.horizontal), isNotNull);
      expect(tree.splitLeaf('editor-2', 'editor-3', Axis.vertical), isNotNull);
      layout.save(tree);
      final session = SessionStore(path: '$path/session.json');
      expect(
        session.save({
          'v': 1,
          'focused': 'editor-3',
          'groups': [
            {
              'region': 'editor-3',
              'active': 24,
              'docs': [
                {'id': 24, 'path': bottom.path},
              ],
            },
            {
              'region': 'editor-2',
              'active': 23,
              'docs': [
                {'id': 23, 'path': top.path},
              ],
            },
            {'region': 'editor', 'active': null, 'docs': []},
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
      expect(commands.byId(_first)?.id, _first);
      expect(commands.byId(_first)?.shortcut, isNotNull);
      expect(commands.byId(_last)?.id, _last);
      expect(commands.byId(_last)?.shortcut, isNull);

      Finder field(String id) => find.descendant(
        of: find.byKey(ValueKey('wb-region-$id')),
        matching: find.byType(RustTextInputField),
      );
      final lastEditor = field('editor-3');
      FocusNode lastFocus() =>
          tester.widget<RustTextInputField>(lastEditor).focusNode!;
      TextSelection lastSelection() => tester
          .state<RustTextInputFieldState>(lastEditor)
          .editingValue
          .selection;
      Future<void> invoke(String id) async {
        final result = commands.execute(id);
        await tester.pumpAndSettle();
        expect(await result, CommandExecutionStatus.executed, reason: id);
      }

      void expectFirst() {
        expect(
          FocusManager.instance.primaryFocus?.debugLabel,
          'empty editor group editor',
        );
      }

      Future<void> expectFirstSelected() async {
        await tester.pump(const Duration(milliseconds: 550));
        expect(
          SessionStore(path: '$path/session.json').tryLoad()?['focused'],
          'editor',
        );
      }

      await _choose(tester, _lastTitle);
      expect(lastFocus().hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      final selection = lastSelection();
      await invoke('workbench.action.focusSideBar');
      await _firstKey(tester);
      expectFirst();
      await _choose(tester, _lastTitle);
      expect(lastFocus().hasPrimaryFocus, isTrue);
      expect(lastSelection(), selection);

      await invoke('workbench.action.toggleMaximizeEditorGroup');
      expect(field('editor-2'), findsNothing);
      await _firstKey(tester);
      expectFirst();
      expect(field('editor-2'), findsOneWidget);

      await _choose(tester, _lastTitle);
      await invoke('workbench.actions.view.problems');
      await invoke('workbench.action.focusPanel');
      final panel = FocusManager.instance.primaryFocus;
      await invoke('workbench.action.toggleEditorVisibility');
      expect(lastEditor, findsNothing);
      await _firstKey(tester);
      expect(lastEditor, findsOneWidget);
      expect(FocusManager.instance.primaryFocus, same(panel));
      await expectFirstSelected();
      await _firstKey(tester);
      expectFirst();

      await invoke('workbench.action.positionPanelTop');
      for (final alignment in ['Left', 'Right', 'Justify']) {
        await invoke('workbench.action.alignPanel$alignment');
        await _choose(tester, _lastTitle);
        await invoke('workbench.action.focusPanel');
        final retained = FocusManager.instance.primaryFocus;
        await invoke('workbench.action.toggleEditorVisibility');
        await _firstKey(tester);
        expect(lastEditor, findsNothing);
        expect(FocusManager.instance.primaryFocus, same(retained));
        await expectFirstSelected();
        await invoke('workbench.action.toggleEditorVisibility');
        expect(lastEditor, findsOneWidget);
      }

      expect(top.readAsBytesSync(), orderedEquals(expectedTop));
      expect(bottom.readAsBytesSync(), orderedEquals(expectedBottom));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'P05.439 endpoint commands return to a detached auxiliary editor',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const windowManagerChannel = MethodChannel('window_manager');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        windowManagerChannel,
        (call) async => switch (call.method) {
          'isAlwaysOnTop' => false,
          'isFocused' => true,
          _ => null,
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          windowManagerChannel,
          null,
        ),
      );
      const text = 'auxiliary group\r\n😀beta\r\nlast';
      final payload = AuxiliaryWindowPayload.forDocument(
        documentId: 719,
        name: 'edge-focus-auxiliary.txt',
        text: text,
        dirty: false,
      );
      await tester.pumpWidget(
        MaterialApp(home: AuxiliaryEditorApp(payload: payload)),
      );
      await tester.pumpAndSettle();
      final editor = find.byType(RustTextInputField);
      final status = find.byKey(const ValueKey('auxiliary-status-bar-focus'));
      final focus = tester.widget<RustTextInputField>(editor).focusNode!;
      focus.requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      final selection = tester
          .state<RustTextInputFieldState>(editor)
          .editingValue
          .selection;

      await _choose(tester, '将焦点移到状态栏');
      expect(tester.widget<Focus>(status).focusNode!.hasPrimaryFocus, isTrue);
      await _choose(tester, _lastTitle);
      expect(focus.hasPrimaryFocus, isTrue);
      expect(
        tester.state<RustTextInputFieldState>(editor).editingValue.selection,
        selection,
      );

      await tester.tap(
        find.byKey(const ValueKey('auxiliary-compact-mode-button')),
      );
      await tester.pumpAndSettle();
      expect(status, findsNothing);
      focus.requestFocus();
      await tester.pumpAndSettle();
      await _firstKey(tester);
      expect(focus.hasPrimaryFocus, isTrue);
      final document = tester
          .widget<RustTextInputField>(editor)
          .inputWindow
          .document;
      expect(document.resync().content, text);
      expect(document.isDirty, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
