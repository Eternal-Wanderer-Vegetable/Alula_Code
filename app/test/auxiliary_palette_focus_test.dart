import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/auxiliary_window.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'P05.422 auxiliary palette focus commands keep their native owner',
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
      documentId: 616,
      name: 'focus-palette.txt',
      text: text,
      dirty: false,
    );
    await tester
        .pumpWidget(MaterialApp(home: AuxiliaryEditorApp(payload: payload)));
    await tester.pumpAndSettle();

    final editor = find.byType(RustTextInputField);
    final status = find.byKey(const ValueKey('auxiliary-status-bar-focus'));
    final compact = find.byKey(const ValueKey('auxiliary-compact-mode-button'));
    final palette = find.byKey(const ValueKey('quick-input'));
    final input =
        find.descendant(of: palette, matching: find.byType(TextField));

    FocusNode editorFocus() =>
        tester.widget<RustTextInputField>(editor).focusNode!;
    FocusNode statusFocus() => tester.widget<Focus>(status).focusNode!;

    Future<void> openPalette() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      expect(palette, findsOneWidget);
    }

    Future<void> choose(String title) async {
      await openPalette();
      await tester.enterText(input, title);
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('qi-查看: $title')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(palette, findsNothing);
    }

    editorFocus().requestFocus();
    await tester.pumpAndSettle();
    await choose('将焦点移到状态栏');
    expect(statusFocus().hasPrimaryFocus, isTrue);
    await choose('将焦点移到下一区域');
    expect(editorFocus().hasPrimaryFocus, isTrue);
    await choose('将焦点移到上一区域');
    expect(statusFocus().hasPrimaryFocus, isTrue);
    await choose('将焦点移到上一区域');
    expect(editorFocus().hasPrimaryFocus, isTrue);
    await choose('将焦点移到下一区域');
    expect(statusFocus().hasPrimaryFocus, isTrue);

    for (final reverse in [false, true]) {
      await choose('将焦点移到状态栏');
      expect(statusFocus().hasPrimaryFocus, isTrue);
      await openPalette();
      await tester.enterText(input, '将焦点');
      await tester.pumpAndSettle();
      if (reverse) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f6);
      if (reverse) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(palette, findsNothing);
      expect(editorFocus().hasPrimaryFocus, isTrue);
    }

    await tester.tap(compact);
    await tester.pumpAndSettle();
    expect(status, findsNothing);
    editorFocus().requestFocus();
    await tester.pumpAndSettle();
    for (final title in ['将焦点移到状态栏', '将焦点移到下一区域', '将焦点移到上一区域']) {
      await choose(title);
      expect(status, findsNothing);
      expect(editorFocus().hasPrimaryFocus, isTrue);
    }

    await tester.tap(compact);
    await tester.pumpAndSettle();
    editorFocus().requestFocus();
    await tester.pumpAndSettle();
    await choose('将焦点移到状态栏');
    expect(statusFocus().hasPrimaryFocus, isTrue);

    final document =
        tester.widget<RustTextInputField>(editor).inputWindow.document;
    expect(document.resync().content, text);
    expect(document.isDirty, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
