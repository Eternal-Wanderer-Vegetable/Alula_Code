import 'dart:convert';
import 'dart:io';

import 'package:alula_app/configuration/configuration_defaults.dart';
import 'package:alula_app/configuration/configuration_layers.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/profile_settings.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/settings_json_schema.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';
import 'package:alula_app/workbench/window_user_data_profiles.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

const _size = 'editor.fontSize';
const _tab = 'editor.tabSize';

Finder _key(String key) => find.byKey(ValueKey(key));

void main() => profileSettingsTests();

void profileSettingsTests({bool desktop = false}) {
  test('parity-cfg-15 profile override order, absence, and JSON source', () {
    const sharedKey = 'files.exclude';
    const missing = 'editor.insertSpaces';
    const defaults = <String, Object?>{
      applySettingsToAllProfilesKey: [sharedKey, _size, missing],
      sharedKey: {'default.txt': true},
      '[dart][rust]': {_size: 20},
      '[dart][python]': {_size: 21},
      '[typescript]': {_size: 28},
    };
    const local = <String, Object?>{
      applySettingsToAllProfilesKey: [_tab],
      sharedKey: {'local.txt': true},
      missing: false,
      '[dart][python]': {_size: 30, _tab: 7},
      '[dart][rust]': {_size: 31, _tab: 8},
      '[typescript]': {_tab: 9},
    };
    final shared = sharedProfileSettingKeys(defaults);
    final layers = ConfigurationLayers(
      user: resolveProfileSettings(local, defaults, shared),
      workspace: const {missing: false},
      sharedUserOverrides: (keys: shared, settings: defaults),
    );
    expect(layers.user[sharedKey], {'default.txt': true});
    expect(layers.user, isNot(contains(missing)));
    expect(layers.getValue(missing), false);
    expect(layers.getValue(_size, languageId: 'dart'), 21);
    expect(layers.getValue(_tab, languageId: 'dart'), 8);
    expect(layers.configuredKeys(ConfigurationLayer.user, languageId: 'dart'),
        {_size, _tab});
    expect(sharedProfileSettingKeys({applySettingsToAllProfilesKey: true}),
        isEmpty);

    const namedJson = '{"editor.fontSize":30,"editor.tabSize":7,'
        '"[dart]":{"editor.fontSize":31}}';
    final diagnostics = SettingsJsonSchema(
            SettingsDocumentScope.user, ConfigurationDefaults.current,
            sharedProfileKeys: shared)
        .diagnostics(namedJson);
    expect(diagnostics.map((finding) => finding.code), [
      'shared-profile',
      'shared-profile',
    ]);
    expect(
        SettingsJsonSchema(
                SettingsDocumentScope.user, ConfigurationDefaults.current)
            .diagnostics(namedJson),
        isEmpty);
  });

  testWidgets('parity-cfg-15 shares one Settings row and routes its writes',
      (tester) async {
    if (desktop) {
      tester.testTextInput.register();
      addTearDown(tester.testTextInput.unregister);
    } else {
      mockNativeDragDrop();
    }
    final temp = Directory.systemTemp.createTempSync('alula-profile-key');
    final root = Directory(p.join(temp.path, 'workspace'))..createSync();
    final defaults =
        UserDataProfile.defaultProfile(p.join(temp.path, 'config'));
    final store = UserDataProfileStore(defaults);
    final a = (await tester.runAsync(
      () => store.save(name: 'A profile', icon: 'book'),
    ))!;
    final b = (await tester.runAsync(
      () => store.save(name: 'B profile', icon: 'code'),
    ))!;

    File file(UserDataProfile profile) => File(profile.settingsPath);
    Map<String, Object?> read(UserDataProfile profile) =>
        decodeJsonc(file(profile).readAsStringSync()) as Map<String, Object?>;
    void write(UserDataProfile profile, String source) {
      file(profile)
        ..createSync(recursive: true)
        ..writeAsStringSync(source, flush: true);
    }

    const aText = '{"editor.fontSize":21,"editor.tabSize":3}';
    const bText = '{"editor.fontSize":27,"editor.tabSize":6}';
    write(
        defaults,
        '\uFEFF{\r\n  // 默认档案 🧭\r\n'
        '  "editor.fontSize":15,\r\n  "editor.tabSize":9,\r\n}\r\n');
    write(a, aText);
    write(b, bText);

    if (!desktop) {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }
    Future<void> unmount() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      await tester.pumpAndSettle();
    }

    addTearDown(() async {
      await unmount();
      for (var attempt = 0;; attempt++) {
        try {
          if (await temp.exists()) await temp.delete(recursive: true);
          break;
        } on FileSystemException {
          if (!Platform.isWindows || attempt == 19) rethrow;
          await tester.pump(const Duration(milliseconds: 50));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
      }
    });

    late CommandService commands;
    Future<void> mount(UserDataProfile profile) async {
      final journal = p.join(temp.path, '${profile.id}.session');
      File('$journal.profile').writeAsStringSync(profile.id);
      final window = (await tester.runAsync(
        () => WindowUserDataProfiles.load(store, journal),
      ))!;
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: root.path,
          layoutStore: LayoutStore(path: '$journal.layout'),
          sessionStore: SessionStore(path: journal),
          keybindingsStore: KeybindingsStore(profile: window.current),
          windowProfiles: window,
          onCommandServiceReady: (service) => commands = service,
          readConfigurationPolicy: (_) => null,
        ),
      ));
      await tester.pumpAndSettle();
      expect(window.current.id, profile.id);
    }

    Future<void> command(String id, {Object? arguments}) async {
      expect(await commands.execute(id, arguments: arguments),
          CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    Future<void> show(String key, {String language = ''}) async {
      final search = _key('settings-search');
      if (search.evaluate().isEmpty) {
        await command('workbench.action.openSettings2');
      }
      await tester.enterText(search, '@id:$key $language');
      await tester.pumpAndSettle();
      expect(_key('settings-row-$key'), findsOneWidget);
    }

    void expectValue(String key, int value, {bool shared = false}) {
      expect(tester.widget<Text>(_key('settings-value-$key')).data,
          '有效值 · $value');
      final source = tester.widget<Text>(_key('settings-source-$key')).data;
      expect(source?.contains('默认档案（所有配置档案）'), shared);
    }

    Future<void> toggle({required bool wasShared}) async {
      await tester.tap(_key('settings-menu-$_size'));
      await tester.pumpAndSettle();
      final item = _key('settings-action-share-profiles');
      expect(tester.widget<CheckedPopupMenuItem>(item).checked, wasShared);
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    Future<void> waitForValue(String key, int value) async {
      for (var attempt = 0; attempt < 60; attempt++) {
        await tester.pumpAndSettle();
        if (find.text('有效值 · $value').evaluate().isNotEmpty) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      fail('Setting $key did not reload with value $value.');
    }

    await mount(a);
    await show(_size);
    expectValue(_size, 21);
    await toggle(wasShared: false);
    expectValue(_size, 21, shared: true);
    expect(read(defaults)[applySettingsToAllProfilesKey], [_size]);
    expect(read(defaults)[_size], 21);
    expect(file(defaults).readAsStringSync(), contains('// 默认档案 🧭\r\n'));
    expect(file(defaults).readAsBytesSync().take(3), [0xef, 0xbb, 0xbf]);
    expect(file(a).readAsStringSync(), aText);
    await unmount();

    await mount(b);
    await show(_tab);
    expectValue(_tab, 6);
    await show(_size);
    expectValue(_size, 21, shared: true);
    final sizeControl = _key('settings-control-$_size');
    await tester.enterText(sizeControl, '31');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await waitForValue(_size, 31);
    expect(read(defaults)[_size], 31);
    expect(file(b).readAsStringSync(), bText);

    await show(_size, language: '@lang:dart');
    await tester.tap(_key('settings-json-$_size'));
    await tester.pumpAndSettle();
    expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is RustTextInputField &&
              widget.inputWindow.document.resync().content.contains('默认档案 🧭'),
        ),
        findsOneWidget);
    final updated = file(defaults)
        .readAsStringSync()
        .replaceFirst('"editor.fontSize":31', '"editor.fontSize":33');
    write(defaults, '\uFEFF$updated');
    await show(_size);
    await waitForValue(_size, 33);
    expectValue(_size, 33, shared: true);
    await unmount();

    await mount(defaults);
    await show(_size);
    expectValue(_size, 33, shared: true);
    await show(_tab);
    expectValue(_tab, 9);
    await unmount();

    await mount(a);
    await show(_size);
    expectValue(_size, 33, shared: true);
    await toggle(wasShared: true);
    expectValue(_size, 21);
    expect(read(defaults), isNot(contains(applySettingsToAllProfilesKey)));
    expect(read(defaults)[_size], 33);
    expect(file(a).readAsStringSync(), aText);
    await show(_tab);
    expectValue(_tab, 3);
    await unmount();

    await mount(b);
    await show(_size);
    expectValue(_size, 27);
    await show(_tab);
    expectValue(_tab, 6);
    expect(file(b).readAsStringSync(), bText);
  });
}
