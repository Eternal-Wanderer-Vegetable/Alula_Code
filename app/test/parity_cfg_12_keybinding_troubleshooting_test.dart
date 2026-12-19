import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybinding_troubleshooting.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  test('parity-cfg-12: bounded output, disabled and disposed capture',
      () async {
    final log = KeybindingTroubleshooting();
    final keys = KeybindingSet.load(
      userJson: '[${List.generate(22, (i) => '{"key":"f9",'
          '"command":"fixture.$i","when":"fixtureFlag"}').join(',')}]',
    );
    final candidates = keys.diagnosticCandidates(
      [const KeyChord(key: LogicalKeyboardKey.f9)],
      (condition) => false,
    );
    expect(candidates.count, greaterThanOrEqualTo(22));
    expect(candidates.rules, hasLength(12));

    void record(int index, {String? logical}) => log.begin(
          physical: 'F9',
          logical: logical ?? 'F9 $index',
          modifiers: 'none',
          dispatch: 'F9',
          layout: 'F9',
          focus: 'test',
          sequence: 'F9',
          candidates: candidates,
        );

    record(-1);
    expect(log.entries, isEmpty);
    log.setEnabled(true);
    for (var index = 0; index < 4096; index++) {
      record(index);
    }
    await Future<void>.delayed(Duration.zero);
    expect(log.entries, hasLength(KeybindingTroubleshooting.capacity));
    expect(log.entries.first, contains('F9 3968'));
    expect(log.entries.last, contains('F9 4095'));
    expect(log.entries.last, contains('已省略'));
    record(4096, logical: 'hidden\n${'x' * 1024}');
    await Future<void>.delayed(Duration.zero);
    expect(log.entries.last, contains('hidden x'));
    expect(log.entries.last, isNot(contains('x' * 113)));
    final frozen = log.entries;
    log.setEnabled(false);
    record(4097);
    await Future<void>.delayed(Duration.zero);
    expect(log.entries, frozen);
    log.setEnabled(true);
    record(4098);
    await Future<void>.delayed(Duration.zero);
    expect(log.entries.last, contains('F9 4098'));
    record(4099);
    log.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(log.entries, isEmpty);
  });

  testWidgets('parity-cfg-12: live dispatch, focus and toggle lifecycle',
      (tester) async {
    mockNativeDragDrop();
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-cfg12-log-');
    final workspace = Directory(p.join(temp.path, 'workspace'))..createSync();
    File(p.join(workspace.path, 'fixture.txt')).writeAsStringSync('Start');
    final user = File(p.join(temp.path, 'keybindings.json'))
      ..writeAsStringSync('''
[
  {"key":"f9","command":"fixture.hit","when":"editorTextFocus"},
  {"key":"f10","command":"fixture.guard","when":"fixtureFlag"},
  {"key":"ctrl+k f9","command":"fixture.chord","when":"editorTextFocus"}
]
''');
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
        layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
        recentHistoryPath: p.join(temp.path, 'recent.json'),
        keybindingsStore: KeybindingsStore(path: user.path),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(temp));
    });
    await tester.pumpAndSettle();

    final invoked = <String>[];
    for (final id in ['fixture.hit', 'fixture.guard', 'fixture.chord']) {
      commands.register(Command(
        id: id,
        title: id,
        category: '',
        run: () async => invoked.add(id),
      ));
    }
    await tester.tap(find.text('fixture.txt').first);
    await tester.pumpAndSettle();
    final editor = tester
        .widget<RustTextInputField>(find.byType(RustTextInputField))
        .focusNode!;
    editor.requestFocus();
    await tester.pumpAndSettle();

    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }

    await commands.execute(toggleKeybindingsLogCommandId);
    await tester.pumpAndSettle();
    final panel = find.byType(KeybindingTroubleshootingPanel);
    final log = tester.widget<KeybindingTroubleshootingPanel>(panel).log;
    expect(editor.hasPrimaryFocus, isTrue);

    await press(LogicalKeyboardKey.f9);
    expect(invoked, ['fixture.hit']);
    expect(log.entries.last, contains('逻辑键 F9'));
    expect(log.entries.last, contains('转换 F9'));
    expect(log.entries.last, contains('布局 '));
    expect(log.entries.last, contains('焦点 编辑器'));
    expect(log.entries.last, contains('匹配命令 fixture.hit'));
    await press(LogicalKeyboardKey.keyQ);
    expect(log.entries.last, contains('没有键位候选'));
    await press(LogicalKeyboardKey.f10);
    expect(invoked, ['fixture.hit']);
    expect(log.entries.last, contains('When fixtureFlag · 不成立'));
    expect(log.entries.last, contains('候选的 When 条件均不成立'));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await press(LogicalKeyboardKey.keyK);
    expect(log.entries.last, contains('共享前缀，等待下一段'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await press(LogicalKeyboardKey.f9);
    expect(invoked.last, 'fixture.chord');
    expect(log.entries.last, contains('解析 Ctrl+K F9'));
    expect(log.entries.last, contains('匹配命令 fixture.chord'));

    await commands.execute('workbench.view.explorer');
    await tester.pumpAndSettle();
    expect(editor.hasPrimaryFocus, isFalse);
    final before = invoked.length;
    await press(LogicalKeyboardKey.f9);
    expect(invoked, hasLength(before));
    expect(log.entries.last, contains('焦点 文件资源管理器'));
    expect(log.entries.last, contains('When editorTextFocus · 不成立'));

    await tester
        .tap(find.byKey(const ValueKey('keybinding-troubleshooting-toggle')));
    await tester.pumpAndSettle();
    final stopped = log.entries;
    expect(log.enabled, isFalse);
    expect(commands.onWillExecute, isNull);
    editor.requestFocus();
    await tester.pumpAndSettle();
    await press(LogicalKeyboardKey.f9);
    expect(invoked.last, 'fixture.hit');
    expect(log.entries, stopped);
    await commands.execute(toggleKeybindingsLogCommandId);
    await tester.pumpAndSettle();
    await press(LogicalKeyboardKey.f9);
    expect(log.entries, hasLength(stopped.length + 1));
    await tester.tap(find.text('查看问题'));
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(commands.onWillExecute, isNull);
    expect(log.entries, isEmpty);
    await press(LogicalKeyboardKey.f9);
  });
}
