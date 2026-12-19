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

const _left = 'workbench.action.focusLeftGroup';
const _right = 'workbench.action.focusRightGroup';
const _above = 'workbench.action.focusAboveGroup';
const _below = 'workbench.action.focusBelowGroup';
const _titles = {
  _left: '将焦点移到左侧编辑器组',
  _right: '将焦点移到右侧编辑器组',
  _above: '将焦点移到上方编辑器组',
  _below: '将焦点移到下方编辑器组',
};
const _arrows = {
  _left: LogicalKeyboardKey.arrowLeft,
  _right: LogicalKeyboardKey.arrowRight,
  _above: LogicalKeyboardKey.arrowUp,
  _below: LogicalKeyboardKey.arrowDown,
};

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

Future<void> _chord(
  WidgetTester tester,
  LogicalKeyboardKey arrow,
  bool macOS,
) async {
  final modifier = macOS
      ? LogicalKeyboardKey.metaLeft
      : LogicalKeyboardKey.controlLeft;
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
  await tester.sendKeyUpEvent(modifier);
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(arrow);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}

void main() {
  final asymmetricCase = ValueVariant<String>({
    'recent neighbour',
    'no shared edge',
    'background close',
    'close active group',
  });
  testWidgets(
    'asymmetric editor groups respect shared edges and activation order',
    variant: asymmetricCase,
    (tester) async {
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final temp = Directory.systemTemp.createTempSync('alula-group-edge-');
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        temp.deleteSync(recursive: true);
      });
      final base = temp.path.replaceAll(r'\', '/');
      final layout = LayoutStore(path: '$base/layout.json');
      final root = defaultLayout();
      root.splitLeaf('editor', 'editor-2', Axis.horizontal);
      root.splitLeaf('editor-2', 'editor-3', Axis.vertical);
      final right = root.parentSplitOf('editor-2')!;
      right.children[0].weight = .22;
      right.children[1].weight = .78;
      layout.save(root);

      final files = [
        for (var i = 0; i < 5; i++)
          File('$base/group-$i.txt')..writeAsStringSync('X group $i 🐙\n'),
      ];
      final session = SessionStore(path: '$base/session.json');
      const left = 'editor';
      const top = 'editor-2';
      const bottom = 'editor-3';
      session.save({
        'v': 1,
        'focused': left,
        'groups': [
          for (final (region, indexes) in [
            (left, [0, 1]),
            (top, [2]),
            (
              bottom,
              [3, if (asymmetricCase.currentValue == 'background close') 4],
            ),
          ])
            {
              'region': region,
              'active': 20 + indexes.last,
              'docs': [
                for (final i in indexes) {'id': 20 + i, 'path': files[i].path},
              ],
            },
        ],
      });
      late CommandService commands;
      await tester.pumpWidget(
        MaterialApp(
          home: WorkbenchPage(
            layoutStore: layout,
            sessionStore: session,
            keybindingsStore: KeybindingsStore(path: '$base/keybindings.json'),
            onCommandServiceReady: (service) => commands = service,
          ),
        ),
      );
      await tester.pumpAndSettle();

      Finder body(String region) => find.descendant(
        of: find.byKey(ValueKey('wb-region-$region')),
        matching: find.byType(RustTextInputField),
      );
      RustTextInputField view(String region) =>
          tester.widget<RustTextInputField>(body(region));
      Future<void> focus(String region) async {
        await tester.tapAt(
          tester.getTopLeft(body(region)) + const Offset(70, 15),
        );
        await tester.pumpAndSettle();
        expect(view(region).focusNode!.hasPrimaryFocus, isTrue);
      }

      Future<void> execute(String id) async {
        final outcome = commands.execute(id);
        await tester.pumpAndSettle();
        expect(await outcome, CommandExecutionStatus.executed);
        await tester.pumpAndSettle();
      }

      expect(
        tester.getSize(body(top)).height,
        lessThan(tester.getSize(body(bottom)).height),
      );
      if (asymmetricCase.currentValue == 'no shared edge') {
        await focus(left);
        final moving = view(left).inputWindow.document.id;
        await execute('workbench.action.moveEditorToAboveGroup');
        expect(view(top).inputWindow.document.id, 22);
        expect(view('editor-4').inputWindow.document.id, moving);
        expect(view('editor-4').focusNode!.hasPrimaryFocus, isTrue);
        return;
      }
      await focus(bottom);
      await focus(top);
      if (asymmetricCase.currentValue == 'recent neighbour') {
        await focus(left);
        final moving = view(left).inputWindow.document.id;
        await execute(_right);
        expect(view(top).focusNode!.hasPrimaryFocus, isTrue);
        await execute(_left);
        await execute('workbench.action.moveEditorToRightGroup');
        expect(view(top).inputWindow.document.id, moving);
        expect(view(top).focusNode!.hasPrimaryFocus, isTrue);
        return;
      }
      if (asymmetricCase.currentValue == 'background close') {
        await focus(left);
        await tester.tap(find.byKey(const ValueKey('close-tab-editor-3-24')));
        await tester.pumpAndSettle();
        expect(view(bottom).inputWindow.document.id, 23);
        expect(view(left).focusNode!.hasPrimaryFocus, isTrue);
        await execute(_right);
        expect(view(top).focusNode!.hasPrimaryFocus, isTrue);
        return;
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      final palette = find.byKey(const ValueKey('quick-input'));
      await tester.enterText(
        find.descendant(of: palette, matching: find.byType(TextField)),
        '关闭所有编辑器（保留固定项）',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('qi-编辑器: 关闭所有编辑器（保留固定项）')),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(palette, findsNothing);
      expect(body(top), findsNothing);
      expect(view(bottom).focusNode!.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pumpAndSettle();
      expect(
        view(bottom).inputWindow.document.readRange(0, maxLenUtf16: 100).text,
        ' group 3 🐙\n',
      );
      expect(files[3].readAsStringSync(), 'X group 3 🐙\n');
    },
  );

  testWidgets(
    'P05.438 directional editor group focus follows shared edges and group recency',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final temp = Directory.systemTemp.createTempSync(
        'alula-directional-group-focus-',
      );
      addTearDown(() => temp.deleteSync(recursive: true));
      final path = temp.path;
      final samples = [
        for (var i = 0; i < 3; i++)
          File('$path/document-$i.txt')
            ..writeAsStringSync('\uFEFFgroup $i 中文 🐙\r\nnext line\r\n'),
      ];
      final bytes = samples.map((file) => file.readAsBytesSync()).toList();
      final layout = LayoutStore(path: '$path/layout.json');
      final root = defaultLayout();
      expect(root.splitLeaf('editor', 'editor-2', Axis.horizontal), isNotNull);
      expect(root.splitLeaf('editor-2', 'editor-3', Axis.vertical), isNotNull);
      expect(
        root.splitLeaf('editor-2', 'editor-4', Axis.horizontal),
        isNotNull,
      );
      layout.save(root);
      const regions = ['editor', 'editor-2', 'editor-3', 'editor-4'];
      final session = SessionStore(path: '$path/session.json');
      expect(
        session.save({
          'v': 1,
          'focused': regions.first,
          'groups': [
            for (var i = 0; i < regions.length; i++)
              {
                'region': regions[i],
                'active': i < samples.length ? 20 + i : null,
                'docs': [
                  if (i < samples.length)
                    {'id': 20 + i, 'path': samples[i].path},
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
      final macOS = defaultTargetPlatform == TargetPlatform.macOS;
      expect(commands.byId(_left)?.id, _left);
      expect(
        _arrows.keys.every((id) => commands.byId(id)?.shortcut != null),
        isTrue,
      );

      Finder body(int index) => find.descendant(
        of: find.byKey(ValueKey('wb-region-${regions[index]}')),
        matching: find.byType(RustTextInputField),
      );
      FocusNode editorFocus(int index) =>
          tester.widget<RustTextInputField>(body(index)).focusNode!;
      Future<void> pointerFocus(int index) async {
        final text = find.descendant(
          of: body(index),
          matching: find.byType(EditableText),
        );
        await tester.tapAt(
          tester.getTopLeft(text) + const Offset(18, 14),
        );
        await tester.pumpAndSettle();
        expect(editorFocus(index).hasPrimaryFocus, isTrue);
      }

      Future<void> invoke(String id) async {
        final result = commands.execute(id);
        await tester.pumpAndSettle();
        expect(await result, CommandExecutionStatus.executed, reason: id);
      }

      Future<void> key(String id) => _chord(tester, _arrows[id]!, macOS);
      TextSelection selection(int index) => tester
          .state<RustTextInputFieldState>(body(index))
          .editingValue
          .selection;

      await pointerFocus(2);
      final bottomSelection = selection(2);
      await key(_left);
      expect(editorFocus(0).hasPrimaryFocus, isTrue);
      await key(_right);
      expect(editorFocus(2).hasPrimaryFocus, isTrue);
      expect(selection(2), bottomSelection);
      await pointerFocus(1);
      final topSelection = selection(1);
      await _choose(tester, _titles[_left]!);
      expect(editorFocus(0).hasPrimaryFocus, isTrue);
      await _choose(tester, _titles[_right]!);
      expect(editorFocus(1).hasPrimaryFocus, isTrue);
      expect(selection(1), topSelection);

      await key(_below);
      expect(editorFocus(2).hasPrimaryFocus, isTrue);
      await key(_below);
      expect(editorFocus(2).hasPrimaryFocus, isTrue);
      await _choose(tester, _titles[_above]!);
      expect(editorFocus(1).hasPrimaryFocus, isTrue);
      await key(_above);
      expect(editorFocus(1).hasPrimaryFocus, isTrue);

      await key(_right);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'empty editor group editor-4',
      );
      await key(_left);
      expect(editorFocus(1).hasPrimaryFocus, isTrue);
      await key(_left);
      expect(editorFocus(0).hasPrimaryFocus, isTrue);
      await invoke('workbench.action.focusSideBar');
      final sidebar = FocusManager.instance.primaryFocus;
      await key(_left);
      expect(FocusManager.instance.primaryFocus, same(sidebar));
      await key(_right);
      expect(editorFocus(1).hasPrimaryFocus, isTrue);
      await key(_left);
      expect(editorFocus(0).hasPrimaryFocus, isTrue);

      await invoke('workbench.action.activityBarLocation.hide');
      await invoke('workbench.action.toggleSidebarVisibility');
      await pointerFocus(2);
      await key(_right);
      expect(editorFocus(0).hasPrimaryFocus, isTrue);
      await key(_left);
      expect(editorFocus(2).hasPrimaryFocus, isTrue);
      await key(_right);
      expect(editorFocus(0).hasPrimaryFocus, isTrue);
      await key(_above);
      expect(editorFocus(0).hasPrimaryFocus, isTrue);
      await invoke('workbench.action.toggleSidebarVisibility');
      await invoke('workbench.action.activityBarLocation.default');

      await invoke('workbench.action.toggleMaximizeEditorGroup');
      expect(body(1), findsNothing);
      await _choose(tester, _titles[_right]!);
      expect(editorFocus(0).hasPrimaryFocus, isTrue);
      expect(body(1), findsNothing);
      await invoke('workbench.action.toggleMaximizeEditorGroup');
      await invoke('workbench.actions.view.problems');
      await invoke('workbench.action.focusPanel');
      final panel = FocusManager.instance.primaryFocus;
      await invoke('workbench.action.toggleEditorVisibility');
      expect(body(1), findsNothing);
      await _choose(tester, _titles[_right]!);
      expect(FocusManager.instance.primaryFocus, same(panel));
      expect(body(1), findsNothing);
      await invoke('workbench.action.toggleEditorVisibility');

      for (var i = 0; i < samples.length; i++) {
        expect(samples[i].readAsBytesSync(), orderedEquals(bytes[i]));
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
    }),
  );

  testWidgets(
    'P05.438 auxiliary palette keeps directional focus in its own editor',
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
        documentId: 718,
        name: 'directional-focus.txt',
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
      await _choose(tester, _titles[_right]!);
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
      await _choose(tester, _titles[_below]!);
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
