import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'web link command, modifier click and hover preserve the source editor',
    (tester) async {
      const web = 'HTTPS://example.invalid/a%20b?q=%E9%9B%AA#part';
      const missingHost = 'http:///missing-host';
      const invalidEscape = 'http://example.invalid/%zz';
      const barePath = '/tmp/plain.txt:3:5';
      const deferred = '当前版本尚未支持打开外部链接';
      const invalid = '无法打开格式无效的链接';
      final profile = Directory.systemTemp.createTempSync('alula-web-link');
      final original = utf8.encode(
        '\uFEFF🦊 $barePath\r\n「$web」，\r\n$missingHost\r\n$invalidEscape\r\n',
      );
      final source = File('${profile.path}/source.txt')
        ..writeAsBytesSync(original);
      final session = SessionStore(path: '${profile.path}/session.json')
        ..save({
          'v': 1,
          'workspace': profile.path,
          'focused': 'editor',
          'groups': [
            {
              'region': 'editor',
              'active': 3,
              'docs': [
                {'id': 3, 'path': source.path},
              ],
            },
          ],
        });
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(() => profile.delete(recursive: true));
      });
      await tester.pumpWidget(
        MaterialApp(
          home: WorkbenchPage(
            autoFolder: profile.path,
            layoutStore: LayoutStore(path: '${profile.path}/layout.json'),
            sessionStore: session,
            keybindingsStore: KeybindingsStore(
              path: '${profile.path}/keys.json',
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 650));

      final editor = find.byType(RustTextInputField);
      final input = find.descendant(
        of: editor,
        matching: find.byType(EditableText),
      );
      final state = tester.state<EditableTextState>(input);
      final controller = state.widget.controller;
      final version =
          tester.widget<RustTextInputField>(editor).inputWindow.version;
      int offsetIn(String token) => controller.text.indexOf(token) + 9;
      Offset pointAt(int offset) => state.renderEditable.localToGlobal(
            state.renderEditable
                .getLocalRectForCaret(TextPosition(offset: offset))
                .center,
          );
      Future<void> openFromPalette(int offset) async {
        controller.selection = TextSelection.collapsed(offset: offset);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.f1);
        await tester.pumpAndSettle();
        final palette = find.byKey(const ValueKey('quick-input'));
        await tester.enterText(
          find.descendant(of: palette, matching: find.byType(TextField)),
          '打开链接',
        );
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(palette, findsNothing);
        expect(controller.selection.extentOffset, offset);
        expect(state.widget.focusNode.hasPrimaryFocus, isTrue);
      }

      await openFromPalette(offsetIn(barePath));
      expect(find.text(deferred), findsNothing);
      await openFromPalette(offsetIn(web));
      expect(find.text(deferred), findsOneWidget);
      await openFromPalette(offsetIn(missingHost));
      expect(find.text(invalid), findsOneWidget);

      final modifier = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      final barePathPoint = pointAt(offsetIn(barePath));
      final webPoint = pointAt(offsetIn(web));
      final action = find.byKey(const ValueKey('editor-file-link-hint-action'));
      await mouse.addPointer(location: barePathPoint);
      try {
        await tester.pump(const Duration(milliseconds: 320));
        expect(action, findsNothing);
        await mouse.moveTo(webPoint);
        await mouse.down(webPoint);
        await mouse.up();
        await tester.pumpAndSettle();
        expect(find.text(invalid), findsOneWidget);

        await tester.sendKeyDownEvent(modifier);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        try {
          await mouse.down(webPoint);
          await mouse.up();
          await tester.pumpAndSettle();
        } finally {
          await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
          await tester.sendKeyUpEvent(modifier);
        }
        expect(find.text(deferred), findsOneWidget);
        expect(editor, findsOneWidget);
        expect(state.widget.focusNode.hasPrimaryFocus, isTrue);

        await mouse.moveTo(pointAt(offsetIn(invalidEscape)));
        await tester.pump(const Duration(milliseconds: 320));
        expect(action, findsOneWidget);
        final actionPoint = tester.getCenter(action);
        await mouse.moveTo(actionPoint);
        await tester.pump();
        await mouse.down(actionPoint);
        await mouse.up();
        await tester.pumpAndSettle();
        expect(find.text(invalid), findsOneWidget);
        expect(action, findsNothing);
      } finally {
        await mouse.removePointer();
      }
      final window = tester.widget<RustTextInputField>(editor).inputWindow;
      expect(window.version, version);
      expect(state.widget.focusNode.hasPrimaryFocus, isTrue);
      expect(source.readAsBytesSync(), original);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS,
    }),
  );
}
