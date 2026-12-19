import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/code_profile_export.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/profile_ui_state.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/user_data_profile.dart';
import 'package:alula_app/workbench/user_data_profile_store.dart';
import 'package:alula_app/workbench/window_user_data_profiles.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

const _settings = '\uFEFF{\r\n  // profile 😀\r\n  "editor.fontSize": 19,\r\n'
    '  "php.validate.executablePath": "machine one",\r\n'
    '  "php.validate.executablePath": "machine two",\r\n}\r\n';
const _sourceKeys = '[{"key":"f8","command":"editor.action.insertSnippet"}]';
const _snippets = '{"Demo":{"prefix":"lab","body":"profile 😀"}}';
const _tasks = '{"version":"2.0.0","tasks":[{"label":"Profile Task"}]}';
const _refs = '[{"identifier":{"id":"demo.requirement","uuid":"test"},'
    '"preRelease":true,"version":"1.5.0","disabled":true}]';
const _portableResources = {
  'settings',
  'keybindings',
  'snippets',
  'tasks',
  'globalState',
  'extensions',
};

Finder _key(String key) => find.byKey(ValueKey(key));

File _write(String path, String contents) => File(path)
  ..createSync(recursive: true)
  ..writeAsStringSync(contents, flush: true);

Map<String, Object?> _object(String source) =>
    jsonDecode(source) as Map<String, Object?>;

Map<String, Object?> _resource(
        Map<String, Object?> template, String resource) =>
    _object(template[resource]! as String);

Future<void> _seed(UserDataProfileStore store, UserDataProfile profile) async {
  _write(profile.settingsPath, _settings);
  _write(profile.keybindingsPath, _sourceKeys);
  _write(profile.tasksPath, _tasks);
  _write(p.join(profile.snippetsDirectory, 'javascript.json'), _snippets);
  _write(p.join(profile.snippetsDirectory, 'notes.txt'), 'local only');
  _write(profile.sessionPath, 'DIRTY_SESSIONS_NEVER_EXPORT');
  await ProfileUiStateFile(profile.uiStatePath).write(captureProfileUiState({
    'panelAlignment': 'right',
    'activityBarAccountsVisible': false,
    'activityBarOrder': ['git', 'outline', 'explorer', 'search'],
    'activityBarPinned': ['explorer', 'git'],
    'sidebarViewLocations': {'search': 'secondary', 'git': 'panel'},
    'activityBarBadgesDisabled': ['git'],
    'problemsBadgeHidden': true,
    'panelGroupPaneWeights': {'unrelated': 2},
  }));
  await store.importExtensions(profile.id, _refs);
}

void main() => profileExportTests();

