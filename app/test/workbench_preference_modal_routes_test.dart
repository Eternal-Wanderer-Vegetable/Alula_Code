import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/modal_editor.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  const modeCommand = '选择模态编辑器模式';
  const settingsCommand = '打开设置 (JSON)';
  const keysCommand = '打开键盘快捷方式 (JSON)';
  final modal = find.byKey(const ValueKey('modal-editor-dialog'));
  final confirmation = find.byKey(const ValueKey('editor-close-dirty-dialog'));
  final palette = find.byKey(const ValueKey('quick-input'));

  late Directory workingDirectory;
  late Directory workspace;
  late File settings;
  late File keybindings;
  late SessionStore sessionStore;

  Future<void> mount(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: WorkbenchPage(
          autoFolder: workspace.path,
          layoutStore: LayoutStore(
            path: p.join(workingDirectory.path, 'layout.json'),
          ),
          sessionStore: sessionStore,
          keybindingsStore: KeybindingsStore(path: keybindings.path),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
  }

  Future<void> prepare(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    workingDirectory = Directory.systemTemp.createTempSync('alula-pref-modal');
    workspace = Directory(p.join(workingDirectory.path, 'workspace'))
      ..createSync();
    File(p.join(workspace.path, 'ordinary.txt')).writeAsStringSync('ordinary');
    sessionStore = SessionStore(
      path: p.join(workingDirectory.path, 'session.json'),
    );
    final preferences = p.join(workingDirectory.path, 'preferences');
    settings = File(p.join(preferences, 'settings.json'));
    // The provider's path can be overridden and need not use a magic basename.
    keybindings = File(p.join(preferences, 'user-keys.json'));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(
        () async => workingDirectory.delete(recursive: true),
      );
    });
    await mount(tester);
  }

  Future<void> runCommand(WidgetTester tester, String title) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(of: palette, matching: find.byType(TextField)),
      title,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('qi-首选项: $title')));
    await tester.pumpAndSettle();
  }

  Future<void> chooseMode(WidgetTester tester, ModalEditorUseMode mode) async {
    await runCommand(tester, modeCommand);
    await tester.tap(find.byKey(ValueKey('qi-${mode.value}')));
    await tester.pumpAndSettle();
  }

  Finder editor({bool inModal = false}) {
    final fields = find.byType(RustTextInputField);
    return inModal ? find.descendant(of: modal, matching: fields) : fields;
  }

  Finder input(Finder field) =>
      find.descendant(of: field, matching: find.byType(EditableText));

  for (final mode in ModalEditorUseMode.values) {
    for (final isKeys in [false, true]) {
      final title = isKeys ? keysCommand : settingsCommand;
      final seed = isKeys ? '[]\n' : '{}\n';
      final draft = isKeys ? '[{"note":"保留🔧"}]\n' : '{"note":"保留🔧"}\n';
      final emojiOffset = draft.indexOf('🔧');
      final selection =
          TextSelection(baseOffset: emojiOffset, extentOffset: emojiOffset + 2);
      testWidgets('$title in ${mode.value} mode', (tester) async {
        await prepare(tester);
        await chooseMode(tester, mode);
        final file = isKeys ? keybindings : settings;
        expect(file.existsSync(), isFalse);

        await tester.tap(input(editor()));
        await tester.pumpAndSettle();
        final previousFocus =
            tester.widget<EditableText>(input(editor())).focusNode;
        expect(previousFocus.hasPrimaryFocus, isTrue);
        await runCommand(tester, title);
        expect(file.readAsBytesSync(), utf8.encode(seed));

        // The keybindings command explicitly targets the main editor group.
        final isModal = !isKeys && mode != ModalEditorUseMode.off;
        expect(modal, isModal ? findsOneWidget : findsNothing);
        var field = editor(inModal: isModal);
        expect(
          tester.widget<EditableText>(input(field)).focusNode.hasFocus,
          isTrue,
        );
        if (!isModal) {
          final document =
              tester.widget<RustTextInputField>(field).inputWindow.document;
          await tester.enterText(input(field), draft);
          await tester.pumpAndSettle();
          await runCommand(tester, title);
          expect(
            tester.widget<RustTextInputField>(editor()).inputWindow.document,
            same(document),
          );
          expect(document.resync().content, draft);
          expect(file.readAsBytesSync(), utf8.encode(seed));
          return;
        }

        final maximize = find.byKey(const ValueKey('modal-editor-maximize'));
        final titleBar = find.byKey(const ValueKey('modal-editor-titlebar'));
        final initialSize = tester.getSize(titleBar);
        await tester.tap(maximize);
        await tester.pumpAndSettle();
        expect(tester.getSize(titleBar).width, greaterThan(initialSize.width));
        await tester.tap(maximize);
        await tester.pumpAndSettle();
        expect(tester.getSize(titleBar), initialSize);

        // Check both traversal directions over more controls than one cycle.
        for (final reverse in [false, true]) {
          final visited = <FocusNode>{};
          if (reverse) {
            await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          }
          for (var step = 0; step < 8; step++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
            final focus = FocusManager.instance.primaryFocus!;
            visited.add(focus);
            final focusContext = focus.context;
            expect(focusContext, isNotNull);
            expect(
              focusContext!.findAncestorWidgetOfExactType<ModalEditorDialog>(),
              isNotNull,
            );
          }
          if (reverse) {
            await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          }
          expect(visited.length, greaterThanOrEqualTo(3));
        }

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(modal, findsNothing);
        expect(previousFocus.hasPrimaryFocus, isTrue);

        await runCommand(tester, title);
        field = editor(inModal: true);
        final view = tester.widget<RustTextInputField>(field).inputWindow;
        await tester.enterText(input(field), draft);
        await tester.pumpAndSettle();
        tester.testTextInput.updateEditingValue(
          TextEditingValue(text: draft, selection: selection),
        );
        await tester.pumpAndSettle();
        expect(view.initialValue.selection, selection);

        await tester.tapAt(const Offset(12, 120));
        await tester.pumpAndSettle();
        expect(confirmation, findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('editor-close-cancel')));
        await tester.pumpAndSettle();
        expect(
          tester.widget<RustTextInputField>(field).inputWindow,
          same(view),
        );
        expect(view.document.resync().content, draft);
        expect(view.initialValue.selection, selection);
        expect(
          tester.widget<EditableText>(input(field)).focusNode.hasFocus,
          isTrue,
        );

        await tester.tap(
          find.byKey(const ValueKey('modal-editor-move-to-tab')),
        );
        await tester.pumpAndSettle();
        expect(modal, findsNothing);
        expect(confirmation, findsNothing);
        field = editor();
        expect(
          tester.widget<RustTextInputField>(field).inputWindow,
          same(view),
        );
        expect(view.initialValue.selection, selection);
        expect(
          tester.widget<EditableText>(input(field)).focusNode.hasPrimaryFocus,
          isTrue,
        );
        expect(view.document.isDirty, isTrue);
        expect(file.readAsBytesSync(), utf8.encode(seed));

        await runCommand(tester, title);
        expect(modal, findsNothing);
        expect(
          tester.widget<RustTextInputField>(editor()).inputWindow,
          same(view),
        );
      });
    }
  }

  testWidgets('mode chooser cancels, persists, and controls ordinary files', (
    tester,
  ) async {
    await prepare(tester);
    await runCommand(tester, modeCommand);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(sessionStore.tryLoad()?['workbench.editor.useModal'], 'some');

    await chooseMode(tester, ModalEditorUseMode.all);
    await tester.pump(const Duration(milliseconds: 600));
    expect(sessionStore.tryLoad()?['workbench.editor.useModal'], 'all');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await mount(tester);

    await tester.tap(
      find.byWidgetPredicate((widget) {
        final key = widget.key;
        return key is ValueKey<String> &&
            key.value.startsWith('explorer-node:') &&
            key.value.endsWith('ordinary.txt');
      }),
    );
    await tester.pumpAndSettle();
    expect(modal, findsOneWidget);
    expect(
      tester
          .widget<RustTextInputField>(editor(inModal: true))
          .inputWindow
          .document
          .resync()
          .content,
      'ordinary',
    );

    await tester.tapAt(const Offset(12, 120));
    await tester.pumpAndSettle();
    expect(modal, findsNothing);
  });
}
