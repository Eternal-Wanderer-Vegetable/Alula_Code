import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);
  testWidgets('parity-cfg-08 composing text stays with the active input',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('alula-compose-');
    final workspace = Directory(p.join(temp.path, 'workspace'))..createSync();
    final document = File(p.join(workspace.path, 'sample.txt'))
      ..writeAsStringSync('😀');
    final keys = File(p.join(temp.path, 'keybindings.json'))
      ..writeAsStringSync(jsonEncode([
        {'key': 'ctrl+alt+q', 'command': 'fixture.ctrlAlt'},
        {'key': 'ctrl+s', 'command': 'fixture.control'},
        {'key': 'cmd+s', 'command': 'fixture.command'},
        {'key': '[KeyX]', 'command': 'fixture.physical'},
      ]));
    late CommandService commands;
    var searches = 0;
    final invoked = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
        layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
        recentHistoryPath: p.join(temp.path, 'recent.json'),
        keybindingsStore: KeybindingsStore(path: keys.path),
        onCommandServiceReady: (service) => commands = service,
        searchProcessStarter: (executable, arguments,
            {workingDirectory}) async {
          if (arguments.contains('--json')) searches++;
          return _SearchProcess();
        },
      ),
    ));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      temp.deleteSync(recursive: true);
    });
    await tester.pumpAndSettle();
    for (final id in ['ctrlAlt', 'control', 'command', 'physical']) {
      commands.register(Command(
        id: 'fixture.$id',
        title: id,
        category: 'Fixture',
        run: () async => invoked.add(id),
      ));
    }
    await tester.tap(find.text('sample.txt').first);
    await tester.pumpAndSettle();
    final editor = find.byType(RustTextInputField);
    final editable = find.descendant(
      of: editor,
      matching: find.byType(EditableText),
    );
    await tester.showKeyboard(editable);
    final input = tester.widget<RustTextInputField>(editor).inputWindow;
    await tester.pumpAndSettle();

    Future<void> chord(
      List<LogicalKeyboardKey> modifiers,
      LogicalKeyboardKey key, {
      String? character,
    }) async {
      for (final modifier in modifiers) {
        await tester.sendKeyDownEvent(modifier);
      }
      await tester.sendKeyEvent(key, character: character);
      for (final modifier in modifiers.reversed) {
        await tester.sendKeyUpEvent(modifier);
      }
      await tester.pump();
    }

    await chord(
      [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.altRight],
      LogicalKeyboardKey.keyQ,
      character: '@',
    );
    expect(invoked, isEmpty);
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: '😀@',
      selection: TextSelection.collapsed(offset: 3),
    ));
    await tester.pumpAndSettle();
    expect(input.document.resync().content, '😀@');

    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: '😀@ni',
      selection: TextSelection.collapsed(offset: 5),
      composing: TextRange(start: 3, end: 5),
    ));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
    await chord([LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.keyS);
    await chord([LogicalKeyboardKey.metaLeft], LogicalKeyboardKey.keyS);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(invoked, isEmpty);
    expect(input.hasComposition, isTrue);
    expect(input.document.resync().content, '😀@');

    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: '😀@你',
      selection: TextSelection.collapsed(offset: 4),
    ));
    await tester.pumpAndSettle();
    expect(input.document.resync().content, '😀@你');
    expect(document.readAsStringSync(), '😀');
    await chord(
      [LogicalKeyboardKey.controlLeft, LogicalKeyboardKey.altLeft],
      LogicalKeyboardKey.keyQ,
    );
    await chord([LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.keyS);
    await chord([LogicalKeyboardKey.metaLeft], LogicalKeyboardKey.keyS);
    expect(invoked, ['ctrlAlt', 'control', 'command']);

    expect(
        await commands.execute('view.search'), CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('search-input'));
    await tester.showKeyboard(search);
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: 'ni',
      composing: TextRange(start: 0, end: 2),
      selection: TextSelection.collapsed(offset: 2),
    ));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(searches, 0);
    expect(tester.widget<TextField>(search).controller!.value.composing,
        const TextRange(start: 0, end: 2));
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: '你',
      selection: TextSelection.collapsed(offset: 1),
    ));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    for (var i = 0; i < 40 && searches == 0; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(searches, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    final picker = find.byKey(const ValueKey('quick-input'));
    final pickerInput =
        find.descendant(of: picker, matching: find.byType(TextField));
    await tester.showKeyboard(pickerInput);
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: 'ni',
      composing: TextRange(start: 0, end: 2),
      selection: TextSelection.collapsed(offset: 2),
    ));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(picker, findsOneWidget);
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: '你',
      selection: TextSelection.collapsed(offset: 1),
    ));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}

class _SearchProcess extends Fake implements Process {
  @override
  int get pid => 2001;

  @override
  Future<int> get exitCode async => 0;

  @override
  Stream<List<int>> get stdout => const Stream.empty();

  @override
  Stream<List<int>> get stderr => const Stream.empty();

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) => true;
}