void profileExportTests({bool desktop = false}) {
  test('parity-cfg-16 encodes all selected fields in the pinned profile format',
      () async {
    final temp = Directory.systemTemp.createTempSync('alula-export-format');
    addTearDown(() => temp.deleteSync(recursive: true));
    final defaults = UserDataProfile.defaultProfile(temp.path);
    final store = UserDataProfileStore(defaults);
    final profile = await store.save(name: 'Portable Demo', icon: 'book');
    await _seed(store, profile);
    final full = await renderCodeProfile(
        store, profile.id, ProfileResource.values.toSet());
    final template = _object(full);
    expect(template.keys,
        unorderedEquals({'name', 'icon', ..._portableResources}));
    expect(template['name'], 'Portable Demo');
    expect(template['icon'], 'book');
    final embeddedSettings =
        _resource(template, 'settings')['settings'] as String;
    expect(embeddedSettings, startsWith('\uFEFF{\r\n  // profile 😀\r\n'));
    expect(embeddedSettings, contains('"editor.fontSize": 19'));
    expect(embeddedSettings, isNot(contains('machine')));
    expect(_resource(template, 'keybindings'), {
      'platform': Platform.isWindows
          ? 3
          : Platform.isMacOS
              ? 1
              : 2,
      'keybindings': _sourceKeys,
    });
    expect(_resource(template, 'tasks'), {'tasks': _tasks});
    expect(_resource(template, 'snippets'), {
      'snippets': {'javascript.json': _snippets}
    });
    expect(jsonDecode(template['extensions']! as String), jsonDecode(_refs));
    final storage =
        _resource(template, 'globalState')['storage']! as Map<String, Object?>;
    expect(storage['workbench.panel.alignment'], 'right');
    expect(storage['workbench.activity.showAccounts'], 'false');
    final pins =
        jsonDecode(storage['workbench.activity.pinnedViewlets2']! as String);
    expect(pins, [
      {'id': 'workbench.view.scm', 'pinned': true, 'order': 0, 'visible': true},
      {
        'id': 'workbench.view.explorer',
        'pinned': true,
        'order': 1,
        'visible': true
      },
      {
        'id': 'workbench.view.search',
        'pinned': false,
        'order': 2,
        'visible': false
      },
    ]);
    final views = _object(storage['views.customizations']! as String);
    expect(views['viewContainerLocations'], {
      'workbench.view.search': 2,
      'workbench.view.scm': 1,
    });
    expect(views['viewContainerBadgeEnablementStates'],
        {'workbench.view.scm': false});
    final alula = _object(storage[alulaProfileUiStorageKey]! as String);
    expect(
        (alula['views.customizations']! as Map)['problemsBadgeHidden'], isTrue);
    expect(full, isNot(contains('DIRTY_SESSIONS_NEVER_EXPORT')));
    expect(full, isNot(contains('panelGroupPaneWeights')));

    final partial = await renderCodeProfile(store, profile.id, {
      ProfileResource.settings,
      ProfileResource.extensions,
    });
    expect(_object(partial).keys,
        unorderedEquals(['name', 'icon', 'settings', 'extensions']));
    _write(profile.tasksPath, 'A' * (2 * 1024 * 1024 + 1));
    await expectLater(
      renderCodeProfile(store, profile.id, {ProfileResource.tasks}),
      throwsFormatException,
    );
    expect(
        await renderCodeProfile(store, profile.id, {
          ProfileResource.settings,
          ProfileResource.extensions,
        }),
        partial);
  });

  testWidgets(
      'parity-cfg-16 exports preview bytes and preserves canceled and read-only targets',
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

    final temp = Directory.systemTemp.createTempSync('alula-profile-export');
    final defaults =
        UserDataProfile.defaultProfile(p.join(temp.path, 'config'));
    final store = UserDataProfileStore(defaults);
    final profile = (await tester.runAsync(() async {
      final created = await store.save(name: 'Portable Demo', icon: 'book');
      await _seed(store, created);
      return created;
    }))!;
    final root = Directory(p.join(temp.path, 'project'))..createSync();
    final workspaceText =
        _write(p.join(root.path, 'workspace.txt'), 'WORKSPACE_DATA');
    final old =
        _write(p.join(temp.path, 'locked.code-profile'), '{"name":"Existing"}');
    final oldBytes = old.readAsBytesSync();
    final journal = p.join(temp.path, 'workspace.json');
    Future<void> setReadOnly(bool readOnly) async {
      final result = Platform.isWindows
          ? await Process.run('attrib', [readOnly ? '+R' : '-R', old.path])
          : await Process.run('chmod', [readOnly ? '444' : '644', old.path]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
    }

    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      await tester.pumpAndSettle();
      await setReadOnly(false);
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

    final window = (await tester
        .runAsync(() => WindowUserDataProfiles.load(store, journal)))!;
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: root.path,
        layoutStore: LayoutStore(path: '$journal.layout'),
        sessionStore: SessionStore(path: journal),
        keybindingsStore: KeybindingsStore(profile: window.current),
        windowProfiles: window,
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pumpAndSettle();

    Future<void> waitFor(bool Function() ready, String reason) async {
      for (var attempt = 0; attempt < 150; attempt++) {
        await tester.pump(const Duration(milliseconds: 25));
        if (ready()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
      }
      fail('Timed out waiting for $reason');
    }

    unawaited(commands.execute('workbench.profiles.actions.manageProfiles'));
    final named = _key(profile.id);
    await waitFor(() => named.evaluate().isNotEmpty, 'named profile');
    await tester.tap(named);
    await tester.pumpAndSettle();

    final export = _key('profile-export-open');
    final prepare = _key('profile-export-prepare');
    final preview = _key('profile-export-preview');
    final save = _key('profile-export-save');
    final path = _key('profile-export-path');
    final confirm = _key('profile-export-path-confirm');
    Future<void> openExport() async {
      await tester.ensureVisible(export);
      await tester.tap(export);
      await tester.pumpAndSettle();
    }

    Future<String> renderPreview() async {
      await tester.tap(prepare);
      await waitFor(() => preview.evaluate().isNotEmpty, 'export preview');
      return tester.widget<SelectableText>(preview).data!;
    }

    Future<void> chooseSave(String file) async {
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(path, findsOneWidget);
      await tester.enterText(path, file);
      await tester.pumpAndSettle();
    }

    await openExport();
    final fullPreview = await renderPreview();
    expect(_object(fullPreview).keys, containsAll(_portableResources));
    await chooseSave(old.path);
    final picker = find.ancestor(of: path, matching: find.byType(AlertDialog));
    await tester.tap(find.descendant(of: picker, matching: find.text('取消')));
    await tester.pumpAndSettle();
    expect(old.readAsBytesSync(), oldBytes);
    expect(preview, findsOneWidget);

    await tester.runAsync(() => setReadOnly(true));
    await chooseSave(old.path);
    await tester.tap(confirm);
    await waitFor(() => _key('profile-export-error').evaluate().isNotEmpty,
        'read-only export error');
    expect(old.readAsBytesSync(), oldBytes);
    expect(preview, findsOneWidget);

    final full = File(p.join(temp.path, 'full.code-profile'));
    await chooseSave(p.withoutExtension(full.path));
    await tester.tap(confirm);
    await waitFor(
        () => full.existsSync() && preview.evaluate().isEmpty, 'retry export');
    expect(full.readAsStringSync(), fullPreview);
    expect(fullPreview, isNot(contains('WORKSPACE_DATA')));

    await openExport();
    await tester.ensureVisible(_key('profile-export-all'));
    await tester.tap(_key('profile-export-all'));
    await tester.pumpAndSettle();
    for (final resource in ['settings', 'extensions']) {
      final option = _key('profile-export-$resource');
      await tester.ensureVisible(option);
      await tester.tap(option);
      await tester.pumpAndSettle();
    }
    final partialPreview = await renderPreview();
    final partial = File(p.join(temp.path, 'partial.code-profile'));
    await chooseSave(partial.path);
    await tester.tap(confirm);
    await waitFor(() => partial.existsSync() && preview.evaluate().isEmpty,
        'partial export');
    expect(partial.readAsStringSync(), partialPreview);
    expect(_object(partialPreview).keys,
        unorderedEquals(['name', 'icon', 'settings', 'extensions']));
    expect(workspaceText.readAsStringSync(), 'WORKSPACE_DATA');

    if (Platform.environment['ALULA_CFG16_PROFILE_FIXTURES']
        case final output?) {
      full.copySync(p.join(output, 'full.code-profile'));
      partial.copySync(p.join(output, 'partial.code-profile'));
    }
  });
}
