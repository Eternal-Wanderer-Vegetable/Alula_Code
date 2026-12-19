import 'dart:async';
import 'dart:io';

import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/profile_extension_state.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';
import 'package:alula_app/workbench/window_user_data_profiles.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

const _mixed = {
  ProfileResource.settings: ProfileCopyChoice.copy,
  ProfileResource.keybindings: ProfileCopyChoice.inherit,
  ProfileResource.snippets: ProfileCopyChoice.copy,
  ProfileResource.tasks: ProfileCopyChoice.empty,
  ProfileResource.globalState: ProfileCopyChoice.inherit,
  ProfileResource.extensions: ProfileCopyChoice.copy,
};
const _local = ProfileExtensionSelection(id: 'demo.profile', version: '1.3.0');
const _default =
    ProfileExtensionSelection(id: 'demo.default', version: '2.0.0');

File _write(String path, String content) => File(path)
  ..createSync(recursive: true)
  ..writeAsStringSync(content, flush: true);
String _read(String path) => File(path).readAsStringSync();
String _userSnippet(UserDataProfile profile,
        [String filename = 'javascript.json']) =>
    p.join(profile.snippetsDirectory, filename);
Finder _key(String key) => find.byKey(ValueKey(key));

void main() => profileCopyTests();

void profileCopyTests({bool desktop = false}) {
  test('parity-cfg-14 parity-cfg-15 profile copies resolve all six resources',
      () async {
    final temp = Directory.systemTemp.createTempSync('alula-profile-copy');
    addTearDown(() => temp.deleteSync(recursive: true));
    final defaults = UserDataProfile.defaultProfile(temp.path);
    final store = UserDataProfileStore(defaults);
    final a = await store.save(name: 'Alpha', icon: 'code');
    final settings =
        _write(a.settingsPath, '\ufeff{\r\n  "editor.fontSize": 22\r\n}\r\n');
    final settingsBytes = settings.readAsBytesSync();
    _write(defaults.settingsPath, '{"editor.fontSize":12}');
    _write(a.keybindingsPath, '[{"key":"f5","command":"alpha"}]');
    _write(defaults.keybindingsPath, '[{"key":"f6","command":"default"}]');
    _write(_userSnippet(a), '{"Alpha":{"body":"from A"}}');
    _write(_userSnippet(a, 'global.code-snippets'),
        '{"Alpha":{"body":"global A"}}');
    _write(_userSnippet(a, 'metadata.txt'), 'skip');
    _write(_userSnippet(defaults), '{"Base":{"body":"from default"}}');
    _write(a.tasksPath, '{"version":"2.0.0","tasks":[]}');
    _write(a.uiStatePath,
        '{"version":1,"storage":{"workbench.panel.alignment":"right"}}');
    _write(defaults.uiStatePath,
        '{"version":1,"storage":{"workbench.panel.alignment":"left"}}');
    final session = _write(a.sessionPath, 'window only');
    await store.setExtensionEnabled(a.id, _local, false);
    await store.setExtensionEnabled(defaults.id, _default, true);

    final b = await store.copyProfile(
      sourceId: a.id,
      name: ' Mixed ',
      icon: a.icon,
      choices: _mixed,
    );
    expect(b.name, 'Mixed');
    expect(b.id, isNot(a.id));
    expect(b.icon, a.icon);
    expect(File(b.settingsPath).readAsBytesSync(), settingsBytes);
    expect(b.keybindingsPath, defaults.keybindingsPath);
    expect(_read(_userSnippet(b)), contains('from A'));
    expect(
        _read(_userSnippet(b, 'global.code-snippets')), contains('global A'));
    expect(File(_userSnippet(b, 'metadata.txt')).existsSync(), isFalse);
    expect(File(b.tasksPath).existsSync(), isFalse);
    expect(b.uiStatePath, defaults.uiStatePath);
    expect(File(b.sessionPath).existsSync(), isFalse);
    expect(session.readAsStringSync(), 'window only');
    final bExtensions = await store.loadExtensions(b.id);
    expect(bExtensions.selection(_local.id)?.version, '1.3.0');
    expect(bExtensions.isEnabled(_local.id), isFalse);
    expect(bExtensions.selection(_default.id), isNull);

    final c = await store.copyProfile(
      sourceId: a.id,
      name: 'Other mixed',
      icon: a.icon,
      choices: const {
        ProfileResource.settings: ProfileCopyChoice.inherit,
        ProfileResource.keybindings: ProfileCopyChoice.copy,
        ProfileResource.snippets: ProfileCopyChoice.inherit,
        ProfileResource.tasks: ProfileCopyChoice.copy,
        ProfileResource.globalState: ProfileCopyChoice.copy,
        ProfileResource.extensions: ProfileCopyChoice.inherit,
      },
    );
    expect(c.settingsPath, defaults.settingsPath);
    expect(_read(c.keybindingsPath), contains('"alpha"'));
    expect(c.snippetsDirectory, defaults.snippetsDirectory);
    expect(_read(c.tasksPath), _read(a.tasksPath));
    expect(_read(c.uiStatePath), contains('"right"'));
    expect((await store.loadExtensions(c.id)).isEnabled(_default.id), isTrue);

    final byEffectiveSource = await store.copyProfile(
      sourceId: b.id,
      name: 'From inherited resources',
      icon: b.icon,
      choices: const {
        ProfileResource.keybindings: ProfileCopyChoice.copy,
        ProfileResource.globalState: ProfileCopyChoice.copy,
      },
    );
    expect(_read(byEffectiveSource.keybindingsPath), contains('"default"'));
    expect(_read(byEffectiveSource.uiStatePath), contains('"left"'));

    _write(a.settingsPath, '{"editor.fontSize": 33}');
    _write(_userSnippet(a), '{"A":{"body":"updated A"}}');
    _write(a.tasksPath, '{"version":"2.0.0","tasks":[{"label":"new A"}]}');
    _write(a.uiStatePath,
        '{"version":1,"storage":{"workbench.panel.alignment":"center"}}');
    _write(defaults.keybindingsPath, '[{"key":"f7","command":"base changed"}]');
    _write(defaults.uiStatePath,
        '{"version":1,"storage":{"workbench.panel.alignment":"justify"}}');
    await store.setExtensionEnabled(a.id, _local, true);
    await store.setExtensionEnabled(c.id, _default, false);

    final reopened = UserDataProfileStore(defaults);
    final loadedB = await reopened.resolveProfile(b.id);
    expect(File(loadedB.settingsPath).readAsBytesSync(), settingsBytes);
    expect(_read(_userSnippet(loadedB)), contains('from A'));
    expect(_read(loadedB.keybindingsPath), contains('base changed'));
    expect(_read(loadedB.uiStatePath), contains('"justify"'));
    expect(_read(c.tasksPath), isNot(contains('new A')));
    expect(_read(c.uiStatePath), contains('"right"'));
    expect(_read(byEffectiveSource.keybindingsPath), contains('"default"'));
    expect(_read(byEffectiveSource.uiStatePath), contains('"left"'));
    expect((await reopened.loadExtensions(b.id)).isEnabled(_local.id), isFalse);
    expect((await reopened.loadExtensions(defaults.id)).isEnabled(_default.id),
        isFalse);
    final detached = await reopened.save(
        id: c.id,
        name: c.name,
        icon: c.icon,
        resourceInheritance: {ProfileResource.extensions: false});
    expect((await reopened.loadExtensions(detached.id)).selection(_default.id),
        isNull);

    final empty = await reopened.copyProfile(
      sourceId: defaults.id,
      name: 'Empty copy',
      icon: defaults.icon,
      choices: const {},
    );
    expect(empty.useDefaultResources, isEmpty);
    expect(File(empty.settingsPath).existsSync(), isFalse);
    expect((await reopened.loadExtensions(empty.id)).ids, isEmpty);
  });

  test(
      'parity-cfg-14 copy failure and concurrent duplicate leave no partial profile',
      () async {
    final temp =
        Directory.systemTemp.createTempSync('alula-profile-copy-failure');
    addTearDown(() => temp.deleteSync(recursive: true));
    final store =
        UserDataProfileStore(UserDataProfile.defaultProfile(temp.path));
    final source = await store.save(name: 'Source', icon: 'code');
    final sourceBytes =
        _write(source.settingsPath, '{"editor.fontSize":22}').readAsBytesSync();
    Directory(source.tasksPath).createSync();
    final catalog = File(store.catalogPath);
    final before = catalog.readAsBytesSync();
    final resourceRoot = Directory(p.dirname(source.location));
    List<String> folders() =>
        resourceRoot.listSync().map((entry) => p.basename(entry.path)).toList()
          ..sort();
    final beforePaths = folders();
    Future<UserDataProfile> tryCopy(
            String name, Map<ProfileResource, ProfileCopyChoice> choices) =>
        store.copyProfile(
            sourceId: source.id,
            name: name,
            icon: source.icon,
            choices: choices);

    await expectLater(tryCopy('Source', _mixed), throwsFormatException);
    await expectLater(
        tryCopy('Broken', const {
          ProfileResource.settings: ProfileCopyChoice.copy,
          ProfileResource.tasks: ProfileCopyChoice.copy,
        }),
        throwsA(isA<FileSystemException>()));
    expect(catalog.readAsBytesSync(), before);
    expect(folders(), beforePaths);
    expect(File(source.settingsPath).readAsBytesSync(), sourceBytes);

    Future<String> createOnce() async {
      try {
        return (await tryCopy('Retried', _mixed)).id;
      } on FormatException {
        return 'duplicate';
      }
    }

    final results = await Future.wait([createOnce(), createOnce()]);
    expect(results.where((id) => id == 'duplicate'), hasLength(1));
    final id = results.singleWhere((id) => id != 'duplicate');
    expect(folders(), unorderedEquals([...beforePaths, id]));
    expect((await store.load()).where((row) => row.name == 'Retried'),
        hasLength(1));
  });

  testWidgets(
      'parity-cfg-14 copy preview cancels and a new profile can be opened',
      (tester) async {
    if (desktop) {
      tester.testTextInput.register();
      addTearDown(tester.testTextInput.unregister);
    } else {
      mockNativeDragDrop();
      tester.view.physicalSize = const Size(1440, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }
    final temp =
        Directory.systemTemp.createTempSync('alula-profile-copy-editor');
    final root = Directory(p.join(temp.path, 'project'))..createSync();
    final marker =
        _write(p.join(root.path, 'profile-copy-marker.txt'), 'project bytes');
    final defaults =
        UserDataProfile.defaultProfile(p.join(temp.path, 'config'));
    final store = UserDataProfileStore(defaults);
    final a = (await tester
        .runAsync(() => store.save(name: 'Source A', icon: 'code')))!;
    final b = (await tester
        .runAsync(() => store.save(name: 'Source B', icon: 'book')))!;
    _write(
        a.settingsPath, '{"files.exclude":{"profile-copy-marker.txt":false}}');
    _write(
        b.settingsPath, '{"files.exclude":{"profile-copy-marker.txt":true}}');
    _write(defaults.keybindingsPath, '[]');
    _write(b.tasksPath, '{"version":"2.0.0","tasks":[]}');
    final journal = p.join(temp.path, 'session.json');
    final workspace = workspaceProfileKey(root.path, workspaceFile: false);
    final catalogBefore = File(store.catalogPath).readAsBytesSync();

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
    var restarts = 0;
    Future<UserDataProfile> mount() async {
      final window = (await tester.runAsync(() =>
          WindowUserDataProfiles.load(store, journal, workspace: workspace)))!;
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: root.path,
          layoutStore: LayoutStore(path: '$journal.layout'),
          sessionStore: SessionStore(path: journal),
          keybindingsStore: KeybindingsStore(profile: window.current),
          windowProfiles: window,
          restartWorkbenchWindow: () async {
            restarts++;
          },
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      await tester.pumpAndSettle();
      return window.current;
    }

    Future<void> waitFor(bool Function() ready, String condition) async {
      for (var attempt = 0; attempt < 150; attempt++) {
        await tester.pump(const Duration(milliseconds: 25));
        if (ready()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
      }
      fail('Timed out waiting for $condition');
    }

    final openCopy = _key('profile-copy-open');
    final sourceField = _key('profile-copy-source');
    final name = _key('profile-name');
    final create = find.widgetWithText(FilledButton, '创建副本');
    final projectRow = find.text(p.basename(marker.path));

    expect((await mount()).id, defaults.id);
    await waitFor(
        () => projectRow.evaluate().isNotEmpty, 'default project marker');
    unawaited(commands.execute('workbench.profiles.actions.manageProfiles'));
    await waitFor(
        () =>
            openCopy.evaluate().isNotEmpty &&
            tester.widget<TextButton>(openCopy).onPressed != null,
        'Profiles editor');
    await tester.pumpAndSettle();

    Future<void> preview() async {
      await tester.tap(openCopy);
      await tester.pumpAndSettle();
      expect(sourceField, findsOneWidget);
    }

    Future<void> choose(Finder field, String text) async {
      await tester.ensureVisible(field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text(text).last);
      await tester.pumpAndSettle();
    }

    await preview();
    expect(tester.widget<TextField>(name).controller?.text, '默认（副本）');
    await choose(sourceField, b.name);
    expect(tester.widget<TextField>(name).controller?.text, 'Source B（副本）');
    await tester.tap(find.widgetWithText(TextButton, '取消'));
    await tester.pumpAndSettle();
    expect(File(store.catalogPath).readAsBytesSync(), catalogBefore);

    await preview();
    await choose(sourceField, b.name);
    await tester.enterText(name, a.name);
    await tester.tap(create);
    await waitFor(() => find.textContaining('已存在').evaluate().isNotEmpty,
        'duplicate name');
    expect(File(store.catalogPath).readAsBytesSync(), catalogBefore);
    await tester.ensureVisible(name);
    await tester.enterText(name, 'Chosen Copy');
    await choose(_key('profile-copy-keybindings'), '使用默认档案');
    await choose(_key('profile-copy-tasks'), '留空');
    await tester.tap(create);
    await waitFor(
        () =>
            find.text('Chosen Copy').evaluate().isNotEmpty &&
            sourceField.evaluate().isEmpty,
        'new profile');
    final copied = (await tester.runAsync(store.load))!
        .singleWhere((e) => e.name == 'Chosen Copy');
    expect(_read(copied.settingsPath), _read(b.settingsPath));
    expect(copied.keybindingsPath, defaults.keybindingsPath);
    expect(File(copied.tasksPath).existsSync(), isFalse);
    await tester.ensureVisible(find.text('在此窗口使用'));
    await tester.tap(find.text('在此窗口使用'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '重新加载'));
    await waitFor(() => restarts == 1, 'new profile restart');
    await unmount();
    expect((await mount()).id, copied.id);
    final noted =
        await tester.runAsync(() => store.resolveWorkspace(workspace));
    expect(noted?.id, copied.id);
    await tester.pumpAndSettle();
    expect(projectRow, findsNothing);
    expect(marker.readAsStringSync(), 'project bytes');
    expect(_read(b.tasksPath), contains('"tasks":[]'));
  });
}
