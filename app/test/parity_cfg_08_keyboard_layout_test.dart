import 'dart:convert';
import 'dart:io';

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
import 'package:super_native_extensions/raw_keyboard_layout.dart';

import 'helpers/file_paths.dart';

class _Layout extends Fake implements KeyboardLayout {
  _Layout(this.first, this.second);

  final LogicalKeyboardKey first;
  final LogicalKeyboardKey second;

  @override
  LogicalKeyboardKey? getLogicalKeyForPhysicalKey(
    PhysicalKeyboardKey key, {
    bool shift = false,
    bool alt = false,
    bool meta = false,
  }) =>
      switch (key) {
        PhysicalKeyboardKey.keyY => first,
        PhysicalKeyboardKey.keyZ => second,
        PhysicalKeyboardKey.keyX => LogicalKeyboardKey.keyX,
        _ => null,
      };
}

class _LayoutManager extends ChangeNotifier implements KeyboardLayoutManager {
  @override
  KeyboardLayout currentLayout =
      _Layout(LogicalKeyboardKey.keyY, LogicalKeyboardKey.keyZ);

  @override
  bool get supported => true;

  bool get hasSubscribers => hasListeners;

  @override
  Listenable get onLayoutChanged => this;

  void switchToSwissGerman() {
    currentLayout = _Layout(LogicalKeyboardKey.keyZ, LogicalKeyboardKey.keyY);
    notifyListeners();
  }
}

Iterable<TitleMenuItem> _items(Iterable<TitleMenuItem> items) sync* {
  for (final item in items) {
    yield item;
    yield* _items(item.children);
  }
}

void main() {
  test('parity-cfg-08 scan codes retain identity and modifiers', () {
    final physical = parseChord('  CTRL-ShIfT+[keyY]  ')!;
    expect(physical.key, PhysicalKeyboardKey.keyY);
    expect(physical.display, 'Ctrl+Shift+[KeyY]');
    expect(physical, isNot(parseChord('ctrl+shift+y')));
    expect(parseChord('win+[IntlBackslash]')?.key,
        PhysicalKeyboardKey.intlBackslash);
    expect(parseChord('ctrl+[doesNotExist]'), isNull);
    expect(parseChord('ctrl+[KeyY'), isNull);
    expect(parseChordSequence('ctrl+[KeyY] [KeyX]')?.chords.last.key,
        PhysicalKeyboardKey.keyX);
  });

  testWidgets(
    'parity-cfg-08 layout switch updates menu labels and live dispatch',
    (tester) async {
      final directory = Directory.systemTemp.createTempSync('alula-layout-');
      final manager = _LayoutManager();
      final user = File(p.join(directory.path, 'keybindings.json'));
      final original = const JsonEncoder.withIndent('  ').convert([
        {'key': 'Ctrl+Shift+[KeYY]', 'command': togglePanelCommandId},
        {
          'key': 'ctrl+shift+y',
          'command': togglePrimarySideBarVisibilityCommandId
        },
        {'key': 'ctrl+[KeyY] [KeyX]', 'command': focusOpenEditorsViewCommandId},
      ]);
      user.writeAsStringSync(original);
      late CommandService commands;
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          sessionStore:
              SessionStore(path: p.join(directory.path, 'session.json')),
          layoutStore: LayoutStore(path: p.join(directory.path, 'layout.json')),
          keybindingsStore: KeybindingsStore(path: user.path),
          recentHistoryPath: p.join(directory.path, 'recent.json'),
          keyboardLayoutManager: manager,
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        manager.dispose();
        await tester.runAsync(() => deleteWatchedFixture(directory));
      });
      await tester.pumpAndSettle();

      final invoked = <String>[];
      for (final id in [
        togglePanelCommandId,
        togglePrimarySideBarVisibilityCommandId,
        focusOpenEditorsViewCommandId,
      ]) {
        final command = commands.byId(id)!;
        commands.register(Command(
          id: id,
          title: command.title,
          category: command.category,
          run: () async => invoked.add(id),
        ));
      }
      await tester.pumpAndSettle();

      String menuLabel(String id) {
        final titleBar =
            tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar));
        return _items(titleBar.menus.expand((group) => group.$2))
            .firstWhere((item) => item.commandId == id)
            .label;
      }

      Future<void> press(
        LogicalKeyboardKey logical,
        PhysicalKeyboardKey physical, {
        bool shift = true,
      }) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(logical, physicalKey: physical);
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
      }

      expect(menuLabel(togglePanelCommandId), isNot(contains('Ctrl+Shift+Y')));
      expect(menuLabel(togglePrimarySideBarVisibilityCommandId),
          endsWith('Ctrl+Shift+Y'));
      await press(LogicalKeyboardKey.keyY, PhysicalKeyboardKey.keyY);
      expect(invoked, [togglePrimarySideBarVisibilityCommandId]);

      await press(LogicalKeyboardKey.keyY, PhysicalKeyboardKey.keyY,
          shift: false);
      manager.switchToSwissGerman();
      await tester.pumpAndSettle();
      expect(menuLabel(togglePanelCommandId), endsWith('Ctrl+Shift+Z'));
      expect(menuLabel(togglePrimarySideBarVisibilityCommandId),
          endsWith('Ctrl+Shift+Y'));

      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
      await tester.pump();
      expect(invoked, [togglePrimarySideBarVisibilityCommandId]);

      await press(LogicalKeyboardKey.keyZ, PhysicalKeyboardKey.keyY);
      await press(LogicalKeyboardKey.keyY, PhysicalKeyboardKey.keyZ);
      await press(LogicalKeyboardKey.keyZ, PhysicalKeyboardKey.keyY,
          shift: false);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
      await tester.pump();
      expect(invoked, [
        togglePrimarySideBarVisibilityCommandId,
        togglePanelCommandId,
        togglePrimarySideBarVisibilityCommandId,
        focusOpenEditorsViewCommandId,
      ]);
      expect(user.readAsStringSync(), original);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(manager.hasSubscribers, isFalse);
    },
    variant: const TargetPlatformVariant(
        {TargetPlatform.windows, TargetPlatform.linux}),
  );
}
