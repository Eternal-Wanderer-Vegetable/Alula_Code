import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/context_keys.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  final fixtures = jsonDecode(
    File('test/fixtures/parity-cfg-10-removal-rules.json').readAsStringSync(),
  ) as List<dynamic>;
  for (final row in fixtures.cast<Map<String, dynamic>>()) {
    test('parity-cfg-10: ${row['label']}', () {
      final keys = KeybindingSet.load(
        platform: TargetPlatform.windows,
        userJson: jsonEncode(row['rules']),
      );
      for (final spec in (row['checks'] as List).cast<List<dynamic>>()) {
        final chord = spec[0] as String;
        final context = ContextKeyService();
        addTearDown(context.dispose);
        context.setValues({
          'editorTextFocus': true,
          if (spec.length > 3) ...(spec[3] as Map).cast<String, Object?>(),
        });
        final sequence = parseChordSequence(chord);
        final binding = sequence == null
            ? keys.bindingForChord(parseChord(chord)!,
                matchesWhen: context.matches)
            : keys.bindingForSequence(sequence.chords,
                matchesWhen: context.matches);
        expect(binding?.commandId, spec[1], reason: chord);
        expect(binding?.arguments, spec[2], reason: chord);
        if (spec.length > 4 && spec[4] == true) {
          expect(binding?.isUserDefined, isFalse, reason: chord);
        }
      }
    });
  }

  test('parity-cfg-10: platform constants scope removal to Windows', () {
    const rules = '[{"key":"ctrl+p","command":"-workbench.action.quickOpen",'
        '"when":"isWindows"}]';
    final chord = parseChord('ctrl+p')!;
    final windows = KeybindingSet.load(
      platform: TargetPlatform.windows,
      userJson: rules,
    );
    final linux = KeybindingSet.load(
      platform: TargetPlatform.linux,
      userJson: rules,
    );
    expect(windows.commandForChord(chord), isNull);
    expect(linux.commandForChord(chord), 'workbench.action.quickOpen');
  });

  setUp(mockNativeDragDrop);
  testWidgets(
    'parity-cfg-10: empty commands suppress defaults and reload restores them',
    (tester) async {
      tester.view
        ..physicalSize = const Size(1440, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final temp = Directory.systemTemp.createTempSync('alula-cfg10-removals-');
      final root = Directory.fromUri(temp.uri.resolve('workspace/'))
        ..createSync();
      File.fromUri(root.uri.resolve('notes.txt')).writeAsStringSync('Note 🧪');
      final file = File.fromUri(temp.uri.resolve('keybindings.json'));
      final rules = [
        {'key': 'f9', 'command': togglePanelCommandId, 'args': 'first'},
        {'key': 'f10', 'command': togglePanelCommandId, 'args': 'second'},
        {'key': 'f7 f8', 'command': togglePanelCommandId},
        {'key': 'f7 f8', 'command': '', 'when': 'editorTextFocus'},
      ];
      file.writeAsStringSync(jsonEncode([
        ...rules,
        {'key': 'ctrl+j', 'command': '', 'when': 'editorTextFocus'},
      ]));

      late CommandService commands;
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: root.path,
          sessionStore:
              SessionStore(path: temp.uri.resolve('session.json').toFilePath()),
          layoutStore:
              LayoutStore(path: temp.uri.resolve('layout.json').toFilePath()),
          recentHistoryPath: temp.uri.resolve('recent.json').toFilePath(),
          keybindingsStore: KeybindingsStore(path: file.path),
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.runAsync(() => deleteWatchedFixture(temp));
      });
      await tester.pumpAndSettle();

      final calls = <Object?>[];
      commands.register(Command(
        id: togglePanelCommandId,
        title: '切换面板',
        category: 'CFG-10',
        run: () async => calls.add(null),
        runWithArguments: (args) async => calls.add(args),
      ));
      await tester.tap(find.text('notes.txt').first);
      await tester.pumpAndSettle();
      final editable = find.descendant(
        of: find.byType(RustTextInputField),
        matching: find.byType(EditableText),
      );
      tester.widget<EditableText>(editable).focusNode.requestFocus();
      await tester.pumpAndSettle();

      Future<void> press(LogicalKeyboardKey key, {bool control = false}) async {
        if (control) {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        }
        await tester.sendKeyEvent(key);
        if (control) {
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        }
        await tester.pump();
      }

      await press(LogicalKeyboardKey.keyJ, control: true);
      expect(calls, isEmpty);
      await press(LogicalKeyboardKey.f9);
      await press(LogicalKeyboardKey.f10);
      expect(calls, ['first', 'second']);
      await press(LogicalKeyboardKey.f7);
      expect(find.textContaining('等待第二键'), findsOneWidget);
      await press(LogicalKeyboardKey.f8);
      expect(find.textContaining('未绑定命令'), findsOneWidget);
      expect(calls, ['first', 'second']);

      await tester.runAsync(() => file.writeAsString(jsonEncode(rules)));
      for (var tick = 0; tick < 120 && calls.length == 2; tick++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 60));
        await press(LogicalKeyboardKey.keyJ, control: true);
      }
      expect(calls, ['first', 'second', null]);
      await press(LogicalKeyboardKey.f10);
      expect(calls, ['first', 'second', null, 'second']);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );
}
