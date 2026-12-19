import 'dart:ui' show PointerDeviceKind, SemanticsRole, Tristate;

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/auxiliary_window.dart';
import 'package:alula_app/workbench/window_chrome_configuration.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'compact mode reduces auxiliary chrome and restores it without changing the document',
    (tester) async {
      const windowManagerChannel = MethodChannel('window_manager');
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        windowManagerChannel,
        (call) async {
          calls.add(call);
          switch (call.method) {
            case 'isAlwaysOnTop':
            case 'isFocused':
            case 'isFullScreen':
              return false;
            case 'setPreventClose':
              return null;
            default:
              return null;
          }
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(windowManagerChannel, null);
      });

      const body = 'alpha\r\nsecond 😀 line\n';
      final payload = AuxiliaryWindowPayload.forDocument(
        documentId: 100,
        name: 'notes.txt',
        mainWindowId: 'main',
        text: body,
        dirty: false,
      );
      final originalPayload = payload.toArguments();
      await tester.pumpWidget(
        MaterialApp(
          home: AuxiliaryEditorApp(
            payload: payload,
            windowChrome:
                WindowChromeConfiguration.forPlatform(TargetPlatform.linux),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final inputFinder = find.byType(RustTextInputField);
      expect(inputFinder, findsOneWidget);
      final inputState = tester.state<RustTextInputFieldState>(inputFinder);
      final inputWindow = inputState.widget.inputWindow;
      final doc = inputWindow.document;
      final tab = find.byKey(const ValueKey('auxiliary-editor-active-tab'));
      final strip = find.byKey(const ValueKey('auxiliary-editor-tab-strip'));
      final closeAction =
          find.byKey(const ValueKey('auxiliary-editor-tab-close'));
      final dirtyGlyph = find.descendant(
        of: closeAction,
        matching: find.byIcon(Icons.circle),
      );
      final cleanTab = tester.getSemantics(tab).getSemanticsData();
      expect(cleanTab.role, SemanticsRole.tab);
      expect(cleanTab.flagsCollection.isSelected, Tristate.isTrue);
      expect(cleanTab.label, 'notes.txt');
      expect(tester.getSize(strip).height, 32);
      expect(tester.getSize(tab).height, 31);
      expect(find.text('notes.txt'), findsOneWidget);
      expect(tester.getSize(closeAction), const Size(20, 20));
      expect(dirtyGlyph, findsNothing);
      final cleanTabRect = tester.getRect(tab);
      final cleanCloseRect = tester.getRect(closeAction);
      inputState.widget.focusNode!.unfocus();
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(inputState.widget.focusNode!.hasFocus, isTrue);

      const editedBody = 'alpha\r\nsecond 😀 line\ninput';
      final cleanVersion = doc.version;
      Future<void> typeBody(String text) async {
        tester.testTextInput.updateEditingValue(TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ));
        await tester.pumpAndSettle();
        expect(doc.resync().content, text);
        expect(inputWindow.text, text);
      }

      await typeBody(editedBody);
      expect(doc.version, cleanVersion + 1);
      expect(doc.isDirty, isTrue);
      expect(find.text('notes.txt'), findsOneWidget);
      expect(dirtyGlyph, findsOneWidget);
      expect(tester.getRect(tab), cleanTabRect);
      expect(tester.getRect(closeAction), cleanCloseRect);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(closeAction));
      await tester.pump();
      expect(dirtyGlyph, findsNothing);
      expect(
        find.descendant(of: closeAction, matching: find.byIcon(Icons.close)),
        findsOneWidget,
      );
      await mouse.removePointer();
      await tester.pump();
      expect(dirtyGlyph, findsOneWidget);

      await typeBody(body);
      expect(doc.isDirty, isFalse);
      expect(dirtyGlyph, findsNothing);
      expect(find.text('notes.txt'), findsOneWidget);

      await typeBody(editedBody);
      final tabSemantics = tester.getSemantics(tab).getSemanticsData();
      expect(tabSemantics.label, 'notes.txt，未保存');
      inputState.setSelection(
        const TextSelection(baseOffset: 1, extentOffset: 5),
      );
      await tester.pump();

      final originalSelection = inputState.editingValue.selection;
      final originalVersion = doc.version;
      final originalTitleSize =
          tester.getSize(find.byKey(const ValueKey('auxiliary-title-row')));
      final originalEditorRect = tester.getRect(inputFinder);
      final callsBeforeToggle = calls.length;

      final compactSemantics =
          find.byKey(const ValueKey('auxiliary-compact-mode-semantics'));
      final compactButton =
          find.byKey(const ValueKey('auxiliary-compact-mode-button'));
      expect(
        tester.widget<IconButton>(compactButton).tooltip,
        '启用紧凑模式',
      );
      final expandedSemantics =
          tester.getSemantics(compactSemantics).getSemanticsData();
      expect(expandedSemantics.label, '紧凑模式');
      expect(expandedSemantics.flagsCollection.isButton, isTrue);
      expect(
        expandedSemantics.flagsCollection.isToggled,
        Tristate.isFalse,
      );
      await tester.tap(compactButton);
      await tester.pumpAndSettle();

      final compactTitleSize =
          tester.getSize(find.byKey(const ValueKey('auxiliary-title-row')));
      final compactEditorRect = tester.getRect(inputFinder);
      expect(originalTitleSize.height, 35);
      expect(compactTitleSize.height, 30);
      expect(originalEditorRect.top - compactEditorRect.top,
          originalTitleSize.height - compactTitleSize.height + 32);
      expect(strip, findsNothing);
      expect(tab, findsNothing);
      expect(originalEditorRect.left - compactEditorRect.left, 8);
      expect(find.text('notes.txt'), findsNothing);
      expect(closeAction, findsNothing);
      expect(tester.widget<IconButton>(compactButton).tooltip, '退出紧凑模式');
      expect(
        tester
            .getSemantics(compactSemantics)
            .getSemanticsData()
            .flagsCollection
            .isToggled,
        Tristate.isTrue,
      );
      expect(
        find.byKey(const ValueKey('auxiliary-always-on-top-button')),
        findsOneWidget,
      );
      expect(
          find.byKey(const ValueKey('auxiliary-close-button')), findsOneWidget);
      final captionArea = tester.getRect(find.byMaterialTooltip('最小化'));
      final maximizeArea = tester.getRect(find.byMaterialTooltip('最大化'));
      final closeArea = tester.getRect(find.byMaterialTooltip('移回主窗口并关闭'));
      expect(captionArea.size, const Size(32, 30));
      expect(captionArea.right, maximizeArea.left);
      expect(maximizeArea.right, closeArea.left);

      await tester.tap(compactButton);
      await tester.pumpAndSettle();

      expect(
        tester.getSize(find.byKey(const ValueKey('auxiliary-title-row'))),
        originalTitleSize,
      );
      expect(tester.getRect(inputFinder), originalEditorRect);
      expect(find.text('notes.txt'), findsOneWidget);
      expect(dirtyGlyph, findsOneWidget);
      expect(tester.getRect(tab), cleanTabRect);
      expect(tester.getRect(closeAction), cleanCloseRect);
      expect(tester.getSize(strip).height, 32);
      expect(tester.getSize(tab).height, 31);
      expect(tester.getSemantics(tab).getSemanticsData().label,
          tabSemantics.label);
      expect(tester.widget<IconButton>(compactButton).tooltip, '启用紧凑模式');
      expect(doc.resync().content, editedBody);
      expect(inputWindow.text, editedBody);
      expect(doc.version, originalVersion);
      expect(doc.isDirty, isTrue);
      expect(inputState.editingValue.selection, originalSelection);
      expect(payload.toArguments(), originalPayload);
      expect(calls, hasLength(callsBeforeToggle));
      expect(calls.where((call) => call.method == 'setAlwaysOnTop'), isEmpty);

      final titleRect =
          tester.getRect(find.byKey(const ValueKey('auxiliary-title-row')));
      await tester.dragFrom(
        Offset(titleRect.left + 2, titleRect.center.dy),
        const Offset(-35, 0),
      );
      await tester.pump(kDoubleTapTimeout);
      final resize = calls.lastWhere((call) => call.method == 'startResizing');
      expect(resize.arguments, containsPair('resizeEdge', 'left'));
    },
  );

  testWidgets(
    'auxiliary command palette exposes its compact toggle and restores editor focus',
    (tester) async {
      const windowChannel = MethodChannel('window_manager');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(windowChannel, (call) async {
        if (call.method == 'isFocused') return true;
        if (call.method == 'isAlwaysOnTop') return false;
        return null;
      });
      addTearDown(
          () => messenger.setMockMethodCallHandler(windowChannel, null));

      const text = 'seed 😀\r\nab\r\n';
      final payload = AuxiliaryWindowPayload.forDocument(
        documentId: 902182,
        name: 'compact-command.txt',
        text: text,
        dirty: true,
      );
      await tester.pumpWidget(AuxiliaryEditorApp(payload: payload));
      await tester.pumpAndSettle();

      final field = tester.state<RustTextInputFieldState>(
        find.byType(RustTextInputField),
      );
      final focus = field.widget.focusNode!;
      focus.requestFocus();
      const selection = TextSelection(baseOffset: 11, extentOffset: 7);
      field.setSelection(selection);
      await tester.pumpAndSettle();
      final document = field.widget.inputWindow.document;
      final version = document.version;
      final title = find.byKey(const ValueKey('auxiliary-title-row'));
      final toggle = find.text('查看: 切换窗口紧凑模式');

      Future<void> openWithF1() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.f1);
        await tester.pumpAndSettle();
        expect(toggle, findsOneWidget);
        expect(find.text('查看: 启用紧凑模式'), findsNothing);
        expect(find.text('查看: 退出紧凑模式'), findsNothing);
        expect(focus.hasFocus, isFalse);
      }

      await openWithF1();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(toggle, findsNothing);
      expect(focus.hasFocus, isTrue);
      expect(tester.getSize(title).height, 35);

      await openWithF1();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(toggle, findsNothing);
      expect(tester.getSize(title).height, 30);
      expect(focus.hasFocus, isTrue);

      final modifier = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
      expect(toggle, findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(tester.getSize(title).height, 35);
      expect(focus.hasFocus, isTrue);
      expect(field.editingValue.selection, selection);
      expect(document.resync().content, text);
      expect(document.isDirty, isTrue);
      expect(document.version, version);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.windows,
      TargetPlatform.macOS,
    }),
  );
}
