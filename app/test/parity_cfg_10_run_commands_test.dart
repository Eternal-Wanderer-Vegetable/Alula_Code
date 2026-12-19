import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/run_commands.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  final fixtures = jsonDecode(
    File('test/fixtures/parity-cfg-10-run-commands.json').readAsStringSync(),
  ) as List<dynamic>;
  for (final row in fixtures.cast<Map<String, dynamic>>()) {
    test('parity-cfg-10: ${row['label']}', () async {
      final commands = CommandService();
      addTearDown(commands.dispose);
      final calls = <List<Object?>>[];
      final notifications = <String>[];
      for (final id in ['fixture.record', 'fixture.noArgs', 'fixture.fail']) {
        commands.register(Command(
          id: id,
          title: id,
          category: 'CFG-10',
          run: () async {
            calls.add([id, const <Object?>[]]);
            if (id == 'fixture.fail') throw StateError('fixture failure');
          },
          runWithPositionalArguments: id == 'fixture.record'
              ? (arguments) async => calls.add([id, arguments])
              : null,
        ));
      }
      commands.register(createRunCommands(
        commands,
        notify: (_, {required warning}) =>
            notifications.add(warning ? 'warning' : 'error'),
      ));
      final keys = KeybindingSet.load(
          userJson: jsonEncode([
        {'key': 'f9', 'command': row['command'], 'args': row['args']},
      ]));
      final binding = keys.bindingForChord(parseChord('f9')!)!;
      expect(
        await commands.execute(binding.commandId, arguments: binding.arguments),
        CommandExecutionStatus.executed,
      );
      expect(calls, row['calls']);
      expect(notifications,
          [if (row['notification'] case final String value) value]);
    });
  }

  setUp(mockNativeDragDrop);
  testWidgets(
      'parity-cfg-10: user keys await commands in order and surface errors',
      (tester) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp =
        Directory.systemTemp.createTempSync('alula-cfg10-run-commands-');
    final workspace = Directory.fromUri(temp.uri.resolve('workspace/'))
      ..createSync();
    File.fromUri(workspace.uri.resolve('notes.txt')).writeAsStringSync('');
    const snippet = 'editor.action.insertSnippet';
    final bindings = File.fromUri(temp.uri.resolve('keybindings.json'))
      ..writeAsStringSync(jsonEncode([
        {
          'key': 'f7',
          'command': snippet,
          'args': {'snippet': 'first;'}
        },
        {
          'key': 'f9',
          'command': runCommandsCommandId,
          'args': {
            'commands': [
              'fixture.pause',
              {
                'command': snippet,
                'args': {'snippet': 'second;'}
              },
              {
                'command': 'fixture.record',
                'args': [
                  {'name': 'first position'},
                  ['nested', 12],
                ],
              },
              'fixture.before',
            ],
          },
        },
        {
          'key': 'f10',
          'command': runCommandsCommandId,
          'args': {
            'commands': ['fixture.before', 'fixture.unknown', 'fixture.after'],
          },
        },
        {
          'key': 'f11',
          'command': runCommandsCommandId,
          'args': {
            'commands': ['fixture.before', 'fixture.fail', 'fixture.after']
          },
        },
        {
          'key': 'f12',
          'command': runCommandsCommandId,
          'args': {'commands': []},
        },
      ]));
    final center = NotificationCenter();
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        sessionStore:
            SessionStore(path: temp.uri.resolve('session.json').toFilePath()),
        layoutStore:
            LayoutStore(path: temp.uri.resolve('layout.json').toFilePath()),
        recentHistoryPath: temp.uri.resolve('recent.json').toFilePath(),
        keybindingsStore: KeybindingsStore(path: bindings.path),
        notifications: center,
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(temp));
    });
    await tester.pumpAndSettle();
    expect(commands.byId(runCommandsCommandId)?.showInPalette, isFalse);

    final resume = Completer<void>();
    final calls = <Object?>[];
    for (final id in [
      'fixture.pause',
      'fixture.before',
      'fixture.fail',
      'fixture.after'
    ]) {
      commands.register(Command(
        id: id,
        title: id,
        category: 'CFG-10',
        run: () async {
          calls.add(id);
          if (id == 'fixture.pause') await resume.future;
          if (id == 'fixture.fail') throw StateError('fixture failure');
        },
      ));
    }
    commands.register(Command(
      id: 'fixture.record',
      title: '记录命令参数',
      category: 'CFG-10',
      run: () async {},
      runWithPositionalArguments: (arguments) async => calls.add(arguments),
    ));
    await tester.tap(find.text('notes.txt').first);
    await tester.pumpAndSettle();
    final editor = find.byType(RustTextInputField);
    tester.widget<RustTextInputField>(editor).focusNode!.requestFocus();
    await tester.pumpAndSettle();
    String text() => tester
        .widget<RustTextInputField>(editor)
        .inputWindow
        .document
        .resync()
        .content;
    Future<void> key(LogicalKeyboardKey value) async {
      await tester.sendKeyEvent(value);
      await tester.pumpAndSettle();
    }

    await key(LogicalKeyboardKey.f7);
    expect(text(), 'first;');
    await key(LogicalKeyboardKey.f9);
    expect(text(), 'first;');
    expect(calls, ['fixture.pause']);
    resume.complete();
    await tester.pumpAndSettle();
    expect(text(), 'first;second;');
    final success = [
      'fixture.pause',
      [
        {'name': 'first position'},
        ['nested', 12],
      ],
      'fixture.before',
    ];
    expect(calls, success);

    await key(LogicalKeyboardKey.f10);
    expect(calls, [...success, 'fixture.before']);
    await key(LogicalKeyboardKey.f11);
    expect(calls,
        [...success, 'fixture.before', 'fixture.before', 'fixture.fail']);
    await key(LogicalKeyboardKey.f12);
    expect(calls,
        [...success, 'fixture.before', 'fixture.before', 'fixture.fail']);
    final notices =
        center.items.where((item) => item.sourceId == 'alula.runCommands');
    expect(notices, hasLength(3));
    expect(
        notices.where(
            (item) => item.severity == WorkbenchNotificationSeverity.warning),
        hasLength(1));
    expect(notices.where((item) => item.message.contains('fixture.unknown')),
        hasLength(1));
    expect(notices.where((item) => item.message.contains('fixture failure')),
        hasLength(1));
    expect(tester.takeException(), isNull);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
