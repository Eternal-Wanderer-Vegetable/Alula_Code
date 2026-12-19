import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/keybinding_recording.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/keybindings_table.dart';
import 'package:alula_app/workbench/keyboard_layout_settings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:super_native_extensions/raw_keyboard_layout.dart';

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

class _Layout extends Fake implements KeyboardLayout {
  _Layout(this.keyY);

  final LogicalKeyboardKey keyY;

  @override
  LogicalKeyboardKey? getLogicalKeyForPhysicalKey(
    PhysicalKeyboardKey key, {
    bool shift = false,
    bool alt = false,
    bool meta = false,
  }) =>
      key == PhysicalKeyboardKey.keyY ? keyY : null;
}

class _LayoutManager extends ChangeNotifier implements KeyboardLayoutManager {
  @override
  KeyboardLayout currentLayout = _Layout(LogicalKeyboardKey.keyY);

  @override
  bool get supported => true;

  @override
  Listenable get onLayoutChanged => this;

  void switchToGerman() {
    currentLayout = _Layout(LogicalKeyboardKey.keyZ);
    notifyListeners();
  }
}

void main() {
  const rule = '{"key":"ctrl+shift+z","command":"fixture.target"}';
  const original = '\uFEFF[\r\n'
      '  // Existing shortcut 😀\r\n'
      '  {"key":"f9","command":"fixture.probe"}, // keep inline\r\n'
      ']\r\n';
  test('parity-cfg-11: appends a recording without rewriting JSONC', () {
    final updated = appendRecordedKeybinding(
        original, 'fixture.target', 'ctrl+shift+z', null);
    expect(updated, original.replaceFirst(']\r\n', '  $rule,\r\n]\r\n'));
    expect(decodeJsonc(updated!), hasLength(2));
    expect(
        appendRecordedKeybinding(
            updated, 'fixture.target', 'ctrl+shift+z', null),
        isNull);
    expect(
        appendRecordedKeybinding(
            '[]', 'fixture.target', 'ctrl+shift+z', 'editorTextFocus'),
        '[\n  {"key":"ctrl+shift+z","command":"fixture.target","when":"editorTextFocus"}\n]');
    expect(
        appendRecordedKeybinding('[{"key":"f9"} // inline\n]', 'fixture.target',
            'ctrl+shift+z', null),
        '[{"key":"f9"}, // inline\n  $rule\n]');
    expect(
        () => appendRecordedKeybinding(
            '[', 'fixture.target', 'ctrl+shift+z', null),
        throwsFormatException);
  });

  test('parity-cfg-11: native settings routes respect the desktop', () {
    expect(keyboardSettingsCommands(platform: TargetPlatform.windows), const [
      ('explorer.exe', ['ms-settings:regionlanguage'])
    ]);
    expect(keyboardSettingsCommands(platform: TargetPlatform.macOS), const [
      (
        '/usr/bin/open',
        ['x-apple.systempreferences:com.apple.Keyboard-Settings.extension']
      ),
    ]);
    expect(
        keyboardSettingsCommands(
            platform: TargetPlatform.linux, desktop: 'ubuntu:GNOME'),
        const [
          ('gnome-control-center', ['keyboard']),
        ]);
    expect(
        keyboardSettingsCommands(platform: TargetPlatform.linux, desktop: 'KDE')
            .map((command) => command.$1),
        ['kcmshell6', 'kcmshell5']);
    expect(
        keyboardSettingsCommands(
                platform: TargetPlatform.linux, desktop: 'XFCE')
            .single
            .$1,
        'xfce4-keyboard-settings');
    expect(
        keyboardSettingsCommands(
            platform: TargetPlatform.linux, desktop: 'unknown'),
        isEmpty);
    expect(keyboardSettingsCommands(platform: TargetPlatform.android), isEmpty);
  });

  test('parity-cfg-11: a key without a logical name retains its scan code', () {
    final keys = KeybindingSet.load(platform: TargetPlatform.windows);
    final stroke = keys.recordStroke(const KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.intlBackslash,
      logicalKey: LogicalKeyboardKey.unidentified,
      timeStamp: Duration.zero,
    ));
    expect(stroke?.physical, 'IntlBackslash');
    expect(stroke?.settings, '[IntlBackslash]');
    expect(
        parseChord(stroke!.settings)?.key, PhysicalKeyboardKey.intlBackslash);
    for (final modifier in ['win', 'meta', 'cmd']) {
      expect(parseChord('$modifier+k')!.meta, isTrue);
    }
  });

  setUp(mockNativeDragDrop);
  testWidgets(
    'parity-cfg-11: isolates capture, restores focus, and saves the current layout',
    (tester) async {
      tester.view
        ..physicalSize = const Size(1440, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final temp =
          Directory.systemTemp.createTempSync('alula-cfg11-recording-');
      final workspace = Directory(p.join(temp.path, 'workspace'))..createSync();
      File(p.join(workspace.path, 'fixture.txt')).writeAsStringSync('Start');
      final user = File(p.join(temp.path, 'keybindings.json'))
        ..writeAsStringSync(original);
      final manager = _LayoutManager();
      late CommandService commands;
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: workspace.path,
          sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
          layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
          recentHistoryPath: p.join(temp.path, 'recent.json'),
          keybindingsStore: KeybindingsStore(path: user.path),
          keyboardLayoutManager: manager,
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        manager.dispose();
        await tester.runAsync(() => deleteWatchedFixture(temp));
      });
      await tester.pumpAndSettle();

      final invoked = <String>[];
      for (final id in ['fixture.probe', 'fixture.target']) {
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
      final opened = commands.execute(keybindingsTableCommandId);
      await tester.pumpAndSettle();

      final record =
          find.byKey(const ValueKey('keybindings-table-record-search'));
      final input = find.byKey(const ValueKey('keybindings-table-search'));
      final search = tester.widget<TextField>(input);
      final table = find.byKey(const ValueKey('keybindings-table-navigation'));
      final tableFocus = tester.widget<Focus>(table).focusNode!;
      final dialog = find.byKey(const ValueKey('define-keybinding-capture'));
      final preview = find.byKey(const ValueKey('recorded-keybinding-preview'));
      String recorded() => tester.widget<Text>(preview).data!;

      Future<void> press(
        LogicalKeyboardKey key, {
        bool control = false,
        bool shift = false,
        PhysicalKeyboardKey? physical,
      }) async {
        if (control) {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        }
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(key, physicalKey: physical);
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        if (control) {
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        }
        await tester.pumpAndSettle();
      }

      await tester.tap(record);
      await tester.pumpAndSettle();
      await press(LogicalKeyboardKey.f9);
      expect(search.controller!.text, '"F9"');
      expect(invoked, isEmpty);
      await press(LogicalKeyboardKey.keyK, control: true);
      expect(search.controller!.text, '"F9 Ctrl+K"');
      await press(LogicalKeyboardKey.keyX, control: true);
      expect(search.controller!.text, '"Ctrl+X"');
      await press(LogicalKeyboardKey.escape);
      expect(search.focusNode!.hasPrimaryFocus, isTrue);
      expect(tester.widget<TextField>(input).readOnly, isFalse);
      await tester.tap(record);
      await tester.pumpAndSettle();
      await press(LogicalKeyboardKey.keyK, control: true);
      await press(LogicalKeyboardKey.keyX, control: true);
      expect(search.controller!.text, '"Ctrl+K Ctrl+X"');
      await press(LogicalKeyboardKey.escape);
      expect(invoked, isEmpty);
      expect(user.readAsBytesSync(), utf8.encode(original));

      await tester.enterText(input, '@command:fixture.target');
      await tester.pumpAndSettle();
      await press(LogicalKeyboardKey.arrowDown);
      expect(tableFocus.hasPrimaryFocus, isTrue);
      await press(LogicalKeyboardKey.f2);
      expect(dialog, findsOneWidget);
      await press(LogicalKeyboardKey.keyY,
          control: true, shift: true, physical: PhysicalKeyboardKey.keyY);
      expect(recorded(), 'Ctrl+Shift+Y\n物理键 KeyY\nJSON ctrl+shift+y');
      await press(LogicalKeyboardKey.escape);
      expect(preview, findsNothing);
      expect(dialog, findsOneWidget);
      await press(LogicalKeyboardKey.escape);
      expect(dialog, findsNothing);
      expect(tableFocus.hasPrimaryFocus, isTrue);
      expect(user.readAsBytesSync(), utf8.encode(original));

      manager.switchToGerman();
      await tester.pumpAndSettle();
      await press(LogicalKeyboardKey.f2);
      await press(LogicalKeyboardKey.keyZ,
          control: true, shift: true, physical: PhysicalKeyboardKey.keyY);
      expect(recorded(), 'Ctrl+Shift+Z\n物理键 KeyY\nJSON ctrl+shift+z');
      await press(LogicalKeyboardKey.enter);
      expect(dialog, findsNothing);
      expect(tableFocus.hasPrimaryFocus, isTrue);
      expect(user.readAsBytesSync(),
          utf8.encode(original.replaceFirst(']\r\n', '  $rule,\r\n]\r\n')));
      expect(invoked, isEmpty);

      await press(LogicalKeyboardKey.escape);
      await opened;
      expect(find.byType(KeybindingsTable), findsNothing);
      expect(editor.hasPrimaryFocus, isTrue);
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpAndSettle();
      await press(LogicalKeyboardKey.keyZ,
          control: true, shift: true, physical: PhysicalKeyboardKey.keyY);
      expect(invoked, ['fixture.target']);
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );
}
