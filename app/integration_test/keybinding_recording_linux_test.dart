import 'dart:ffi';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/keybinding_troubleshooting.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/keybindings_table.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:super_native_extensions/raw_keyboard_layout.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'native XKB layout switch records and saves the same physical key',
      (tester) async {
    final x11 = DynamicLibrary.open('libX11.so.6');
    final xtest = DynamicLibrary.open('libXtst.so.6');
    final connect = x11.lookupFunction<Pointer<Void> Function(Pointer<Char>),
        Pointer<Void> Function(Pointer<Char>)>('XOpenDisplay');
    final disconnect = x11.lookupFunction<Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)>('XCloseDisplay');
    final lockGroup = x11.lookupFunction<
        Int32 Function(Pointer<Void>, Uint32, Uint32),
        int Function(Pointer<Void>, int, int)>('XkbLockGroup');
    final sync = x11.lookupFunction<Int32 Function(Pointer<Void>, Int32),
        int Function(Pointer<Void>, int)>('XSync');
    final send = xtest.lookupFunction<
        Int32 Function(Pointer<Void>, Uint32, Int32, UnsignedLong),
        int Function(Pointer<Void>, int, int, int)>('XTestFakeKeyEvent');
    final display = connect(nullptr);
    expect(display, isNot(nullptr));
    addTearDown(() {
      lockGroup(display, 0x0100, 0);
      disconnect(display);
    });

    final manager = await KeyboardLayoutManager.instance();
    expect(manager.supported, isTrue);
    final directory = Directory.systemTemp.createTempSync('alula-xkb-record-');
    final workspace = Directory(p.join(directory.path, 'workspace'))
      ..createSync();
    File(p.join(workspace.path, 'fixture.txt')).writeAsStringSync('Start');
    final userKeys = File(p.join(directory.path, 'keybindings.json'))
      ..writeAsStringSync('[]\n');
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        sessionStore:
            SessionStore(path: p.join(directory.path, 'session.json')),
        layoutStore: LayoutStore(path: p.join(directory.path, 'layout.json')),
        recentHistoryPath: p.join(directory.path, 'recent.json'),
        keybindingsStore: KeybindingsStore(path: userKeys.path),
        keyboardLayoutManager: manager,
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      directory.deleteSync(recursive: true);
    });
    await tester.pumpAndSettle();
    commands.register(Command(
      id: 'fixture.nativeRecord',
      title: 'Native Record',
      category: '',
      run: () async {},
    ));
    final opened = commands.execute(keybindingsTableCommandId);
    await tester.pumpAndSettle();

    final windows = await Process.run(
        'xdotool', ['search', '--onlyvisible', '--pid', '$pid']);
    expect(windows.exitCode, 0, reason: '${windows.stderr}');
    final id = (windows.stdout as String).trim().split('\n').first;
    final focused = await Process.run('xdotool', ['windowfocus', '--sync', id]);
    expect(focused.exitCode, 0, reason: '${focused.stderr}');

    final input = find.byKey(const ValueKey('keybindings-table-search'));
    final record =
        find.byKey(const ValueKey('keybindings-table-record-search'));
    final preview = find.byKey(const ValueKey('recorded-keybinding-preview'));
    String recorded() => tester.widget<Text>(preview).data!;
    Future<void> sendPhysical(List<int> down) async {
      final owned = await Process.run('xdotool', ['getwindowfocus']);
      expect((owned.stdout as String).trim(), id);
      for (final code in down) {
        expect(send(display, code, 1, 0), isNonZero);
      }
      for (final code in down.reversed) {
        expect(send(display, code, 0, 0), isNonZero);
      }
      sync(display, 0);
      await tester.pumpAndSettle();
    }

    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    List<Map<String, dynamic>> rules() =>
        (decodeJsonc(userKeys.readAsStringSync()) as List)
            .cast<Map<String, dynamic>>();
    Future<void> waitForReload() async {
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pumpAndSettle();
    }

    Future<void> rowAction(String key, String action) async {
      final row = find.byWidgetPredicate((widget) {
        final id = widget.key;
        return id is ValueKey<KeybindingTableRow> &&
            id.value.command == 'fixture.nativeRecord' &&
            id.value.keybinding == key;
      });
      await tester.tap(row, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
    }

    // Xvfb runs the standard evdev XKB map. Keycodes 37, 50, and 29 are
    // left Control, left Shift, and the physical KeyY position.
    for (final (group, expected, letter) in [
      (0, LogicalKeyboardKey.keyY, 'y'),
      (1, LogicalKeyboardKey.keyZ, 'z'),
    ]) {
      await tester.tap(record);
      await tester.pumpAndSettle();
      expect(lockGroup(display, 0x0100, group), isNonZero);
      sync(display, 0);
      await sendPhysical([37]);
      for (var retry = 0;
          retry < 30 &&
              manager.currentLayout
                      .getLogicalKeyForPhysicalKey(PhysicalKeyboardKey.keyY) !=
                  expected;
          retry++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(
          manager.currentLayout
              .getLogicalKeyForPhysicalKey(PhysicalKeyboardKey.keyY),
          expected);
      final displayName = 'Ctrl+Shift+${letter.toUpperCase()}';
      final key = 'ctrl+shift+$letter';
      final expectedPreview = '$displayName\n物理键 KeyY\nJSON $key';
      await sendPhysical([37, 50, 29]);
      expect(
          tester.widget<TextField>(input).controller!.text, '"$displayName"');
      expect(recorded(), expectedPreview);

      await press(LogicalKeyboardKey.escape);
      await tester.enterText(input, '@command:fixture.nativeRecord');
      await tester.pumpAndSettle();
      await press(LogicalKeyboardKey.arrowDown);
      await press(LogicalKeyboardKey.f2);
      await sendPhysical([37, 50, 29]);
      expect(recorded(), expectedPreview);
      await press(LogicalKeyboardKey.enter);
      await waitForReload();
      expect(rules().single, {'key': key, 'command': 'fixture.nativeRecord'});
      debugPrint('parity-cfg-11 XKB group $group KeyY $displayName $key');
    }
    await rowAction('Ctrl+Shift+Z', '添加快捷键');
    await sendPhysical([37, 50, 53]); // Physical KeyX on the evdev map.
    await press(LogicalKeyboardKey.enter);
    await waitForReload();
    expect(
        rules().map((rule) => rule['key']), ['ctrl+shift+z', 'ctrl+shift+x']);
    await rowAction('Ctrl+Shift+Z', '编辑 When 条件');
    await tester.enterText(
        find.byKey(const ValueKey('keybinding-when-input')), 'editorTextFocus');
    await tester.tap(find.text('保存条件'));
    await waitForReload();
    expect(rules().first['when'], 'editorTextFocus');
    expect(rules().last['when'], isNull);
    await rowAction('Ctrl+Shift+Z', '移除快捷键');
    await waitForReload();
    expect(rules().single['key'], 'ctrl+shift+x');
    await rowAction('Ctrl+Shift+X', '重置快捷键');
    await waitForReload();
    expect(rules(), isEmpty);
    debugPrint(
        'parity-cfg-11 XKB row edits add replace when remove reset passed');
    await press(LogicalKeyboardKey.escape);
    await opened;

    final invoked = <String>[];
    for (final id in ['fixture.hit', 'fixture.guard', 'fixture.chord']) {
      commands.register(Command(
        id: id,
        title: id,
        category: '',
        run: () async => invoked.add(id),
      ));
    }
    userKeys.writeAsStringSync('''
[
  {"key":"ctrl+shift+z","command":"fixture.hit","when":"editorTextFocus"},
  {"key":"f10","command":"fixture.guard","when":"fixtureFlag"},
  {"key":"ctrl+k f9","command":"fixture.chord","when":"editorTextFocus"}
]
''');
    await waitForReload();
    await tester.tap(find.text('fixture.txt').first);
    await tester.pumpAndSettle();
    final editor = tester
        .widget<RustTextInputField>(find.byType(RustTextInputField))
        .focusNode!;
    editor.requestFocus();
    await tester.pumpAndSettle();
    await commands.execute(toggleKeybindingsLogCommandId);
    await tester.pumpAndSettle();
    final log = tester
        .widget<KeybindingTroubleshootingPanel>(
            find.byType(KeybindingTroubleshootingPanel))
        .log;
    expect(editor.hasPrimaryFocus, isTrue);

    await sendPhysical([37, 50, 29]); // Ctrl+Shift+KeyY on German XKB.
    expect(log.entries.last, contains('原始按键 KeyY · 逻辑键 Z'));
    expect(log.entries.last, contains('布局 Ctrl+Shift+Z'));
    expect(log.entries.last, contains('匹配命令 fixture.hit'));
    await sendPhysical([24]); // KeyQ.
    expect(log.entries.last, contains('没有键位候选'));
    await sendPhysical([76]); // F10.
    expect(log.entries.last, contains('When fixtureFlag · 不成立'));
    expect(log.entries.last, contains('候选的 When 条件均不成立'));
    await sendPhysical([37, 45]); // Ctrl+K.
    expect(log.entries.last, contains('共享前缀，等待下一段'));
    await sendPhysical([75]); // F9.
    expect(log.entries.last, contains('匹配命令 fixture.chord'));
    expect(invoked, ['fixture.hit', 'fixture.chord']);

    await commands.execute('workbench.view.explorer');
    await tester.pumpAndSettle();
    await sendPhysical([37, 50, 29]);
    expect(invoked, ['fixture.hit', 'fixture.chord']);
    expect(log.entries.last, contains('焦点 文件资源管理器'));
    expect(log.entries.last, contains('When editorTextFocus · 不成立'));
    final frozen = log.entries;
    await commands.execute(toggleKeybindingsLogCommandId);
    editor.requestFocus();
    await tester.pumpAndSettle();
    await sendPhysical([37, 50, 29]);
    expect(log.entries, frozen);
    expect(invoked, ['fixture.hit', 'fixture.chord', 'fixture.hit']);
    await commands.execute(toggleKeybindingsLogCommandId);
    await tester.pumpAndSettle();
    await sendPhysical([24]);
    expect(log.entries, hasLength(frozen.length + 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(log.entries, isEmpty);
    expect(commands.onWillExecute, isNull);
    debugPrint(
        'parity-cfg-12 XKB KeyY/Z dispatch, miss, when, shared prefix, focus, toggle and disposal passed');
  }, skip: !Platform.isLinux);
}
