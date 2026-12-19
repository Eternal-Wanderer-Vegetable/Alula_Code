import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';
import 'package:alula_app/workbench/window_user_data_profiles.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void _write(String path, Object value) {
  final file = File(path)..createSync(recursive: true);
  file.writeAsStringSync(jsonEncode(value), flush: true);
}

void _keys(String path, String? token) => _write(path, [
      {
        'key': 'f8',
        'command': token == null
            ? 'editor.action.insertFinalNewLine'
            : 'editor.action.insertSnippet',
        if (token != null) 'args': {'snippet': token},
      },
    ]);

void _settings(String path, bool visible) => _write(path, {
      'files.exclude': {'profile-marker.txt': !visible},
      'workbench.localHistory.enabled': false,
    });

void main() {
  test('parity-cfg-15: old catalogs, independent resources and reattach',
      () async {
    final temp = Directory.systemTemp.createTempSync('alula-profile-map');
    addTearDown(() => temp.deleteSync(recursive: true));
    final defaults = UserDataProfile.defaultProfile(temp.path);
    final store = UserDataProfileStore(defaults);
    const id = '1234567890abcdef1234567890abcdef';
    _write(store.catalogPath, {
      'version': 1,
      'profiles': [
        {'id': id, 'name': 'A', 'icon': 'book'},
      ],
    });
    final owned = await store.resolveProfile(id);
    expect(owned.useDefaultResources, isEmpty);
    _settings(owned.settingsPath, false);
    _keys(owned.keybindingsPath, 'A');
    _settings(defaults.settingsPath, true);
    _keys(defaults.keybindingsPath, 'Default');

    await Future.wait([
      store.save(
        id: id,
        name: 'A',
        icon: 'book',
        resourceInheritance: {ProfileResource.settings: true},
      ),
      store.save(
        id: id,
        name: 'A',
        icon: 'book',
        resourceInheritance: {ProfileResource.keybindings: true},
      ),
    ]);
    final collected = await store.resolveProfile(id);
    expect(collected.settingsPath, defaults.settingsPath);
    expect(collected.keybindingsPath, defaults.keybindingsPath);
    final selection = File('${defaults.sessionPath}.profile');
    selection.writeAsStringSync(id);
    final window =
        await WindowUserDataProfiles.load(store, defaults.sessionPath);
    final bindings = KeybindingsStore(profile: window.current);
    expect(bindings.profileDirectory, owned.location);
    expect(bindings.userSettingsPath, defaults.settingsPath);
    expect(bindings.resolvePath(), defaults.keybindingsPath);

    final renamed = await store.save(
      id: id,
      name: 'Renamed A',
      icon: 'code',
      resourceInheritance: {ProfileResource.settings: false},
    );
    expect(renamed.settingsPath, owned.settingsPath);
    expect(renamed.keybindingsPath, defaults.keybindingsPath);
    final detached = await store.save(
      id: id,
      name: 'Renamed A',
      icon: 'code',
      resourceInheritance: {ProfileResource.keybindings: false},
    );
    expect(detached.settingsPath, owned.settingsPath);
    expect(detached.keybindingsPath, owned.keybindingsPath);
    expect(File(detached.settingsPath).readAsStringSync(), contains('false'));
    expect(File(detached.keybindingsPath).readAsStringSync(), contains('"A"'));
  });

  testWidgets(
      'parity-cfg-15: sharing changes effective settings and key dispatch independently',
      (tester) async {
    mockNativeDragDrop();
    final temp = Directory.systemTemp.createTempSync('alula-profile-resources');
    final root = Directory(p.join(temp.path, 'work'))..createSync();
    File(p.join(root.path, 'profile-marker.txt')).writeAsStringSync('marker');
    final doc = File(p.join(root.path, 'sample.txt'))..writeAsStringSync('');
    final defaults =
        UserDataProfile.defaultProfile(p.join(temp.path, 'config'));
    final profiles = UserDataProfileStore(defaults);
    final profileA = (await tester.runAsync(
      () => profiles.save(name: 'A profile', icon: 'book'),
    ))!;
    final profileB = (await tester.runAsync(
      () => profiles.save(name: 'B profile', icon: 'code'),
    ))!;
    _settings(defaults.settingsPath, true);
    _keys(defaults.keybindingsPath, 'DEFAULT');
    _settings(profileA.settingsPath, false);
    _keys(profileA.keybindingsPath, 'A');
    _settings(profileB.settingsPath, true);
    _keys(profileB.keybindingsPath, null);
    final ownedSettings = File(profileA.settingsPath).readAsBytesSync();
    final ownedKeys = File(profileA.keybindingsPath).readAsBytesSync();

    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Future<void> unmount() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }

    addTearDown(() async {
      await unmount();
      for (var attempt = 0;; attempt++) {
        try {
          if (await temp.exists()) await temp.delete(recursive: true);
          break;
        } on FileSystemException {
          if (!Platform.isWindows || attempt == 9) rethrow;
          await tester.pump(const Duration(milliseconds: 50));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      }
    });

    late CommandService commands;
    late KeybindingsStore keys;
    var mountOrdinal = 0;
    Future<void> mount(UserDataProfile profile) async {
      final journal = p.join(temp.path, 'session-${++mountOrdinal}.json');
      File('$journal.profile').writeAsStringSync(profile.id);
      final window = (await tester.runAsync(
        () => WindowUserDataProfiles.load(profiles, journal),
      ))!;
      keys = KeybindingsStore(profile: window.current);
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: root.path,
          layoutStore: LayoutStore(path: '$journal.layout'),
          sessionStore: SessionStore(path: journal),
          keybindingsStore: keys,
          windowProfiles: window,
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      await tester.pumpAndSettle();
    }

    final markerRow = find.text('profile-marker.txt');
    final modal = find.byKey(const ValueKey('modal-editor-dialog'));
    final editor = find.byKey(const ValueKey('rust-bounded-text-input'));
    String activeText() => tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first)
        .inputWindow
        .document
        .resync()
        .content;

    Future<void> waitFor(bool Function() ready) async {
      for (var attempt = 0; attempt < 75; attempt++) {
        await tester.pumpAndSettle();
        if (ready()) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      fail('Profile presentation did not catch up to its resources.');
    }

    Future<void> applyShare(bool settings, bool keybindings) async {
      unawaited(commands.execute('workbench.profiles.actions.manageProfiles'));
      await waitFor(() => find.text('编辑名称和图标').evaluate().isNotEmpty);
      await tester.tap(find.text('编辑名称和图标'));
      await tester.pumpAndSettle();
      for (final (name, expected) in [
        ('settings', settings),
        ('keybindings', keybindings)
      ]) {
        final choice = find.byKey(ValueKey('profile-use-default-$name'));
        await tester.ensureVisible(choice);
        if (tester.widget<CheckboxListTile>(choice).value != expected) {
          await tester.tap(choice);
          await tester.pumpAndSettle();
        }
      }
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      final settingsPath =
          settings ? defaults.settingsPath : profileA.settingsPath;
      final keysPath =
          keybindings ? defaults.keybindingsPath : profileA.keybindingsPath;
      await waitFor(() =>
          keys.userSettingsPath == settingsPath &&
          keys.resolvePath() == keysPath);
      await waitFor(
          () => find.widgetWithText(FilledButton, '保存').evaluate().isEmpty);
      await waitFor(() =>
          find.text(settingsPath).evaluate().isNotEmpty &&
          find.text(keysPath).evaluate().isNotEmpty);
      await tester.tap(find.byKey(const ValueKey('modal-editor-close')));
      await tester.pumpAndSettle();
    }

    Future<void> dispatch(String expected) async {
      await tester.tap(find.text(p.basename(doc.path)).first);
      await tester.pumpAndSettle();
      await tester.showKeyboard(editor);
      for (var attempt = 0; attempt < 40; attempt++) {
        await tester.enterText(editor, '');
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.f8);
        await tester.pumpAndSettle();
        if (activeText() == expected) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 75));
      }
      expect(activeText(), expected, reason: 'F8 should use the effective resource');
    }

    await mount(profileA);
    expect(markerRow, findsNothing);
    await dispatch('A');
    await applyShare(true, false);
    await waitFor(() => markerRow.evaluate().isNotEmpty);
    await dispatch('A');
    unawaited(commands.execute('workbench.action.openSettingsJson'));
    final settingsEditor =
        find.descendant(of: modal, matching: find.byType(RustTextInputField));
    await waitFor(() => settingsEditor.evaluate().isNotEmpty);
    expect(
        tester
            .widget<RustTextInputField>(settingsEditor)
            .inputWindow
            .document
            .resync()
            .content,
        File(defaults.settingsPath).readAsStringSync());
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    _settings(defaults.settingsPath, false);
    await waitFor(() => markerRow.evaluate().isEmpty);
    _settings(defaults.settingsPath, true);
    await waitFor(() => markerRow.evaluate().isNotEmpty);

    await applyShare(false, true);
    await waitFor(() => markerRow.evaluate().isEmpty);
    await dispatch('DEFAULT');
    _keys(defaults.keybindingsPath, 'DEFAULT HOT RELOAD');
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pumpAndSettle();
    await dispatch('DEFAULT HOT RELOAD');

    unawaited(commands.execute('workbench.action.openGlobalKeybindingsFile'));
    await waitFor(() => activeText().contains('DEFAULT HOT RELOAD'));
    expect(modal, findsNothing);

    await unmount();
    await mount(profileB);
    await waitFor(() => markerRow.evaluate().isNotEmpty);
    await dispatch('\n');
    await unmount();
    await mount(profileA);
    expect(markerRow, findsNothing);
    await dispatch('DEFAULT HOT RELOAD');
    await applyShare(false, false);
    await dispatch('A');
    expect(File(profileA.settingsPath).readAsBytesSync(), ownedSettings);
    expect(File(profileA.keybindingsPath).readAsBytesSync(), ownedKeys);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}
