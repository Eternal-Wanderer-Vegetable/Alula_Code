import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/auxiliary_window.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('P05.421 auxiliary focus cycles only between its visible parts',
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

    const text = 'alpha\r\n😀beta\r\nlast';
    final payload = AuxiliaryWindowPayload.forDocument(
      documentId: 615,
      name: 'focus.txt',
      text: text,
      dirty: false,
    );
    await tester
        .pumpWidget(MaterialApp(home: AuxiliaryEditorApp(payload: payload)));
    await tester.pumpAndSettle();

    final aux = find.byType(RustTextInputField);
    final field = find.byKey(const ValueKey('rust-bounded-text-input'));
    final status = find.byKey(const ValueKey('auxiliary-status-bar-focus'));
    final position = find.byKey(const ValueKey('auxiliary-status-position'));
    final compact = find.byKey(const ValueKey('auxiliary-compact-mode-button'));

    FocusNode editorFocus() =>
        tester.widget<RustTextInputField>(aux).focusNode!;
    FocusNode statusFocus() => tester.widget<Focus>(status).focusNode!;

    Future<void> step({required bool reverse}) async {
      if (reverse) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f6);
      if (reverse) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
    }

    expect(status, findsOneWidget);
    expect(position, findsOneWidget);
    expect(tester.getSize(status).height, 22.0);
    editorFocus().requestFocus();
    await tester.pumpAndSettle();
    final controller = tester.widget<TextField>(field).controller!;
    tester.testTextInput.updateEditingValue(controller.value.copyWith(
      selection: const TextSelection.collapsed(offset: 9),
    ));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(position).data, '行 2，列 3');

    for (final reverse in [false, true]) {
      expect(editorFocus().hasPrimaryFocus, isTrue);
      await step(reverse: reverse);
      expect(statusFocus().hasPrimaryFocus, isTrue);
      await step(reverse: reverse);
      expect(editorFocus().hasPrimaryFocus, isTrue);
      expect(controller.selection.extentOffset, 9);
    }

    await step(reverse: false);
    expect(statusFocus().hasPrimaryFocus, isTrue);
    await tester.tap(compact);
    await tester.pumpAndSettle();
    expect(status, findsNothing);
    await step(reverse: false);
    expect(editorFocus().hasPrimaryFocus, isTrue);
    await step(reverse: true);
    expect(editorFocus().hasPrimaryFocus, isTrue);

    await tester.tap(compact);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(position).data, '行 2，列 3');
    editorFocus().requestFocus();
    await tester.pumpAndSettle();
    await step(reverse: true);
    expect(statusFocus().hasPrimaryFocus, isTrue);

    final input = tester.widget<RustTextInputField>(aux).inputWindow;
    expect(input.document.resync().content, text);
    expect(input.document.isDirty, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
