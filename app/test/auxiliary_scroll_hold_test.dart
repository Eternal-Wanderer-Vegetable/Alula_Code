import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/auxiliary_focus_context.dart';
import 'package:alula_app/workbench/auxiliary_window.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auxiliary_window_test.dart' show dispatchPlatformMethod;
import 'helpers/file_paths.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const focusChannel = MethodChannel('window_manager');
  const windows = MethodChannel('mixin.one/desktop_multi_window');
  const cross = MethodChannel('mixin.one/desktop_multi_window/channels');

  for (final strokes in [1, 2, 3]) {
    testWidgets(
      'the auxiliary $strokes-stroke shortcut ends on key-up or native blur',
      (tester) async {
        final temp = Directory.systemTemp.createTempSync('alula-aux-hold-');
        addTearDown(() => tester.runAsync(() => deleteWatchedFixture(temp)));
        final bindings = File('${temp.path}/hold-keybindings.json');
        bindings.writeAsStringSync(jsonEncode([
          {
            'key': switch (strokes) {
              1 => 'f8',
              2 => 'ctrl+k f8',
              _ => 'ctrl+k f7 f8',
            },
            'command': 'workbench.action.holdLockedScrolling',
            'when': 'editorTextFocus && !quickInputVisible',
          },
        ]));
        final payload = AuxiliaryWindowPayload.forDocument(
          documentId: 101,
          mainWindowId: 'main',
          name: 'aux-hold.txt',
          text: 'fixture 😀\r\n',
          dirty: false,
        );
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(windows, (call) async {
          if (call.method == 'getWindowDefinition') {
            return {
              'windowId': 'aux-1',
              'windowArgument': payload.toArguments()
            };
          }
          return null;
        });
        messenger.setMockMethodCallHandler(focusChannel, (call) async {
          if (call.method == 'isFocused') return true;
          if (call.method == 'isAlwaysOnTop') return false;
          return null;
        });
        final events = <Map<String, Object?>>[];
        messenger.setMockMethodCallHandler(cross, (call) async {
          if (call.method != 'invokeMethod') return null;
          final request = call.arguments as Map;
          switch (request['method']) {
            case auxiliaryFocusContextMethod:
              return {
                'windowId': 'aux-1',
                'groupId': 'aux-1:editor',
                'revision': 1
              };
            case auxiliaryLockedScrollingMethod:
              return {'revision': 0, 'active': false};
            case auxiliaryLockedScrollHoldMethod:
              final arguments =
                  Map<String, Object?>.from(request['arguments'] as Map);
              expect(arguments['windowId'], 'aux-1');
              if (arguments['keybindings'] == true) return bindings.path;
              events.add(arguments);
              return true;
          }
          return null;
        });
        addTearDown(() {
          for (final channel in [windows, focusChannel, cross]) {
            messenger.setMockMethodCallHandler(channel, null);
          }
        });
        await tester.pumpWidget(AuxiliaryEditorApp(payload: payload));
        await tester.pumpAndSettle();
        final editor =
            tester.widget<RustTextInputField>(find.byType(RustTextInputField));
        editor.focusNode!.requestFocus();
        await tester.pumpAndSettle();

        Future<void> prefix() async {
          if (strokes == 1) return;
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          if (strokes == 3) {
            await tester.sendKeyEvent(LogicalKeyboardKey.f7);
          }
        }

        await prefix();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.f8);
        await tester.pump();
        expect(events.map((e) => e['held']), [true]);
        await tester.sendKeyEvent(LogicalKeyboardKey.f9);
        await tester.pump();
        expect(events.map((e) => e['held']), [true, false]);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.f8);
        await prefix();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.f8);
        await tester.pump();
        await dispatchPlatformMethod(tester, focusChannel.name,
            const MethodCall('onEvent', {'eventName': 'blur'}));
        await tester.pump();
        expect(events.map((e) => e['held']), [true, false, true, false]);
        expect(events.map((e) => e['sequence']), [1, 2, 3, 4]);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.f8);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        expect(events, hasLength(4));
      },
    );
  }

  testWidgets('auxiliary refocus chooses one rule and reloads changed JSONC',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-aux-when-');
    addTearDown(() => tester.runAsync(() => deleteWatchedFixture(temp)));
    final bindings = File.fromUri(temp.uri.resolve('keybindings.json'))
      ..writeAsStringSync(jsonEncode([
        {
          'key': 'ctrl+s',
          'command': focusFirstEditorGroupCommandId,
          'when': 'isAuxiliaryWindowFocused && editorTextFocus',
        },
        {
          'key': 'ctrl+s',
          'command': focusSecondEditorGroupCommandId,
          'when': 'inputFocus && !editorTextFocus',
        },
      ]));
    final payload = AuxiliaryWindowPayload.forDocument(
      documentId: 301,
      mainWindowId: 'main',
      name: 'aux-when.txt',
      text: 'aux fixture 😀',
      dirty: false,
    );
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(windows, (call) async {
      if (call.method == 'getWindowDefinition') {
        return {'windowId': 'aux-1', 'windowArgument': payload.toArguments()};
      }
      return null;
    });
    messenger.setMockMethodCallHandler(focusChannel, (call) async {
      if (call.method == 'isFocused') return true;
      if (call.method == 'isAlwaysOnTop') return false;
      return null;
    });
    final ordinals = <int>[];
    messenger.setMockMethodCallHandler(cross, (call) async {
      if (call.method != 'invokeMethod') return null;
      final request = call.arguments as Map;
      switch (request['method']) {
        case auxiliaryFocusContextMethod:
          return {
            'windowId': 'aux-1',
            'groupId': 'aux-1:editor',
            'revision': 1
          };
        case auxiliaryLockedScrollingMethod:
          return {'revision': 0, 'active': false};
        case auxiliaryLockedScrollHoldMethod:
          return (request['arguments'] as Map)['keybindings'] == true
              ? bindings.path
              : true;
        case auxiliaryEditorGroupEndMethod:
          expect((request['arguments'] as Map)['last'], isFalse);
          ordinals.add(1);
          return false;
        case auxiliaryEditorGroupOrdinalMethod:
          ordinals.add((request['arguments'] as Map)['ordinal'] as int);
          return AuxiliaryEditorGroupOrdinalResult.local.name;
      }
      return null;
    });
    addTearDown(() {
      for (final channel in [windows, focusChannel, cross]) {
        messenger.setMockMethodCallHandler(channel, null);
      }
    });
    await tester.pumpWidget(AuxiliaryEditorApp(payload: payload));
    await tester.pumpAndSettle();
    final editor =
        tester.widget<RustTextInputField>(find.byType(RustTextInputField));
    editor.focusNode!.requestFocus();
    await tester.pumpAndSettle();

    Future<void> pressControl(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await pressControl(LogicalKeyboardKey.keyS);
    expect(ordinals, [1]);
    await dispatchPlatformMethod(tester, focusChannel.name,
        const MethodCall('onEvent', {'eventName': 'blur'}));
    await tester.pumpAndSettle();
    await pressControl(LogicalKeyboardKey.keyS);
    expect(ordinals, [1]);
    await dispatchPlatformMethod(tester, focusChannel.name,
        const MethodCall('onEvent', {'eventName': 'focus'}));
    editor.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    await pressControl(LogicalKeyboardKey.keyS);
    expect(ordinals, [1, 1]);
    // Leave Ctrl+S on its default save action and move group focus to Ctrl+F9.
    await tester.runAsync(() async {
      bindings.writeAsStringSync(
        '// Reload in the detached editor\n'
        '[{"key":"ctrl+f9","command":"$focusSecondEditorGroupCommandId",},]',
        flush: true,
      );
    });
    for (var tick = 0; tick < 120 && ordinals.length == 2; tick++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 60));
      await pressControl(LogicalKeyboardKey.f9);
    }
    expect(ordinals, [1, 1, 2]);
    await pressControl(LogicalKeyboardKey.keyS);
    expect(ordinals, [1, 1, 2]);
    expect(editor.inputWindow.text, 'aux fixture 😀');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
