import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/context_keys.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/title_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:alula_app/workbench/desktop_window.dart';

import 'helpers/native_drag_drop.dart';

void main() {
  final fixture = jsonDecode(
    File('test/fixtures/parity-cfg-09-chord-sequences.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  group('parity-cfg-09 fixed Code-OSS sequence resolution', () {
    for (final row in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
      test(row['label'] as String, () {
        final bindings =
            KeybindingSet.load(userJson: jsonEncode(fixture['rules']));
        final context = ContextKeyService();
        addTearDown(context.dispose);
        context.setValues(row['values'] as Map<String, dynamic>);
        final pressed = <KeyChord>[];
        final actual = <String?>[];
        for (final text in (row['keys'] as List).cast<String>()) {
          final key = parseChord(text)!;
          pressed.add(key);
          final result = bindings.resolveSequence(
            pressed,
            matchesWhen: context.matches,
          );
          if (result?.waitsForNext == true) {
            actual.add('wait');
          } else {
            actual.add(result?.binding.commandId ??
                (pressed.length == 1
                    ? bindings
                        .bindingForChord(key, matchesWhen: context.matches)
                        ?.commandId
                    : null));
            pressed.clear();
          }
        }
        expect(actual, row['results']);
      });
    }
  });

  setUp(mockNativeDragDrop);
  testWidgets('workbench chords reset on errors, timeout, focus and disposal',
      (tester) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-chords-');
    final workspace = Directory(p.join(temp.path, 'workspace'))..createSync();
    final document = File(p.join(workspace.path, 'notes.txt'))
      ..writeAsStringSync('Original 😀');
    final keys = File(p.join(temp.path, 'keybindings.json'))
      ..writeAsStringSync(jsonEncode([
        {'key': 'f7 f8', 'command': 'fixture.two', 'when': 'mode == two'},
        {'key': 'f7 f8 f9', 'command': 'help.about', 'when': 'mode == three'},
        {
          'key': 'f7 f8 f10',
          'command': 'fixture.other',
          'when': 'mode == three && extra'
        },
      ]));
    late CommandService commands;
    final calls = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
        layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
        recentHistoryPath: p.join(temp.path, 'recent.json'),
        keybindingsStore: KeybindingsStore(path: keys.path),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      temp.deleteSync(recursive: true);
    });
    await tester.pumpAndSettle();
    for (final id in ['fixture.two', 'help.about', 'fixture.other']) {
      commands.register(Command(
        id: id,
        title: id,
        category: 'CFG-09',
        run: () async => calls.add(id),
      ));
    }
    await tester.tap(find.text('notes.txt').first);
    await tester.pumpAndSettle();
    final editor = find.byType(RustTextInputField);
    final editable =
        find.descendant(of: editor, matching: find.byType(EditableText));
    final editorFocus = tester.widget<EditableText>(editable).focusNode;
    editorFocus.requestFocus();
    await tester.pumpAndSettle();

    final second = find.textContaining('等待第二键');
    final next = find.textContaining('等待下一键');
    Future<void> key(LogicalKeyboardKey key, {String? character}) async {
      await tester.sendKeyEvent(key, character: character);
      await tester.pump();
    }

    commands.context.setValue('mode', 'two');
    await tester.pump();
    await key(LogicalKeyboardKey.f7);
    expect(second, findsOneWidget);
    await key(LogicalKeyboardKey.f8);
    expect(second, findsNothing);
    expect(calls, ['fixture.two']);

    commands.context.setValue('mode', 'three');
    await tester.pump();
    final menuLabel = tester
        .widget<AlulaTitleBar>(find.byType(AlulaTitleBar))
        .menus
        .expand((menu) => menu.$2)
        .firstWhere((item) => item.commandId == 'help.about')
        .label;
    expect(menuLabel, endsWith('F7 F8 F9'));
    await key(LogicalKeyboardKey.f7);
    await tester.pump(const Duration(seconds: 4));
    await key(LogicalKeyboardKey.f8);
    expect(second, findsNothing);
    expect(next, findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(next, findsOneWidget);
    expect(calls, ['fixture.two']);
    await key(LogicalKeyboardKey.f9);
    expect(next, findsNothing);
    expect(calls, ['fixture.two', 'help.about']);

    await key(LogicalKeyboardKey.f7);
    await key(LogicalKeyboardKey.keyX, character: 'x');
    expect(second, findsNothing);
    expect(find.textContaining('未绑定命令'), findsWidgets);
    await key(LogicalKeyboardKey.f8);
    await key(LogicalKeyboardKey.f9);
    expect(calls, hasLength(2));
    expect(
        tester.widget<EditableText>(editable).controller.text, 'Original 😀');

    await key(LogicalKeyboardKey.f7);
    await key(LogicalKeyboardKey.escape);
    expect(second, findsNothing);
    await key(LogicalKeyboardKey.f8);
    await key(LogicalKeyboardKey.f9);
    expect(calls, hasLength(2));

    await key(LogicalKeyboardKey.f7);
    await tester.pump(const Duration(seconds: 6));
    expect(second, findsNothing);
    await key(LogicalKeyboardKey.f8);
    await key(LogicalKeyboardKey.f9);
    expect(calls, hasLength(2));

    await key(LogicalKeyboardKey.f7);
    expect(second, findsOneWidget);
    await commands.execute('view.search');
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('search-input'));
    await tester.showKeyboard(search);
    await tester.pumpAndSettle();
    expect(second, findsNothing);
    editorFocus.requestFocus();
    await tester.pumpAndSettle();
    await key(LogicalKeyboardKey.f8);
    await key(LogicalKeyboardKey.f9);
    expect(calls, hasLength(2));

    final listener = tester.state(find.byType(WorkbenchPage)) as WindowListener;
    await key(LogicalKeyboardKey.f7);
    expect(second, findsOneWidget);
    listener.onWindowBlur();
    await tester.pumpAndSettle();
    expect(second, findsNothing);
    listener.onWindowFocus();
    await tester.pumpAndSettle();
    await key(LogicalKeyboardKey.f8);
    await key(LogicalKeyboardKey.f9);
    expect(calls, hasLength(2));

    await tester.enterText(editable, 'Updated 😀');
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await key(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(document.readAsStringSync(), 'Updated 😀');

    await key(LogicalKeyboardKey.f7);
    expect(second, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
