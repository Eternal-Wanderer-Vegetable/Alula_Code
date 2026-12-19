import 'dart:io';

import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/command_history_store.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'P05.420 focus-cycle keys dismiss Quick Input and cancel previews',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-quick-focus-');
    const text = '\uFEFFalpha\r\n😀beta\r\nlast';
    final file = File('${temp.path}/main.txt')..writeAsStringSync(text);
    final originalBytes = file.readAsBytesSync();
    final historyFile = File('${temp.path}/command-history.json');
    final session = SessionStore(path: '${temp.path}/session.json')
      ..save({
        'v': 1,
        'focused': 'editor',
        'workspace': temp.path,
        'groups': [
          {
            'region': 'editor',
            'active': 70,
            'docs': [
              {'id': 70, 'path': file.path}
            ],
          },
        ],
      });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() => temp.delete(recursive: true));
    });
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        layoutStore: LayoutStore(path: '${temp.path}/layout.json'),
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: '${temp.path}/keys.json'),
        commandHistoryStore: CommandHistoryStore(path: historyFile.path),
        onCommandServiceReady: (value) => commands = value,
      ),
    ));
    await tester.pump(const Duration(milliseconds: 600));

    final editor = find.byKey(const ValueKey('rust-bounded-text-input'));
    final controller = tester.widget<TextField>(editor).controller!;
    final palette = find.byKey(const ValueKey('quick-input'));
    final input =
        find.descendant(of: palette, matching: find.byType(TextField));
    final status = find.byKey(const ValueKey('status-bar-keyboard-focus'));

    Future<void> press(LogicalKeyboardKey key,
        {LogicalKeyboardKey? modifier}) async {
      if (modifier != null) await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(key);
      if (modifier != null) await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
    }

    Future<void> focusEditor() async {
      tester.widget<TextField>(editor).focusNode!.requestFocus();
      await tester.pumpAndSettle();
      tester.testTextInput.updateEditingValue(
        controller.value
            .copyWith(selection: const TextSelection.collapsed(offset: 0)),
      );
      await tester.pumpAndSettle();
      expect(
          tester.widget<TextField>(editor).focusNode!.hasPrimaryFocus, isTrue);
    }

    await focusEditor();
    final original = controller.selection;
    final applicationText = controller.text;
    final originalHistory =
        historyFile.existsSync() ? historyFile.readAsBytesSync() : null;
    expect(original.extentOffset, 0);

    Future<void> dismiss({required bool reverse}) async {
      await press(LogicalKeyboardKey.f6,
          modifier: reverse ? LogicalKeyboardKey.shiftLeft : null);
      expect(palette, findsNothing);
      expect(
          tester.widget<TextField>(editor).focusNode!.hasPrimaryFocus, isTrue);
      expect(controller.selection, original);
      expect(controller.text, applicationText);
      expect(file.readAsBytesSync(), originalBytes);
      expect(historyFile.existsSync() ? historyFile.readAsBytesSync() : null,
          originalHistory);
    }

    for (final reverse in [false, true]) {
      await press(LogicalKeyboardKey.f1);
      expect(palette, findsOneWidget);
      await tester.enterText(input, '将焦点');
      await tester.pumpAndSettle();
      await dismiss(reverse: reverse);

      await press(LogicalKeyboardKey.keyP,
          modifier: LogicalKeyboardKey.controlLeft);
      expect(palette, findsOneWidget);
      await tester.enterText(input, 'main.txt');
      await tester.pump(const Duration(milliseconds: 120));
      await dismiss(reverse: reverse);

      await press(LogicalKeyboardKey.keyG,
          modifier: LogicalKeyboardKey.controlLeft);
      expect(palette, findsOneWidget);
      await tester.enterText(input, ':2:3');
      await tester.pumpAndSettle();
      expect(controller.selection.extentOffset, 8);
      await dismiss(reverse: reverse);

      expect(await commands.execute('workbench.action.focusStatusBar'),
          CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
      expect(tester.widget<Focus>(status).focusNode!.hasPrimaryFocus, isTrue);
      await press(LogicalKeyboardKey.f1);
      expect(palette, findsOneWidget);
      await dismiss(reverse: reverse);
    }
  });
}
