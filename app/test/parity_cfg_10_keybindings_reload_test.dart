import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/title_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/local_history.dart';
import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

Iterable<TitleMenuItem> _items(Iterable<TitleMenuItem> items) sync* {
  for (final item in items) {
    yield item;
    yield* _items(item.children);
  }
}

void main() {
  final fixtures = jsonDecode(
    File('test/fixtures/parity-cfg-10-keybindings-jsonc.json')
        .readAsStringSync(),
  ) as List<dynamic>;
  group('parity-cfg-10 pinned JSONC behavior', () {
    for (final row in fixtures.cast<Map<String, dynamic>>()) {
      test(row['label'] as String, () {
        final keys = KeybindingSet.load(userJson: row['source'] as String?);
        for (final key in ['f9', 'f10', 'f12']) {
          final binding = keys.bindingForChord(parseChord(key)!);
          final isFixture = binding?.commandId == 'fixture.action';
          expect(isFixture, (row['matches'] as List).contains(key));
          if (isFixture && row.containsKey('expectedArgs')) {
            expect(binding?.arguments, row['expectedArgs']);
          }
        }
      });
    }
  });

  test('a partial when keeps its diagnostic and cannot become unconditional',
      () {
    final keys = KeybindingSet.load(
      userJson: '[{"key":"f9","command":"fixture.valid"},'
          '{"key":"f10","command":"fixture.bad","when":',
    );
    expect(keys.commandForChord(parseChord('f9')!), 'fixture.valid');
    expect(keys.commandForChord(parseChord('f10')!), isNot('fixture.bad'));
    expect(keys.conditionIssues.single.entryNumber, 2);
  });

  setUp(mockNativeDragDrop);
  testWidgets('active user keybindings reload on save, replace and delete',
      (tester) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-cfg10-');
    final file = File(p.join(temp.path, 'preferences', 'nested', 'keys.json'));
    final session = SessionStore(path: p.join(temp.path, 'session.json'));
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        sessionStore: session,
        layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
        recentHistoryPath: p.join(temp.path, 'recent.json'),
        keybindingsStore: KeybindingsStore(path: file.path),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await flushLocalHistory(tester, temp);
      await tester.runAsync(() => deleteWatchedFixture(temp));
    });
    await tester.pumpAndSettle();

    var calls = 0;
    commands.register(Command(
      id: togglePanelCommandId,
      title: '切换面板',
      category: 'CFG-10',
      run: () async {
        calls++;
      },
    ));
    String panelLabel() {
      final title = tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar));
      return _items(title.menus.expand((menu) => menu.$2))
          .firstWhere((item) => item.commandId == togglePanelCommandId)
          .label;
    }

    Future<void> untilLabel(String label, {String? skipped}) async {
      for (var tick = 0; tick < 120; tick++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 60));
        if (skipped != null) expect(panelLabel(), isNot(endsWith(skipped)));
        if (panelLabel().endsWith(label)) return;
      }
      fail('Expected $label for Toggle Panel. Actual label ${panelLabel()}');
    }

    Future<void> key(LogicalKeyboardKey key, {bool control = false}) async {
      if (control) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      }
      await tester.sendKeyEvent(key);
      if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    String config(String key) => '// CFG-10 🧪\n'
        '[{"key":"$key","command":"$togglePanelCommandId",},]\n';

    expect(panelLabel(), endsWith('Ctrl+J'));
    expect(file.existsSync(), isFalse);
    expect(
      await commands.execute('workbench.action.openGlobalKeybindingsFile'),
      CommandExecutionStatus.executed,
    );
    await tester.pumpAndSettle();
    final editor = find.byType(RustTextInputField);
    final input =
        find.descendant(of: editor, matching: find.byType(EditableText));
    await tester.enterText(input, config('f9'));
    await tester.pumpAndSettle();
    expect(panelLabel(), endsWith('Ctrl+J'));
    await key(LogicalKeyboardKey.keyS, control: true);
    expect(file.readAsStringSync(), config('f9'));
    await untilLabel('F9');
    await key(LogicalKeyboardKey.f9);
    expect(calls, 1);

    await tester.runAsync(() async {
      final replacement = File(p.join(file.parent.path, 'replacement.tmp'));
      replacement.writeAsStringSync(config('f10'), flush: true);
      replacement.renameSync(file.path);
    });
    await untilLabel('F10');
    await key(LogicalKeyboardKey.f9);
    await key(LogicalKeyboardKey.f10);
    expect(calls, 2);

    await tester.runAsync(() async {
      for (final code in ['f11', 'f12']) {
        file.writeAsStringSync(config(code), flush: true);
      }
    });
    await untilLabel('F12', skipped: 'F11');
    await key(LogicalKeyboardKey.f12);
    expect(calls, 3);

    // A complete entry survives recoverable syntax at the end of the file.
    await tester.runAsync(() async {
      file.writeAsStringSync(
        '[{"key":"f7","command":"$togglePanelCommandId"}, {"key":',
      );
    });
    await untilLabel('F7');
    await key(LogicalKeyboardKey.f7);
    expect(calls, 4);

    await tester.runAsync(() async => file.writeAsStringSync('broken root'));
    await untilLabel('Ctrl+J');
    await key(LogicalKeyboardKey.f7);
    await key(LogicalKeyboardKey.keyJ, control: true);
    expect(calls, 5);

    await tester.runAsync(() async => file.writeAsStringSync(config('f9')));
    await untilLabel('F9');
    await tester.runAsync(() async => file.deleteSync());
    await untilLabel('Ctrl+J');
    await tester.runAsync(() async => file.writeAsStringSync(config('f10')));
    await untilLabel('F10');
    await key(LogicalKeyboardKey.f10);
    expect(calls, 6);

    await tester.runAsync(() async => file.writeAsStringSync(config('f7')));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.takeException(), isNull);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
